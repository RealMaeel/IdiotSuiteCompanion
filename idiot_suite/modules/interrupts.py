"""Missed interrupts for the Play tab: enemy casts that got through and hurt you, and which are worth stopping.

The log shows when an enemy starts a cast and when it lands on you. It doesn't say which casts can be stopped, so
physical ones (bow shots) are left out and a spell somebody was seen stopping is marked as such. It doesn't say
whether you were in range either, so what your interrupt could have stopped is always "up to".
"""
import datetime
import re

from ..vendor.mobstats_core import FRIENDLY, MINE, TYPE_PLAYER, flags

EVENTS = ("SPELL_CAST_START", "SPELL_CAST_SUCCESS", "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "SPELL_AURA_APPLIED",
          "SPELL_AURA_REFRESH", "SPELL_INTERRUPT", "SPELL_MISSED")
# Interrupts -> cooldown in seconds, from the Forever game data in WoWSims (MIT). Silence is a talent and Feral Charge
# needs a form, so those two only count once you've used them. Pet interrupts and stuns are left out.
COOLDOWNS = {"Counterspell": 30, "Kick": 10, "Pummel": 10, "Shield Bash": 12, "Earth Shock": 6, "Silence": 45,
             "Feral Charge": 15}
SHARED = {"Flame Shock": "Earth Shock", "Frost Shock": "Earth Shock", "Shield Bash": "Pummel"}  # one cooldown for both
# a class's early spells -> its interrupt, and what to call it for someone who has never used it
CLASSES = (
    ({"Arcane Missiles", "Arcane Blast", "Fireball", "Frostbolt", "Fire Blast", "Arcane Intellect", "Frost Nova",
      "Blink", "Polymorph"}, "Counterspell", "Mages learn it at level 24."),
    ({"Sinister Strike", "Eviscerate", "Backstab", "Slice and Dice", "Stealth", "Gouge"}, "Kick",
     "Rogues learn it at level 12."),
    ({"Heroic Strike", "Battle Shout", "Rend", "Charge", "Overpower", "Sunder Armor"}, "Pummel",
     "Warriors learn it at level 38. With a shield, Shield Bash does the same from level 12."),
    ({"Lightning Bolt", "Rockbiter Weapon", "Lightning Shield", "Flame Shock", "Stormstrike", "Healing Wave",
      "Chain Lightning", "Windfury Weapon", "Flametongue Weapon"}, "Earth Shock",
     "Shamans learn it at level 4."),
)
CASTERS = ("Counterspell", "Earth Shock", "Silence")  # these players are often mid-cast themselves
PHYSICAL = 1
LANDS = 12.0   # seconds from the start of a cast to its hit, flight included
SAME = 0.2     # a hit and its debuff this close together are one cast
LINGERS = 30.0  # damage over time this long after it landed belongs to the cast
SHOWN = 3
WORTH = 0.05     # a cast that takes less than this share of your health isn't worth an interrupt
ENOUGH = 5       # this many casts your interrupt could have stopped make a tip


def my_interrupt(cast):
    """(spell, note) for a player who cast these spells {spell: times}; note is "" once they've used it.
    (None, "") if the class has none or isn't clear."""
    used = [s for s in COOLDOWNS if cast.get(s)]
    if used:
        return max(used, key=lambda s: cast[s]), ""
    for spells, s, note in CLASSES:
        if len(spells & set(cast)) >= 2:
            return s, note
    return None, ""


def moment(stamp):
    """'12/19/2026 20:01:02.123-6' -> seconds that keep counting past midnight."""
    m = re.match(r"(\d+)/(\d+)(?:/(\d+))?\s+(\d+):(\d+):(\d+(?:\.\d+)?)", stamp)
    if not m:
        return 0.0
    try:
        day = datetime.date(int(m[3]) if m[3] else datetime.date.today().year, int(m[1]), int(m[2]))
    except ValueError:
        return 0.0
    return day.toordinal() * 86400 + int(m[4]) * 3600 + int(m[5]) * 60 + float(m[6])


def _hit(f):
    """(damage, most health or 0) of a spell damage line, with or without the game's advanced logging."""
    end = f[:-1] if f[-1] in ("ST", "AOE") else f
    try:
        if len(end) >= 38 and f[12] == f[5]:
            return max(0, int(end[-10])), int(f[15])
        return max(0, int(f[12])), 0
    except (ValueError, IndexError):
        return 0, 0


class Watch:
    """Counts enemy casts. day(guid, name, stamp) gives the counts to add to; chars is only read, for your class."""

    def __init__(self, chars, day):
        self.chars, self.day = chars, day
        self.me = None      # (your GUID, name): the log is written for one player at a time
        self.casting = {}   # (mob GUID, spell id) -> when the cast going on now started
        self.flying = {}    # (mob GUID, spell id) -> starts of finished casts that haven't landed yet
        self.landed = {}    # (mob GUID, spell id) -> (when it last landed on you, what undoes its "free" count)
        self.ready = {}     # (your GUID, cooldown) -> when your interrupt is ready again
        self.mine = {}      # your GUID -> interrupt

    def _interrupt(self, guid):
        if guid not in self.mine:
            cast = {}
            for d in self.chars.get(guid, {}).get("days", {}).values():
                for s, n in d.get("cast", {}).items():
                    cast[s] = cast.get(s, 0) + n
            spell = my_interrupt(cast)[0]
            if not spell:
                return None
            self.mine[guid] = spell
        return self.mine[guid]

    def line(self, ev, f, stamp):
        if ev not in EVENTS or len(f) < 12:
            return
        ts = moment(stamp)
        to_me = bool(flags(f[7]) & MINE and flags(f[7]) & TYPE_PLAYER)
        if flags(f[3]) & MINE and f[1].startswith("Player-"):
            self.me = (f[1], f[2])
            if ev == "SPELL_CAST_SUCCESS":
                shared = SHARED.get(f[10], f[10])
                if shared in COOLDOWNS:
                    self.ready[f[1], shared] = ts + COOLDOWNS.get(f[10], COOLDOWNS[shared])
                if f[10] in COOLDOWNS:
                    self.mine[f[1]] = f[10]
        elif to_me:
            self.me = (f[5], f[6])
        if ev == "SPELL_INTERRUPT":
            if self.me and len(f) > 13 and f[5].startswith(("Creature-", "Vehicle-")) and not flags(f[7]) & FRIENDLY:
                self.casting.pop((f[5], f[12]), None)
                c = self.day(*self.me, stamp)
                self._add(c, "stopped", f"{f[6]}|{f[13]}")
                if f[1] == self.me[0]:
                    self._add(c, "my_stops", f[13])
            return
        if not f[1].startswith(("Creature-", "Vehicle-")) or flags(f[3]) & (FRIENDLY | MINE):
            return
        key = (f[1], f[9])
        if ev == "SPELL_CAST_START":
            if flags(f[11]) != PHYSICAL:
                self.casting[key] = ts
            return
        if ev == "SPELL_CAST_SUCCESS":
            started = self.casting.pop(key, None)
            if started is not None and (to_me or f[6] in ("", "nil")):  # not aimed at somebody else
                self.flying.setdefault(key, []).append(started)
            return
        if not to_me or ev.startswith("SPELL_AURA") and (len(f) < 13 or f[12] != "DEBUFF"):
            return
        if ev == "SPELL_MISSED":
            self._land(key, ts)
            return
        at, undo = self.landed.get(key, (None, None))
        same = at is not None and 0 <= ts - at <= SAME
        started = None if same or ev == "SPELL_PERIODIC_DAMAGE" else self._land(key, ts)
        if started is None and (at is None or not 0 <= ts - at <= LINGERS):
            return
        d = self.day(f[5], f[6], stamp).setdefault("enemy", {}).setdefault(
            f"{f[2]}|{f[10]}", {"hits": 0, "dmg": 0, "share": 0, "sized": 0, "free": 0, "debuff": 0})
        dmg, most = _hit(f) if ev.endswith("_DAMAGE") else (0, 0)
        d["dmg"] += dmg
        if most > 0:
            d["share"] += round(1000 * dmg / most)  # thousandths of your health
            if dmg and ev == "SPELL_DAMAGE":
                d["sized"] += 1  # hits that went into the share
        if ev.startswith("SPELL_AURA") and (same or started is not None):
            d["debuff"] += 1
        tiny = 0 < dmg < most * WORTH
        if started is not None:
            d["hits"] += 1
            self.landed[key] = (ts, None if tiny else self._free(f[5], d, started))
        elif same and tiny and undo and ev == "SPELL_DAMAGE":  # its debuff was logged first
            d["free"] -= 1
            self.ready[undo[0]] = undo[1]
            self.landed[key] = (at, None)

    def _land(self, key, ts):
        """The start of the cast that just reached you, or None if no cast was seen."""
        starts = [t for t in self.flying.pop(key, ()) if 0 <= ts - t <= LANDS]
        if starts:
            self.flying[key] = starts[1:]
            return starts[0]
        started = self.casting.get(key)
        if started is None or not 0 <= ts - started <= LANDS:
            return None
        return self.casting.pop(key)

    def _free(self, guid, d, started):
        """Count the cast if your interrupt was ready for it; one use can't stop two casts. Returns how to undo it."""
        spell = self._interrupt(guid)
        if not spell:
            return None
        k = (guid, SHARED.get(spell, spell))
        before = self.ready.get(k, 0)
        if started < before:
            return None
        d["free"] += 1
        self.ready[k] = started + COOLDOWNS[spell]
        return k, before

    @staticmethod
    def _add(c, kind, spell):
        d = c.setdefault(kind, {})
        d[spell] = d.get(spell, 0) + 1


def sound(enemy):
    """True if this looks like enemy cast counts (they can come from a shared file)."""
    want = {"hits", "dmg", "share", "sized", "free", "debuff"}
    return all("|" in k and set(v) == want for k, v in enemy.items())


# ---------------------------------------------------------------- in words
def _times(n):
    return "once" if n == 1 else f"{n} times"


def tip(t, has_stop_macro=False):
    """(title, seen, advice, macro, weight) from play.totals(), or None."""
    spell, note = my_interrupt(t["cast"])
    if not spell:
        return None
    rows, small = [], []
    for key, d in t["enemy"].items():
        mob, what = key.split("|", 1)
        if d["hits"] < 1:
            continue
        share = d["share"] / d["sized"] / 1000 if d["sized"] else 0
        row = {"mob": mob, "what": what, "hits": d["hits"], "dmg": d["dmg"], "each": d["dmg"] / d["hits"],
               "share": share, "free": d["free"], "seen": bool(t["stopped"].get(key))}
        if not 0 < share < WORTH:
            rows.append(row)
        elif not d["debuff"] and d["hits"] >= 3:  # with a debuff, damage isn't the whole story
            small.append(row)
    free, stops = sum(r["free"] for r in rows), sum(t["my_stops"].values())
    if free < ENOUGH or stops * 2 >= free:  # nothing much, or you already stop plenty
        return None
    rows.sort(key=lambda r: (-r["dmg"], -r["hits"], r["mob"], r["what"]))
    uses = t["cast"].get(spell, 0)
    if uses:
        out = [f"{spell} looked ready for up to {free} enemy casts that hit you. You used it {_times(uses)}."]
    else:  # maybe not learned yet
        out = [f"{spell} could have stopped up to {free} enemy casts that hit you. You haven't used it in these logs."]
    for r in rows[:SHOWN]:
        line = f"  {r['what']} from {r['mob']}: hit you {_times(r['hits'])}"
        if r["dmg"]:
            line += f" for {r['dmg']:,} damage"
            if r["share"]:
                line += f", about {r['share']:.0%} of your health{' each' if r['hits'] > 1 else ''}"
        out.append(line + (" (seen stopped)" if r["seen"] else ""))
    out.append("The log can't tell if you were in range" + ("." if all(r["seen"] for r in rows[:SHOWN]) else
               ", or if the ones not marked \"seen stopped\" can be stopped."))
    first = next(r for r in rows if r["free"])
    advice = [f"{'Save' if first['seen'] else 'If it can be stopped, save'} {spell} for {first['what']} from {first['mob']}."]
    if small:
        r = max(small, key=lambda r: r["hits"])
        advice.append(f"You can let {r['what']} from {r['mob']} through, it only does about {r['each']:,.0f} damage.")
    if note:
        advice.append(note)
    macro = ""
    if spell in CASTERS and not has_stop_macro:
        macro = f"#showtooltip {spell}\n/stopcasting\n/cast {spell}"
        advice.append(f"This macro ends your own cast first, so {spell} goes off right away.")
    return "Enemy casts worth stopping", "\n".join(out), " ".join(advice), macro, free * 3
