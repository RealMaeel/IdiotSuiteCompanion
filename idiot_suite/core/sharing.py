"""Sharing between the player's own computers, through a folder that Google Drive, OneDrive or similar syncs.

Off until the player picks a folder. The app never signs in anywhere: it only reads and writes files there.

Every computer writes only its own files and reads the others', so two computers never change the same file
and the sync tool has nothing to make conflict copies of. What the others wrote is copied into the app's data
folder first: when the shared folder can't be reached, or sharing is turned off, nothing learned is lost.

There is one file per computer and part:
  choices   what the player decided (see choices.py); the newest change wins
  flags     word counts from the player's own clicks in game (Confirm, Rescue, right-click)
  chat      word counts learned from chat labels, and settled messages (no chat log, no senders)
  mobs      this computer's own Mob Stats counts
  play      this computer's own Play Tips counts
  crafts    this computer's own craft counts, for the profession leveling guide
  addons    names and versions of the addons here, only if the player compares computers (modules/othercomputers.py)
  settings  the saved settings of the addons the player picked for that (same place)
With "Same addons on all PCs" there is also a folder Addons\\<computer> with packed addons another one lacks (samefiles.py).
Counts are added up by whoever reads them, so each computer only ever writes what it counted itself.
"""
import functools
import gzip
import hashlib
import json
import os
import math
import platform
import re
import threading
import time
import uuid
import zlib

from . import atomic

FOLDER = "Idiot Suite Sharing"
FORMAT = 1
PARTS = ("choices", "flags", "chat", "mobs", "play", "crafts", "pace", "addons", "settings")
MAX_BYTES = 200 * 1024 * 1024   # unpacked; anything bigger isn't ours


def pack(doc):
    return gzip.compress(json.dumps(doc, sort_keys=True, separators=(",", ":")).encode("utf-8"), 6, mtime=0)


def _no_constant(name):
    raise ValueError(f"{name} isn't a number we use")  # Python reads NaN and Infinity, Lua can't


def unpack(path):
    """A shared file's content, or None if it isn't one of ours (or hasn't fully synced yet).
    Raises OSError when it can't be read right now, e.g. while the sync app holds it."""
    try:
        with gzip.open(path, "rb") as f:
            raw = f.read(MAX_BYTES + 1)
        doc = json.loads(raw.decode("utf-8"), parse_constant=_no_constant) if len(raw) <= MAX_BYTES else None
    except (gzip.BadGzipFile, EOFError, ValueError, zlib.error, RecursionError):
        return None
    if not isinstance(doc, dict) or doc.get("app") != "IdiotSuite" or doc.get("part") not in PARTS:
        return None
    if not re.fullmatch(r"[0-9a-f]{32}", str(doc.get("computer"))) or not isinstance(doc.get("data"), dict):
        return None
    if type(doc.get("written")) not in (int, float) or not math.isfinite(doc["written"]) \
            or type(doc.get("format")) is not int:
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


def locked(fn):
    @functools.wraps(fn)
    def call(self, *a, **k):
        with self.lock:
            return fn(self, *a, **k)
    return call


class Sharing:
    """Used by the runner's thread and by the window, so everything that touches its tables takes the lock."""

    def __init__(self, data_dir, settings):
        self.dir = os.path.join(data_dir, "sharing")
        self.settings = settings
        self.lock = threading.RLock()
        self._me = None
        self._index = None    # {computer: {part: {"written", "name"}}}: the others' files we have copies of
        self._looked = {}     # file name -> (time, size) already looked at
        self._folder = ""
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
    @locked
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
    @locked
    def put(self, part, data):
        """Offer this computer's own data to the others. Does nothing when it hasn't changed.
        data None: there is nothing (yet); a part that was never sent then stays unsent."""
        if not self.on():
            return
        if data is None:
            if part not in atomic.read_json(self._path("out.json")):
                return
            data = {}
        body = hashlib.sha256(json.dumps(data, sort_keys=True).encode("utf-8")).hexdigest()
        state = atomic.read_json(self._path("out.json"))
        if state.get(part, {}).get("body") != body or not os.path.isfile(self._path("out", part + ".gz")):
            doc = {"app": "IdiotSuite", "format": FORMAT, "part": part, "computer": self.me["id"],
                   "name": self.me["name"], "written": time.time(), "data": data}
            atomic.write_bytes(self._path("out", part + ".gz"), pack(doc))
            state[part] = {"body": body}
            atomic.write_json(self._path("out.json"), state)
        self.push()

    @locked
    def unsent(self):
        """Parts whose newest version isn't in the shared folder yet."""
        folder = shared_dir(self.picked)
        state = atomic.read_json(self._path("out.json"))
        return [p for p in PARTS if p in state and (state[p].get("sent") != folder
                                                    or not os.path.isfile(os.path.join(folder, self._file_name(p))))]

    @locked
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
    @locked
    def index(self):
        if self._index is None:
            self._index = atomic.read_json(self._path("others.json"))
        return self._index

    @locked
    def pull(self):
        """Copy what other computers wrote since the last look. True if there was anything new."""
        folder = shared_dir(self.picked)
        if not self.reachable() or not os.path.isdir(folder):
            return False
        if folder != self._folder:
            self._folder = folder
            self._looked, self.newer = {}, set()
        new = False
        try:
            entries = [e for e in os.scandir(folder) if e.name.endswith(".json.gz") and not e.name.startswith(".")]
        except OSError:
            return False
        for e in entries:
            try:
                info = e.stat()
                sig = (info.st_mtime_ns, info.st_size)
                if self._looked.get(e.name) == sig:
                    continue
                doc = unpack(e.path)
            except OSError:
                continue  # looked at again next time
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

    @locked
    def version(self, part):
        """Changes whenever another computer's data for this part does ('' while there is none)."""
        return ",".join(f"{c[:8]}:{p[part]['written']}" for c, p in sorted(self.index().items()) if part in p)

    def others(self, part):
        """[data] of the other computers for this part. Treat as read-only."""
        return [d["data"] for d in self.docs(part)]

    @locked
    def docs(self, part):
        """The same with who wrote it: [{"computer", "name", "written", "data"}]."""
        v = self.version(part)
        if self._cache.get(part, ("", None))[0] != v:
            docs = []
            for c, p in sorted(self.index().items()):
                path = self._path("others", f"{c}-{part}.gz")
                if part in p and os.path.isfile(path):
                    docs.append(unpack(path))
            self._cache[part] = (v, [d for d in docs if d])
        return self._cache[part][1] if v else []

    # -- for the modules: run once more when others sent something, or sharing was just turned on
    def _token(self, parts):
        return "|".join([shared_dir(self.picked), *(self.version(p) for p in parts)])

    def due(self, state, *parts):
        return self.on() and state.get("shared") != self._token(parts)

    def mark(self, state, *parts):
        if self.on():
            state.set("shared", self._token(parts))

    # -- for the window
    @locked
    def newer_ones(self):
        return sorted(self.newer)

    @locked
    def computers(self):
        """[(name, time of its newest file)], newest first."""
        out = [(max(p.values(), key=lambda x: x["written"])["name"], max(x["written"] for x in p.values()))
               for p in self.index().values() if p]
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
