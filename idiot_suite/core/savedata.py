"""The saved data of Idiot Combat, Gear, Leveling and Professions as separate items, so each one can be the same on all
of the player's computers (see choices.py, which decides which computer's value counts).

An item is one place in the addon's saved table: "learn|["Player-1-2",123]" is IdiotPrepDB.learn["Player-1-2"][123]. How
deep an item goes is listed in DOCS; what's below it goes along whole. Values are kept as Lua text written in one fixed
way: that keeps number keys apart from text ones, and makes comparing them easy. Text from another computer is read and
written again before it gets into a file the game runs, so it can only ever be plain data."""
import functools
import json
import math

# addon, saved variable, and how deep the items are: {first key: levels}, or {first key: {second or third key: levels}} with
# "" for the rest. What isn't listed counts as one item by itself. skip: what belongs to this computer (window places) or is
# shared another way. only: nothing but these.
DOCS = {
    "range": {"addon": "IdiotCombat", "var": "IdiotCheckRangeDB", "out": "IdiotCombat_SyncedRange",
              "only": ("plate", "range", "reminders", "control"),
              "depth": {"plate": 2, "range": 2, "control": 2, "reminders": {"": 2, "off": 3, "custom": 3, "consumables": 3, "group": 3}}},
    "mobstats": {"addon": "IdiotCombat", "var": "IdiotCheckMobStatsDB", "out": "IdiotCombat_SyncedMobStats",
                 "only": ("settings",), "depth": {"settings": 2}},
    "gear": {"addon": "IdiotGear", "var": "IdiotCheckGearDB", "out": "IdiotGear_Synced", "skip": ("pawnShown",),
             "depth": {"chars": 2, "setThresholds": 2, "bagAdvice": {"": 2, "marks": 3, "chars": 3}}},
    "leveling": {"addon": "IdiotLeveling", "var": "IdiotPrepDB", "out": "IdiotLeveling_Synced",
                 "skip": ("windowSizes", "notes", "learnTally"), "skip_deep": {"guides": ("x", "y", "options")},
                 "depth": {"off": 2, "marks": 2, "found": 3, "guides": {"": 3, "skip": 4},
                           # each thing learned about a quest by itself, so what two computers found out adds up
                           "learn": {"": 4, "spots": 5, "did": 5, "bad": 6}}},
    "professions": {"addon": "IdiotProfessions", "var": "IdiotStashDB", "out": "IdiotProfessions_Synced",
                    "skip": ("windowSizes", "planAt", "names", "skillups"), "depth": {"chars": 3},
                    "lists": {"plans": ("guid", "recipe")}},
}
ALWAYS_SKIP = ("born", "synced", "parts")
TABLES = {("professions", "chars"): ("bags", "bank", "mail", "own", "leveling", "known")}  # the addon looks inside these
LEARN_NUMBERS = ("level", "at", "done", "xp", "pays", "others", "hard")            # the addon counts with these
LEARN_TABLES = {"spots": 5, "bad": 6}
PACE_KEEP = 40                                                                      # same as in Idiot Leveling's Learn.lua
MAX_TEXT = 2 << 20


# ------------------------------------------------------------ values as text
def _key(k):
    return int(k) if isinstance(k, float) and k.is_integer() else k


def _number(v):
    return str(int(v)) if float(v).is_integer() and abs(v) < 1e15 else repr(float(v))


def text(v):
    """A value as Lua, always written the same way. Raises ValueError for what can't be saved."""
    from ..vendor.trainer_core import lua_str
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        if not math.isfinite(v):
            raise ValueError("not a number")
        return _number(v)
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, list):
        v = dict(enumerate(v, 1))
    if not isinstance(v, dict):
        raise ValueError("not data")
    v = {_key(k): x for k, x in v.items() if x is not None}
    out, n = [], 1
    while n in v and not isinstance(n, bool):
        out.append(text(v.pop(n)))
        n += 1
    if any(isinstance(k, bool) or not isinstance(k, (int, float, str)) for k in v):
        raise ValueError("not a key")
    for k in sorted(v, key=lambda k: (isinstance(k, str), k)):
        out.append(f"[{text(k)}]={text(v[k])}")
    return "{" + ",".join(out) + "}"


@functools.lru_cache(maxsize=20000)
def clean(s):
    """True if this text is exactly what text() writes for some data: nothing else in it that Lua could run."""
    from ..vendor.trainer_core import LuaReader
    if not isinstance(s, str) or len(s) > MAX_TEXT:
        return False
    try:
        r = LuaReader(s)
        v = r.value()
        return r.i == len(s) and v is not None and text(v) == s
    except (ValueError, IndexError, RecursionError, OverflowError):
        return False


# ------------------------------------------------------------ saved data -> items
def _depth(rule, keys):
    """How many levels down the item with these first keys is."""
    if isinstance(rule, dict):
        return next((rule[k] for k in keys[1:] if isinstance(k, str) and k and k in rule), rule[""])
    return rule or 1


def path_of(keys):
    return f"{keys[0]}|" + json.dumps(list(keys[1:]), separators=(",", ":"), ensure_ascii=False)


@functools.lru_cache(maxsize=50000)
def keys_of(path):
    """The keys of an item, or None if that isn't one."""
    top, _, rest = path.partition("|")
    try:
        keys = json.loads(rest)
    except (ValueError, RecursionError):
        return None
    if not top or not isinstance(keys, list) or len(keys) > 5 \
            or not all(isinstance(k, str) or (type(k) in (int, float) and math.isfinite(k)) for k in keys):
        return None
    keys = (top, *keys)
    return keys if path_of(keys) == path else None


def _wanted(doc, keys):
    d = DOCS[doc]
    if keys[0] in ALWAYS_SKIP or keys[0] in d.get("skip", ()) or ("only" in d and keys[0] not in d["only"]):
        return False
    return not (len(keys) > 1 and keys[-1] in d.get("skip_deep", {}).get(keys[0], ()))


def valid(doc, path, v):
    """Can this item be handed to the addon? v None: removed there."""
    keys = keys_of(path)
    if not keys or not _wanted(doc, keys) or (v is not None and not clean(v)):
        return False
    d = DOCS[doc]
    if keys[0] in d.get("lists", {}):
        return len(keys) == 1 + len(d["lists"][keys[0]]) and (v is None or v.startswith("{"))
    rule = d["depth"].get(keys[0])
    if len(keys) != _depth(rule, keys):
        return False
    if doc == "leveling" and keys[0] == "learn" and v is not None:
        if keys[3] in LEARN_NUMBERS:
            return v[0] in "-0123456789"
        return keys[3] not in LEARN_TABLES or _place(v)
    return v is None or v.startswith("{") or keys[-1] not in TABLES.get((doc, keys[0]), ())


def _place(v):
    from ..vendor.trainer_core import LuaReader
    v = LuaReader(v).value()
    return isinstance(v, dict) and all(_real(v.get(k)) for k in ("zone", "mx", "my")) and _real(v.get("n", 1))


def _real(n):
    return isinstance(n, (int, float)) and not isinstance(n, bool) and math.isfinite(n)


def _learned(v):
    """IdiotPrepDB.learn the way Idiot Leveling 2.5 keeps it (L.Tidy in Learn.lua does the same in game). Before, wrong
    places were a list, so the first one here and the first one elsewhere looked like the same thing."""
    out = {}
    for who, quests in _pairs(v) if isinstance(v, (dict, list)) else ():
        out[who] = {}
        for quest, rec in _pairs(quests) if isinstance(quests, (dict, list)) else ():
            if not isinstance(rec, dict):
                continue
            rec = dict(rec)
            if rec.get("hard"):  # whom it was too hard for goes with it
                rec["style"], rec["buffs"] = rec.get("style") or False, rec.get("buffs") or False
            bad = {}
            for side, places in _pairs(rec["bad"]) if isinstance(rec.get("bad"), (dict, list)) else ():
                bad[side] = {}
                for k, p in _pairs(places) if isinstance(places, (dict, list)) else ():
                    if isinstance(p, dict) and all(_real(p.get(f)) for f in ("zone", "mx", "my")):
                        k = f"{int(p['zone'])}:{math.floor(p['mx'] * 10 + 0.5)}:{math.floor(p['my'] * 10 + 0.5)}"
                        bad[side][k] = p
            rec["bad"] = bad
            out[who][quest] = rec
    return out


def _pairs(v):
    if isinstance(v, list):
        v = dict(enumerate(v, 1))
    return [(_key(k), x) for k, x in v.items() if x is not None]


def items(doc, db):
    """{path: value as text} for one addon's saved table."""
    d, out = DOCS[doc], {}

    def add(keys, v):
        if not _wanted(doc, keys):
            return
        rule = d["depth"].get(keys[0])
        if len(keys) < _depth(rule, keys):
            if isinstance(v, (dict, list)):
                for k, x in _pairs(v):
                    add((*keys, k), x)
            return
        try:
            path = path_of(keys)
            s = text(v)
        except (ValueError, OverflowError):
            return
        if valid(doc, path, s):
            out[path] = s

    for top, v in _pairs(db):
        if not isinstance(top, str) or "|" in top:
            continue
        if (doc, top) == ("leveling", "learn"):
            v = _learned(v)
        fields = d.get("lists", {}).get(top)
        if not fields:
            add((top,), v)
        elif _wanted(doc, (top,)):
            for _, x in _pairs(v) if isinstance(v, (dict, list)) else ():
                if isinstance(x, dict) and all(isinstance(x.get(f), (str, float, int)) for f in fields):
                    path = path_of((top, *(_key(x[f]) for f in fields)))
                    if valid(doc, path, text(x)):
                        out[path] = text(x)
    return out


def times(doc, db, found):
    """{path: when it was saved}, as far as the data itself says so. Only for the first time two computers meet: later
    the companion knows itself when something changed."""
    def table(v):
        return v if isinstance(v, dict) else {}

    chars, guides = table(db.get("chars")), table(db.get("guides"))
    by_name = {c.get("name"): c.get("time") for c in chars.values() if isinstance(c, dict)}
    out = {}
    for path in found:
        keys, t = keys_of(path), None
        who = keys[1] if len(keys) > 1 else None
        if doc == "professions" and keys[0] == "chars":
            c = table(chars.get(who))
            t = c.get("bankSeen") if keys[2] in ("bank", "bankSeen") else c.get("seen")
        elif doc == "professions" and keys[0] == "plans":
            t = table(chars.get(who)).get("seen")
        elif doc == "gear" and keys[0] == "chars":
            t = table(chars.get(who)).get("time")
        elif doc == "gear" and keys[:2] == ("bagAdvice", "chars"):
            name = str(table(table(table(db.get("bagAdvice")).get("chars")).get(keys[2])).get("name") or "")
            t = by_name.get(name) or by_name.get(name.split(" ")[0])
        elif doc == "leveling" and keys[0] == "learn":
            t = table(table(table(db.get("learn")).get(who)).get(float(keys[2]) if type(keys[2]) is int else keys[2])).get("at")
        elif doc == "leveling" and keys[0] == "guides":
            t = table(guides.get(who)).get("at")
        if isinstance(t, (int, float)) and not isinstance(t, bool) and math.isfinite(t):
            out[path] = t
    return out


# ------------------------------------------------------------ items -> Lua
def change_lua(doc, path, was, now):
    """One change as the addon reads it (IdiotSuiteSynced.lua)."""
    keys = keys_of(path)
    fields = DOCS[doc].get("lists", {}).get(keys[0])
    if fields:
        where = f"list = {text(keys[0])}, match = {text(dict(zip(fields, keys[1:])))}"
    else:
        where = f"path = {text(list(keys))}"
    return f"  {{ {where}, was = {was or 'nil'}, now = {now or 'nil'} }},"


# ------------------------------------------------------------ what your crafts taught the profession guide
def crafts(db):
    """IdiotStashDB.skillups, checked: {"recipe": {"skill": [crafts, points]}}. JSON has no number keys."""
    out = {}
    v = db.get("skillups")
    for recipe, skills in _pairs(v) if isinstance(v, (dict, list)) else ():
        rows = {}
        for skill, n in _pairs(skills) if isinstance(skills, (dict, list)) else ():
            n = [x for _, x in _pairs(n)] if isinstance(n, (dict, list)) else []
            if type(skill) is int and len(n) == 2 and _count(n[0]) and _count(n[1]):
                rows[str(skill)] = [int(n[0]), int(n[1])]
        if type(recipe) is int and rows:
            out[str(recipe)] = rows
    return out


def _count(n):
    return isinstance(n, (int, float)) and not isinstance(n, bool) and 0 <= n < 1e7


def add_crafts(*tables):
    """Counts of several computers together. Reads shared files, so everything is checked."""
    out = {}
    for t in tables:
        for recipe, rows in t.items() if isinstance(t, dict) else ():
            for skill, n in rows.items() if isinstance(rows, dict) else ():
                if str(recipe).isdecimal() and str(skill).isdecimal() and isinstance(n, list) and len(n) == 2 and all(map(_count, n)):
                    have = out.setdefault(str(recipe), {}).setdefault(str(skill), [0, 0])
                    have[0] += int(n[0])
                    have[1] += int(n[1])
    return out


def crafts_lua(table):
    data = {int(r): {int(s): n for s, n in rows.items()} for r, rows in table.items()}
    return ("-- Written by the Idiot Suite Companion: the crafts you made on your other computers, for the leveling guide.\n"
            f"IdiotProfessions_OtherCrafts = {text(data) if data else 'nil'}\n")


# ------------------------------------------------------------ how fast your kills are
def pace(db):
    """The kill times in IdiotPrepDB.learnTally, checked: {"Player-1-2": [1.1, 0.9]}."""
    v = db.get("learnTally")
    return _paces({who: [x for _, x in _pairs(t["pace"])] for who, t in (v.items() if isinstance(v, dict) else ())
                   if isinstance(who, str) and isinstance(t, dict) and isinstance(t.get("pace"), (dict, list))})


def _paces(t):
    out = {}
    for who, times in t.items() if isinstance(t, dict) else ():
        times = [n for n in times if _real(n) and 0 <= n < 1000] if isinstance(times, list) else []
        if times:
            out[who] = times[-PACE_KEEP:]
    return out


def add_pace(*tables):
    """The kill times of several computers together, the newest last. Reads shared files, so everything is checked."""
    out = {}
    for t in map(_paces, tables):
        for who, times in t.items():
            out[who] = out.get(who, []) + times
    return out


def pace_lua(table):
    return ("-- Written by the Idiot Suite Companion: how fast your characters killed on your other computers.\n"
            f"IdiotLeveling_OtherPace = {text(table) if table else 'nil'}\n")
