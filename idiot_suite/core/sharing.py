"""Sharing between the player's own computers, through a folder that Google Drive, OneDrive or similar syncs.

Off until the player picks a folder. The app never signs in anywhere: it only reads and writes files there.

Every computer writes only its own files and reads the others', so two computers never change the same file
and the sync tool has nothing to make conflict copies of. What the others wrote is copied into the app's data
folder first: when the shared folder can't be reached, or sharing is turned off, nothing learned is lost.

There is one file per computer and part:
  choices   what the player decided (see choices.py); the newest change wins
  chat      word counts learned from chat labels, and settled messages (no chat log, no senders)
  mobs      this computer's own Mob Stats counts    } added up by whoever reads them, so each computer
  play      this computer's own Play Tips counts    } only ever writes what it counted itself
"""
import gzip
import hashlib
import json
import os
import platform
import re
import time
import uuid
import zlib

from . import atomic

FOLDER = "Idiot Suite Sharing"
FORMAT = 1
PARTS = ("choices", "chat", "mobs", "play")
MAX_BYTES = 200 * 1024 * 1024   # unpacked; anything bigger isn't ours


def pack(doc):
    return gzip.compress(json.dumps(doc, sort_keys=True, separators=(",", ":")).encode("utf-8"), 6, mtime=0)


def unpack(path):
    """A shared file's content, or None if it isn't one of ours (or hasn't fully synced yet)."""
    try:
        with gzip.open(path, "rb") as f:
            raw = f.read(MAX_BYTES + 1)
        doc = json.loads(raw.decode("utf-8")) if len(raw) <= MAX_BYTES else None
    except (OSError, EOFError, ValueError, zlib.error, RecursionError):
        return None
    if not isinstance(doc, dict) or doc.get("app") != "IdiotSuite" or doc.get("part") not in PARTS:
        return None
    if not re.fullmatch(r"[0-9a-f]{32}", str(doc.get("computer"))) or not isinstance(doc.get("data"), dict):
        return None
    if not isinstance(doc.get("written"), (int, float)) or not isinstance(doc.get("format"), int):
        return None
    doc["name"] = str(doc.get("name") or "another computer")[:60]
    return doc


def suggest_folder():
    """Where a synced folder usually is on this PC, to start the folder picker there ('' if none found)."""
    home = os.path.expanduser("~")
    found = [f"{d}:\\My Drive" for d in "GHIJKLDEF"] if os.name == "nt" else []
    found += [os.path.join(home, "My Drive"), os.path.join(home, "Google Drive"), os.environ.get("OneDrive") or "",
              os.path.join(home, "Dropbox")]
    return next((p for p in found if p and os.path.isdir(p)), "")


def shared_dir(picked):
    """The folder for our files inside the one the player picked (which may already be ours)."""
    if not picked:
        return ""
    picked = os.path.normpath(picked)
    return picked if os.path.basename(picked).lower() == FOLDER.lower() else os.path.join(picked, FOLDER)


class Sharing:
    def __init__(self, data_dir, settings):
        self.dir = os.path.join(data_dir, "sharing")
        self.settings = settings
        self._me = None
        self._index = None    # {computer: {part: {"written", "name"}}}: the others' files we have copies of
        self._looked = {}     # file name -> (time, size) already looked at
        self._cache = {}      # part -> (version, data)
        self.newer = set()    # computers whose companion is newer than this one can read

    # -- where things are
    @property
    def picked(self):
        return self.settings.data.get("sharing", {}).get("folder") or ""

    def on(self):
        return bool(self.picked)

    def reachable(self):
        return self.on() and os.path.isdir(self.picked)

    def _path(self, *names):
        return os.path.join(self.dir, *names)

    @property
    def me(self):
        """This computer: {"id", "name", "joined"}, made the first time sharing is used."""
        if self._me is None:
            self._me = atomic.read_json(self._path("this-computer.json"))
            if not self._me.get("id"):
                self._me = {"id": uuid.uuid4().hex, "name": platform.node() or "PC", "joined": time.time()}
                atomic.write_json(self._path("this-computer.json"), self._me)
        return self._me

    def _file_name(self, part):
        name = re.sub(r"[^\w-]+", "-", self.me["name"])[:40]
        return f"{name}-{self.me['id'][:8]}-{part}.json.gz"

    # -- out
    def put(self, part, data):
        """Offer this computer's own data to the others. Does nothing when it hasn't changed."""
        if not self.on():
            return
        body = hashlib.sha256(json.dumps(data, sort_keys=True).encode("utf-8")).hexdigest()
        state = atomic.read_json(self._path("out.json"))
        if state.get(part, {}).get("body") != body or not os.path.isfile(self._path("out", part + ".gz")):
            doc = {"app": "IdiotSuite", "format": FORMAT, "part": part, "computer": self.me["id"],
                   "name": self.me["name"], "written": time.time(), "data": data}
            atomic.write_bytes(self._path("out", part + ".gz"), pack(doc))
            state[part] = {"body": body}
            atomic.write_json(self._path("out.json"), state)
        self.push()

    def unsent(self):
        """Parts whose newest version isn't in the shared folder yet."""
        folder = shared_dir(self.picked)
        state = atomic.read_json(self._path("out.json"))
        return [p for p in PARTS if p in state and (state[p].get("sent") != folder
                                                    or not os.path.isfile(os.path.join(folder, self._file_name(p))))]

    def push(self):
        if not self.reachable():
            return
        folder = shared_dir(self.picked)
        for part in self.unsent():
            try:
                with open(self._path("out", part + ".gz"), "rb") as f:
                    data = f.read()
                atomic.write_bytes(os.path.join(folder, self._file_name(part)), data)
            except OSError:
                return  # tried again at the next look
            state = atomic.read_json(self._path("out.json"))
            state[part]["sent"] = folder
            atomic.write_json(self._path("out.json"), state)

    # -- in
    def index(self):
        if self._index is None:
            self._index = atomic.read_json(self._path("others.json"))
        return self._index

    def pull(self):
        """Copy what other computers wrote since the last look. True if there was anything new."""
        folder = shared_dir(self.picked)
        if not self.reachable() or not os.path.isdir(folder):
            return False
        new = False
        try:
            entries = [e for e in os.scandir(folder) if e.name.endswith(".json.gz") and not e.name.startswith(".")]
        except OSError:
            return False
        for e in entries:
            try:
                info = e.stat()
                sig = (folder, info.st_mtime_ns, info.st_size)
                if self._looked.get(e.name) == sig:
                    continue
                doc = unpack(e.path)
            except OSError:
                continue
            self._looked[e.name] = sig
            if not doc or doc["computer"] == self.me["id"]:
                continue
            if doc["format"] > FORMAT:
                self.newer.add(doc["name"])
                continue
            have = self.index().setdefault(doc["computer"], {})
            if have.get(doc["part"], {}).get("written", 0) >= doc["written"]:
                continue
            atomic.write_bytes(self._path("others", f"{doc['computer']}-{doc['part']}.gz"), pack(doc))
            have[doc["part"]] = {"written": doc["written"], "name": doc["name"]}
            atomic.write_json(self._path("others.json"), self.index())
            new = True
        return new

    def version(self, part):
        """Changes whenever another computer's data for this part does ('' while there is none)."""
        return ",".join(f"{c[:8]}:{p[part]['written']}" for c, p in sorted(list(self.index().items())) if part in p)

    def others(self, part):
        """[data] of the other computers for this part. Treat as read-only."""
        v = self.version(part)
        if self._cache.get(part, ("", None))[0] != v:
            docs = [unpack(self._path("others", f"{c}-{part}.gz")) for c, p in sorted(self.index().items()) if part in p]
            self._cache[part] = (v, [d["data"] for d in docs if d])
        return self._cache[part][1] if v else []

    # -- for the modules: run once more when others sent something, or sharing was just turned on
    def _token(self, part):
        return f"{shared_dir(self.picked)}|{self.version(part)}"

    def due(self, state, part):
        return self.on() and state.get("shared") != self._token(part)

    def mark(self, state, part):
        if self.on():
            state.set("shared", self._token(part))

    # -- for the window
    def computers(self):
        """[(name, time of its newest file)], newest first."""
        out = [(max(p.values(), key=lambda x: x["written"])["name"], max(x["written"] for x in p.values()))
               for p in list(self.index().values()) if p]
        return sorted(out, key=lambda x: -x[1])


def add_counts(a, b, keep=("name", "sc")):
    """a + b for nested tables of counts. Names (and spell schools) are kept, not added."""
    out = dict(a)
    for k, v in b.items():
        if isinstance(v, dict):
            mine = out.get(k)
            out[k] = add_counts(mine if isinstance(mine, dict) else {}, v, keep)
        elif k in keep:
            out.setdefault(k, v)
        elif isinstance(v, (int, float)) and not isinstance(v, bool):
            mine = out.get(k, 0)
            out[k] = (mine if isinstance(mine, (int, float)) else 0) + v
        else:
            out.setdefault(k, v)
    return out
