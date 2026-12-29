"""Consumables you had but didn't use, for the Play tab.

The combat log shows a potion you drink, never one that stays in your bags. Idiot Check - Mob Stats (Bags.lua)
records what you carry, and this puts the two together. A death or fight without a bag record says nothing about
your bags.
"""
import os
import re

from ..core import paths
from ..vendor.trainer_core import LuaReader, as_list

# Item -> (name, level it needs, group, what it restores), from the Forever item data in WoWSims (MIT); bandages have
# no level there, and the smallest potion and healthstone need none (it lists their item level). Items of one group share a cooldown.
_H, _M, _HM = "health", "mana", "health mana"
ITEMS = {
    118: ("Minor Healing Potion", 1, "potion", _H), 858: ("Lesser Healing Potion", 3, "potion", _H),
    929: ("Healing Potion", 12, "potion", _H), 1710: ("Greater Healing Potion", 21, "potion", _H),
    3928: ("Superior Healing Potion", 35, "potion", _H), 13446: ("Major Healing Potion", 45, "potion", _H),
    268881: ("Perishable Minor Healing Potion", 1, "potion", _H),
    268882: ("Perishable Lesser Healing Potion", 3, "potion", _H),
    268883: ("Perishable Healing Potion", 12, "potion", _H),
    282011: ("Restored Healing Potion", 60, "potion", _H),
    2456: ("Minor Rejuvenation Potion", 5, "potion", _HM), 18253: ("Major Rejuvenation Potion", 50, "potion", _HM),
    2455: ("Minor Mana Potion", 5, "potion", _M), 3385: ("Lesser Mana Potion", 14, "potion", _M),
    3827: ("Mana Potion", 22, "potion", _M), 6149: ("Greater Mana Potion", 31, "potion", _M),
    13443: ("Superior Mana Potion", 41, "potion", _M), 13444: ("Major Mana Potion", 49, "potion", _M),
    282013: ("Restored Mana Potion", 60, "potion", _M),
    **{i: ("Minor Healthstone", 1, "stone", _H) for i in (5512, 19004, 19005)},
    **{i: ("Lesser Healthstone", 12, "stone", _H) for i in (5511, 19006, 19007)},
    **{i: ("Healthstone", 24, "stone", _H) for i in (5509, 19008, 19009)},
    **{i: ("Greater Healthstone", 36, "stone", _H) for i in (5510, 19010, 19011)},
    **{i: ("Major Healthstone", 48, "stone", _H) for i in (9421, 19012, 19013)},
    5514: ("Mana Agate", 28, "stone", _M), 5513: ("Mana Jade", 38, "stone", _M),
    8007: ("Mana Citrine", 48, "stone", _M), 8008: ("Mana Ruby", 58, "stone", _M),
    1251: ("Linen Bandage", 0, "bandage", _H), 2581: ("Heavy Linen Bandage", 0, "bandage", _H),
    3530: ("Wool Bandage", 0, "bandage", _H), 3531: ("Heavy Wool Bandage", 0, "bandage", _H),
    6450: ("Silk Bandage", 0, "bandage", _H), 6451: ("Heavy Silk Bandage", 0, "bandage", _H),
    8544: ("Mageweave Bandage", 0, "bandage", _H), 8545: ("Heavy Mageweave Bandage", 0, "bandage", _H),
    14529: ("Runecloth Bandage", 0, "bandage", _H), 14530: ("Heavy Runecloth Bandage", 0, "bandage", _H),
}
COOLDOWN = {"potion": 120, "stone": 120, "bandage": 60}
LONG = {21393: 300, 21394: 300, 21395: 300, 21396: 300}  # the draughts lock potions for 5 minutes

# Spell the log shows when you use one -> group. By number: making a Healing Potion is a cast of that name too.
HEALING_POTIONS = {439, 440, 441, 2024, 4042, 17534, 21393, 21394, 1312698, 2370, 22729}
MANA_POTIONS = {437, 438, 2023, 11903, 17530, 17531, 21395, 21396, 1312702, 2370, 22729}
OTHER_POTIONS = {2380, 4941, 6612, 6613, 7233, 7239, 7242, 7245, 7254, 11364, 11387, 11406, 17528, 17540, 17543, 17544,
                 17545, 17546, 17548, 17549, 18832, 29236, 1251919, 1251922, 1251923, 1251924, 1251931, 1251932,
                 1251933, 1251935, 1251936, 1251937, 1251938, 1251940, 1251942, 1251944, 1251945, 1251946, 1251947,
                 1251948, 1252525, 1252554, 1252558, 1252559, 1259231, 1295688}
HEALTHSTONES = {5720, 5723, 6262, 6263, 11732} | set(range(23468, 23478))
GEMS = {5405, 10052, 10057, 10058}
# other items on the healthstone cooldown: Thistle Tea, runes, tubers and the like
OTHER_STONES = {1138, 7396, 9512, 15700, 15701, 16666, 19199, 21955, 27869}
BANDAGES = {746, 1159, 3267, 3268, 7162, 7926, 7927, 10838, 10839, 18608, 18610}
GROUP = {**dict.fromkeys(HEALING_POTIONS | MANA_POTIONS | OTHER_POTIONS, "potion"),
         **dict.fromkeys(HEALTHSTONES | GEMS | OTHER_STONES, "stone"), **dict.fromkeys(BANDAGES, "bandage")}

FAIR = 3.0       # seconds it has to be ready before it counts as unused
FIGHTING = 10.0  # a refused cast this soon after hitting or being hit is part of a fight
PAUSE = 30.0     # refused casts closer together than this are the same dry spell
KEPT = 100       # dry spells kept per character
CALM = 8.0       # seconds without damage a bandage needs
NO_MANA = "Not enough mana"
MISSED = 2       # dry spells with something unused before there's a tip


def spell_id(f):
    try:
        return int(f[9])
    except (IndexError, ValueError):
        return 0


class Use:
    """When you last used one of each group. used: {group: time}, kept between runs."""

    def __init__(self, used):
        self.used = used

    def cast(self, sid, at):
        group = GROUP.get(sid)
        if group:
            self.used[group] = at + LONG.get(sid, COOLDOWN[group]) - COOLDOWN[group]
        return group

    def free(self, at):
        """The groups that were off cooldown."""
        return [g for g, cd in COOLDOWN.items() if at - self.used.get(g, -1e9) >= cd + FAIR]


class DrySpells:
    """Fights where casts were refused for lack of mana: chars[guid]["no_mana"][time]."""

    def __init__(self, chars, live, when):
        self.chars, self.live, self.when = chars, live, when  # live: {your GUID: [time of the last refusal, key]}

    def _open(self, guid, at):
        last, key = self.live.get(guid, (-1e9, ""))
        return self.chars.get(guid, {}).get("no_mana", {}).get(key) if 0 <= at - last <= PAUSE else None

    def refused(self, guid, name, at, free):
        now = self._open(guid, at)
        if now:
            now["casts"] += 1
            self.live[guid] = [at, self.live[guid][1]]
            return
        spells = self.chars.setdefault(guid, {"name": name, "days": {}}).setdefault("no_mana", {})
        key = self.when(at)
        spells[key] = {"casts": 1, "free": free, "used": False, "bags": None}
        self.live[guid] = [at, key]
        for old in sorted(spells)[:-KEPT]:
            del spells[old]

    def cast(self, guid, sid, at):
        if sid in MANA_POTIONS or sid in GEMS:
            now = self._open(guid, at)
            if now:
                now["used"] = True


# ---------------------------------------------------------------- what was in the bags
def files(wow_dir, account):
    found = [p for p in paths.saved_variables(wow_dir, account, "IdiotCheck_MobStats.lua") if os.path.isfile(p)]
    return sorted(found, key=os.path.getmtime, reverse=True)


def stamp(wow_dir, account):
    """Changes when the game has saved the bags again."""
    return max((os.path.getmtime(p) for p in files(wow_dir, account)), default=0)


def read_bags(wow_dir, account):
    """{your GUID: [(time, "=" all, " " changes or "." logged out, {item: count})]} from the addon, oldest first."""
    out = {}
    for path in files(wow_dir, account):
        try:
            with open(path, encoding="utf-8", errors="replace") as fh:
                text = fh.read()
            m = re.search(r"IdiotCheckMobStatsDB\s*=\s*", text)
            if not m:
                continue
            r = LuaReader(text)
            r.i = m.end()
            bags = r.value().get("bags")
        except (OSError, ValueError, IndexError, AttributeError):
            continue
        for guid, lines in bags.items() if isinstance(bags, dict) else ():
            if guid in out:
                continue  # an older copy of the same character
            for ln in as_list(lines):
                m = re.fullmatch(r"(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)([= .])((?:\d+:\d+ ?)*)", str(ln))
                if m:
                    out.setdefault(str(guid), []).append((m[1], m[2], {
                        int(i): int(n) for i, n in (x.split(":") for x in m[3].split())}))
    return out


def bags_at(lines, at):
    """{item: count} at that moment, or None if the addon wasn't recording then."""
    have = closed = None
    for when, kind, items in lines:
        if when > at:
            return None if closed or have is None else {i: n for i, n in have.items() if n}
        if kind == "=":
            have, closed = dict(items), False
        elif kind == ".":
            closed = True
        elif have is not None:
            have.update(items)
    # the file always ends with the logout or /reload that saved it: later than that isn't known yet
    return {i: n for i, n in have.items() if n} if have is not None and lines[-1][0] == at else None


def unused(have, free, what):
    """[[name, count, group]], the best one of each group: what you carried, could use at your level, and wasn't on
    cooldown."""
    out, lvl = {}, have.get(0, 0)  # item 0 is your level
    for item, n in have.items():
        name, needs, group, gives = ITEMS.get(item, ("", 0, "", ""))
        if what in gives and group in free and needs <= lvl:
            best, count = out.get(group, ((-99, 0, ""), 0))
            this = (needs - 8 * (gives == _HM), item, name)  # a rejuvenation potion gives less of each
            if name == best[2]:
                out[group] = max(best, this), count + n  # a healthstone comes in three versions
            elif this > best:
                out[group] = this, n
    return [[out[g][0][2], out[g][1], g] for g in COOLDOWN if g in out]


def fill(chars, bags):
    """Add what was in your bags to deaths and dry spells that don't have it yet."""
    for guid, ch in chars.items():
        lines = bags.get(guid)
        for kind, what in (("deaths", "health"), ("no_mana", "mana")) if lines else ():
            for at, d in ch.get(kind, {}).items():
                if d["bags"] is None:
                    have = bags_at(lines, at)
                    if have is not None:
                        d["bags"] = unused(have, d["free"], what)


def waiting(chars, since):
    """True if something from that day on still has no bags."""
    return any(d["bags"] is None and at[:10] >= since
               for ch in chars.values() for kind in ("deaths", "no_mana") for at, d in ch.get(kind, {}).items())


# ---------------------------------------------------------------- in words
def listed(items):
    """"Lesser Healing Potion (3), Healthstone"."""
    return ", ".join(name + f" ({n})" * (n > 1) for name, n, _ in items)


def tip(dry):
    """(title, seen, advice, weight) for the dry spells of the days that count, or None."""
    missed = [d for d in dry if d["bags"] and not d["used"]]
    if len(missed) < MISSED:
        return None
    count = {}
    for d in missed:
        for name, _, group in d["bags"]:
            count[name, group] = count.get((name, group), 0) + 1
    top = sorted(count.items(), key=lambda x: (-x[1], x[0]))
    names = []
    for group, any_of in (("potion", "a mana potion"), ("stone", "a mana gem")):
        found = [(name, n) for (name, g), n in top if g == group]
        names.append(f"{found[0][0] if len(found) == 1 else any_of} in {sum(n for _, n in found)}" if found else "")
    advice = "Using a mana potion before you're empty starts its 2-minute cooldown sooner, which helps in long fights."
    if names[1]:
        advice = ("Using a mana gem early in a long fight starts its 2-minute cooldown sooner. It doesn't share that "
                  "cooldown with potions.")
    casts = sum(d["casts"] for d in missed)
    return ("Out of mana with something ready in your bags",
            f"In {len(missed)} fights, {casts} casts were refused for lack of mana while something in your bags looked ready: "
            f"{' and '.join(n for n in names if n)}.", advice, len(missed) * 3)


def sound_items(v):
    return v is None or isinstance(v, list) and all(
        isinstance(x, list) and len(x) == 3 and isinstance(x[0], str) and type(x[1]) is int and x[2] in COOLDOWN for x in v)


def sound_free(v):
    return isinstance(v, list) and all(isinstance(x, str) for x in v)


def sound(spells):
    """True if this looks like dry spells (they can come from a shared file)."""
    kinds = {"casts": lambda v: type(v) is int, "free": sound_free, "used": lambda v: isinstance(v, bool), "bags": sound_items}
    return isinstance(spells, dict) and all(
        re.fullmatch(r"\d{4}-\d\d-\d\d \d\d:\d\d:\d\d", at) and isinstance(d, dict) and set(d) == set(kinds)
        and all(ok(d[k]) for k, ok in kinds.items()) for at, d in spells.items())
