"""Gear module: stat weights simmed on each character's own gear and talents, for Pawn.

Input: IdiotGear's SavedVariables (gear, talents, level saved out of combat).
Work: WoWSims Forever sims the character with its spec's standard setup, once as is and once per stat
with a little extra of that stat; the DPS differences are the weights.
Then it looks for upgrades: WoWSims' current recommended gear and item list, each simmed on the character
(gear_picks.py). Questions about gear are answered the same way (gear_advice.py).
Output: IdiotGear\\GearWeights.lua, which the addon hands to Pawn, plus a Pawn scale tag to copy.
"""
import hashlib
import json
import os
import re
import time

from ..core import addons, atomic, paths, wowsims
from ..core.module import Module, RunResult
from ..vendor.trainer_core import LuaReader, as_list
from . import gear_advice as A
from . import gear_picks as P

N_STATS, N_PSEUDO = 40, 40

# WoWSims stat index -> Pawn stat key (Pawn's internal names for WoW Forever)
STATS = {
    "Strength": 0, "Agility": 1, "Intellect": 3, "Spirit": 13, "Ap": 14, "Rap": 15, "FeralAp": 16,
    "SpellDamage": 5, "ArcaneSpellDamage": 6, "FireSpellDamage": 7, "FrostSpellDamage": 8,
    "HolySpellDamage": 9, "NatureSpellDamage": 10, "ShadowSpellDamage": 11,
    "HitRating": 17, "CritRating": 18, "HasteRating": 19, "ExpertiseRating": 21, "Mp5": 31,
}
PSEUDO = {"MainHandDps": 0, "OffHandDps": 1, "RangedDps": 2}
DELTA = {"Ap": 40, "Rap": 40, "FeralAp": 40, "Mp5": 10, "MainHandDps": 5, "OffHandDps": 5, "RangedDps": 5}
DEFAULT_DELTA = 20

# On WoW Forever, items say "+1% chance to hit/crit", "+1% attack and casting speed", "-1% chance to be
# dodged or parried", and Pawn counts each 1% as one point of HitRating, CritRating, HasteRating or
# ExpertiseRating. So those four are measured per 1%, not per rating point:
#   key: ([(kind, index, amount), ...], divisor)   kind "s" = stat, "p" = pseudo-stat
PER_PERCENT = {
    "HitRating": ([("p", 12, 1.0), ("p", 13, 1.0), ("p", 24, 1.0)], 1.0),     # melee, spell, ranged hit %
    "CritRating": ([("p", 14, 1.0), ("p", 15, 1.0), ("p", 25, 1.0)], 1.0),    # melee, spell, ranged crit %
    "HasteRating": ([("s", 19, 10.0)], 1.0),       # the engine's haste % stat isn't used; 10 rating = 1% (measured)
    "ExpertiseRating": ([("p", 27, 1.0)], 1.0),    # expertise %
}


def bonus_for(stat):
    """[(kind, index, amount)], divisor that turns the DPS gain into a weight per Pawn point."""
    if stat in PER_PERCENT:
        return PER_PERCENT[stat]
    amt = float(DELTA.get(stat, DEFAULT_DELTA))
    if stat in PSEUDO:
        return [("p", PSEUDO[stat], amt)], amt
    return [("s", STATS[stat], amt)], amt


MELEE = ["Strength", "Agility", "Ap", "HitRating", "CritRating", "HasteRating", "ExpertiseRating",
         "MainHandDps", "OffHandDps"]
RANGED = ["Agility", "Intellect", "Spirit", "Mp5", "Ap", "Rap", "HitRating", "CritRating", "HasteRating",
          "RangedDps"]
MANA = ["Intellect", "Spirit", "Mp5", "SpellDamage"]  # melee specs that also spend mana
CASTER = ["Intellect", "Spirit", "SpellDamage", "HitRating", "CritRating", "HasteRating", "Mp5"]
FERAL = ["Strength", "Agility", "FeralAp", "HitRating", "CritRating", "HasteRating"]


def _caster(*schools):
    return CASTER + [f"{s}SpellDamage" for s in schools]


# (class token, main talent tree) -> (WoWSims spec folder, name, stats to weigh); None = not simmed in v1
SPECS = {
    ("SHAMAN", 1): ("shaman/elemental", "Elemental Shaman", _caster("Nature", "Fire")),
    ("SHAMAN", 2): ("shaman/enhancement", "Enhancement Shaman", MELEE + MANA + ["NatureSpellDamage",
                                                                                "FireSpellDamage"]),
    ("HUNTER", 1): ("hunter/dps", "Beast Mastery Hunter", RANGED),
    ("HUNTER", 2): ("hunter/dps", "Marksmanship Hunter", RANGED),
    ("HUNTER", 3): ("hunter/dps", "Survival Hunter", RANGED),
    ("MAGE", 1): ("mage/arcane", "Arcane Mage", _caster("Arcane")),
    ("MAGE", 2): ("mage/fire", "Fire Mage", _caster("Fire")),
    ("MAGE", 3): ("mage/frost", "Frost Mage", _caster("Frost")),
    ("WARLOCK", 1): ("warlock/affliction", "Affliction Warlock", _caster("Shadow")),
    ("WARLOCK", 2): ("warlock/demonology", "Demonology Warlock", _caster("Shadow", "Fire")),
    ("WARLOCK", 3): ("warlock/destruction", "Destruction Warlock", _caster("Shadow", "Fire")),
    ("ROGUE", 1): ("rogue/dps", "Assassination Rogue", MELEE),
    ("ROGUE", 2): ("rogue/dps", "Combat Rogue", MELEE),
    ("ROGUE", 3): ("rogue/dps", "Subtlety Rogue", MELEE),
    ("WARRIOR", 1): ("warrior/arms", "Arms Warrior", MELEE),
    ("WARRIOR", 2): ("warrior/fury", "Fury Warrior", MELEE),
    ("PALADIN", 3): ("paladin/retribution", "Retribution Paladin", MELEE + MANA + ["HolySpellDamage"]),
    ("PRIEST", 3): ("priest/dps", "Shadow Priest", _caster("Shadow")),
    ("DRUID", 1): ("druid/balance", "Balance Druid", _caster("Nature", "Arcane")),
    ("DRUID", 2): ("druid/feralcat", "Feral Druid", FERAL),
}

# Specs WoWSims sets up in its web UI's code instead of a defaults.siml. Their setup is put together here from
# the pieces the repo does ship as data: the spec's rotation (an APL file), its class options as in the UI's
# presets.ts, and raid buffs and debuffs from a full saved build. Warlock builds are complete setups already.
BUFFS_FROM = "ui/specs/warlock/dps/builds/destro.build.json"
_WARRIOR = {"queueDelay": 250, "startingRage": 50, "useBattleShout": True, "stanceSnapshot": True}
BUILT_SETUPS = {
    "rogue/dps": {"cls": "ClassRogue", "spec": "rogue", "options": {"classOptions": {}},
                  "apl": "ui/specs/rogue/dps/apls/default.apl.json"},
    "warrior/arms": {"cls": "ClassWarrior", "spec": "dpsWarrior",
                     "options": {"classOptions": dict(_WARRIOR, defaultStance="WarriorStanceBattle")},
                     "apl": "ui/specs/warrior/dps/apls/arms.apl.json"},
    "warrior/fury": {"cls": "ClassWarrior", "spec": "dpsWarrior",
                     "options": {"classOptions": dict(_WARRIOR, defaultStance="WarriorStanceBerserker")},
                     "apl": "ui/specs/warrior/dps/apls/fury.apl.json"},
    "mage/arcane": {"cls": "ClassMage", "spec": "mage", "ranged": True,
                    "options": {"classOptions": {"defaultMageArmor": "MageArmorMageArmor"}},
                    "apl": "ui/specs/mage/dps/apls/arcane.apl.json"},
    "mage/fire": {"cls": "ClassMage", "spec": "mage", "ranged": True,
                  "options": {"classOptions": {"defaultMageArmor": "MageArmorMageArmor"}},
                  "apl": "ui/specs/mage/dps/apls/deepFire.apl.json"},
    "mage/frost": {"cls": "ClassMage", "spec": "mage", "ranged": True,
                   "options": {"classOptions": {"defaultMageArmor": "MageArmorMageArmor"}},
                   "apl": "ui/specs/mage/dps/apls/frost.apl.json"},
    "warlock/affliction": {"build": "ui/specs/warlock/dps/builds/aff_wrack.build.json"},
    "warlock/demonology": {"build": "ui/specs/warlock/dps/builds/demo_fire_brand.build.json"},
    "warlock/destruction": {"build": "ui/specs/warlock/dps/builds/destro.build.json"},
    # Ret's defaults.siml uses the sim's "simple" rotation, which does no damage here; its APL file does
    "paladin/retribution": {"siml": "paladin/retribution", "distance": 5,
                            "apl_siml": "ui/specs/paladin/retribution/apls/default.apl.siml"},
    "druid/feralcat": {"cls": "ClassDruid", "spec": "feralCatDruid", "options": {"assumeBleedActive": True},
                       "apl_siml": "ui/specs/druid/feralcat/apls/adaptive.apl.siml"},
}


def find_rotation(parsed):
    """The APL rotation in what the CLI gives back for a rotation file, wherever it put it."""
    if not isinstance(parsed, dict):
        return None
    if parsed.get("priorityList") or parsed.get("type") == "TypeAPL":
        return parsed
    for key in ("rotation", "aplRotation"):
        if isinstance(parsed.get(key), dict):
            return parsed[key]
    for key in ("player", "settings"):
        found = find_rotation(parsed.get(key))
        if found:
            return found
    return None


def load_setup(spec_dir, cli, data_dir, tag, allow_download, say):
    """The spec's standard setup (IndividualSimSettings JSON): from its defaults.siml, or built from the
    pieces in BUILT_SETUPS for specs that don't have one."""
    get = lambda rel: wowsims.ensure_file(data_dir, tag, rel, allow_download, say)
    b = BUILT_SETUPS.get(spec_dir)
    if not b:
        root, siml = wowsims.ensure_spec(data_dir, tag, spec_dir, allow_download, say)
        return wowsims.parse_setup(cli, root, siml)
    if b.get("build"):
        with open(get(b["build"])[1], encoding="utf-8") as f:
            return json.load(f)
    if b.get("siml"):
        root, siml = wowsims.ensure_spec(data_dir, tag, b["siml"], allow_download, say)
        setup = wowsims.parse_setup(cli, root, siml)
        root, path = get(b["apl_siml"])
        rotation = find_rotation(wowsims.parse_setup(cli, root, path))
        if not rotation:
            raise ValueError(f"The sim engine found no rotation in {b['apl_siml']}.")
        setup.setdefault("player", {})["rotation"] = rotation
        if b.get("distance") is not None:
            setup["player"]["distanceFromTarget"] = b["distance"]
        return setup
    with open(get(BUFFS_FROM)[1], encoding="utf-8") as f:
        template = json.load(f)
    if b.get("apl"):
        with open(get(b["apl"])[1], encoding="utf-8") as f:
            rotation = json.load(f)
    else:
        root, path = get(b["apl_siml"])
        parsed = wowsims.parse_setup(cli, root, path)
        rotation = find_rotation(parsed)
        if not rotation:
            raise ValueError(f"The sim engine found no rotation in {b['apl_siml']} "
                             f"(it gave: {', '.join(sorted(parsed))[:200]}).")
    setup = {k: template[k] for k in ("raidBuffs", "partyBuffs", "debuffs") if template.get(k)}
    setup["player"] = {"class": b["cls"], b["spec"]: {"options": b["options"]}, "rotation": rotation,
                       "buffs": (template.get("player") or {}).get("buffs", {}), "consumables": {},
                       "distanceFromTarget": 20 if b.get("ranged") else 5}
    return setup


NOT_SIMMED = "The sim measures damage, so healer and tank specs aren't simmed yet. Pawn Forever's scales cover them."

RACES = {"Scourge": "RaceUndead", "NightElf": "RaceNightElf", "BloodElf": "RaceBloodElf"}
ACCURACY = {"fast": 1000, "normal": 3000, "precise": 10000}

# The sim measures damage only. In game, every stat it doesn't measure keeps the value from Pawn's own starter
# scale for the character's class and spec; the player can override survival stats in the Gear tab.
SURVIVAL_KEYS = ["Stamina", "Armor", "DefenseRating", "DodgeRating", "ParryRating", "BlockRating", "BlockValue",
                 "Hp5", "FireResist", "NatureResist", "FrostResist", "ShadowResist", "ArcaneResist"]
# Pawn's built-in Enhancement Shaman starter values (for reference and tests).
PAWN_STARTER_SURVIVAL = {"Stamina": 0.3, "Armor": 0.005, "DefenseRating": 0.075, "DodgeRating": 0.472,
                         "ParryRating": 0.472, "Hp5": 1.0, "FireResist": 0.04, "NatureResist": 0.04,
                         "FrostResist": 0.04, "ShadowResist": 0.04, "ArcaneResist": 0.04}


def survival_weights(cfg):
    """Your own survival weights (Gear tab). Empty = use Pawn's starter values for each spec, in game."""
    out = {}
    for k, v in (cfg.get("survival") or {}).items():
        try:
            v = float(v)
        except (TypeError, ValueError):
            continue
        if k in SURVIVAL_KEYS and v > 0:
            out[k] = round(v, 3)
    return out


def final_scale(result, survival):
    """What goes to Pawn: the simmed weights plus the player's survival weights."""
    if not result.get("scale"):
        return {}
    merged = dict(result["scale"])
    merged.update(survival)
    return merged
METHOD = "7"  # bump when the stats measured change, so every character is simmed again


def race_enum(token):
    return RACES.get(token, "Race" + (token or "Human"))


def fingerprint(snap, extra=""):
    key = json.dumps([snap.get("class"), snap.get("level"), snap.get("talents"), snap.get("tree"),
                      snap.get("gear"), extra] + ([snap["professions"]] if snap.get("professions") is not None else []),
                     sort_keys=True)
    return hashlib.sha1(key.encode("utf-8")).hexdigest()[:16]


def read_snapshots(wow_dir, account):
    """Characters saved by IdiotGear: {name: snapshot}."""
    out = {}
    for path in paths.saved_variables(wow_dir, account, "IdiotGear.lua"):
        try:
            text = open(path, encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        m = re.search(r"IdiotCheckGearDB\s*=\s*", text)
        if not m:
            continue
        r = LuaReader(text)
        r.i = m.end()
        db = r.value()
        chars = db.get("chars") if isinstance(db, dict) else None
        if not isinstance(chars, dict):
            continue
        for name, snap in chars.items():
            if isinstance(snap, dict):
                snap = dict(snap)
                snap["gear"] = as_list(snap.get("gear"))
                if snap.get("professions") is not None:
                    snap["professions"] = sorted(as_list(snap["professions"]))
                snap["level"] = int(snap.get("level") or 0)
                snap["tree"] = int(snap.get("tree") or 0)
                out[str(name)] = snap
    return out


def build_request(setup, snap, iterations):
    """A RaidSimRequest: the spec's standard setup with this character's gear, talents, level and race."""
    player = json.loads(json.dumps(setup.get("player", {})))
    player["name"] = snap.get("name") or "Player"
    player["race"] = race_enum(snap.get("race"))
    player["level"] = snap["level"]
    player["talentsString"] = snap.get("talents") or ""
    items = []
    for g in snap["gear"][:17]:
        items.append({k: int(v) for k, v in g.items() if k in ("id", "enchant", "random_suffix")}
                     if isinstance(g, dict) else {})
    items += [{}] * (17 - len(items))
    player["equipment"] = {"items": items}
    player.pop("itemSwap", None)
    player.pop("bonusStats", None)
    encounter = json.loads(json.dumps(setup.get("encounter") or {}))
    if snap["level"] < 60:
        # Leveling: no raid consumables, and a target a couple of levels above you instead of a raid boss.
        player["consumables"] = {}
        encounter["targets"] = [{"name": "Target", "level": snap["level"] + 2,
                                 "mobType": (encounter.get("targets") or [{}])[0].get("mobType", "MobTypeBeast")}]
    if not encounter.get("targets"):
        encounter["targets"] = [{"name": "Target", "level": min(63, snap["level"] + 3)}]
    encounter.setdefault("duration", 180)
    encounter.setdefault("durationVariation", 5)
    party = {"players": [player]}
    if setup.get("partyBuffs"):
        party["buffs"] = setup["partyBuffs"]
    raid = {"parties": [party]}
    if setup.get("raidBuffs"):
        raid["buffs"] = setup["raidBuffs"]
    if setup.get("debuffs"):
        raid["debuffs"] = setup["debuffs"]
    if setup.get("tanks"):
        raid["tanks"] = setup["tanks"]
    return {"raid": raid, "encounter": encounter, "simOptions": {"iterations": iterations, "randomSeed": 1}}


UNKNOWN_SUFFIX = re.compile(r"No random suffix with id:?\s*(\d+)", re.I)
UNKNOWN_ITEM = re.compile(r"No item with id:?\s*(\d+)", re.I)


def sim_known_items(cli, request, workdir):
    """Run the base sim. If the sim's item list lacks something the character wears (often plain white or
    gray gear), take that item out of the request and try again. Returns (dps, ids left out); the request
    is changed in place so the stat runs use the same gear."""
    skipped = []
    items = request["raid"]["parties"][0]["players"][0].get("equipment", {}).get("items", [])
    for _ in range(2 * len(items) + 1):
        try:
            return wowsims.run_sim(cli, request, workdir, "base"), skipped
        except ValueError as ex:
            m = UNKNOWN_SUFFIX.search(str(ex))
            worn = [it for it in items if m and int(it.get("random_suffix") or 0) == int(m.group(1))]
            if worn:  # keep the item, without its "of the ..." stats
                for it in worn:
                    del it["random_suffix"]
                continue
            m = UNKNOWN_ITEM.search(str(ex))
            if not m:
                raise
            bad = int(m.group(1))
            hit = [i for i, it in enumerate(items) if isinstance(it, dict) and int(it.get("id") or 0) == bad]
            if not hit:
                raise
            for i in hit:
                items[i] = {}
            skipped.append(bad)
    raise ValueError("Too many items the sim doesn't know.")


def with_bonus(request, stat):
    """The request with a little extra of one stat. Returns (request, divisor)."""
    req = json.loads(json.dumps(request))
    p = req["raid"]["parties"][0]["players"][0]
    s, ps = [0.0] * N_STATS, [0.0] * N_PSEUDO
    parts, divisor = bonus_for(stat)
    for kind, idx, amt in parts:
        (s if kind == "s" else ps)[idx] += amt
    p["bonusStats"] = {"stats": s, "pseudoStats": ps}
    return req, divisor


def unit(raw):
    """The DPS that counts as 1.00 on the scale: one point of the best main stat (or of the best stat at all)."""
    return max((raw.get(k, 0) for k in ("Strength", "Agility", "Intellect")), default=0) or max(raw.values(), default=0)


def normalize(raw):
    """Scale so the best main stat (or the best stat at all) is 1.00; drop zero and negative weights."""
    pos = {k: v for k, v in raw.items() if v > 0}
    if not pos:
        return {}
    ref = unit(pos)
    return {k: round(v / ref, 2) for k, v in pos.items() if round(v / ref, 2) > 0}


def pawn_tag(name, scale):
    """A Pawn scale tag: ( Pawn: v1: "Name": Stat=Value, ... )."""
    safe = name.replace('"', "'")
    body = ", ".join(f"{k}={v:g}" for k, v in sorted(scale.items(), key=lambda kv: -kv[1]))
    return f'( Pawn: v1: "{safe}": {body} )'


UNMEASURED_BELOW_60 = ("HitRating", "ExpertiseRating")


def measured(result):
    """The sim's per-point measurements that should replace Pawn's values in game."""
    raw = dict(result.get("raw") or {})
    if int(result.get("level") or 0) < 60:
        for k in UNMEASURED_BELOW_60:
            raw.pop(k, None)
    return raw


def lua_table(d):
    return "{ " + ", ".join(f"{k} = {v:g}" for k, v in sorted(d.items())) + " }"


def lua_weights(results):
    from ..vendor.trainer_core import lua_str
    lines = ["-- Written by the Idiot Suite Companion after it sims your gear. Do not edit by hand.",
             f"-- {wowsims.CREDIT}",
             f"IdiotCheckGear_Weights = {{ generated = {lua_str(time.strftime('%Y-%m-%d %H:%M'))}, chars = {{"]
    for name in sorted(results):
        r = results[name]
        vals = ", ".join(f"{k} = {v:g}" for k, v in sorted(r["scale"].items()))
        lines.append(f"  [{lua_str(name)}] = {{ specName = {lua_str(r['spec_name'])}, "
                     f"generated = {lua_str(r['generated'])}, level = {int(r['level'])}, "
                     f"class = {lua_str(r.get('class', ''))}, tree = {int(r.get('tree') or 0)}, "
                     f"note = {lua_str(r.get('note', ''))}, scale = {{ {vals} }}, "
                     f"raw = {lua_table(measured(r))}, survival = {lua_table(r.get('survival_out') or {})}"
                     + (f", hands = {lua_table(r['hands'])}" if r.get("hands") else "") + " },")
    lines += ["} }", ""]
    return "\n".join(lines)


def lua_picks(results):
    """The upgrades found, for item tooltips and /icgear next."""
    from ..vendor.trainer_core import lua_str
    lines = ["IdiotCheckGear_Picks = {"]
    for name in sorted(results):
        picks = (results[name].get("advice") or {}).get("picks") or []
        if not picks:
            continue
        lines.append(f"  [{lua_str(name)}] = {{")
        step = {i["id"]: n for n, s in enumerate(results[name]["advice"].get("path") or [], 1) for i in s["items"]}
        for p in sorted(picks, key=lambda p: step.get(p["id"], 99)):
            gain = f"gain = {p['gain']:g}, " if p.get("gain") is not None else ""
            gain += f"step = {step[p['id']]}, " if p["id"] in step else ""
            lines.append(f"    {{ id = {int(p['id'])}, name = {lua_str(p['name'])}, slot = {lua_str(p['slot'])}, "
                         f"{gain}stage = {lua_str(p.get('stage', ''))}, from = {lua_str(p['from'])} }},")
        lines.append("  },")
    lines += ["}", ""]
    return "\n".join(lines)


UPDATE_EVERY = 7 * 86400    # auto_update asks GitHub this often
RETRY_ADVICE = 86400        # gear lists couldn't be read (offline?): try again after this long


class Gear(Module):
    id = "gear"
    name = "Gear"
    addon = "IdiotGear"
    run_while_wow_open = True  # input is SavedVariables (written at logout/reload); sims at character select

    def cli(self, ctx):
        return wowsims.find_cli(ctx.data_dir, self.cfg(ctx).get("cli_path", ""))

    def inactive_reason(self, ctx):
        r = super().inactive_reason(ctx)
        if r:
            return r
        if not self.cli(ctx):
            return "Sim engine not installed yet (Gear tab)."
        return ""

    def results(self, ctx):
        return atomic.read_json(self.state(ctx).file("results.json"))

    def engine_tag(self, ctx):
        """The installed engine's version; only asks the engine again when its file changed."""
        cli = self.cli(ctx)
        if not cli:
            return ""
        st, info = self.state(ctx), os.stat(cli)
        stamp = f"{cli}|{info.st_mtime_ns}|{info.st_size}"
        if st.get("cli_stamp") != stamp or not st.get("cli_version"):
            st.set("cli_version", wowsims.cli_version(cli) or "master")
            st.set("cli_stamp", stamp)
            st.save()
        return st.get("cli_version")

    def update_due(self, ctx):
        cfg = self.cfg(ctx)
        if not (cfg.get("auto_update") and cfg.get("downloads_ok")) or cfg.get("cli_path") or not self.cli(ctx):
            return False
        return time.time() - float(self.state(ctx).get("engine_checked") or 0) > UPDATE_EVERY

    def _update_engine(self, ctx, say):
        """Get the newest engine; its rotations, item list and recommended gear come with it."""
        have = self.engine_tag(ctx)
        self.state(ctx).set("engine_checked", time.time())
        try:
            _, tag = wowsims.download_latest(ctx.data_dir, say, have)
        except Exception as ex:
            say(f"Couldn't check for a newer sim engine ({ex}). Carrying on with {have}.")
            return
        if tag != have:
            say(f"Sim engine and gear lists updated from {have} to {tag}; simming your characters again.")

    def _fp_extra(self, ctx):
        return ":".join((self.cfg(ctx).get("accuracy", "normal"), METHOD, self.engine_tag(ctx)))

    def _due(self, ctx):
        snaps = read_snapshots(ctx.wow_dir, ctx.settings.get("account"))
        done = self.results(ctx)
        extra = self._fp_extra(ctx)
        due = {}
        online = self.cfg(ctx).get("downloads_ok")  # with downloads off, trying again can't help
        for name, snap in snaps.items():
            prev = done.get(name, {})
            retry = (prev.get("advice") or {}).get("retry_at")
            if prev.get("fingerprint") != fingerprint(snap, extra) or (retry and online and time.time() > retry):
                due[name] = snap
        return due, snaps

    def _survival_hash(self, ctx):
        return json.dumps(survival_weights(self.cfg(ctx)), sort_keys=True)

    def needs_run(self, ctx, playing=False):
        due, _ = self._due(ctx)
        if due or self.update_due(ctx):
            return True
        # survival weights changed: just rewrite GearWeights.lua (no sims)
        return bool(self.results(ctx)) and self.state(ctx).get("survival_hash") != self._survival_hash(ctx)

    def run(self, ctx):
        say = ctx.say(self.id)
        cfg = self.cfg(ctx)
        st = self.state(ctx)
        if self.update_due(ctx):
            self._update_engine(ctx, say)
        cli, tag = self.cli(ctx), self.engine_tag(ctx)
        fp_extra = self._fp_extra(ctx)
        iterations = ACCURACY.get(cfg.get("accuracy", "normal"), 3000)
        due, snaps = self._due(ctx)
        results = self.results(ctx)
        workdir = st.file("work")
        os.makedirs(workdir, exist_ok=True)
        simmed, problems = 0, []
        setups = {}
        for name, snap in due.items():
            key = (snap.get("class"), snap.get("tree"))
            spec = SPECS.get(key)
            fp = fingerprint(snap, fp_extra)
            if not any(isinstance(g, dict) and g.get("id") for g in snap["gear"]):
                results[name] = {"fingerprint": fp, "spec_name": "", "level": snap["level"], "scale": {},
                                 "generated": time.strftime("%Y-%m-%d %H:%M"), "raw": {},
                                 "note": "No gear saved yet. Log in on this character for a few seconds, "
                                         "then log out or /reload."}
                continue
            if not spec:
                results[name] = {"fingerprint": fp, "spec_name": "", "level": snap["level"], "scale": {},
                                 "generated": time.strftime("%Y-%m-%d %H:%M"), "note": NOT_SIMMED, "raw": {}}
                results[name]["advice"] = self._advise(ctx, name, snap, cli, tag, None, None, 0, {}, workdir)
                say(f"{name}: {NOT_SIMMED}")
                continue
            spec_dir, spec_name, stats = spec
            try:
                if spec_dir not in setups:
                    setups[spec_dir] = load_setup(spec_dir, cli, ctx.data_dir, tag,
                                                  bool(cfg.get("downloads_ok")), say)
                request = build_request(setups[spec_dir], snap, iterations)
                say(f"{name} ({spec_name}, level {snap['level']}): simming {len(stats) + 1} runs "
                    f"at {iterations} fights each...")
                t0 = time.time()
                base, skipped = sim_known_items(cli, request, workdir)
                if skipped:
                    say(f"{name}: the sim doesn't know item{'s' if len(skipped) > 1 else ''} "
                        f"{', '.join(map(str, skipped))} (usually plain white or gray gear), so "
                        f"{'they were' if len(skipped) > 1 else 'it was'} left out.")
                raw = {}
                for stat in stats:
                    req, divisor = with_bonus(request, stat)
                    dps = wowsims.run_sim(cli, req, workdir, "delta")
                    raw[stat] = round((dps - base) / divisor, 4)
                scale = normalize(raw)
                note = ""
                if skipped:
                    note = (f"Left out item{'s' if len(skipped) > 1 else ''} the sim doesn't know: "
                            f"{', '.join(map(str, skipped))}. ")
                if snap["level"] < 60:
                    note += ("Leveling: simmed against a target 2 levels above you, without raid consumables. "
                            "The sim can't value Hit or Expertise below level 60, so those keep Pawn's values.")
                results[name] = {"fingerprint": fp, "spec_name": spec_name, "level": snap["level"],
                                 "class": snap.get("class", ""), "tree": snap.get("tree", 0),
                                 "generated": time.strftime("%Y-%m-%d %H:%M"), "base_dps": round(base, 1),
                                 "raw": raw, "scale": scale, "note": note,
                                 "seconds": round(time.time() - t0, 1)}
                hands = self._hands(ctx, name, snap, cli, tag, request, raw, workdir)
                if hands and unit(raw) > 0:
                    results[name]["hands"] = {k: round(v / unit(raw), 2) for k, v in hands.items()}
                simmed += 1
                say(f"{name}: done in {time.time() - t0:.0f} s, {base:.1f} DPS as geared. "
                    f"Top stats: {', '.join(k for k, _ in sorted(scale.items(), key=lambda kv: -kv[1])[:3])}.")
                results[name]["advice"] = self._advise(ctx, name, snap, cli, tag, setups[spec_dir], request, base,
                                                       raw, workdir)
            except Exception as ex:
                problems.append(f"{name}: {ex}")
                say(f"{name}: {ex}", "error")
        # forget characters whose snapshot is gone
        for name in list(results):
            if name not in snaps:
                del results[name]
        if not problems:
            wowsims.drop_old_specs(ctx.data_dir, tag)
        survival = survival_weights(cfg)
        out = {}
        for name, r in results.items():
            final = final_scale(r, survival)
            if final:
                r["pawn"] = pawn_tag(f"Idiot Gear - {name} ({r['spec_name']})", final)
                out[name] = dict(r, scale=final, survival_out=survival)
        atomic.write_json(st.file("results.json"), results)
        with addons.LOCK:
            atomic.write_text(os.path.join(paths.addon_dir(ctx.wow_dir, self.addon), "GearWeights.lua"),
                              lua_weights(out) + lua_picks(results))
        if st.get("survival_hash") != self._survival_hash(ctx) and not simmed:
            say("Updated GearWeights.lua with your survival weights. /reload to use them in Pawn.")
        st.set("survival_hash", self._survival_hash(ctx))
        st.save()
        if simmed:
            say("Wrote GearWeights.lua. /reload or log in to see the weights in Pawn.")
        if problems:
            return RunResult(False, "; ".join(problems)[:300])
        return RunResult(True, f"Simmed {simmed} character(s)." if simmed else "Weights file updated.")

    def _hands(self, ctx, name, snap, cli, tag, request, raw, workdir):
        """One hand or two: how far the weights are off between them. Never raises: the weights stand without it."""
        if snap.get("class") not in P.HANDS_FOR:
            return {}
        try:
            db = P.load_db(ctx.data_dir, tag, bool(self.cfg(ctx).get("downloads_ok")), ctx.say(self.id))
            return P.hand_gap(cli, request, snap, raw, db, workdir)
        except Exception as ex:
            ctx.say(self.id)(f"{name}: couldn't compare one-handed and two-handed weapons: {ex}", "error")
            return {}

    # -- upgrades --------------------------------------------------------
    def _advise(self, ctx, name, snap, cli, tag, setup, request, base, raw, workdir):
        """What to get next for one character. Never raises: the weights stand without it."""
        say, key = ctx.say(self.id), (snap.get("class"), snap.get("tree"))
        if key not in P.PICKS:
            return {}
        try:
            allow = bool(self.cfg(ctx).get("downloads_ok"))
            db = P.load_db(ctx.data_dir, tag, allow, say)
            sets = P.load_sets(cli, ctx.data_dir, tag, key, setup, allow, say)
            advice = {"tag": tag, "spec": P.PICKS[key][1], "progress": P.progress(snap, sets),
                      "simmed": request is not None,
                      "phase": max([db.items[i].get("phase") or 1 for s in sets for i in s["ids"] if i in db.items]
                                   or [1])}
            advice.update(self._changes(ctx, key, tag, sets, db))
            if request is None:
                advice["picks"] = P.unsimmed_picks(snap, sets, db)
            else:
                rows = P.candidates(snap, raw, sets, db)
                if rows:
                    say(f"{name}: simming {len(rows)} possible upgrades...")
                found = P.sim_picks(cli, request, base, rows, snap, db, workdir)
                advice["path"] = P.path(found, snap["level"], db, cli, request, base, workdir)
                advice["lucky"] = P.lucky(found, advice["path"], base)
                advice["picks"] = P.top_picks(found, advice["path"])
                if advice["picks"]:
                    best = advice["picks"][0]
                    say(f"{name}: best upgrade found is {best['name']} (+{best['gain']:g} DPS), {best['from']}.")
            return advice
        except Exception as ex:
            say(f"{name}: couldn't look for upgrades: {ex}", "error")
            return {"error": f"Couldn't look for upgrades: {ex}", "retry_at": time.time() + RETRY_ADVICE}

    def _changes(self, ctx, key, tag, sets, db):
        """How the recommended gear moved since the last engine version, remembered until it moves again."""
        st = self.state(ctx)
        seen = dict(st.get("gear_sets") or {})
        k = f"{key[0]}:{key[1]}"
        old = seen.get(k) or {}
        if old.get("tag") != tag:
            changes = P.set_changes(old.get("sets"), sets, db)
            keep = {"changes": changes, "changed_on": time.strftime("%b %d")} if changes else \
                {"changes": old.get("changes") or [], "changed_on": old.get("changed_on", "")}
            old = dict(keep, tag=tag, sets=sets)
            seen[k] = old
            st.set("gear_sets", seen)
        return {"changes": old.get("changes") or [], "changed_on": old.get("changed_on", "")}

    def ask(self, ctx, name, question):
        """Answer a question about a character's gear by simming what it's about. The LLM, if on, only works out
        what the question means; the answer comes from the sims either way."""
        cfg, cli, tag = self.cfg(ctx), self.cli(ctx), self.engine_tag(ctx)
        snap = read_snapshots(ctx.wow_dir, ctx.settings.get("account")).get(name)
        r = self.results(ctx).get(name) or {}
        spec = SPECS.get(((snap or {}).get("class"), (snap or {}).get("tree")))
        if snap and not spec:
            return "This spec isn't simmed (the sim measures damage only), so gear can't be compared for it."
        if not cli or not snap or not r.get("raw"):
            return "This character hasn't been simmed yet, so there's nothing to compare with."
        allow, quiet, advice = bool(cfg.get("downloads_ok")), lambda *a: None, r.get("advice") or {}
        db = P.load_db(ctx.data_dir, tag, allow, quiet)
        read, trouble = None, []
        if ctx.llm_for("gear"):
            try:
                read = A.read_question(ctx.settings.llm, question)
            except Exception as ex:
                from .chatfilter import llm_error_reason
                trouble = [f"(The LLM didn't answer: {llm_error_reason(ex, ctx.settings.llm.get('model'))})"]
        want = A.understand(question, db, read)
        if not (want["items"] or want["places"] or want["slots"] or want["kinds"] is not None):
            lines = P.path_lines(advice["path"], advice.get("lucky")) if advice.get("path") else \
                ["Nothing better found right now."]
            if not A.is_general(question):
                lines.insert(0, "I didn't spot an item, place or slot in that, so here's the overall picture.")
            hint = "Ask about an item, a dungeon or a slot" + (
                ", or say what you don't want to do." if ctx.llm_for("gear") else
                ". With the local LLM on (Settings), you can also say things like \"I can't raid\".")
            return "\n".join(lines + ["", hint] + trouble)
        workdir = self.state(ctx).file("ask")
        os.makedirs(workdir, exist_ok=True)
        setup = load_setup(spec[0], cli, ctx.data_dir, tag, allow, quiet)
        request = build_request(setup, snap, ACCURACY.get(cfg.get("accuracy", "normal"), 3000))
        base, _ = sim_known_items(cli, request, workdir)
        sets = P.load_sets(cli, ctx.data_dir, tag, (snap["class"], snap["tree"]), setup, allow, quiet)
        ids = A.find_items(want, snap, r["raw"], db, advice.get("phase") or 1, sets)
        rows = P.candidates(snap, r["raw"], sets, db, ids)
        if want["items"] and not rows:
            worn = [db.name(i) for i in ids if i in P.worn_ids(snap)]
            if not worn and db.items[ids[0]].get("type") == 13:
                return (f"{db.name(ids[0])} can't be compared on its own: it doesn't go with the weapons you wear now "
                        "(a two-hander fills both hands).")
            return (f"You already wear {worn[0]}." if worn else
                    f"{db.name(ids[0])} can't go in any of your slots with what you wear now.")
        picks = P.sim_picks(cli, request, base, rows, snap, db, workdir, keep_all=True, kinds=want["kinds"])
        if want["items"] and not picks:
            return "\n".join([f"The sim couldn't use {db.name(ids[0])}, so there's no answer for it."] + trouble)
        lines = []
        for i in want["items"]:
            why = P.why_not(db.items[i], snap, db)
            if why.startswith("it needs"):  # later on it might be worth having
                lines.append(f"This character can't wear {db.name(i)} yet: {why}. If they could:")
            elif why:
                lines.append(f"This character can't wear {db.name(i)}: {why}.")
                picks = [p for p in picks if p["id"] != i]
        if picks or not lines:
            lines.append(A.verdict(want, picks, base))
        if want["kinds"] is not None and not want["slots"] and not want["places"]:
            steps = P.path(picks, snap["level"], db, cli, request, base, workdir)
            if steps:  # "I can't raid, what next": a path that fits
                return "\n".join([f"What fits ({A.scope(want)}):"] + P.path_lines(steps, P.lucky(picks, steps, base))
                                 + trouble)
        shown = picks if want["items"] else [p for p in picks if p["gain"] > base * P.MIN_GAIN]
        if len(shown) > 1:
            lines += ["", "Simmed on your character:"] + [P.pick_line(p) for p in shown[:10]]
        return "\n".join(lines + trouble)

    def status(self, ctx):
        res = self.results(ctx)
        d = []
        for name, r in sorted(res.items()):
            if r.get("scale"):
                top = ", ".join(k for k, _ in sorted(r["scale"].items(), key=lambda kv: -kv[1])[:3])
                d.append(f"{name}: {r['spec_name']}, simmed {r['generated']} (top: {top})")
            elif r.get("note"):
                d.append(f"{name}: {r['note']}")
        return {"line": self.state(ctx).get("last_summary") or "Not run yet.", "details": d}
