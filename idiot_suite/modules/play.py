"""Play tips module: counts what went wrong with your own casts and suggests macros.

Reads the same combat logs as Mob Stats, each with its own saved position. The app does all the counting,
and every macro comes from a fixed template below. No LLM involved: a comment on a tip is only searched for a
spell name, and the player confirms what it should change.

The log shows finished casts, failed casts and the game's reason. It doesn't show key presses, macros used
or the current target, so no tip claims to know those.
"""
import csv
import datetime
import difflib
import glob
import os
import re
import time

from ..core import atomic, logs, paths
from ..core.module import Module, RunResult
from ..core.sharing import add_counts
from ..vendor.mobstats_core import FRIENDLY, MINE, TYPE_PLAYER, flags, seconds
from . import consumables, deaths, gear, interrupts, sessions, spells
from .mobstats import LOG_GLOB

DAYS_USED = 10    # tips look at the last days you played, so fixed habits drop off
DAYS_KEPT = 30
EVENTS = ("SPELL_CAST_SUCCESS", "SPELL_CAST_START", "SPELL_CAST_FAILED", "SPELL_DAMAGE", "SPELL_INTERRUPT",
          "UNIT_DIED", "PARTY_KILL", "SPELL_AURA_APPLIED", "SPELL_AURA_REFRESH", "SPELL_AURA_REMOVED",
          "SPELL_MISSED", "SPELL_PERIODIC_MISSED", *deaths.EVENTS,
          *deaths.CONTROL_EVENTS)
VERSION = 7       # raise it when counting changes: the logs still there are read again
HOSTILE = 0x40
CLOSE = 0.5       # seconds: a mob's death or an enemy's interrupt this near a stopped cast explains it

SWITCH = 2.0      # seconds: your next cast this soon after a stopped one is what you stopped it for. Arcane
                  # Missiles is only logged from its first missile, about half a second in
MISSILE_GAP = 0.7  # each missile is logged as a cast; closer together than this is one cast

MAGE_SPELLS = {"Arcane Missiles", "Arcane Blast", "Fireball", "Frostbolt", "Fire Blast", "Arcane Intellect",
               "Conjure Water", "Conjure Food", "Frost Nova", "Blink", "Polymorph"}
# logged like casts, but they go off by themselves -> the spell they free
PROCS = {"Missile Barrage": "Arcane Missiles"}
PROC_LASTS = 15.0  # seconds
STILL_FIGHTING = 1.5  # seconds after a proc: casting at an enemy or being hit later than this means the fight went on
GROUND = ("Blizzard", "Flamestrike")
FOCUS = ("Polymorph", "Counterspell")
CHANNELS = ("Arcane Missiles", "Blizzard", "Evocation")
SPAM_CASTS, SPAM_SHARE = 20, 0.15  # this many casts and this share of all your casts: a spell you spam
NO_TARGET = ("No target", "You have no target", "Invalid target", "Your target is dead")

# counts per spell, and those that go one level deeper
FLAT = ("cast", "started", "on_friend", "on_enemy", "kicked", "died", "proc", "procs", "stopped",
        "my_stops")
NESTED = ("failed", "switched", "enemy", "dots", "ranks")
PROC_ENDS = ("used", "ran_out", "after", "replaced")  # keys of "procs"


# ---------------------------------------------------------------- counting
class Counter:
    """Adds combat log lines to chars: {guid: {"name", "days": {"2026-12-27": counts}}}."""

    def __init__(self, chars, live=None):
        self.chars = chars
        self.live = live if live is not None else {}  # kept until the next run, in case it starts mid-fight
        self.recaps = deaths.Recaps(chars, self.live.setdefault("deaths", {}))
        self.dry = consumables.DrySpells(chars, self.live.setdefault("no_mana", {}), deaths.when)
        self.gained = self.live.setdefault("gained", {})  # your GUID -> {proc: when it came up}
        self.lost = {}       # your GUID -> (time, day's proc counts) of the last proc counted as used
        self.fight = self.live.setdefault("fight", {})    # your GUID -> when you last hit an enemy or got hit
        self.killed = 0      # when a mob you were fighting last died
        self.fought = {}     # mob GUID -> when you last damaged it
        self.deaths = []     # recent deaths of mobs you were fighting
        self.kicks = []      # recent enemy interrupts on you: (time, your GUID)
        self.procs = set()   # (your GUID, proc) up right now
        self.stops = {}      # your GUID -> (time, day counts, spell, procs up) of the last stopped cast
        self.missile = {}    # (your GUID, spell) -> time of the last missile
        self.watch = interrupts.Watch(chars, self._day)
        self.spells = spells.Watch(self.live, self._day)
        self.sessions = sessions.Watch(chars, self.live.setdefault("sessions", {}))
        self.open = []       # stopped casts still without a cause: (time, GUID, day counts, spell)

    def line(self, raw):
        if "  " not in raw:
            return
        stamp, payload = raw.split("  ", 1)
        ev = payload.split(",", 1)[0]
        if ev not in EVENTS:
            return
        try:
            f = next(csv.reader([payload.strip()]))
        except (csv.Error, StopIteration):
            return
        if len(f) < 9:
            return
        ts, at = seconds(stamp), deaths.moment(stamp)
        self.watch.line(ev, f, at, stamp)
        self.spells.line(ev, f, at, stamp)
        self.recaps.control(ev, f, at)
        if ev in deaths.EVENTS:
            self.recaps.line(ev, f, at)
            if ev == "UNIT_DIED":
                self.gained.pop(f[5], None)  # what you still had up when you died was neither used nor wasted,
                then, counts = self.lost.pop(f[5], (0, None))  # and it goes just before the death is logged
                if counts and 0 <= at - then <= 0.1:
                    counts["used"] -= 1
            elif flags(f[7]) & MINE and f[5].startswith("Player-") and f[1] != f[5]:
                self.fight[f[5]] = at
        self.sessions.line(ev, f, at)  # after the recaps: they tell a death from Feign Death
        if ev in ("UNIT_DIED", "PARTY_KILL"):
            if abs(ts - self.fought.get(f[5], -99)) < 10:
                self.killed = at
                self.deaths = [t for t in self.deaths if abs(ts - t) < 5] + [ts]
                self._explain("died", ts)
            return
        if ev == "SPELL_INTERRUPT" and flags(f[7]) & MINE and not flags(f[3]) & MINE:
            self.kicks = [k for k in self.kicks if abs(ts - k[0]) < 5] + [(ts, f[5])]
            self._explain("kicked", ts, f[5])
            return
        if not flags(f[3]) & MINE or not f[1].startswith("Player-") or len(f) < 12:
            return
        if ev == "SPELL_DAMAGE":
            self.fought[f[5]] = ts
            if flags(f[7]) & HOSTILE:
                self.fight[f[1]] = at  # Blizzard and the like are cast at no one, but they hit
            return
        if ev in deaths.EVENTS or ev.endswith("_MISSED"):
            return  # not a cast
        spell = f[10]
        if ev == "SPELL_INTERRUPT" or not spell or spell == "nil":
            return
        if ev.startswith("SPELL_AURA"):
            if spell in PROCS and f[5] == f[1]:
                self._proc(f, ev, spell, at, stamp)
                (self.procs.discard if ev == "SPELL_AURA_REMOVED" else self.procs.add)((f[1], spell))
            return
        c = self._day(f[1], f[2], stamp)
        if ev == "SPELL_CAST_START":
            self._add(c, "started", spell)
            self._switched(f[1], spell, ts)
        elif ev == "SPELL_CAST_SUCCESS":
            if spell in PROCS:
                return
            sid = consumables.spell_id(f)
            self.recaps.cast(f[1], spell, at, sid)
            self.dry.cast(f[1], sid, at)
            if flags(f[7]) & HOSTILE:
                self.fight[f[1]] = at
            self._switched(f[1], spell, ts)
            if spell in PROCS.values():
                last, self.missile[f[1], spell] = self.missile.get((f[1], spell)), ts
                if last is not None and 0 <= ts - last < MISSILE_GAP:
                    return
            self._add(c, "cast", spell)
            to = flags(f[7])
            if to & TYPE_PLAYER and to & FRIENDLY and f[5] != f[1]:
                self._add(c, "on_friend", spell)
            elif to & HOSTILE:
                self._add(c, "on_enemy", spell)
        elif len(f) > 12:
            self.recaps.failed(f[1], spell, f[12], at, consumables.spell_id(f))
            hit = self.fight.get(f[1], -1e9)  # nothing since the last kill: that fight is over
            if f[12] == consumables.NO_MANA and 0 <= at - hit <= consumables.FIGHTING and hit > self.killed:
                self.dry.refused(f[1], f[2], at, self.recaps.items(f[1]).free(at))
            why = c.setdefault("failed", {}).setdefault(spell, {})
            why[f[12]] = why.get(f[12], 0) + 1
            if f[12] == "Interrupted":
                if any(g == f[1] and abs(ts - t) <= CLOSE for t, g in self.kicks):
                    self._add(c, "kicked", spell)
                elif any(abs(ts - t) <= CLOSE for t in self.deaths):
                    self._add(c, "died", spell)
                else:
                    self.open = [o for o in self.open if abs(ts - o[0]) <= CLOSE] + [(ts, f[1], c, spell)]
                    self.stops[f[1]] = (ts, c, spell, {PROCS[p] for g, p in self.procs if g == f[1]})

    def _proc(self, f, ev, proc, at, stamp):
        """Count how a proc ended. It lasts PROC_LASTS seconds, so one that goes sooner was used."""
        mine = self.gained.setdefault(f[1], {})
        since = mine.get(proc)
        if ev != "SPELL_AURA_REMOVED":
            mine[proc] = at
            if since is None or ev == "SPELL_AURA_APPLIED":
                return
            end = "replaced"
        elif since is None:
            return
        else:
            del mine[proc]
            if at < since:
                return
            if at - since < PROC_LASTS - 0.2:
                end = "used"
            else:
                end = "ran_out" if self.fight.get(f[1], 0) - since > STILL_FIGHTING else "after"
        day = self._day(f[1], f[2], stamp)
        self._add(day, "procs", end)
        if end == "used":
            self.lost[f[1]] = at, day["procs"]

    def _explain(self, cause, ts, guid=None):
        rest = []
        for o in self.open:
            if 0 <= ts - o[0] <= CLOSE and guid in (None, o[1]):
                self._add(o[2], cause, o[3])
                self.stops.pop(o[1], None)
            else:
                rest.append(o)
        self.open = rest

    def _switched(self, guid, spell, ts):
        """Your first cast after a stopped one: note what you switched to, and if a proc had made it free."""
        at, c, stopped, free = self.stops.pop(guid, (None,) * 4)
        if at is None or spell == stopped or not 0 <= ts - at <= SWITCH:
            return
        to = c.setdefault("switched", {}).setdefault(stopped, {})
        to[spell] = to.get(spell, 0) + 1
        if spell in free:
            self._add(c, "proc", stopped)

    @staticmethod
    def _add(c, kind, spell):
        d = c.setdefault(kind, {})
        d[spell] = d.get(spell, 0) + 1

    def _day(self, guid, name, stamp):
        m = re.match(r"(\d+)/(\d+)(?:/(\d+))?", stamp)
        if m:
            year = int(m[3]) if m[3] else datetime.date.today().year
            day = f"{year:04d}-{int(m[1]):02d}-{int(m[2]):02d}"
        else:
            day = time.strftime("%Y-%m-%d")
        ch = self.chars.setdefault(guid, {"name": name, "days": {}})
        if name and name != "nil":
            ch["name"] = name
        return ch["days"].setdefault(day, {})


def totals(ch):
    """One character's counts added up over the last DAYS_USED days played."""
    out = {k: {} for k in FLAT + NESTED}
    days = sorted(ch.get("days", {}))[-DAYS_USED:]
    for day in days:
        for kind, spells in ch["days"][day].items():
            for spell, v in spells.items():
                if kind in NESTED:
                    why = out[kind].setdefault(spell, {})
                    for reason, n in v.items():
                        why[reason] = why.get(reason, 0) + n
                else:
                    out[kind][spell] = out[kind].get(spell, 0) + v
    out["days"] = days
    return out


def show_name(name):
    """"First-Last-Realm-US" from the log -> "First Last"."""
    parts = (name or "").split("-")
    return " ".join(parts[:2]) if len(parts) > 3 else parts[0]


def upgrade(data):
    """Counts from 0.10.0 lack what consumables need. Keep them: the logs behind them may be gone."""
    old = data.get("version")
    if old == 5:
        for ch in data.get("chars", {}).values():
            for d in ch.get("deaths", {}).values():
                d.update(free=[], bags=None)
        for me in data.get("live", {}).get("deaths", {}).values():
            me["fails"] = []
    if old in (5, 6):  # 0.10.0 and before lack what the spell tips and broken crowd control need: run() catches up
        for ch in data.get("chars", {}).values():
            for d in ch.get("deaths", {}).values():
                d["broken"] = []
        data.update(version=VERSION, catch_up=True)
    return data


def catch_up(data, files):
    """Count what is new in this version from the part of the logs that was already read. Nothing else is counted twice."""
    chars, live = {}, {}
    counter = Counter(chars, live)
    for p in files:
        end = data.get("offsets", {}).get(os.path.basename(p), 0)
        if 0 < end <= os.path.getsize(p):
            for raw in logs.read_before(p, end):
                counter.line(raw)
    for guid, new in chars.items():
        ch = data.get("chars", {}).get(guid)
        for day, counts in new["days"].items() if ch else ():
            if day in ch["days"]:
                ch["days"][day].update({k: counts[k] for k in ("dots", "ranks") if k in counts})
        for at, d in new.get("deaths", {}).items() if ch else ():
            if at in ch.get("deaths", {}):
                ch["deaths"][at]["broken"] = d["broken"]
    for k in ("dots", "points"):
        data.setdefault("live", {})[k] = live.get(k, {})
    data["live"].setdefault("deaths", {})["control"] = live["deaths"].get("control", {})


def catch_up_sessions(data, files):
    """Find the play sessions in the part of the logs that was read before the app counted them."""
    chars, live = {}, {}
    counter = Counter(chars, live)
    for p in files:
        end = data.get("offsets", {}).get(os.path.basename(p), 0)
        if 0 < end <= os.path.getsize(p):
            for raw in logs.read_before(p, end):
                counter.line(raw)
    for guid, new in chars.items():
        if guid in data.get("chars", {}) and "sessions" in new:
            data["chars"][guid]["sessions"] = new["sessions"]
    known, old = data.get("chars", {}), live["sessions"]
    if old.get("me") not in known:
        old.pop("me", None)
    if old.get("fight", {}).get("me") not in known:
        old.pop("fight", None)
    old["now"] = {g: now for g, now in old.get("now", {}).items() if g in known}
    data.setdefault("live", {})["sessions"] = old


def dry_spells(ch):
    """One character's dry spells on the days that count."""
    first = min(sorted(ch.get("days", {}))[-DAYS_USED:], default="")
    return [d for at, d in ch.get("no_mana", {}).items() if at[:10] >= first]


def recaps(ch):
    """One character's deaths on the days that count, newest first: [{"at", ...}]."""
    first = min(sorted(ch.get("days", {}))[-DAYS_USED:], default="")
    found = ch.get("deaths", {})
    return [dict(found[at], at=at) for at in sorted(found, reverse=True) if at[:10] >= first]


# ---------------------------------------------------------------- your macros
def macro_bodies(wow_dir, account, name):
    """Text of the account's macros and this character's own ones, from the game's macro files."""
    base = os.path.join(wow_dir or "", "WTF", "Account", account or "*")
    who = (name or "").lower() + "-"  # the log says "First-Last-Realm-US", the folder "First-Last"
    files = glob.glob(os.path.join(base, "macros-cache.txt"))
    files += [p for p in glob.glob(os.path.join(base, "*", "*", "macros-cache.txt"))
              if who.startswith(os.path.basename(os.path.dirname(p)).lower() + "-")]
    out = []
    for p in files:
        try:
            with open(p, encoding="utf-8", errors="replace") as fh:
                text = fh.read()
        except OSError:
            continue
        out += re.findall(r'^(?:MACRO|VER)[^\n]*"[^\n]*\n(.*?)^END', text, re.M | re.S)
    return out


def has_macro(bodies, spell, *words):
    """True if one of your macro lines already casts this spell with one of these conditions."""
    for body in bodies:
        for line in body.lower().splitlines():
            if (line.startswith(("/cast", "/use")) and spell.lower() in re.sub(r"\[.*?\]", "", line)
                    and any(w in line for w in words)):
                return True
    return False


# ---------------------------------------------------------------- tips
def times(n):
    return "once" if n == 1 else "twice" if n == 2 else f"{n} times"


def _tip(tid, title, seen, advice, macro="", weight=0):
    return {"id": tid, "title": title, "seen": seen, "try": advice, "macro": macro, "weight": weight}


def is_mage(t):
    return len(MAGE_SPELLS & set(t["cast"])) >= 2


def is_spammed(t, s):
    """True for a spell you cast over and over. It gets no macro: the game's press and hold option doesn't repeat macros."""
    n = t["cast"].get(s, 0)
    return n >= SPAM_CASTS and n / sum(t["cast"].values()) >= SPAM_SHARE


def stop_counts(t, s, skip=""):
    """(stops that count, what was left out in words) for spell s. Stops to use a proc never count;
    skip: a spell the player says they stop s for."""
    n = t["failed"].get(s, {}).get("Interrupted", 0)
    to = t["switched"].get(s, {})
    free = t["proc"].get(s, 0)
    chosen = to.get(skip, 0)
    if skip in PROCS.values():
        free = 0  # part of chosen
    parts = [f"{free} to use a free Arcane Missiles"] if free else []
    if chosen:
        parts.append(f"{chosen} to cast {skip}")
    return n - free - chosen, " and ".join(parts)


def enough_stops(t, s, n):
    starts = t["started"].get(s, 0)
    return n >= 5 and starts > 0 and n / starts >= 0.15


def tips(t, bodies=(), notes=None, dry=(), level=0, gone=()):
    """Tips for one character, most useful first. t: totals(). bodies: macro_bodies(). notes: the player's
    comments, {tip id: {"text", "action", "spell"}}."""
    notes = notes or {}
    out = []
    failed = lambda s, *why: sum(t["failed"].get(s, {}).get(w, 0) for w in why)
    every = lambda *why: sum(failed(s, *why) for s in t["failed"])

    # stopped casts
    for s in t["failed"]:
        starts = t["started"].get(s, 0)
        n, left_out = stop_counts(t, s, notes.get(f"stopped:{s}", {}).get("spell", ""))
        if s in PROCS or not enough_stops(t, s, n) or not t["on_enemy"].get(s):
            continue
        died, kicked = t["died"].get(s, 0), t["kicked"].get(s, 0)
        rest = n - died - kicked
        known = [x for x in (died and f"{died} as something you were fighting died",
                             kicked and f"{kicked} to an enemy interrupt") if x]
        seen = f"{s} was stopped {times(n)} out of {starts} started casts" + (f", not counting {left_out}." if left_out else ".")
        if known:
            seen += " " + " and ".join(known).capitalize() + "."
        if rest * 2 >= n:
            advice = ("The log doesn't say why the rest stopped. Moving or cancelling are the usual reasons, so "
                      "try finishing the cast before you step." if known else
                      "The log doesn't say why. Moving or cancelling are the usual reasons, so try finishing the "
                      "cast before you step.")
        elif died >= kicked:
            advice = "Try an instant spell when the target is nearly dead."
        else:
            advice = "Try a short pause or a spell from another school when that enemy is ready to interrupt."
        out.append(_tip(f"stopped:{s}", f"{s} often doesn't finish", seen, advice, weight=n * 2))

    # no usable target: pick one in the same press
    for s in t["failed"]:
        n = failed(s, *NO_TARGET)
        if n >= 3 and t["on_enemy"].get(s) and not has_macro(bodies, s, "@mouseover", "@focus") \
                and not any("/targetenemy" in b.lower() and s.lower() in b.lower() for b in bodies):
            spam = is_spammed(t, s)
            out.append(_tip(f"target:{s}", f"{s} without a living target",
                            f"{s} failed {times(n)} because the target was missing, dead or not an enemy.",
                            "Pick your next enemy before you cast again." if spam else
                            "This macro picks the nearest enemy first, but only when you have no living enemy "
                            "targeted. Careful near mobs you don't want to pull.",
                            "" if spam else f"#showtooltip {s}\n/targetenemy [noexists][noharm][dead]\n/cast {s}", n * 2))

    # helpful spells on other players
    for s, n in t["on_friend"].items():
        if n >= 5 and not is_spammed(t, s) and not has_macro(bodies, s, "@mouseover"):
            out.append(_tip(f"mouseover:{s}", f"Cast {s} without changing target",
                            f"You cast {s} on other players {times(n)}.",
                            "This macro casts on the player under your mouse, party frames included. With nobody "
                            "there it works as usual.",
                            f"#showtooltip {s}\n/cast [@mouseover,help,nodead][] {s}", n))

    moving = every("Can't do that while moving")
    if moving >= 5:
        out.append(_tip("moving", "Casting while moving",
                        f"{moving} casts failed because you were moving.",
                        "Stop a moment earlier, or use an instant spell while you run.", weight=moving))
    far = every("Out of range")
    if far >= 5:
        out.append(_tip("range", "Out of range", f"{far} casts failed because the target was too far away.",
                        "Idiot Combat shows when you're close enough.", weight=far))

    out += proc_tips(t)
    ticking = spells.dot_tip(t["dots"], max(level, spells.least_level(t["ranks"])))
    if ticking:
        out.append(_tip("dots", *ticking[:3], weight=ticking[3]))
    hid = [*gone, *(i for i, x in notes.items() if x.get("action") == "hide")]
    out += [_tip(*x[:4], weight=x[4]) for x in spells.rank_tips(t["ranks"], level, hid)]
    left = consumables.tip(dry)
    if left:
        out.append(_tip("consumables", *left[:3], weight=left[3]))
    stop = interrupts.my_interrupt(t["cast"])[0]
    missed = interrupts.tip(t, any("/stopcasting" in b.lower() and stop.lower() in b.lower() for b in bodies if stop))
    if missed:
        out.append(_tip("interrupt", *missed))

    if is_mage(t):
        out += [x for x in mage_tips(t, bodies, failed, every) if x["id"] != "mana" or not left]
    out.sort(key=lambda x: (-x["weight"], x["id"]))
    return [dict(x, note=notes.get(x["id"])) for x in out if notes.get(x["id"], {}).get("action") != "hide"]


# ---------------------------------------------------------------- comments on tips
def named_spell(text, spells):
    """The spell a comment names ('' if none), allowing plurals, small typos and capital initials (AM).
    spells: likeliest first."""
    for word in re.findall(r"\b[A-Z]{2,}\b", text):
        for s in spells:
            if word == "".join(w[0] for w in s.split()).upper():
                return s
    words = re.findall(r"[a-z']+", text.lower())
    best, score = "", 0.86
    for s in sorted(spells, key=lambda x: (-len(x), x)):  # the longest name wins a tie
        n = len(s.split())
        for i in range(len(words) - n + 1):
            said = " ".join(words[i:i + n])
            r = 1.0 if said in (s.lower(), s.lower() + "s") else difflib.SequenceMatcher(None, said, s.lower()).ratio()
            if r > score:
                best, score = s, r
    return best


def switch_spells(t, tip_id):
    """Spells a comment on this tip can be about, the ones you switched to most first; [] if none apply."""
    kind, _, s = tip_id.partition(":")
    if kind != "stopped":
        return []
    to = t["switched"].get(s, {})
    seen = set(to) | set(t["cast"]) | set(t["failed"])
    return sorted(seen - {s} - set(PROCS), key=lambda x: (-to.get(x, 0), x))


def preview(t, tip_id, action, spell):
    """What saving a comment will do, in plain words."""
    if action == "hide":
        return "This tip won't show again. You can change that under Your comments."
    if action != "skip":
        return "Your comment is kept with the tip. The count stays the same."
    s = tip_id.partition(":")[2]
    before, after = stop_counts(t, s)[0], stop_counts(t, s, spell)[0]
    if after == before:
        return f"Your log has no other stops to cast {spell} yet. Future ones won't count."
    text = f"The count goes from {before} to {after}"
    return text + (", too few for a tip, so it goes away." if not enough_stops(t, s, after) else ".")


def proc_line(t):
    """How your free Arcane Missiles ended, in one line; "" without any."""
    p = t["procs"]
    got = sum(p.values())
    if not got:
        return ""
    lost = [f"{n} {why}" for n, why in ((p.get("ran_out", 0), "ran out during a fight"),
                                        (p.get("replaced", 0), "replaced by a new one"),
                                        (p.get("after", 0), "ran out after the fight")) if n]
    return f"Free Arcane Missiles: you used {p.get('used', 0)} of {got}" + (f" ({', '.join(lost)})." if lost else ".")


def proc_tips(t):
    """Shown only when enough of them go to waste in a fight; proc_line() has the numbers either way."""
    p = t["procs"]
    out, new = p.get("ran_out", 0), p.get("replaced", 0)
    got = sum(p.values()) - p.get("after", 0)
    if out + new < 5 or (out + new) / got < 0.1:
        return []
    advice = ("The next Missile Barrage replaces one you still have, so use it before you cast more Arcane Blasts."
              if new > out else "Missile Barrage lasts 15 seconds. Try firing Arcane Missiles soon after it lights up.")
    return [_tip("procs", "Free Arcane Missiles go unused",
                 f"{out + new} of the {got} you got during fights went to waste.", advice, weight=(out + new) * 2)]


def mage_tips(t, bodies, failed, every):
    out = []
    for s in GROUND:
        n = t["cast"].get(s, 0)
        if n >= 5 and not has_macro(bodies, s, "@cursor"):
            out.append(_tip(f"cursor:{s}", f"Drop {s} right at your mouse", f"You cast {s} {times(n)}.",
                            "This macro skips the targeting circle, so there's no second click.",
                            f"#showtooltip {s}\n/cast [@cursor] {s}", n))
    for s in FOCUS:
        n = t["cast"].get(s, 0)
        if n >= 3 and not has_macro(bodies, s, "@focus", "@mouseover"):
            out.append(_tip(f"focus:{s}", f"{s} a second enemy without switching", f"You cast {s} {times(n)}.",
                            "Target the enemy you want to control and type /focus. The macro then hits that one "
                            "and leaves your target alone. Without a focus it works as usual.",
                            f"#showtooltip {s}\n/cast [@focus,harm,nodead][] {s}", n))
    s = "Arcane Missiles"
    n = failed(s, "Not yet recovered")
    if n >= 5 and not any("channeling" in b.lower() and s.lower() in b.lower() for b in bodies):
        spam = is_spammed(t, s)
        out.append(_tip(f"channel:{s}", f"Keep {s} from restarting", f"{s} failed {times(n)} because it wasn't ready yet.",
                        "Casting it again while it's still firing can restart it and waste the missiles that are "
                        "left. " + ("Let them finish before you cast it again." if spam else
                                    "This macro does nothing until the missiles are done."),
                        "" if spam else f"#showtooltip {s}\n/cast [nochanneling:{s}] {s}", n))
    n = every("Not enough mana")
    if n >= 5:
        evo = t["cast"].get("Evocation", 0)
        used = f"Evocation was used {times(evo)}." if evo else "Evocation wasn't used at all."
        out.append(_tip("mana", "Running out of mana", f"{n} casts failed for lack of mana. {used}",
                        "If you have Evocation or a mana gem, use it before you run dry.", weight=n))
    return out


# ---------------------------------------------------------------- the module
class Play(Module):
    id = "play"
    name = "Play Tips"
    addon = "IdiotCombat"  # it turns the combat log on; the tips also work with /combatlog alone

    def addon_installed(self, ctx):
        return bool(ctx.wow_dir)  # needs only the game's combat log, not one of our addons

    def data_path(self, ctx):
        return self.state(ctx).file("play.json")

    def data(self, ctx):
        return upgrade(atomic.read_json(self.data_path(ctx)))

    def chars(self, ctx):
        """Every character's counts: ours plus what the player's other computers counted."""
        data = self.data(ctx)
        chars = data.get("chars", {}) if data.get("version") == VERSION else {}
        for other in ctx.sharing.others("play"):
            if other.get("version") == VERSION and isinstance(other.get("chars"), dict):  # another version counts differently
                chars = add_counts(chars, {g: c for g, c in other["chars"].items() if self._sound(c)})
        return chars

    @staticmethod
    def _sound(ch):
        """True if this looks like a character's counts (it comes from a shared file)."""
        def counts(v):
            return isinstance(v, dict) and all(type(n) is int for n in v.values())

        return (isinstance(ch, dict) and isinstance(ch.get("name"), str) and isinstance(ch.get("days"), dict)
                and deaths.sound(ch.get("deaths", {})) and consumables.sound(ch.get("no_mana", {}))
                and sessions.sound(ch.get("sessions", {}))
                and all(isinstance(d, dict) and all(
                    isinstance(v, dict) and all(counts(x) for x in v.values()) and (kind != "enemy" or interrupts.sound(v))
                    if kind in NESTED
                    else kind in FLAT and counts(v) for kind, v in d.items()) for d in ch["days"].values()))

    def log_files(self, ctx):
        return sorted(glob.glob(os.path.join(glob.escape(paths.logs_dir(ctx.wow_dir)), LOG_GLOB)),
                      key=lambda p: (os.path.getmtime(p), p))

    def needs_run(self, ctx, playing=False):
        if not playing and ctx.sharing.due(self.state(ctx), "play"):
            return True
        data = self.data(ctx)
        if data.get("catch_up") or data.get("chars") and not data.get("sessions"):
            return not playing
        offsets = data.get("offsets", {}) if data.get("version") == VERSION else {}
        if not any(logs.has_new(p, offsets.get(os.path.basename(p), 0)) for p in self.log_files(ctx)) \
                and not self._bags_due(ctx, data):
            return False
        if playing:
            mins = max(1, float(self.cfg(ctx).get("interval_minutes", 5)))
            return time.time() - float(self.state(ctx).get("last_run", 0) or 0) >= mins * 60
        return True

    @staticmethod
    def _saved(ctx):
        return consumables.stamp(ctx.wow_dir, ctx.settings.get("account"))

    def _bags_due(self, ctx, data):
        """The game saved the bags since the last run, and a recap is waiting for them."""
        week = str(datetime.date.today() - datetime.timedelta(days=7))
        return consumables.waiting(data.get("chars", {}), week) and self._saved(ctx) > data.get("bags_read", 0)

    def run(self, ctx):
        say = ctx.say(self.id)
        data = self.data(ctx)
        if data.get("version") != VERSION:
            data = {"version": VERSION}
        old = data.get("offsets", {})
        if data.pop("catch_up", False):
            catch_up(data, self.log_files(ctx))
        if not data.get("sessions"):
            catch_up_sessions(data, self.log_files(ctx))
            data["sessions"] = 1  # done: from here on they're counted with the rest
        offsets, n = {}, 0
        chars = data.setdefault("chars", {})
        counter = Counter(chars, data.setdefault("live", {}))
        files = self.log_files(ctx)
        for p in files:
            name = os.path.basename(p)
            lines, offsets[name] = logs.read_new(p, old.get(name, 0))
            for raw in lines:
                counter.line(raw)
            n += len(lines)
        for ch in chars.values():
            for day in sorted(ch["days"])[:-DAYS_KEPT]:
                del ch["days"][day]
            first = min(ch["days"], default="")
            for kind in ("deaths", "no_mana"):
                ch[kind] = {at: d for at, d in ch.get(kind, {}).items() if at[:10] >= first}
        data["bags_read"] = self._saved(ctx)
        consumables.fill(chars, consumables.read_bags(ctx.wow_dir, ctx.settings.get("account")))
        data["offsets"] = offsets  # files that are gone drop out
        atomic.write_json(self.data_path(ctx), data)
        ctx.sharing.put("play", {"version": VERSION, "chars": chars} if chars else None)
        ctx.sharing.mark(self.state(ctx), "play")
        chars = self.chars(ctx)
        if not files and not chars:
            say("No combat log yet. Mob Stats turns combat logging on in game (or type /combatlog).")
            return RunResult(True, "No combat log yet.")
        found = sum(len(self.tips(ctx, g)) for g in chars)
        text = f"{n} new log lines read; {found} tip{'' if found == 1 else 's'} for {len(chars)} " \
               f"character{'' if len(chars) == 1 else 's'}."
        say(text)
        return RunResult(True, text)

    # -- for the window
    is_mage = staticmethod(is_mage)

    def characters(self, ctx):
        """[(guid, name)], most recently played first."""
        chars = self.chars(ctx)
        order = sorted(chars, key=lambda g: (max(chars[g]["days"], default=""), chars[g]["name"]), reverse=True)
        return [(g, chars[g]["name"]) for g in order]

    def totals(self, ctx, guid):
        return totals(self.chars(ctx).get(guid, {}))

    def deaths(self, ctx, guid):
        return recaps(self.chars(ctx).get(guid, {}))

    def tips(self, ctx, guid, hidden=False):
        """Tips still to show (hidden=False), or the ones the player hid."""
        ch = self.chars(ctx).get(guid)
        if not ch:
            return []
        gone = self.state(ctx).get("hidden", {}).get(guid, [])
        found = tips(totals(ch), macro_bodies(ctx.wow_dir, ctx.settings.get("account"), ch["name"]),
                     self.notes(ctx, guid), dry_spells(ch), self.level(ctx, ch["name"]), gone)
        return [t for t in found if (t["id"] in gone) == hidden]

    def last_session(self, ctx):
        """What the "what next" card on the Home tab shows: sessions.last() of the character played last, plus "guid",
        "name" and "next". None without a session, or when the player dismissed it and hasn't played since."""
        chars = self.chars(ctx)
        found = [dict(s, guid=g) for g, ch in chars.items() for s in [sessions.last(ch)] if s]
        s = max(found, key=lambda s: (s["end"], s["guid"]), default=None)
        if not s or self.state(ctx).get("session_done") == [s["guid"], s["end"]]:
            return None
        ch = chars[s["guid"]]
        # counts are kept per day, so a tip has to hold on the day of the session too, not just over the last days
        days = {day: c for day, c in ch["days"].items() if s["start"][:10] <= day <= s["end"][:10]}
        dry = [d for at, d in ch.get("no_mana", {}).items() if s["start"] <= at <= s["end"]]
        kind = lambda t: "ranks:" if t["id"].startswith("ranks:") else t["id"]  # its id changes with what it lists
        gone = self.state(ctx).get("hidden", {}).get(s["guid"], [])
        now = {kind(t): t for t in tips(totals({"days": days}), macro_bodies(
            ctx.wow_dir, ctx.settings.get("account"), ch["name"]), self.notes(ctx, s["guid"]), dry, self.level(ctx, ch["name"]), gone) if t["id"] not in gone}
        both = [dict(now[kind(t)], id=t["id"]) for t in self.tips(ctx, s["guid"]) if kind(t) in now]
        return dict(s, name=ch["name"], next=sessions.work_on(s, both))

    def dismiss_session(self, ctx, s):
        self.state(ctx).set("session_done", [s["guid"], s["end"]])
        self.state(ctx).save()

    @staticmethod
    def level(ctx, name):
        """Your level as Idiot Gear last saved it, 0 without it. It may save only the first name."""
        full = show_name(name)
        snaps = gear.read_snapshots(ctx.wow_dir, ctx.settings.get("account")) if ctx.wow_dir else {}
        for want in (full, full.replace(" ", "-"), full.split(" ")[0]):
            if want in snaps:
                return snaps[want]["level"]
        return 0

    def notes(self, ctx, guid):
        return self.state(ctx).get("notes", {}).get(guid, {})

    def set_note(self, ctx, guid, tip_id, title, text, action="note", spell=""):
        """Save a comment. action: "skip" (stops to cast spell don't count), "hide" or "note"."""
        notes = dict(self.state(ctx).get("notes", {}))
        notes[guid] = dict(notes.get(guid, {}), **{tip_id: {
            "title": title, "text": text, "action": action, "spell": spell if action == "skip" else ""}})
        self.state(ctx).set("notes", notes)
        self.state(ctx).save()

    def remove_note(self, ctx, guid, tip_id):
        notes = dict(self.state(ctx).get("notes", {}))
        notes[guid] = {k: v for k, v in notes.get(guid, {}).items() if k != tip_id}
        self.state(ctx).set("notes", notes)
        self.state(ctx).save()

    def hide(self, ctx, guid, tip_id):
        gone = dict(self.state(ctx).get("hidden", {}))
        gone[guid] = sorted(set(gone.get(guid, [])) | {tip_id})
        self.state(ctx).set("hidden", gone)
        self.state(ctx).save()

    def unhide_all(self, ctx, guid):
        gone = dict(self.state(ctx).get("hidden", {}))
        gone.pop(guid, None)
        self.state(ctx).set("hidden", gone)
        self.state(ctx).save()
