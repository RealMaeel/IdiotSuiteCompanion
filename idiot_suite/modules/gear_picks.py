"""What to get next: current gear picks for a character, checked by simming them on that character.

Two sources, both from the WoWSims Forever project (MIT) at the same release as the sim engine, so they stay as
current as the engine is:
  * the recommended gear sets its contributors keep for each spec (pre-raid, raid, ...)
  * its item list (stats, level needed, where it comes from), used to find upgrades while leveling

Nothing here needs the LLM, and every gain shown is a sim of this character with that one item swapped in.
"""
import json
import os
import re
import statistics

from ..core import wowsims

DB_FILE = "assets/database/db.json"

# (class, main talent tree) -> (WoWSims spec folder, name, which of its gear set files count, as a regex)
PICKS = {
    ("SHAMAN", 1): ("shaman/elemental", "Elemental Shaman", ""),
    ("SHAMAN", 2): ("shaman/enhancement", "Enhancement Shaman", ""),
    ("SHAMAN", 3): ("shaman/restoration", "Restoration Shaman", ""),
    ("HUNTER", 1): ("hunter/dps", "Beast Mastery Hunter", "turret"),
    ("HUNTER", 2): ("hunter/dps", "Marksmanship Hunter", "turret"),
    ("HUNTER", 3): ("hunter/dps", "Survival Hunter", "turret|weave"),
    ("MAGE", 1): ("mage/arcane", "Arcane Mage", r"arcane|^preraid$"),
    ("MAGE", 2): ("mage/fire", "Fire Mage", "fire"),
    ("MAGE", 3): ("mage/frost", "Frost Mage", "frost"),
    ("WARLOCK", 1): ("warlock/affliction", "Affliction Warlock", "aff"),
    ("WARLOCK", 2): ("warlock/demonology", "Demonology Warlock", "demo"),
    ("WARLOCK", 3): ("warlock/destruction", "Destruction Warlock", "destro"),
    ("ROGUE", 1): ("rogue/dps", "Assassination Rogue", "muti"),
    ("ROGUE", 2): ("rogue/dps", "Combat Rogue", "sinister|backstab"),
    ("ROGUE", 3): ("rogue/dps", "Subtlety Rogue", "hemo"),
    # the warrior p1_ files are older sets the WoWSims site no longer shows
    ("WARRIOR", 1): ("warrior/arms", "Arms Warrior", "^(?!p1_).*arms"),
    ("WARRIOR", 2): ("warrior/fury", "Fury Warrior", "^(?!p1_).*fury"),
    ("WARRIOR", 3): ("warrior/protection", "Protection Warrior", "^(?!p1_).*bis_"),
    ("PALADIN", 1): ("paladin/holy", "Holy Paladin", ""),
    ("PALADIN", 2): ("paladin/protection", "Protection Paladin", ""),
    ("PALADIN", 3): ("paladin/retribution", "Retribution Paladin", "^(?!.*item_swap)"),
    ("PRIEST", 1): ("priest/healer", "Discipline Priest", ""),
    ("PRIEST", 2): ("priest/healer", "Holy Priest", ""),
    ("PRIEST", 3): ("priest/dps", "Shadow Priest", ""),
    ("DRUID", 1): ("druid/balance", "Balance Druid", ""),
    ("DRUID", 2): ("druid/feralcat", "Feral Druid", ""),
    ("DRUID", 3): ("druid/restoration", "Restoration Druid", ""),
}
# specs whose gear sets sit in a folder shared by the class's damage specs
SET_DIRS = {"mage/arcane": "mage/dps", "mage/fire": "mage/dps", "mage/frost": "mage/dps",
            "warlock/affliction": "warlock/dps", "warlock/demonology": "warlock/dps",
            "warlock/destruction": "warlock/dps", "warrior/arms": "warrior/dps", "warrior/fury": "warrior/dps"}

SLOT_NAMES = ["Head", "Neck", "Shoulders", "Back", "Chest", "Wrists", "Hands", "Waist", "Legs", "Feet", "Ring 1",
              "Ring 2", "Trinket 1", "Trinket 2", "Main hand", "Off hand", "Ranged"]
TYPE_SLOTS = {1: [0], 2: [1], 3: [2], 4: [3], 5: [4], 6: [5], 7: [6], 8: [7], 9: [8], 10: [9], 11: [10, 11],
              12: [12, 13], 14: [16]}
MAIN, OFF = 14, 15
MAINHAND, ONEHAND, OFFHAND, TWOHAND = 1, 2, 3, 4  # handType
AXE, DAGGER, FIST, MACE, HELD, POLEARM, SHIELD, STAFF, SWORD = range(1, 10)

CLASS_ID = {"WARRIOR": 1, "PALADIN": 2, "HUNTER": 3, "ROGUE": 4, "PRIEST": 5, "SHAMAN": 7, "MAGE": 8,
            "WARLOCK": 9, "DRUID": 11}
WEAPONS = {
    "WARRIOR": {AXE, DAGGER, FIST, MACE, POLEARM, SHIELD, STAFF, SWORD}, "PALADIN": {AXE, MACE, POLEARM, SHIELD, SWORD, HELD},
    "HUNTER": {AXE, DAGGER, FIST, POLEARM, STAFF, SWORD}, "ROGUE": {DAGGER, FIST, MACE, SWORD},
    "PRIEST": {DAGGER, MACE, STAFF, HELD}, "SHAMAN": {AXE, DAGGER, FIST, MACE, SHIELD, STAFF, HELD},
    "MAGE": {DAGGER, STAFF, SWORD, HELD}, "WARLOCK": {DAGGER, STAFF, SWORD, HELD},
    "DRUID": {DAGGER, FIST, MACE, STAFF, HELD},
}
DUAL_WIELD = {"WARRIOR", "ROGUE", "HUNTER"}  # others only if they already wear an off-hand weapon
RANGED = {"WARRIOR": {1, 2, 3, 4}, "ROGUE": {1, 2, 3, 4}, "HUNTER": {1, 2, 3}, "PRIEST": {5}, "MAGE": {5},
          "WARLOCK": {5}, "DRUID": {6}, "PALADIN": {7}, "SHAMAN": {8}}
HORDE = {"Orc", "Troll", "Tauren", "Scourge", "BloodElf"}
PROFESSIONS = {1: "Alchemy", 2: "Blacksmithing", 3: "Enchanting", 4: "Engineering", 5: "Herbalism",
               6: "Inscription", 8: "Leatherworking", 9: "Mining", 10: "Skinning", 11: "Tailoring"}
RAIDS = {"Hyjal Summit", "The Barrow Deeps", "Onyxia's Lair", "Molten Core", "Blackwing Lair", "Zul'Gurub",
         "Ahn'Qiraj", "Ruins of Ahn'Qiraj", "Naxxramas"}
DUNGEONS = {"Ragefire Chasm", "Wailing Caverns", "The Deadmines", "Shadowfang Keep", "Blackfathom Deeps",
            "The Stockade", "Gnomeregan", "Razorfen Kraul", "Scarlet Monastery", "Razorfen Downs", "Uldaman",
            "Zul'Farrak", "Maraudon", "The Temple of Atal'Hakkar", "Blackrock Depths", "Blackrock Spire", "Dire Maul",
            "Scholomance", "Stratholme", "The Shaper's Terrace", "City of Dalaran", "The Drowned City",
            "Blackmaw Hold", "Ruins of Lordaeron", "Krol'dok Stronghold", "Alcaz Prison", "The Hall of Thanes",
            "Excavation Site: Wetlands"}
# ways to get gear, and how to say them
KINDS = {"raid": "raids", "dungeon": "dungeons", "outdoor": "outdoor bosses and drops", "quest": "quests",
         "crafted": "crafting", "vendor": "vendors", "reputation": "reputation", "pvp": "PvP",
         "random": "random world drops"}
# the game's skill line numbers, as the addon saves a character's professions
SKILL_LINES = {171: "Alchemy", 164: "Blacksmithing", 333: "Enchanting", 202: "Engineering", 182: "Herbalism",
               773: "Inscription", 165: "Leatherworking", 186: "Mining", 393: "Skinning", 197: "Tailoring"}
# rating points per 1% on Forever (the simmed weights for these four are per 1%)
PER_PERCENT = {"HitRating": 10.0, "CritRating": 14.0, "HasteRating": 10.0, "ExpertiseRating": 10.0}

MAX_SIMS = 40          # swaps simmed per character
MAX_PICKS = 12         # upgrades kept per character
MIN_GAIN = 0.003       # smaller gains than this share of your DPS are noise


# ---------------------------------------------------------------- the item list
class ItemDb:
    def __init__(self, data):
        self.items = {int(i["id"]): i for i in data.get("items", []) if i.get("id")}
        self.zones = {z.get("id"): z.get("name", "") for z in data.get("zones", [])}
        self.npcs = {n.get("id"): n.get("name", "") for n in data.get("npcs", [])}
        self._place_levels = {}
        self.factions = {f.get("id"): f.get("name", "") for f in data.get("factions", [])}

    def name(self, item_id):
        return (self.items.get(int(item_id or 0)) or {}).get("name") or f"item {item_id}"

    def stats(self, item):
        opts = item.get("scalingOptions") or {}
        return opts.get("0") or next(iter(opts.values()), {})

    def level(self, item):
        """The level needed. Quest rewards often say 1 or nothing, but the quest itself needs about the level the
        item is made for."""
        need = int(item.get("reqLvl") or 0)
        if need <= 1 or any("quest" in s for s in item.get("sources") or []):
            need = max(need, min(60, int(self.stats(item).get("ilvl") or 0) - 5))
        return max(1, need)

    def place_level(self, place, item):
        """About the level a dungeon or raid wants, judged by what drops there. Dungeons with wings span many levels,
        so there it goes by the item."""
        if place not in self._place_levels:
            levels = sorted(self.level(i) for i in self.items.values()
                            if any(o[1] == place and o[2][:6] != "quest:" for o in self.origins(i)))
            n = len(levels)
            self._place_levels[place] = (levels[n // 4], levels[n * 3 // 4]) if n else (0, 0)
        low, high = self._place_levels[place]
        own = self.level(item)
        return min(60, max(own, high) if high - low <= 6 else own + 2)

    def place_names(self, item):
        return {o[1] for o in self.origins(item) if o[1] and o[0] != "crafted"}

    def origins(self, item, horde=None):
        """[(kind, place, words)]: every way this side can get it, surest first. kind is one of KINDS."""
        out = []
        for s in item.get("sources") or []:
            how, src = next(iter(s.items()), ("", {}))
            src = src or {}
            side = src.get("faction") or src.get("factionId") or 0
            if horde is not None and side and side != (2 if horde else 1):
                continue
            zone = self.zones.get(src.get("zoneId"), "")
            inside = "raid" if zone in RAIDS else "dungeon" if zone in DUNGEONS else ""
            at = f" ({zone})" if zone else ""
            if how == "drop":
                who = self.npcs.get(src.get("npcId")) or src.get("otherName") or ""
                if not zone and who in ("", "World Drop"):
                    out.append(("random", "", "random world drop"
                                + (", also on the auction house" if item.get("bindType") == 2 else "")))
                else:
                    out.append((inside or "outdoor", zone, f"{who} in {zone}" if who and zone
                                else who or f"drops in {zone}"))
            elif how == "quest":
                out.append((inside or "quest", zone, f"quest: {src.get('name') or '?'}{at}"))
            elif how == "crafted":
                trade = PROFESSIONS.get(src.get("profession"), "a profession")
                own = item.get("bindType") == 1  # binds when made: only the crafter can wear it
                out.append(("crafted", trade, f"crafted: {trade}" + (" (only if you have it yourself)" if own else "")))
            elif how == "soldBy":
                out.append(("vendor", zone, f"sold by {src.get('npcName') or 'a vendor'}{at}"))
            elif how == "rep":
                who = self.factions.get(src.get("repFactionId"), "a faction")
                out.append(("reputation", who, f"reputation: {who}"))
            elif how == "pvp":
                out.append(("pvp", "", "PvP reward"))
        return sorted(out, key=lambda o: o[0] == "random")

    def source(self, item, horde=None):
        """Where it comes from, in plain words; '' if the item list doesn't say (or it's the other side's)."""
        return next((o[2] for o in self.origins(item, horde)), "")


def load_db(data_dir, tag, allow_download, say=print):
    with open(wowsims.ensure_file(data_dir, tag, DB_FILE, allow_download, say)[1], encoding="utf-8") as f:
        return ItemDb(json.load(f))


# ---------------------------------------------------------------- the recommended gear sets
def stage(name):
    """'pre-raid', 'raid', ... from a gear set's file name."""
    n = name.lower()
    if re.search(r"cheap|budget", n):
        return "easier pre-raid"
    if "pre" in n or n == "holy_shock":  # Retribution's pre-raid set; its raid one is p1_holy_shock
        return "pre-raid"
    if n in ("default", "hybrid", "cat", "bear"):
        return "recommended"
    return "raid"


def load_sets(cli, data_dir, tag, key, setup, allow_download, say=print):
    """[{name, stage, ids: [item id per slot]}] for a spec, newest the engine's release has."""
    spec_dir, _, want = PICKS[key]
    folder = f"ui/specs/{SET_DIRS.get(spec_dir, spec_dir)}/gear_sets/"
    out = []
    for rel in wowsims.list_gear_sets(data_dir, tag, allow_download):
        if not rel.startswith(folder):
            continue
        name = re.sub(r"\.gear\.(json|siml)$", "", os.path.basename(rel))
        if want and not re.search(want, name, re.I):
            continue
        root, path = wowsims.ensure_file(data_dir, tag, rel, allow_download, say)
        if path.endswith(".siml"):
            data = wowsims.parse_setup(cli, root, path)
        else:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
        _add_set(out, name, stage(name), data)
    # some specs keep their raid set in the standard setup instead of a file of its own
    if setup and not any(s["stage"] == "raid" for s in out):
        _add_set(out, "raid", "raid", (setup.get("player") or {}).get("equipment") or {})
    return out


def _add_set(out, name, stage_name, data):
    ids = [int((it or {}).get("id") or 0) for it in (data.get("items") or [])][:17]
    if any(ids):
        out.append({"name": name, "stage": stage_name, "ids": ids + [0] * (17 - len(ids))})


def set_changes(old, new, db):
    """What changed in a spec's recommended gear since last time: [{set, added, removed}] (item names)."""
    before = {s["name"]: s for s in old or []}
    out = []
    for s in new:
        prev = before.get(s["name"])
        if not prev:
            continue
        was, now = set(prev["ids"]) - {0}, set(s["ids"]) - {0}
        if was != now:
            out.append({"set": s["stage"], "added": sorted(db.name(i) for i in now - was),
                        "removed": sorted(db.name(i) for i in was - now)})
    return out


# ---------------------------------------------------------------- choosing what to sim
def worn_ids(snap):
    ids = [int(g.get("id") or 0) if isinstance(g, dict) else 0 for g in snap["gear"][:17]]
    return ids + [0] * (17 - len(ids))


def worn_names(snap, db):
    """What's in each slot, as the addon saved it (the item list doesn't have every plain item)."""
    ids = worn_ids(snap)
    gear = snap["gear"][:17] + [False] * (17 - len(snap["gear"]))
    return [(isinstance(g, dict) and g.get("name")) or (db.name(i) if i else "") for g, i in zip(gear, ids)]


def allowed(item, snap, db):
    """The game would let this character wear it (class, level, side)."""
    classes = item.get("classAllowlist")
    if classes and CLASS_ID.get(snap.get("class")) not in classes:
        return False
    if db.level(item) > snap["level"]:
        return False
    horde = snap.get("race") in HORDE
    side = item.get("factionRestriction")
    if side and side != (2 if horde else 1):
        return False
    return not item.get("sources") or bool(ways(item, snap, db))  # not only from the other side's vendors


def self_made(item):
    return item.get("bindType") == 1 and any("crafted" in s for s in item.get("sources") or [])


def ways(item, snap, db):
    """The ways this character can get it: origins() without crafting that needs a profession they don't have."""
    known = snap.get("professions")
    out = db.origins(item, snap.get("race") in HORDE)
    if known is None or not self_made(item):
        return out
    trades = {SKILL_LINES.get(n) for n in known}
    return [o for o in out if o[0] != "crafted" or o[1] in trades]


def usable(item, snap, db):
    """allowed(), plus armor and weapon types: for items no recommended set vouches for."""
    return allowed(item, snap, db) and right_type(item, snap, db)


def why_not(item, snap, db):
    """Why this character can't wear it, in plain words; "" if they can."""
    if (item.get("classAllowlist") and CLASS_ID.get(snap.get("class")) not in item["classAllowlist"]) \
            or not right_type(item, snap, db):
        return "their class can't use it"
    if db.level(item) > snap["level"]:
        return f"it needs about level {db.level(item)}"
    if not allowed(item, snap, db):
        return "only someone with the profession can wear it" if self_made(item) and \
            db.origins(item, snap.get("race") in HORDE) else "it's for the other side"
    return ""


def right_type(item, snap, db):
    """The class uses this kind of armor or weapon."""
    cls, kind = snap.get("class"), item.get("type")
    if kind == 13:
        w, hand = item.get("weaponType"), item.get("handType")
        if w not in WEAPONS.get(cls, ()):
            return False
        if hand == OFFHAND and w not in (SHIELD, HELD) and cls not in DUAL_WIELD:
            off = db.items.get(worn_ids(snap)[OFF]) or {}
            if not off or off.get("weaponType") in (SHIELD, HELD):
                return False
        return hand != TWOHAND or w == STAFF or cls not in ("ROGUE", "PRIEST", "MAGE", "WARLOCK")
    if kind == 14:
        return item.get("rangedWeaponType") in RANGED.get(cls, ())
    if kind in (2, 4, 11, 12):
        return True
    best = {"PRIEST": 1, "MAGE": 1, "WARLOCK": 1, "ROGUE": 2, "DRUID": 2, "HUNTER": 3, "SHAMAN": 3,
            "WARRIOR": 4, "PALADIN": 4}.get(cls, 1)
    if best >= 3 and snap["level"] < 40:
        best -= 1
    return 0 < (item.get("armorType") or 0) <= best


def score(item, raw, db, off_hand=False):
    """The item's worth by the character's simmed weights: only used to choose what to sim."""
    from .gear import STATS
    p = db.stats(item)
    total = 0.0
    for key, idx in STATS.items():
        v = float((p.get("stats") or {}).get(str(idx)) or 0)
        if v:
            total += v / PER_PERCENT.get(key, 1.0) * float(raw.get(key) or 0)
    if p.get("unroundedDps"):
        weight = "RangedDps" if item.get("type") == 14 else "OffHandDps" if off_hand else "MainHandDps"
        total += p["unroundedDps"] * float(raw.get(weight) or 0)
    return total


HANDS_FOR = ("PALADIN", "SHAMAN", "WARRIOR")   # classes that can fight with one hand or two, and get weapon DPS weights
OFF_HAND_DPS = 0.5     # an off-hand weapon hits for half; Idiot Gear's Hands.lua counts it the same way
REFERENCES = 3         # weapons of each kind simmed


def reference_weapons(snap, db, hands):
    """Plain weapons about this level (no procs, no daggers or fist weapons, as those are far too fast to stand for the
    rest), the nearest first."""
    def fits(i):
        return (i.get("type") == 13 and i.get("handType") in hands and i.get("weaponType") not in (2, 3, SHIELD, HELD)
                and i.get("weaponType") in WEAPONS.get(snap.get("class"), ()) and not i.get("itemEffects")
                and 2 <= (i.get("quality") or 0) <= 4 and db.stats(i).get("unroundedDps") and i.get("reqLvl")
                and i["reqLvl"] <= snap["level"])
    return sorted(filter(fits, db.items.values()), key=lambda i: (snap["level"] - i["reqLvl"], i["id"]))


def hand_gap(cli, request, snap, raw, db, workdir):
    """What the weights can't see about fighting with one hand or two. Talents, seals and instant attacks make more of a
    big two-hander, so adding up the scores of both hands overrates one-handers. Measured by simming a few plain
    weapons of each kind in place of the worn ones: {"one": DPS to add to the score of a one-hander with a shield or
    nothing, "dual": the same for two weapons}, next to a two-hander. {} if it can't be told."""
    weight = raw.get("MainHandDps") or 0
    if snap.get("class") not in HANDS_FOR or weight <= 0:
        return {}
    twos = reference_weapons(snap, db, {TWOHAND})[:REFERENCES]
    ones = reference_weapons(snap, db, {ONEHAND})[:REFERENCES + 1]
    if not twos or not ones:
        return {}

    def gap(main, off=None):
        req = json.loads(json.dumps(request))
        worn = req["raid"]["parties"][0]["players"][0]["equipment"]["items"]
        worn[MAIN], worn[OFF] = {"id": main["id"]}, {"id": off["id"]} if off else {}
        guess = score(main, raw, db)
        if off:
            guess += score(off, dict(raw, OffHandDps=weight * OFF_HAND_DPS), db, True)
        return wowsims.run_sim(cli, req, workdir, "hands") - guess

    base = statistics.median(gap(w) for w in twos)
    out = {"one": statistics.median(gap(w) for w in ones[:REFERENCES]) - base}
    if snap["class"] == "WARRIOR" and snap["level"] >= 20 and len(ones) > 1:
        out["dual"] = statistics.median(gap(a, b) for a, b in zip(ones, ones[1:])) - base
    return {k: round(v, 2) for k, v in out.items()}


def slots_for(item, worn, db):
    """The slots this item could go in, given the weapons worn now. Weapons only replace like with like, except
    that a two-hander may replace a main hand and off hand."""
    if item.get("type") != 13:
        return TYPE_SLOTS.get(item.get("type"), [])
    hand = item.get("handType")
    two = (db.items.get(worn[MAIN]) or {}).get("handType") == TWOHAND
    if hand == TWOHAND:
        return [MAIN]
    if two:
        return []
    off = db.items.get(worn[OFF]) or {}
    if hand == OFFHAND:
        held = {SHIELD, HELD}
        if off and (off.get("weaponType") in held) != (item.get("weaponType") in held):
            return []
        return [OFF]
    if hand == ONEHAND and off and off.get("weaponType") not in (SHIELD, HELD):
        return [MAIN, OFF]
    return [MAIN]


def rank(item_id, worn, raw, db):
    """(how much better than what it replaces by the simmed weights, slot), or None if it can't go in or is worn."""
    item = db.items[item_id]
    slots = slots_for(item, worn, db)
    if not slots or item_id in worn:
        return None
    worth = lambda i: score(db.items[worn[i]], raw, db, i == OFF) if worn[i] in db.items else 0.0
    slot = min(slots, key=worth)  # rings, trinkets, one-handers: replace the weaker one
    base = worth(slot) + (worth(OFF) if slot == MAIN and item.get("handType") == TWOHAND else 0)
    return score(item, raw, db, slot == OFF) - base, slot


def candidates(snap, raw, sets, db, ids=None):
    """[(slot, item id, stage)] worth simming, best first. ids: only consider these items (a player's question)."""
    worn = worn_ids(snap)
    stages = {}
    for s in sets:
        for i in s["ids"]:
            if i and i in db.items:
                stages.setdefault(i, s["stage"])
    found = []

    def add(item_id, st):
        r = rank(item_id, worn, raw, db)
        if r:
            found.append(r + (item_id, st))

    if ids is not None:
        for i in ids:
            add(i, stages.get(i, ""))
        return [(slot, i, st) for _, slot, i, st in sorted(found, reverse=True)][:MAX_SIMS]
    for i, st in stages.items():
        if allowed(db.items[i], snap, db):
            add(i, st)
    picked = sorted(found, reverse=True)
    covered = {slot for _, slot, _, _ in picked}
    # slots no recommended set covers yet (leveling): the best items around your level by your own weights
    phase = max([db.items[i].get("phase") or 1 for i in stages] or [1])
    found = []
    for i, item in db.items.items():
        if (item.get("quality") or 0) not in (2, 3, 4) or (item.get("phase") or 1) > phase:
            continue
        if item.get("type") != 13 and set(TYPE_SLOTS.get(item.get("type"), [])) & covered:
            continue
        if item.get("type") == 13 and covered & {MAIN, OFF}:
            continue
        if usable(item, snap, db) and item.get("sources"):
            add(i, "")
    per_slot, extra, names = {}, [], set()
    for row in sorted(found, reverse=True):
        name = db.items[row[2]]["name"]  # some items come in several levels: the best one is enough
        if row[0] > 0 and per_slot.get(row[1], 0) < 2 and name not in names:
            names.add(name)
            per_slot[row[1]] = per_slot.get(row[1], 0) + 1
            extra.append(row)
    return [(slot, i, st) for _, slot, i, st in picked + extra][:MAX_SIMS]


# ---------------------------------------------------------------- simming them
def swapped(request, slot, item, db):
    """The request with one item put on. Keeps the slot's enchant, except when the kind of weapon changes."""
    req = json.loads(json.dumps(request))
    items = req["raid"]["parties"][0]["players"][0]["equipment"]["items"]
    new = {"id": int(item["id"])}
    enchant = items[slot].get("enchant")
    if enchant and (item.get("type") != 13 or _same_kind(db.items.get(items[slot].get("id")), item)):
        new["enchant"] = enchant
    items[slot] = new
    if slot == MAIN and item.get("handType") == TWOHAND:
        items[OFF] = {}
    return req


def _same_kind(old, new):
    """Both weapons take the same enchants: two-handers, one-handers, shields, held items."""
    kind = lambda i: i.get("weaponType") if i.get("weaponType") in (SHIELD, HELD) else i.get("handType") == TWOHAND
    return bool(old) and kind(old) == kind(new)


def sim_picks(cli, request, base, rows, snap, db, workdir, keep_all=False, kinds=None):
    """Sim each (slot, id, stage) row on the character. Returns picks, best first; without keep_all, only real
    upgrades. kinds: the ways to get gear that count (None = all)."""
    names, out = worn_names(snap, db), []
    for slot, item_id, st in rows:
        item = db.items[item_id]
        try:
            gain = wowsims.run_sim(cli, swapped(request, slot, item, db), workdir, "swap") - base
        except ValueError:
            continue  # the sim can't use it
        pick = make_pick(slot, item, st, names, snap, db, kinds)
        pick["gain"] = round(gain, 1)
        pick["percent"] = round(100 * gain / base, 1) if base else 0.0
        if keep_all or gain > base * MIN_GAIN:
            out.append(pick)
    out.sort(key=lambda p: -p["gain"])
    return out


def top_picks(picks, steps=()):
    """The ones to show: the best, at most two for each slot, and everything the path uses."""
    path_ids = {i["id"] for s in steps for i in s["items"]}
    seen, best = {}, []
    for p in picks:
        if seen.get(p["slot"], 0) < 2:
            seen[p["slot"]] = seen.get(p["slot"], 0) + 1
            best.append(p["id"])
    keep = set(best[:MAX_PICKS]) | path_ids
    return [p for p in picks if p["id"] in keep]


def make_pick(slot, item, st, names, snap, db, kinds=None):
    replaces = names[slot] or "an empty slot"
    if slot == MAIN and item.get("handType") == TWOHAND and names[OFF]:
        replaces += f" and {names[OFF]}"
    found = ways(item, snap, db)
    kind, place, words = next((o for o in found if kinds is None or o[0] in kinds),
                              found[0] if found else ("", "", "source not listed"))
    return {"id": int(item["id"]), "name": item.get("name", ""), "slot": SLOT_NAMES[slot], "stage": st,
            "kind": kind, "place": place, "from": words, "level": db.level(item), "replaces": replaces,
            "maybe": kind == "crafted" and self_made(item) and snap.get("professions") is None}


PATH_STEPS = 8


def _choices(items, request, db):
    """What to try wearing from one place: all of it, but never a two-hander together with an off hand."""
    main, off = SLOT_NAMES[MAIN], SLOT_NAMES[OFF]
    two = lambda i: (db.items.get(i) or {}).get("handType") == TWOHAND
    now = request["raid"]["parties"][0]["players"][0]["equipment"]["items"][MAIN].get("id")
    new = next((p["id"] for p in items if p["slot"] == main), None)
    out = [items]
    if two(new or now):
        out = [[p for p in items if p["slot"] != off]]
    if two(new):
        out.append([p for p in items if p["slot"] != main and (p["slot"] != off or not two(now))])
    return [c for c in out if c]


def path(picks, level, db, cli, request, base, workdir):
    """The order to get things in: [{"when", "level", "place", "kind", "items", "gain", "dps"}].

    One step is one place and what to get there. What this level can do comes first, then dungeons that are still
    too hard, then raids; inside each of those, the biggest gains first. Every step is simmed with the steps before it
    already worn, so its gain is what it adds by then, and a step that no longer adds anything is left out. Nothing is
    listed that the path itself replaces right after: each slot gets one item for each of the three, and none now if a
    better one is at most three levels away. Random world drops can't be planned (see lucky()), and neither can
    items the list gives no source for or crafting that needs a profession we don't know the character has."""
    best = {}
    for p in picks:
        if p.get("gain") is None or p["gain"] <= 0 or p["kind"] in ("random", "") or p.get("maybe"):
            continue
        need = db.place_level(p["place"], db.items[p["id"]]) if p["kind"] in ("dungeon", "raid") else p["level"]
        when = 2 if p["kind"] == "raid" else 1 if need > level + 1 else 0
        if p["gain"] > best.get((when, p["slot"]), (0,))[0]:
            best[(when, p["slot"])] = (p["gain"], need, p)
    for (when, slot), (gain, _, _) in list(best.items()):
        soon = best.get((1, slot))
        if when == 0 and soon and soon[0] > gain and soon[1] <= level + 3:
            del best[(when, slot)]
    places = {}
    for (when, _), (_, need, p) in best.items():
        g = places.setdefault((when, p["kind"], p["place"]), {"level": need, "picks": []})
        g["level"] = max(g["level"], need)
        g["picks"].append(p)
    order = sorted(places.items(), key=lambda kv: (kv[0][0], kv[1]["level"] if kv[0][0] == 1 else 0,
                                                   -sum(p["gain"] for p in kv[1]["picks"])))
    steps, worn, dps, have = [], request, base, {}
    for (when, kind, place), g in order:
        if len(steps) >= PATH_STEPS:
            break
        # better than what an earlier step already put in that slot
        found = [p for p in g["picks"] if p["gain"] > have.get(p["slot"], 0)]
        now, req, items = dps, None, []
        for choice in _choices(found, worn, db):
            trial = worn
            for p in choice:
                trial = swapped(trial, SLOT_NAMES.index(p["slot"]), db.items[p["id"]], db)
            try:
                got = wowsims.run_sim(cli, trial, workdir, "path")
            except ValueError:
                continue
            if got > now:
                now, req, items = got, trial, choice
        if now - dps <= base * MIN_GAIN:
            continue
        steps.append({"when": ("now", "later", "raid")[when], "level": g["level"], "place": place, "kind": kind,
                      "gain": round(now - dps, 1), "dps": round(now, 1),
                      "items": [{k: p[k] for k in ("id", "name", "slot", "from")} for p in items]})
        worn, dps = req, now
        have.update({p["slot"]: p["gain"] for p in items})
    return steps


def lucky(picks, steps, base):
    """What the path can't plan but beats what it has for that slot now: random drops, and (with "own" set to the
    profession) gear only its crafter can wear while we don't know the character's professions."""
    ids = {i["id"] for s in steps if s["when"] == "now" for i in s["items"]}
    have = {p["slot"]: p["gain"] for p in picks if p["id"] in ids}
    better = [{"name": p["name"], "slot": p["slot"], "gain": p["gain"], "from": p["from"],
               "own": p["place"] if p.get("maybe") else ""} for p in picks
              if (p["kind"] == "random" or p.get("maybe"))
              and (p.get("gain") or 0) - have.get(p["slot"], 0) > base * MIN_GAIN]
    crafts = {}
    for p in better:
        if p["own"]:
            crafts.setdefault(p["slot"], p)  # best first: one for each slot
    return [p for p in better if not p["own"]][:3] + list(crafts.values())[:3]


def step_place(s):
    if s["kind"] == "crafted":
        return f"Crafted ({s['place']})"
    where = s["place"] or KINDS.get(s["kind"], "Elsewhere")
    if s["place"] and s["kind"] in ("vendor", "quest"):
        where += f" ({KINDS[s['kind']]})"
    return where[:1].upper() + where[1:]


def path_lines(steps, luck=()):
    heads = {"now": "Your path, in this order (each step counts the ones before it):",
             "later": "Later, when you're high enough:", "raid": "Then raids:"}
    out, last = [], None
    for n, s in enumerate(steps, 1):
        if s["when"] != last:
            last = s["when"]
            out.append(heads[last] if n > 1 or last != "raid" else "Your path is raids now:")
        need = f", about level {s['level']}" if s["when"] == "later" else ""
        out.append(f"{n}. {step_place(s)}{need}: +{s['gain']:g} DPS, to {s['dps']:g}")
        for i in s["items"]:
            where = i["from"]
            if s["place"]:  # the place is in the line above
                where = where.replace(f" in {s['place']}", "").replace(f" ({s['place']})", "")
            where = "boss or mob drop" if where == "drops" else where
            out.append(f"     {i['slot']}: {i['name']}" + ("" if s["kind"] == "crafted" else f" - {where}"))
    drops, own = [p for p in luck if not p.get("own")], [p for p in luck if p.get("own")]
    if drops:
        same = len({p["from"] for p in drops}) == 1  # say where once
        out.append("Can't be planned, but grab it if you see it"
                   + (f" ({drops[0]['from']})" if same else "") + ": "
                   + "; ".join(f"{p['name']} (+{p['gain']:g} DPS" + ("" if same else f", {p['from']}") + ")"
                               for p in drops))
    if own:
        out.append("Only if you have the profession (the addon saves yours when you log out): "
                   + "; ".join(f"{p['name']} ({p['own']}, +{p['gain']:g} DPS)" for p in own))
    return out


def unsimmed_picks(snap, sets, db):
    """For tanks and healers: recommended items not worn yet, without a gain (the sim measures damage only)."""
    worn, names = worn_ids(snap), worn_names(snap, db)
    order = {"pre-raid": 0, "easier pre-raid": 0, "recommended": 1, "raid": 2}
    out, seen = [], set()
    for s in sorted(sets, key=lambda s: order.get(s["stage"], 3)):
        for slot, i in enumerate(s["ids"]):
            item = db.items.get(i)
            if item and i not in seen and i not in worn and allowed(item, snap, db):
                seen.add(i)
                out.append(make_pick(slot, item, s["stage"], names, snap, db))
    return out[:MAX_PICKS]


def progress(snap, sets):
    """How much of each kind of recommended set the character wears: {stage: [worn, total]} (closest set)."""
    worn, out = set(worn_ids(snap)) - {0}, {}
    for s in sets:
        ids = set(s["ids"]) - {0}
        have = len(ids & worn)
        if s["stage"] not in out or have > out[s["stage"]][0]:
            out[s["stage"]] = [have, len(ids)]
    return out


# ---------------------------------------------------------------- in words (no LLM)
def pick_line(p):
    gain = f"+{p['gain']:g} DPS ({p['percent']:g}%)  " if p.get("gain") is not None and p["gain"] > 0 else \
        f"{p['gain']:g} DPS ({p['percent']:g}%)  " if p.get("gain") is not None else ""
    tag = f" [{p['stage']} pick]" if p.get("stage") else ""
    return f"{p['slot']}: {p['name']}  {gain}{p['from']}{tag}; replaces {p['replaces']}"


def advice_lines(advice):
    if not advice:
        return []
    out = []
    if advice.get("error"):
        return [advice["error"]]
    if advice.get("path"):
        out += path_lines(advice["path"], advice.get("lucky") or ()) + ["", "Best upgrades, each simmed on what you wear now:"]
    if advice.get("picks"):
        out += [pick_line(p) for p in advice["picks"]]
    elif not advice.get("progress") and advice.get("simmed") is False:
        out.append("WoWSims doesn't recommend gear for this spec yet.")
    else:
        out.append("Nothing better found right now.")
    for st, (have, total) in sorted((advice.get("progress") or {}).items()):
        if have:
            out.append(f"You wear {have} of the {total} items in the {st} set.")
    for c in advice.get("changes") or []:
        out.append(f"Changed in the {c['set']} set ({advice.get('changed_on', '')}): "
                   f"now {', '.join(c['added']) or 'nothing new'}; was {', '.join(c['removed']) or 'empty'}.")
    if advice.get("tag"):
        out.append(f"Gear lists from WoWSims Forever {advice['tag']}.")
    return out
