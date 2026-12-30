"""Danger list: what each kind of mob costs you per fight, and which ones killed you.

Counted by the Mob Stats module from the combat log, per character. The Play tab lists it, and the Mob Stats addon
warns when you target one. Only the last KEPT fights with a kind of mob count, so a mob you've got the hang of
drops off by itself.

A fight is one mob and you: it starts when either hits the other and ends when one dies or nothing happens for
QUIET seconds. Its cost is the damage that mob did to you, in percent of your full health (healing isn't taken off).
"""
import csv
import datetime
import re

from ..vendor.mobstats_core import FRIENDLY, MINE, flags, npc_id

KEPT = 20          # fights kept per character and kind of mob
QUIET = 30.0       # seconds without a hit that end a fight
BEFORE = 15.0      # seconds before your death that count
PART = 0.3         # a kind of mob that did this share of that damage had a part in the death,
PART_COST = 20     # if that, or its whole fight, also took this much of your health: a weak last hit isn't what killed you
STALE = 30 * 86400 # a mob you haven't fought for this long before your newest fight is left out
HARD = 40          # average cost, in percent of your health, that makes a mob dangerous...
HARD_ONCE = 60     # ...or this much when you've fought it only once
YOU_HIT = ("SWING_DAMAGE", "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "RANGE_DAMAGE")
HITS_YOU = ("SWING_DAMAGE_LANDED", "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "RANGE_DAMAGE", "ENVIRONMENTAL_DAMAGE")
EVENTS = set(YOU_HIT + HITS_YOU + ("UNIT_DIED", "PARTY_KILL"))


def moment(stamp):
    """'12/19/2026 20:01:02.123-6' -> seconds that keep counting past midnight (0 if unreadable)."""
    m = re.match(r"(\d+)/(\d+)(?:/(\d+))?\s+(\d+):(\d+):(\d+(?:\.\d+)?)", stamp)
    if not m:
        return 0.0
    try:
        day = datetime.date(int(m[3]) if m[3] else datetime.date.today().year, int(m[1]), int(m[2]))
    except ValueError:
        return 0.0
    return day.toordinal() * 86400 + int(m[4]) * 3600 + int(m[5]) * 60 + float(m[6])


def read_hit(ev, f):
    """(ability, damage done, health left, full health) of a hit on you; None if the line has no health in it.
    Such a line ends with: amount, before armor, overkill, school, 6 more, and for spells ST or AOE."""
    end = f[:-1] if f[-1] in ("ST", "AOE") else f
    at = 12 if ev.startswith(("SPELL", "RANGE")) else 9  # where the details of the one who was hit start
    if len(end) < at + 26 or f[at] != f[5]:
        return None
    try:
        amount, left, most = int(end[-10]) - max(0, int(end[-8])), int(f[at + 2]), int(f[at + 3])
    except ValueError:
        return None
    return (f[10] if at == 12 else "Melee", amount, left, most) if most > 0 else None


class Counter:
    """Adds combat log lines to data: {"chars": {your GUID: {"name", "mobs": {npc: {"name", "fights"}}}}, "open", "hits"}.
    A fight is [when it started, cost, 1 if you died, {ability: its part of the cost}].
    "open" and "hits" are what to remember until the next run, in case that one starts mid-fight."""

    def __init__(self, data):
        self.chars = data.setdefault("chars", {})
        self.open = data.setdefault("open", {})   # "your GUID mob GUID" -> the fight so far
        self.hits = data.setdefault("hits", {})   # your GUID -> [[time, npc or 0, percent, health left]]
        self.dead = set()                         # mobs that died: a last tick on them is no new fight
        self.swept = 0.0

    def raw(self, raw):
        """One line as it is in the log."""
        stamp, _, payload = raw.partition("  ")
        ev = payload.split(",", 1)[0]
        if ev in EVENTS:
            try:
                self.line(ev, next(csv.reader([payload.strip()])), moment(stamp))
            except (csv.Error, StopIteration):
                pass

    def line(self, ev, f, at):
        if len(f) < 9 or not at:
            return
        if at - self.swept > QUIET or at < self.swept:
            self.swept = at
            for k, o in list(self.open.items()):
                if not 0 <= at - o["last"] <= QUIET:
                    self._close(k)
        if ev in ("UNIT_DIED", "PARTY_KILL"):
            if npc_id(f[5]):
                self.dead.add(f[5])  # its fight stays open a bit: its poison or last bolt can still kill you
            elif ev == "UNIT_DIED" and f[5].startswith("Player-") and flags(f[7]) & MINE:
                self._you_died(f[5], at)
        elif f[1].startswith("Player-") and flags(f[3]) & MINE:
            if ev in YOU_HIT and npc_id(f[5]) and f[5] not in self.dead and not flags(f[7]) & FRIENDLY:
                self._fight(f[1], f[2], f[5], f[6], at)
        elif ev in HITS_YOU and f[5].startswith("Player-") and flags(f[7]) & MINE:
            hit = read_hit(ev, f)
            if not hit or hit[1] <= 0:
                return
            what, amount, left, most = hit
            cost = 100 * amount / most
            mob = npc_id(f[1]) if not flags(f[3]) & FRIENDLY else None
            self.hits[f[5]] = [h for h in self.hits.get(f[5], []) if 0 <= at - h[0] <= BEFORE] + [
                [at, mob or 0, round(cost, 2), left]]
            o = self._fight(f[5], f[6], f[1], f[2], at) if mob else None
            if o:
                o["by"][what] = round(o["by"].get(what, 0) + cost, 2)

    def _fight(self, me, my_name, guid, name, at):
        k = f"{me} {guid}"
        o = self.open.get(k)
        if o and not 0 <= at - o["last"] <= QUIET:
            self._close(k)
            o = None
        if not o:
            if guid in self.dead:
                return None
            o = self.open[k] = {"me": my_name, "npc": str(npc_id(guid)), "name": name, "at": int(at), "by": {}, "died": 0}
        o["last"] = at
        return o

    def _you_died(self, me, at):
        hits = [h for h in self.hits.pop(me, []) if 0 <= at - h[0] <= BEFORE]
        mine = [k for k in self.open if k.startswith(me + " ")]
        if not hits or hits[-1][3] > 0 or at - hits[-1][0] > 1:
            return  # no killing blow: Feign Death, or a line is missing
        total = sum(h[2] for h in hits)
        for npc in {h[1] for h in hits if h[1]}:
            did = sum(h[2] for h in hits if h[1] == npc)
            same = [self.open[k] for k in mine if self.open[k]["npc"] == str(npc)]
            # one death counts once per kind, for the mob of that kind that hit hardest
            o = max(same, key=lambda o: sum(o["by"].values()), default=None)
            if o and did >= PART * total and max(did, sum(o["by"].values())) >= PART_COST:
                o["died"] = 1
        for k in mine:
            self._close(k)

    def _close(self, k):
        _add(self.chars, k.split(" ")[0], self.open.pop(k))


def _add(chars, me, o):
    ch = chars.setdefault(me, {"name": o["me"], "mobs": {}})
    ch["name"] = o["me"]
    m = ch["mobs"].setdefault(o["npc"], {"name": o["name"], "fights": []})
    m["name"] = o["name"]
    m["fights"] = _last(m["fights"] + [[o["at"], round(sum(o["by"].values())), o["died"],
                                        {what: round(cost) for what, cost in o["by"].items()}]])


def _last(fights):
    return sorted(fights, key=lambda x: x[:3])[-KEPT:]


def known(data, others=()):
    """Everything counted, fights still open included, plus what your other computers counted (checked first)."""
    chars = {me: {"name": c["name"], "mobs": {n: dict(m) for n, m in c["mobs"].items()}}
             for me, c in data.get("chars", {}).items()}
    for k, o in data.get("open", {}).items():
        _add(chars, k.split(" ")[0], o)
    for other in others:
        for me, c in (other.items() if isinstance(other, dict) else ()):
            if not _sound(me, c):
                continue
            mine = chars.setdefault(me, {"name": c["name"], "mobs": {}})
            for n, m in c["mobs"].items():
                have = mine["mobs"].setdefault(n, {"name": m["name"], "fights": []})
                have["fights"] = _last(have["fights"] + m["fights"])
    return chars


def _sound(me, c):
    """True if this looks like one character's fights (it comes from a shared file)."""
    def num(n):
        return type(n) is int and 0 <= n < 10 ** 12

    def fight(x):
        return (isinstance(x, list) and len(x) == 4 and all(num(n) for n in x[:3]) and isinstance(x[3], dict)
                and all(num(n) for n in x[3].values()))

    return (re.fullmatch(r"Player-\d+-[0-9A-F]+", me) is not None and isinstance(c, dict) and isinstance(c.get("name"), str)
            and isinstance(c.get("mobs"), dict) and all(
                str(n).isdecimal() and isinstance(m, dict) and isinstance(m.get("name"), str)
                and isinstance(m.get("fights"), list) and all(fight(x) for x in m["fights"]) for n, m in c["mobs"].items()))


def times(n):
    return "once" if n == 1 else "twice" if n == 2 else f"{n} times"


def dangerous(ch):
    """One character's dangerous mobs, worst first. avg and worst are percent of your full health."""
    out = []
    mobs = (ch or {}).get("mobs", {})
    newest = max((x[0] for m in mobs.values() for x in m["fights"]), default=0)
    for npc, m in mobs.items():
        fights = m["fights"]
        if not fights or newest - fights[-1][0] > STALE:
            continue
        n, deaths = len(fights), sum(1 for x in fights if x[2])
        avg = round(sum(x[1] for x in fights) / n)
        if not deaths and avg < (HARD if n > 1 else HARD_ONCE):
            continue
        by = {}
        for x in fights:
            for what, cost in x[3].items():
                by[what] = by.get(what, 0) + cost
        out.append({"id": int(npc), "name": m["name"], "fights": n, "deaths": deaths, "avg": avg,
                    "worst": max(x[1] for x in fights), "by": max(by, key=by.get, default="")})
    return sorted(out, key=lambda d: (-d["deaths"], -d["avg"], d["name"], d["id"]))


def to_lua(chars, lua_str):
    """The addon's table: only the dangerous mobs, per character."""
    parts = []
    for me in sorted(chars):
        mobs = [f"[{d['id']}] = {{ n = {d['fights']}, k = {d['deaths']}, avg = {d['avg']}, worst = {d['worst']}, "
                f"by = {lua_str(d['by'])} }}" for d in dangerous(chars[me])]
        if mobs:
            parts.append(f"  [{lua_str(me)}] = {{ {', '.join(mobs)} }},")
    return parts
