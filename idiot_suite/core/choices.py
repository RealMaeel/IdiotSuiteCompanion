"""What the player decided, item by item, so it can be the same on all of their computers.

The addons' saved data is flattened into items ("known|<message>", "player|<name>", ...). Each item remembers
when it last changed and on which computer; the newest change wins, and a removed item is remembered as
removed (value None), so an older copy can't bring it back. Every computer passes on the whole table, so the
result is the same in whatever order the files arrive.

The game only writes its saved data at logout or /reload, so a change counts as made at that moment. What
another computer changed goes to the addon as a list of "was this, make it that" (Synced.lua); the addon skips
an entry whose "was" no longer fits, because then the player changed it here in the meantime.
"""
import json
import os
import time

from . import atomic, savedata
from .sharing import add_counts

KNOWN_MAX = 1000          # same as in Idiot Filter's Core.lua
FORGET_REMOVED = 400 * 86400
DOCS = ("filter", "notes", "play", *savedata.DOCS)
TOPIC_FIELDS = {"name": str, "enabled": bool, "threshold": float, "action": str, "strong": list, "context": list,
                "seeded": bool, "hideLfg": bool, "tagAnchor": bool}
THIS_PC_ONLY = {"showPill"}  # what a window looks like is this computer's business
KINDS = {"filter": ("known", "always", "never", "white", "topic", "word", "set", "chan"),
         "notes": ("player", "cat", "list", "set"), "play": ("hidden", "note")}
KEEP = ("set", "chan")       # never "removed": a missing setting only means another addon version


def _dict(v):
    return v if isinstance(v, dict) else {}


def _num(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and v == v and abs(v) < 1e15


def _flat(v):
    return isinstance(v, (str, bool)) or _num(v)


def _fits(v, kind):
    return _num(v) if kind is float else isinstance(v, kind) and (kind is not list or all(isinstance(x, str) for x in v))


def valid(doc, path, v):
    """True if this can safely be handed to an addon. Shared files are read as strictly as anything from outside."""
    if doc in savedata.DOCS:
        return savedata.valid(doc, path, v)
    kind, _, key = path.partition("|")
    if not key or kind not in KINDS[doc]:
        return False
    if kind == "known":
        return isinstance(v, dict) and set(v) == {"cls", "msg", "t"} and v["cls"] in ("junk", "fine") \
            and isinstance(v["msg"], str) and _num(v["t"])
    if kind in ("always", "never"):
        return v is True
    if kind == "hidden":
        return "|" in key and v is True
    if kind == "white":
        return isinstance(v, str)
    if kind == "topic":
        return isinstance(v, dict) and isinstance(v.get("name"), str) and \
            all(k in TOPIC_FIELDS and _fits(x, TOPIC_FIELDS[k]) for k, x in v.items())
    if kind == "word":
        return "|" in key and isinstance(v, list) and len(v) == 2 and all(_num(x) for x in v)
    if kind in ("set", "chan"):
        return isinstance(v, bool) or _num(v)
    if kind == "player":
        return isinstance(v, dict) and all(isinstance(v.get(k), str) for k in ("name", "tag", "note")) and \
            all(_flat(x) for x in v.values())
    if kind == "cat":
        return isinstance(v, dict) and all(isinstance(v.get(k), str) for k in ("name", "icon", "kind")) and \
            all(_flat(x) for x in v.values()) and _num(v.get("order", 1))
    if kind == "list":
        return isinstance(v, dict) and set(v) <= {"at", "entries"} and isinstance(v.get("entries"), dict) and _num(v.get("at", 0)) and all(
            isinstance(e, dict) and all(isinstance(e.get(k), str) for k in ("name", "tag"))
            and all(_flat(x) for x in e.values()) for e in v["entries"].values())
    if kind == "note":
        return "|" in key and isinstance(v, dict) and set(v) == {"title", "text", "action", "spell"} and \
            all(isinstance(x, str) for x in v.values())
    return False


# ---------------------------------------------------------------- saved data -> items
def filter_items(db):
    out = {}
    for k, v in _dict(db.get("known")).items():
        out[f"known|{k}"] = v
    rules = _dict(db.get("rules"))
    for kind in ("always", "never"):
        for phrase in rules.get(kind) if isinstance(rules.get(kind), list) else []:
            out[f"{kind}|{phrase}"] = True
    for k, v in _dict(rules.get("whitelist")).items():
        out[f"white|{k}"] = v
    for tid, t in _dict(db.get("topics")).items():
        t = _dict(t)
        fields = {k: t[k] for k in TOPIC_FIELDS if t.get(k) is not None}
        for k in ("strong", "context"):
            fields[k] = fields.get(k) or []  # the reader can't tell an empty list from an empty table
        out[f"topic|{tid}"] = fields
        for w, n in _dict(t.get("tokens")).items():
            out[f"word|{tid}|{w}"] = n
    settings = _dict(db.get("settings"))
    for k, v in settings.items():
        if k not in THIS_PC_ONLY and not isinstance(v, (dict, list)):
            out[f"set|{k}"] = v
    for k, v in _dict(settings.get("channels")).items():
        out[f"chan|{k}"] = v
    return {p: v for p, v in out.items() if valid("filter", p, v)}


def notes_items(db):
    out = {f"player|{k}": v for k, v in _dict(db.get("players")).items()}
    out.update({f"cat|{k}": v for k, v in _dict(db.get("categories")).items()})
    for k, v in _dict(db.get("imported")).items():
        out[f"list|{k}"] = dict(_dict(v), entries=_dict(_dict(v).get("entries")))
    out.update({f"set|{k}": v for k, v in _dict(db.get("settings")).items()})
    return {p: v for p, v in out.items() if valid("notes", p, v)}


def play_items(state):
    out = {f"hidden|{g}|{t}": True for g, tips in _dict(state.get("hidden")).items() for t in tips}
    out.update({f"note|{g}|{t}": n for g, tips in _dict(state.get("notes")).items() for t, n in _dict(tips).items()})
    return {p: v for p, v in out.items() if valid("play", p, v)}


def own_time(path, v):
    """When the item itself says it was changed (0 if it doesn't say)."""
    field = {"known": "t", "player": "updated", "list": "at"}.get(path.partition("|")[0])
    t = v.get(field) if field and isinstance(v, dict) else 0
    return t if _num(t) else 0


def _both(path, a, b):
    """What a word says about a chat topic, learned on two computers: { times for it, times against it }. These only ever
    go up, so the higher of each keeps what either learned and never counts anything twice. None for everything else."""
    if a and b and path.startswith("word|"):
        return [max(x, y) for x, y in zip(a, b)]
    return None


# ---------------------------------------------------------------- the table
class Choices:
    def __init__(self, data, computer, joined):
        """data: what save() returned last time ({} at first)."""
        self.me = computer
        # For what a computer already had when it started sharing, nobody knows when it was chosen. Any later
        # change beats it, and between two such values the computer that started sharing first wins.
        self.claim = 1 - joined / 1e10
        self.table = {d: dict(_dict(data.get("table")).get(d) or {}) for d in DOCS}   # path -> [value, time, computer]
        self.seen = dict(_dict(data.get("seen")))         # doc -> {path: value} at the last look
        self.offered = dict(_dict(data.get("offered")))   # doc -> {path: [values handed to the addon]}
        self.born = dict(_dict(data.get("born")))         # doc -> which saved data that was

    def save(self):
        return {"table": self.table, "seen": self.seen, "offered": self.offered, "born": self.born}

    def merge(self, others, now=None):
        """Take over what other computers changed later than what we have. others: their tables."""
        now = now or time.time()
        for theirs in others:
            for doc in DOCS:
                mine = self.table[doc]
                for path, row in _dict(theirs.get(doc)).items():
                    if not (isinstance(row, list) and len(row) == 3 and _num(row[1]) and isinstance(row[2], str)):
                        continue
                    v, t, by = row
                    if t > now + 86400 or ((v is not None or doc in savedata.DOCS) and not valid(doc, path, v)) \
                            or (doc in KINDS and path.partition("|")[0] not in KINDS[doc]):
                        continue  # a clock that is days ahead would win forever
                    have = mine.get(path)
                    both = _both(path, have and have[0], v)
                    if both:
                        mine[path] = [both, *max((t, by), (have[1], have[2]))]
                    elif have is None or (t, by) > (have[1], have[2]):
                        mine[path] = [v, t, by]

    def applied(self, doc, changes):
        """The addon says it took over these changes: count from there, so undoing one in game is a new change."""
        seen = self.seen.get(doc)
        for path, was, now in changes if seen is not None else ():
            if seen.get(path) == was:
                if now is None:
                    seen.pop(path, None)
                else:
                    seen[path] = now

    def scan(self, doc, items, at, born=None, times=None):
        """Note what the player changed here since the last look. items: the current ones; at: when they were saved.
        times: when some of them were made, for items that don't say so themselves."""
        table, seen = self.table[doc], self.seen.get(doc)
        old = self.born.get(doc)
        if seen is None or (old and born != old):
            # first look, or the saved data was wiped or replaced: nothing that's missing was removed by the player,
            # and an addon that starts over with its defaults must not win from what was chosen before
            claim = 0 if table or seen is not None else self.claim
            for path, v in items.items():
                t = max(own_time(path, v), min((times or {}).get(path, 0), at), claim)
                have = table.get(path)
                both = _both(path, have and have[0], v)
                if both:
                    if both != have[0]:
                        table[path] = [both, max(t, have[1] + 0.001), self.me]
                elif have is None or (have[0] != v and t > have[1]):
                    table[path] = [v, t, self.me]
            self.offered[doc] = {}
        else:
            offered = self.offered.get(doc) or {}
            known = [own_time(p, v) for p, v in items.items() if p.startswith("known|")]
            for path in set(items) | set(seen):
                v, before = items.get(path), seen.get(path)
                if v == before or v in offered.get(path, ()):
                    continue
                kind = path.partition("|")[0]
                if v is None:
                    if kind in KEEP:
                        continue
                    if kind == "known" and len(known) >= KNOWN_MAX and own_time(path, before) <= min(known):
                        continue  # the addon made room for newer ones; the player didn't remove it
                self._change(table, path, v, before, at)
        self.seen[doc] = dict(items)
        if born:
            self.born[doc] = born

    def _change(self, table, path, v, before, at):
        t = max(at, own_time(path, v) if v is not None else 0)
        have = table.get(path)
        if have:
            if have[0] == v:
                return
            if have[0] != before:
                both = _both(path, have[0], v)
                if both == have[0]:
                    return
                if both:
                    table[path] = [both, max(t, have[1] + 0.001), self.me]
                    return
            if have[1] >= t:
                if have[0] != before:
                    return  # another computer changed it later
                t = have[1] + 0.001  # clocks differ a little: this change was made on top of that one
        table[path] = [v, t, self.me]

    def live(self, doc):
        """{path: value} as it should be everywhere."""
        out = {p: r[0] for p, r in self.table[doc].items() if r[0] is not None}
        known = [p for p in out if p.startswith("known|")]
        if len(known) > KNOWN_MAX:
            known.sort(key=lambda p: (-out[p]["t"], p))
            for p in known[KNOWN_MAX:]:
                del out[p]
        return out

    def pending(self, doc):
        """[(path, value here, value it should get)] still to be changed on this computer."""
        want, here, out = self.live(doc), self.seen.get(doc) or {}, []
        for path, row in self.table[doc].items():
            kind, _, key = path.partition("|")
            now, was = want.get(path), here.get(path)
            if now == was or (now is None and row[0] is not None):
                continue
            if kind in KEEP and (now is None or isinstance(now, bool) != isinstance(was, bool) or was is None):
                continue  # not a setting this addon version has
            if kind == "word" and "topic|" + key.partition("|")[0] not in want:
                continue
            out.append((path, was, now))
        order = {"topic": 0, "cat": 0}  # before what goes in them
        out.sort(key=lambda x: (order.get(x[0].partition("|")[0], 1), x[0]))
        offered = self.offered.setdefault(doc, {})
        for path in list(offered):
            if want.get(path) == here.get(path):
                del offered[path]
        for path, _, now in out:
            vals = offered.setdefault(path, [])
            if now not in vals:
                vals.append(now)
        return out

    def forget(self, now=None):
        limit = (now or time.time()) - FORGET_REMOVED
        for table in self.table.values():
            for path in [p for p, r in table.items() if r[0] is None and 1 < r[1] < limit]:
                del table[path]

    def decisions(self):
        """The player's Confirm / Rescue choices: {text key: (cls, time, message)}, and removed ones
        as {text key: time}."""
        made, gone = {}, {}
        for path, (v, t, _) in self.table["filter"].items():
            if path.startswith("known|"):
                if v is None:
                    gone[path[6:]] = t
                else:
                    made[path[6:]] = (v["cls"], v["t"], v["msg"])
        return made, gone


def load(sharing):
    return Choices(atomic.read_json(path_of(sharing)), sharing.me["id"], sharing.me["joined"])


def path_of(sharing):
    return os.path.join(sharing.dir, "choices.json")


# ---------------------------------------------------------------- what single clicks taught
def flag_counts(v):
    """The word counts of Idiot Filter's manualDelta, checked. A clue the player reset is a negative count."""
    v = _dict(v)
    out = {side: {k: float(n) for k, n in _dict(v.get(side)).items() if isinstance(k, str) and _num(n) and abs(n) < 1e6}
           for side in ("junk", "fine")}
    out.update({n: max(0.0, float(v[n])) if _num(v.get(n)) else 0.0 for n in ("nJunk", "nFine")})
    return out


class Flags:
    """This computer's clicks. The addon keeps the counts in its saved data; when that is wiped, what it held is
    kept here, so nothing learned is lost on any computer."""

    def __init__(self, sharing):
        self.path = os.path.join(sharing.dir, "flags.json")
        data = atomic.read_json(self.path)
        self.born, self.now, self.kept = data.get("born"), flag_counts(data.get("now")), flag_counts(data.get("kept"))

    def update(self, db):
        now, born = flag_counts(db.get("manualDelta")), db.get("born")
        if self.born and born != self.born:
            self.kept = add_counts(self.kept, self.now)
        elif any(self.now.values()) and not any(now.values()):
            self.kept = flag_counts({})  # Reset learning in game
        self.now, self.born = now, born or self.born
        atomic.write_json(self.path, {"born": self.born, "now": self.now, "kept": self.kept})

    def all(self):
        both = add_counts(self.kept, self.now)
        return both if any(both.values()) else None


# ---------------------------------------------------------------- items -> Lua
def lua(v):
    from ..vendor.trainer_core import lua_str
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(int(v)) if float(v).is_integer() else repr(float(v))
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, dict):
        return "{ " + ", ".join(f"[{lua(k)}] = {lua(x)}" for k, x in sorted(v.items(), key=lambda kv: str(kv[0]))) + " }"
    return "{ " + ", ".join(lua(x) for x in v) + " }"


def changes_lua(name, changes, stamp, born, doc=None):
    lines = ["-- Written by the Idiot Suite Companion: what you changed on your other computers.",
             "-- The addon takes each change over once, at login or /reload.",
             f"{name} = {{ stamp = {lua(stamp)}, born = {lua(born)}, changes = {{"]
    for path, was, now in changes:
        if doc in savedata.DOCS:
            lines.append(savedata.change_lua(doc, path, was, now))
            continue
        kind, _, key = path.partition("|")
        sub = ""
        if kind == "word":
            key, _, word = key.partition("|")
            sub = f", word = {lua(word)}"
        lines.append(f"  {{ kind = {lua(kind)}, key = {lua(key)}{sub}, was = {lua(was)}, now = {lua(now)} }},")
    return "\n".join(lines + ["} }", ""])


class Own:
    """What only this computer counted: each one passes on its own, and the addon adds the others' without saving them, so
    nothing counts twice. Like Flags: a wiped saved table loses nothing. read: saved data -> table; add: tables -> one."""

    def __init__(self, sharing, name, read, add):
        self.read, self.add = read, add
        self.path = os.path.join(sharing.dir, name + ".json")
        data = atomic.read_json(self.path)
        self.born, self.now, self.kept = data.get("born"), _dict(data.get("now")), _dict(data.get("kept"))

    def update(self, db):
        now, born = self.read(db), db.get("born")
        if self.born and born != self.born:
            self.kept = self.add(self.kept, self.now)
        self.now, self.born = now, born or self.born
        atomic.write_json(self.path, {"born": self.born, "now": self.now, "kept": self.kept})

    def all(self):
        return self.add(self.kept, self.now) or None


def same(a, b):
    return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)
