"""The other addons on the player's computers: which PC has what, and the same settings on all of them.

Off until the player turns on comparing (on top of sharing, see core/sharing.py). Then this PC's addon names and
versions go into the shared folder, and the saved settings of the addons the player picked, one by one.

A settings file is taken over from another PC only if that PC had this PC's version and changed it since. If both
changed it, nothing is overwritten: the player picks one. Files are only written while WoW is closed (the game
writes them all when it closes), and the old one is backed up first. The checkup's "Fix for me" writes the same files:
both hold checkup_fix.LOCK from reading a file until it's written.

Where windows are, how big and at what scale stays with each PC (core/placement.py): two versions of a file that differ
in nothing else count as the same, and a file that's taken over keeps this PC's places.

With "the same addons on all PCs" (core/samefiles.py) that goes for every addon, and the addons themselves follow too."""
import hashlib
import json
import os
import re
import shutil
import time
import uuid

from ..core import atomic, checkup_fix, library, paths, placement, samefiles, wowproc
from ..core.module import Module, RunResult

MAX_FILE = 40 << 20
QUIET = 10        # seconds: a file saved more recently than this may still be being written
KEEP_BACKUPS = 5  # per addon
MAX_ALL = 150 << 20  # all settings together: core/sharing.py reads files up to 200 MB
ENABLED = "AddOns.txt"  # which addons a character has turned on: shared like one addon's settings
FILES = "apart"   # where the settings are in the shared file
UNREADABLE = "Its settings couldn't be read, so this PC keeps its own."
HISTORY = 60      # earlier versions remembered per file
CHAT = re.compile(rb"\|Hplayer:|\|HBNplayer:")  # chat lines the game made: an addon that saved the player's chat


def _hash(data):
    return hashlib.sha256(data).hexdigest()[:32]


def _text(data):
    return data.decode("utf-8", "surrogateescape")


def _rest(rel, data):
    """What the file says apart from where windows are: the same for two PCs with the same settings."""
    if not rel.endswith("/" + ENABLED):
        try:
            return placement.rest_hash(_text(data))
        except placement.Unreadable:
            pass
    return _hash(data)


def _track(known, rel, data, at):
    """Notice a new version of a file. Versions have ids of their own: the same content can come back later."""
    e, h = known.get(rel), _hash(data)
    if e and e["hash"] == h and e.get("rest"):
        return
    rest = _rest(rel, data)
    if e and rest == e.get("rest", rest if e["hash"] == h else None):  # only a window moved, or nothing at all
        e.update(hash=h, rest=rest)
    else:
        known[rel] = {"hash": h, "rest": rest, "id": uuid.uuid4().hex[:16], "old": _old(e["old"], [e["id"]]) if e else [], "at": at}


def _old(*lists):
    return list(dict.fromkeys(h for x in lists for h in x))[-HISTORY:]


def _path_ok(rel, folders):
    """account/<addon>.lua or char/<realm>/<name>/<addon>.lua, for one of the addon's own folders."""
    parts = str(rel).split("/")
    if parts[-1] == ENABLED:
        return len(parts) == 4 and parts[0] == "char" and ENABLED in folders and all(library.NAME.match(p) for p in parts)
    return (len(parts), parts[0]) in ((2, "account"), (4, "char")) and all(library.NAME.match(p) for p in parts) \
        and parts[-1].endswith(".lua") and parts[-1][:-4] in folders


def _entry_ok(e):
    return isinstance(e, dict) and all(isinstance(e.get(k), str) for k in ("hash", "rest", "id", "text")) \
        and isinstance(e.get("old"), list) and isinstance(e.get("at"), (int, float)) \
        and _hash(e["text"].encode("utf-8", "surrogateescape")) == e["hash"]


class OtherComputers(Module):
    id = "othercomputers"
    name = "Other computers"
    listed = False
    always_watch = True
    run_while_wow_open = True  # reading only: settings are written once WoW is closed

    def inactive_reason(self, ctx):
        if not ctx.sharing.on() or not ctx.settings.data.get("addons", {}).get("compare"):
            return "Turned off."
        if not ctx.wow_dir:
            return "WoW folder not set."
        return ""

    # ------------------------------------------------------------ files
    def _account(self, ctx):
        """The account's folder, or '' when it isn't clear which one."""
        name = ctx.settings.get("account")
        if not name:
            names = paths.accounts(ctx.wow_dir)
            name = names[0] if len(names) == 1 else ""
        base = os.path.join(ctx.wow_dir, "WTF", "Account", name) if name else ""
        return base if base and os.path.isdir(base) else ""

    @staticmethod
    def _file(base, rel):
        parts = rel.split("/")
        if parts[0] == "account":
            return os.path.join(base, "SavedVariables", parts[1])
        if parts[3] == ENABLED:
            return os.path.join(base, *parts[1:])
        return os.path.join(base, parts[1], parts[2], "SavedVariables", parts[3])

    _lib = (None, {})

    def _installed(self, ctx):
        """library.installed(), read again only when a folder changed: this is asked for at every look."""
        stamp = [ctx.wow_dir, library.stamp(ctx.wow_dir)]
        if self._lib[0] != stamp:
            self._lib = (stamp, library.installed(ctx.wow_dir))
        return self._lib[1]

    @staticmethod
    def _spots(base):
        """[(prefix, folder, {file names in it})]: where settings are, for the account and each character."""
        spots = [("account", os.path.join(base, "SavedVariables"))]
        for realm in _dirs(base):
            if realm.lower() != "savedvariables":
                spots += [(f"char/{realm}/{c}", os.path.join(base, realm, c, "SavedVariables"))
                          for c in _dirs(os.path.join(base, realm))]
        out = []
        for prefix, folder in spots:
            try:
                names = {e.name.lower() for e in os.scandir(folder)}
            except OSError:
                names = set()
            out.append((prefix, folder, names))
        return out

    @staticmethod
    def _files(base, folders, spots=None):
        """{rel: path} of an addon's settings on this PC."""
        out = {}
        spots = OtherComputers._spots(base) if spots is None else spots
        if ENABLED in folders:
            return {f"{p}/{ENABLED}": os.path.join(os.path.dirname(d), ENABLED) for p, d, _ in spots[1:]
                    if os.path.isfile(os.path.join(os.path.dirname(d), ENABLED))}
        for prefix, folder, names in spots:
            for f in folders:
                path = os.path.join(folder, f + ".lua")
                if f.lower() + ".lua" in names and os.path.isfile(path):
                    out[f"{prefix}/{f}.lua"] = path
        return out

    # ------------------------------------------------------------ which addons share their settings
    @staticmethod
    def same_on(ctx):
        """Did the player ask for the same addons on all computers, here?"""
        cfg = ctx.settings.data.get("addons", {})
        return bool(cfg.get("compare") and cfg.get("same"))

    def picks(self, ctx, lib=None):
        """{addon: {"on", "at", "folders", "name"}}, the newest choice from any of the computers. With the same addons
        everywhere, every addon is on ("auto") unless the player turned it off."""
        out, same = {}, self.same_on(ctx)
        if same:
            lib = self._installed(ctx) if lib is None else lib
            out = {aid: {"on": True, "at": 0, "folders": list(a["folders"]), "name": a["name"], "auto": True}
                   for aid, a in lib.items()}
            out[ENABLED] = {"on": True, "at": 0, "folders": [ENABLED], "name": "Which addons are turned on", "auto": True}
        for table in [self.state(ctx).get("picks") or {}, *(d.get("on") or {} for d in ctx.sharing.others("settings"))]:
            for aid, p in table.items() if isinstance(table, dict) else ():
                if not (isinstance(p, dict) and library.NAME.match(aid) and aid.lower() not in library.OURS
                        and isinstance(p.get("at"), (int, float)) and isinstance(p.get("folders"), list)):
                    continue
                if p.get("auto") and not same:
                    continue
                folders = [f for f in p["folders"] if isinstance(f, str) and library.NAME.match(f)
                           and f.lower() not in library.OURS and not f.lower().startswith("blizzard_")]
                if aid not in out or p["at"] > out[aid]["at"]:
                    out[aid] = {"on": bool(p.get("on")), "at": p["at"], "folders": folders,
                                "name": str(p.get("name") or aid)[:80], **({"auto": True} if p.get("auto") else {})}
        return out

    @staticmethod
    def _chosen(picks):
        return {aid: p for aid, p in picks.items() if not p.get("auto")}

    def pick(self, ctx, aid, on, addon):
        st = self.state(ctx)
        table = self.picks(ctx)
        table[aid] = {"on": bool(on), "at": time.time(), "folders": list(addon["folders"]), "name": addon["name"]}
        st.set("picks", self._chosen(table))
        st.set("signature", None)
        st.save()

    # ------------------------------------------------------------ running
    def _signature(self, ctx):
        base = self._account(ctx)
        sig = [library.stamp(ctx.wow_dir), base, ctx.sharing.picked, ctx.sharing.version("settings"),
               ctx.sharing.version("addons"), self.same_on(ctx), ctx.sharing.reachable()]
        spots = self._spots(base) if base else []
        for aid, p in sorted(self.picks(ctx).items()):
            files = self._files(base, p["folders"], spots) if p["on"] and base else {}
            sig.append([aid, p["on"], sorted([rel, *_stat(path)] for rel, path in files.items())])
        return sig

    def needs_run(self, ctx, playing=False):
        st = self.state(ctx)
        if st.get("waiting") and not wowproc.forever_running(ctx.wow_dir):
            return True
        if samefiles.due(st) or samefiles.arrived(st) and not wowproc.forever_running(ctx.wow_dir):
            return True
        return st.get("signature") != self._signature(ctx)

    def run(self, ctx):
        samefiles.sync(ctx, self.state(ctx), self.same_on(ctx), ctx.say(self.id))  # the addons first: new settings may need them
        with checkup_fix.LOCK:
            return self._run(ctx)

    def _run(self, ctx):
        st, sharing, say = self.state(ctx), ctx.sharing, ctx.say(self.id)
        signature = self._signature(ctx)
        lib = library.installed(ctx.wow_dir)
        sharing.put("addons", {"list": {i: {"name": a["name"], "version": a["version"]} for i, a in lib.items()},
                               **samefiles.offer(st, self.same_on(ctx))})
        picks = self.picks(ctx, lib)
        st.set("picks", self._chosen(picks))
        self._moved(ctx, st, lib)
        older = samefiles.older_here(ctx, lib) if self.same_on(ctx) else set()
        base = self._account(ctx)
        table = atomic.read_json(st.file("files.json"))
        running = wowproc.forever_running(ctx.wow_dir)
        out, problems, clashes, waiting, busy = {}, {}, {}, set(), False
        docs = sharing.docs("settings")
        for aid, p in sorted(picks.items()):
            if not p["on"] or not base:
                continue
            mine, problem = self._read(base, p["folders"], running)
            if mine is None:  # the game is writing right now: this addon waits for the next look
                busy = True
                out = None
                break
            if problem:
                problems[aid] = problem
                continue
            known = table.setdefault(aid, {})
            for rel, (data, at) in mine.items():
                _track(known, rel, data, at)
            if aid in older:
                problems[aid] = "Another computer has a newer version. The settings follow once that's here too."
            try:
                took = "" if aid in older else self._take(ctx, aid, p, base, mine, known, docs, running, clashes, waiting)
            except placement.Unreadable:
                took, problems[aid] = "", UNREADABLE
            if took:
                say(f"{p['name']}: settings taken over from {took}.")
            out[aid] = {rel: {**known[rel], "text": _text(data)} for rel, (data, _) in mine.items()}
        if out is not None:
            left = MAX_ALL
            for aid in sorted(out, key=lambda a: sum(len(e["text"]) for e in out[a].values())):
                left -= sum(len(json.dumps(e["text"])) + 5000 for e in out[aid].values())
                if left < 0:
                    problems[aid] = "All your addons' settings together are too big to share, so the biggest stay on this PC."
                    del out[aid]
            # "files" is what companions up to 0.22 wrote and read: they'd copy the window places as well
            sharing.put("settings", {"on": picks, FILES: out})
        atomic.write_json(st.file("files.json"), table)
        if not busy:  # else what was found last time still counts
            st.set("problems", problems)
            if len(clashes) > len(st.get("clashes") or {}):
                say(f"{len(clashes)} addon{' has' if len(clashes) == 1 else 's have'} other settings on another computer. "
                    "Pick which to keep on the Addons tab.")
            st.set("clashes", clashes)
            st.set("waiting", sorted(waiting))
        st.set("signature", None if busy else self._signature(ctx) if out is not None else signature)
        n = len(clashes)
        return RunResult(True, f"{n} addon{'' if n == 1 else 's'} changed on two computers." if n else "Up to date.")

    @staticmethod
    def _read(base, folders, running):
        """({rel: (content, saved at)}, problem). None instead of the first if the game may still be writing."""
        out = {}
        for rel, path in OtherComputers._files(base, folders).items():
            try:
                info = os.stat(path)
                if running and time.time() - info.st_mtime < QUIET:
                    return None, ""
                if info.st_size > MAX_FILE:
                    return {}, "Its settings are too big to share."
                with open(path, "rb") as f:
                    data = f.read()
            except OSError:
                return None, ""
            if CHAT.search(data):
                return {}, "It saves your chat in its settings, and chat never leaves this PC."
            out[rel] = (data, info.st_mtime)
        return out, ""

    def _take(self, ctx, aid, p, base, mine, known, docs, running, clashes, waiting):
        """Bring in what other computers changed. Returns the name of the computer it came from, or ''."""
        best = {}
        for doc in docs:
            files = doc["data"][FILES].get(aid) if isinstance(doc["data"].get(FILES), dict) else None
            for rel, e in files.items() if isinstance(files, dict) else ():
                if not _path_ok(rel, p["folders"]) or not _entry_ok(e):
                    continue
                own = known.get(rel) if rel in mine else None
                if own and own["rest"] == e["rest"]:
                    if e["id"] < own["id"]:  # the same thing under two ids: both go on with the lower one
                        own["old"], own["id"] = _old(e["old"], own["old"], [own["id"]]), e["id"]
                elif own and e["id"] in own["old"]:
                    pass  # theirs is an earlier one of ours: they'll take ours
                elif own and own["id"] not in e["old"]:
                    c = clashes.setdefault(aid, {"name": p["name"], "with": {}, "at": 0})
                    c["at"] = max(c["at"], own["at"])
                    c["with"][doc["computer"]] = {"name": doc["name"],
                                                  "at": max(e["at"], c["with"].get(doc["computer"], {}).get("at", 0))}
                elif rel not in best or best[rel][0]["id"] in e["old"] \
                        or (e["id"] not in best[rel][0]["old"] and e["at"] > best[rel][0]["at"]):
                    best[rel] = (e, doc["name"])
        if aid in clashes or not best:  # an addon's files belong together: all of them wait for the player's pick
            return ""
        if running or wowproc.forever_running(ctx.wow_dir):  # it can have been started since
            waiting.add(aid)
            return ""
        self._write(ctx, aid, base, mine, known, {rel: e for rel, (e, _) in best.items()})
        return next(iter(best.values()))[1]

    def _write(self, ctx, aid, base, mine, known, new):
        files = {}
        for rel, e in new.items():
            text = e["text"]
            if rel in mine and not rel.endswith("/" + ENABLED) and _rest(rel, mine[rel][0]) != e["rest"]:
                text = placement.keep_places(text, _text(mine[rel][0]))
            files[rel] = text.encode("utf-8", "surrogateescape")
        for rel in [r for r in files if r in mine and known[r]["rest"] == new[r]["rest"]]:
            del files[rel]  # nothing but windows differs
        self._backup(ctx, aid, {rel: mine[rel][0] for rel in files if rel in mine})
        for rel, data in files.items():
            e = new[rel]
            atomic.write_bytes(self._file(base, rel), data)
            known[rel] = {"hash": _hash(data), **{k: e[k] for k in ("rest", "id", "old", "at")}}
            mine[rel] = (data, e["at"])

    def _backup(self, ctx, aid, files):
        if not files:
            return
        spot = os.path.join(ctx.data_dir, "backup", "settings", aid)
        folder = os.path.join(spot, time.strftime("%Y-%m-%d %H%M%S"))
        for rel, data in files.items():
            atomic.write_bytes(os.path.join(folder, *rel.split("/")), data)
        keep = ((self.state(ctx).get("moved") or {}).get(aid) or {}).get("folder")
        for old in sorted(_dirs(spot))[:-KEEP_BACKUPS]:
            if old != keep:
                shutil.rmtree(os.path.join(spot, old), ignore_errors=True)

    # ------------------------------------------------------------ window places that came along up to 0.22
    def _moved(self, ctx, st, lib):
        """Once: which addons' windows aren't where they were before another computer's settings came in? The oldest
        backup says so. {addon: {"name", "folder", "at"}}"""
        if st.get("moved") is not None:
            return
        base, root, out = self._account(ctx), os.path.join(ctx.data_dir, "backup", "settings"), {}
        for aid in _dirs(root) if base else ():
            folder = next(iter(_dirs(os.path.join(root, aid))), None)
            if folder and aid in lib and any(True for _ in self._put_back_files(base, os.path.join(root, aid, folder), lib[aid]["folders"])):
                out[aid] = {"name": lib[aid]["name"], "folder": folder, "at": _when(folder)}
        if base:
            st.set("moved", out)

    def _put_back_files(self, base, folder, folders):
        """(rel, the file now, the same with the windows where they were) for each file in which that differs."""
        for rel, path in _below(folder):
            if not _path_ok(rel, folders) or rel.endswith("/" + ENABLED):
                continue
            try:
                with open(path, "rb") as f, open(self._file(base, rel), "rb") as g:
                    then, now = f.read(), g.read()
                text = placement.keep_places(_text(now), _text(then), drop=False).encode("utf-8", "surrogateescape")
            except (OSError, placement.Unreadable):
                continue
            if placement.places(_text(text)) != placement.places(_text(now)):
                yield rel, now, text

    def put_back(self, ctx, yes=True):
        """The player's answer: the windows go back to where they were on this PC, or stay. Everything else stays as it is."""
        with checkup_fix.LOCK:
            st, base = self.state(ctx), self._account(ctx)
            moved = st.get("moved") or {}
            if yes and wowproc.forever_running(ctx.wow_dir):
                raise library.LibraryError("Close WoW first. It would write its own settings over these when it closes.")
            lib = library.installed(ctx.wow_dir)
            for aid, m in sorted(moved.items()) if yes and base else ():
                folder = os.path.join(ctx.data_dir, "backup", "settings", aid, m["folder"])
                files = list(self._put_back_files(base, folder, lib[aid]["folders"])) if aid in lib else []
                self._backup(ctx, aid, {rel: now for rel, now, _ in files})
                for rel, _, data in files:
                    atomic.write_bytes(self._file(base, rel), data)
            st.set("moved", {})
            st.set("signature", None)
            st.save()
            return len(moved)

    # ------------------------------------------------------------ for the window
    def settle(self, ctx, aid, computer=None):
        """The player's pick after a change on two computers: this PC's settings (None), or that computer's.
        Raises LibraryError if it can't be done now."""
        with checkup_fix.LOCK:
            self._settle(ctx, aid, computer)

    def settle_all(self, ctx, computer=None):
        """The same pick for every addon that waits for one. Another computer's: only where that one has settings."""
        with checkup_fix.LOCK:
            for aid, c in sorted((self.state(ctx).get("clashes") or {}).items()):
                if not computer or computer in c["with"]:
                    self._settle(ctx, aid, computer)

    def _settle(self, ctx, aid, computer):
        st, base = self.state(ctx), self._account(ctx)
        p = self.picks(ctx).get(aid)
        running = wowproc.forever_running(ctx.wow_dir)
        if computer and running:
            raise library.LibraryError("Close WoW first. It would write its own settings over these when it closes.")
        mine, problem = self._read(base, p["folders"], running) if base and p else (None, "")
        if mine is None or problem:
            raise library.LibraryError(problem or "The game is saving right now. Try again in a moment.")
        table = atomic.read_json(st.file("files.json"))
        known, new = table.setdefault(aid, {}), {}
        for rel, (data, at) in mine.items():
            _track(known, rel, data, at)
        for doc in ctx.sharing.docs("settings"):
            for rel, e in ((doc["data"].get(FILES) or {}).get(aid) or {}).items():
                if not _path_ok(rel, p["folders"]) or not _entry_ok(e):
                    continue
                if doc["computer"] == computer:
                    new[rel] = e
                elif not computer and rel in known and known[rel]["rest"] != e["rest"]:
                    known[rel]["old"] = _old(known[rel]["old"], e["old"], [e["id"]])
        if computer:
            try:
                self._write(ctx, aid, base, mine, known, new)
            except placement.Unreadable:
                raise library.LibraryError(UNREADABLE)
        atomic.write_json(st.file("files.json"), table)
        clashes = dict(st.get("clashes") or {})
        clashes.pop(aid, None)
        st.set("clashes", clashes)
        st.set("signature", None)
        st.save()

    def computers(self, ctx):
        """[(name, when, {addon: {"name", "version"}})] of the other computers that compare too."""
        out = []
        for d in ctx.sharing.docs("addons"):
            theirs = d["data"].get("list")
            if isinstance(theirs, dict):
                out.append((d["name"], d["written"], {str(i): {"name": str(a.get("name") or i), "version": str(a.get("version") or "")}
                                                     for i, a in theirs.items() if isinstance(a, dict)}))
        return sorted(out, key=lambda x: -x[1])

    def turn(self, ctx, on, same=False):
        ctx.settings.data.setdefault("addons", {}).update(compare=bool(on), same=bool(on and same))
        ctx.settings.save()
        if not (on and same):
            samefiles.stop(ctx, self.state(ctx))
        if not on:  # take back what this PC offered
            ctx.sharing.put("addons", None)
            ctx.sharing.put("settings", None)
        st = self.state(ctx)
        st.set("signature", None)
        st.save()


def _when(folder):
    try:
        return time.mktime(time.strptime(folder, "%Y-%m-%d %H%M%S"))
    except ValueError:
        return 0


def _below(folder):
    """[(its path from there with /, path)] of all files in a folder."""
    return [(os.path.relpath(os.path.join(d, f), folder).replace(os.sep, "/"), os.path.join(d, f))
            for d, _, files in os.walk(folder) for f in sorted(files)]


def _stat(path):
    try:
        s = os.stat(path)
        return [s.st_mtime_ns, s.st_size]
    except OSError:
        return [0, 0]


def _dirs(path):
    try:
        return sorted(e.name for e in os.scandir(path) if e.is_dir())
    except OSError:
        return []
