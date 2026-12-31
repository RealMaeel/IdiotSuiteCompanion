"""Turning off, for the player, what the addon checkup found: only after they saw the list and agreed, and only while
WoW is closed (the game writes its own copy of these files when it closes).

A change is one on/off setting in an addon's saved settings, or one addon in a character's addon list. Everything else in
the file stays as it was, byte for byte: the setting is changed in the text itself, and the result is read back and
compared before it's written. If anything looks different from what's expected, nothing is written and the player gets the
written steps instead. Undo is the same change the other way, so whatever the player changed since then stays."""
import os
import re
import shutil
import threading
import time

from . import atomic, wowproc

KEEP = 20           # fixes that can still be undone
LOCK = threading.RLock()    # held while changing addons' saved settings, here and in modules/othercomputers.py


class CantFix(Exception):
    """Not safe to change. The text is for the player."""


def told(changes):
    """The changes in words, one line for each addon and the characters it's for."""
    out = {}
    for ch in changes:
        out.setdefault((ch["addon"], ch["what"] is None, tuple(ch["chars"]) if ch["what"] else None), []).append(ch)
    lines = []
    for (addon, whole, chars), chs in out.items():
        names = ", ".join(dict.fromkeys(n for ch in chs for n in ch["chars"]))
        what = "the whole addon" if whole else ", ".join(dict.fromkeys(ch["what"] for ch in chs))
        lines.append(f"{addon}: {what} (for {names})")
    return lines


# ------------------------------------------------------------ one setting in a file WoW wrote
def _reader(text, at):
    from ..vendor.trainer_core import LuaReader
    r = LuaReader(text)
    r.i = at
    return r


def _same(a, b):
    if type(a) is bool or type(b) is bool:
        return a is b
    return a == b


def _entry(text, at, key):
    """Where the value of key is in the table that starts at `at`: (start, end), or None. The last one wins, as in Lua."""
    r, n, found = _reader(text, at), 0, None
    r.ws()
    if text[r.i] != "{":
        raise ValueError("not a table")
    r.i += 1
    while True:
        r.ws()
        if text[r.i] == "}":
            return found
        m = re.compile(r"([A-Za-z_]\w*)\s*=").match(text, r.i)
        if text[r.i] == "[":
            r.i += 1
            k = r.value()
            r.ws()
            if text[r.i] != "]":
                raise ValueError("no ]")
            r.i += 1
            r.ws()
            if text[r.i] != "=":
                raise ValueError("no =")
            r.i += 1
        elif m:
            k, r.i = m.group(1), m.end()
        else:
            n += 1
            k = n
        r.ws()
        start = r.i
        r.value()
        if _same(k, key):
            found = (start, r.i)
        r.ws()
        if text[r.i] in ",;":
            r.i += 1
        elif text[r.i] != "}":
            raise ValueError("no comma")


def _tables(v):
    """Lists and tables read the same way, so that two readings can be compared."""
    if isinstance(v, list):
        v = {float(i + 1): x for i, x in enumerate(v)}
    return {k: _tables(x) for k, x in v.items()} if isinstance(v, dict) else v


def set_switch(text, var, keys, on, create=False):
    """The text with one on/off setting changed. create: tables on the way there may be added; otherwise only the last
    key may be missing (addons leave out what's still at its default)."""
    m = re.search(rf"^{re.escape(var)}\s*=\s*", text, re.M)
    if not m:
        raise CantFix("The addon hasn't saved its settings yet.")
    word = "true" if on else "false"
    try:
        want = _tables(_reader(text, m.end()).value())
        at, new = m.end(), None
        for i, k in enumerate(keys):
            span = _entry(text, at, k)
            if span is None:
                if not isinstance(k, str) or not re.fullmatch(r"[^\"\\\r\n]+", k) or i < len(keys) - 1 and not create:
                    raise CantFix("The setting isn't where it was expected.")
                eol = "\r\n" if "\r\n" in text else "\n"
                inner = word
                for x in reversed(keys[i + 1:]):
                    inner = f'{{{eol}["{x}"] = {inner},{eol}}}'
                brace = text.index("{", at) + 1
                new = f'{text[:brace]}{eol}["{k}"] = {inner},{text[brace:]}'
                break
            at = span[0]
        else:
            if text[slice(*span)] not in ("true", "false"):
                raise CantFix("The setting isn't a plain on or off.")
            new = text[:span[0]] + word + text[span[1]:]
        spot = want
        for k in keys[:-1]:
            spot = spot.setdefault(k, {})
        spot[keys[-1]] = bool(on)
        if _tables(_reader(new, m.end()).value()) != want:
            raise CantFix("The changed settings didn't read back right.")
    except (ValueError, IndexError, RecursionError, AttributeError, TypeError):
        raise CantFix("The addon's settings couldn't be read.")
    return new


def set_addon(text, folder, on):
    """A character's addon list with one addon turned on or off. An addon that isn't listed is on."""
    word, eol, seen, out = "enabled" if on else "disabled", "\r\n" if "\r\n" in text else "\n", False, []
    for ln in text.splitlines(keepends=True):
        name, colon, _ = ln.rpartition(":")
        if colon and name.lstrip("\ufeff").strip().lower() == folder.lower():
            ln, seen = f"{name}: {word}{ln[len(ln.rstrip()):]}", True
        out.append(ln)
    text = "".join(out)
    if not seen:
        text += ("" if not text or text.endswith("\n") else eol) + f"{folder}: {word}{eol}"
    return text


# ------------------------------------------------------------ carrying a fix out
def _load(path):
    try:
        with open(path, "rb") as f:
            return f.read().decode("utf-8", "surrogateescape")
    except OSError:
        raise CantFix("The file with this setting couldn't be read.")


def _edit(text, ch, on):
    if "folder" in ch:
        return set_addon(text, ch["folder"], on)
    return set_switch(text, ch["var"], ch["keys"], on, ch.get("create", False))


def carry_out(wow_dir, changes, on, backup):
    """Set every change to on or off, or none of them. Returns the changes that made a difference: what was already right
    isn't the companion's to undo later. Raises CantFix."""
    old, new, did = {}, {}, []
    for ch in changes:
        path = os.path.realpath(ch["path"])
        if path not in old:
            old[path] = new[path] = _load(path)
        try:
            text = _edit(new[path], ch, on)
        except CantFix as e:
            raise CantFix(f"{ch['addon']}: {e}")
        if text != new[path]:
            new[path] = text
            did.append(ch)
    todo = [p for p in old if new[p] != old[p]]
    done = []
    try:
        os.makedirs(backup, exist_ok=True)
        for i, p in enumerate(todo):
            shutil.copy2(p, os.path.join(backup, f"{i + 1}-{os.path.basename(p)}"))
        atomic.write_json(os.path.join(backup, "files.json"),
                          {f"{i + 1}-{os.path.basename(p)}": p for i, p in enumerate(todo)})
        for p in todo:
            if wowproc.forever_running(wow_dir):
                raise CantFix("WoW was started again.")
            if _load(p) != old[p]:
                raise CantFix("The settings were being changed at the same time.")
            atomic.write_bytes(p, new[p].encode("utf-8", "surrogateescape"))
            done.append(p)
    except (OSError, CantFix) as e:
        for p in done:
            try:
                atomic.write_bytes(p, old[p].encode("utf-8", "surrogateescape"))
            except OSError:
                raise CantFix(f"Windows wouldn't let the companion put a file back. The copies are in {backup}.")
        raise e if isinstance(e, CantFix) else CantFix(f"Windows wouldn't let the companion change the file ({e}).")
    return did


class Fixes:
    """The fixes the player agreed to: waiting for WoW to close, or done and still possible to undo. Kept in a file, so
    one that waits also happens when the companion was closed in between.
    A fix: {id, overlap: the checkup's id for it, title, changes, state: "waiting" | "done" | "undoing", when, error}"""

    def __init__(self, data_dir):
        self.path = os.path.join(data_dir, "checkup-fixes.json")
        self.backup = os.path.join(data_dir, "backup", "checkup")
        got = atomic.read_json(self.path).get("fixes")
        self.all = [f for f in got if isinstance(f, dict) and f.get("changes")] if isinstance(got, list) else []

    def _save(self):
        gone = [f for f in self.all if f["state"] == "done"][KEEP:]
        self.all = [f for f in self.all if f not in gone]
        for f in gone:
            shutil.rmtree(os.path.join(self.backup, f["id"]), ignore_errors=True)
        atomic.write_json(self.path, {"fixes": self.all})

    def waiting(self):
        return [f for f in self.all if f["state"] != "done"]

    def get(self, fid):
        return next((f for f in self.all if f["id"] == fid), None)

    def add(self, title, changes, oid=""):
        """The player agreed to this list. It happens at the next run()."""
        with LOCK:
            now = time.time()
            f = {"id": str(time.time_ns()), "overlap": oid, "title": title, "changes": changes, "state": "waiting", "when": now}
            self.all.insert(0, f)
            self._save()
            return f

    def undo(self, fid):
        with LOCK:
            f = self.get(fid)
            if f and f["state"] == "done":
                f["state"] = "undoing"
                f.pop("error", None)
                self._save()

    def cancel(self, fid):
        """Forget a fix, or an undo, that is still waiting."""
        with LOCK:
            f = self.get(fid)
            if f and f["state"] == "waiting":
                self.all.remove(f)
            elif f and f["state"] == "undoing":
                f["state"] = "done"
            self._save()

    def run(self, wow_dir):
        """Carry out what's waiting, if WoW is closed. Returns what happened: [(fix, "done" | "undone" | "failed")]."""
        out = []
        with LOCK:
            if not self.waiting() or wowproc.forever_running(wow_dir):
                return out
            for f in reversed(self.waiting()):      # in the order they were asked for
                undo = f["state"] == "undoing"
                try:
                    did = carry_out(wow_dir, f["changes"], undo,
                                    os.path.join(self.backup, f["id"], "undo" if undo else "fix"))
                except CantFix as e:
                    f["error"] = str(e)
                    out.append((f, "failed"))
                    if undo:
                        f["state"] = "done"
                    else:
                        self.all.remove(f)
                    continue
                f.pop("error", None)
                f["when"] = time.time()
                if undo or not did:
                    self.all.remove(f)
                else:
                    f["state"], f["changes"] = "done", did
                out.append((f, "undone" if undo else "done"))
            self._save()
        return out
