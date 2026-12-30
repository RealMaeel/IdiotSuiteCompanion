"""Two Play tab tips about your spells: damage over time on mobs that died first, and ranks you've outgrown.

The log gives each cast's spell number, which says the rank, and every tick. It doesn't give your level or what you
know: the level comes from Idiot Check - Gear, or at least from the highest rank you cast.
"""
from ..vendor.mobstats_core import FRIENDLY, MINE, flags, npc_id
from .spell_data import RANKS, TICKS

EVENTS = ("SPELL_CAST_SUCCESS", "SPELL_AURA_APPLIED", "SPELL_AURA_REFRESH", "SPELL_PERIODIC_DAMAGE",
          "SPELL_PERIODIC_MISSED", "UNIT_DIED", "PARTY_KILL")
RUPTURE = "Rupture"
SLACK = 5.0       # seconds after the last tick that a spell is still remembered
LANDED = 10       # a spell has to land this often to be in the damage over time tip...
DIED = 5          # ...on at least this many mobs that died before it finished...
DIED_PART = 0.4   # ...which is at least this share of all...
TICKED = 0.65     # ...and with no more than this share of its ticks done
CASTS = 10        # casts of a spell before its rank is worth a mention
SHOWN = (3, 5)    # spells named in the damage over time tip and in the rank tip

_RANK = {i: (cls, name, rank, needs) for cls, spells in RANKS.items() for name, rows in spells.items()
         for rank, needs, ids in rows for i in ids}


def _int(v):
    try:
        return int(v)
    except ValueError:
        return 0


class Watch:
    """Counts "dots" {spell: {"landed", "died", "got", "ticks"}} and "ranks" {class:spell: {rank: casts}} per day.
    live: what is still ticking, kept until the next run."""

    def __init__(self, live, day):
        self.day = day
        self.on = live.setdefault("dots", {})      # "mob GUID your GUID spell" -> [when it ends, ticks got, ticks, name, stamp, ("died")]
        self.points = live.setdefault("points", {})  # your GUID -> combo points of the last Rupture

    def line(self, ev, f, at, stamp):
        if ev not in EVENTS or not at:
            return
        if ev in ("UNIT_DIED", "PARTY_KILL"):
            if npc_id(f[5]):
                self._died(f[5], at)
            return
        if len(f) < 12 or not f[1].startswith("Player-") or not flags(f[3]) & MINE:
            return
        sid = _int(f[9])
        if ev == "SPELL_CAST_SUCCESS":
            if sid in _RANK:
                cls, name, rank, _ = _RANK[sid]
                self._add(f[1], f[2], stamp, "ranks", f"{cls}:{name}", str(rank))
            if f[10] == RUPTURE and sid in TICKS:
                self.points[f[1]] = _int(f[25].rpartition("|")[2]) if len(f) > 25 and "|" in f[25] else 0
        elif sid in TICKS and npc_id(f[5]) and not flags(f[7]) & FRIENDLY:
            key = f"{f[5]} {f[1]} {f[10]}"
            if ev.startswith("SPELL_AURA"):
                self._landed(key, f, sid, at, stamp)
            elif key in self.on:
                o = self.on[key]
                if o[1] < o[2]:
                    o[1] += 1
                    self._add(f[1], o[3], o[4], "dots", f[10], "got")
                    if o[1] == o[2] and len(o) > 5:  # the last tick killed it: that one did finish
                        o.pop()
                        self._add(f[1], o[3], o[4], "dots", f[10], "died", -1)

    def _landed(self, key, f, sid, at, stamp):
        for k in [k for k, o in self.on.items() if not -3600 < at - o[0] <= SLACK]:
            del self.on[k]
        ticks, gap = TICKS[sid]
        if f[10] == RUPTURE:
            points = self.points.pop(f[1], 0)
            if not points:
                return  # without them its length isn't known
            ticks += points
        before = self.on.get(key)
        if before and len(before) == 5:  # cast again while it ran: what the first had left wasn't lost to a death
            self._add(f[1], before[3], before[4], "dots", f[10], "ticks", before[1] - before[2])
        self.on[key] = [at + ticks * gap, 0, ticks, f[2], stamp]
        self._add(f[1], f[2], stamp, "dots", f[10], "landed")
        self._add(f[1], f[2], stamp, "dots", f[10], "ticks", ticks)

    def _died(self, mob, at):
        for key in [k for k in self.on if k.startswith(mob + " ")]:
            o = self.on[key]
            end, got, ticks, name, stamp = o[:5]
            _, me, spell = key.split(" ", 2)
            if len(o) == 5 and got < ticks and at < end - 0.2:
                o.append("died")  # it stays: the tick that killed can be logged after the death
                self._add(me, name, stamp, "dots", spell, "died")

    def _add(self, guid, name, stamp, kind, spell, what, n=1):
        d = self.day(guid, name, stamp).setdefault(kind, {}).setdefault(spell, {})
        d[what] = d.get(what, 0) + n


# ---------------------------------------------------------------- tips
def dot_tip(dots, level=60):
    """(title, seen, advice, weight), or None when your damage over time mostly gets to finish."""
    rows = []
    for spell, d in dots.items():
        landed, died, got, ticks = (d.get(k, 0) for k in ("landed", "died", "got", "ticks"))
        if landed >= LANDED and died >= max(DIED, landed * DIED_PART) and got <= ticks * TICKED:
            rows.append((ticks - got, spell, landed, died, got, ticks))
    if not rows:
        return None
    rows.sort(key=lambda x: (-x[0], x[1]))
    if len(rows) == 1:
        _, spell, landed, died, got, ticks = rows[0]
        seen = (f"{spell} landed {landed} times, and {died} times the enemy died before it finished ({got} of {ticks} "
                f"ticks landed, about {100 * got / ticks:.0f}%).")
    else:
        seen = "\n".join(["Enemies often die before these spells finish:"] + [
            f"{spell}: cut short {died} of {landed} times ({got} of {ticks} ticks landed, about {100 * got / ticks:.0f}%)"
            for _, spell, landed, died, got, ticks in rows[:SHOWN[0]]])
    finisher = [f"{FINISHERS[x[1]][0]} instead of {x[1]}" for x in rows[:SHOWN[0]]
                if x[1] in FINISHERS and level >= FINISHERS[x[1]][1]]
    return ("Damage over time ending early", seen,
            "Damage over time pays off most on enemies that live through it. When one is nearly dead or dies fast, "
            + (f"try {finisher[0]}." if finisher else "a spell that hits at once usually does more."),
            sum(x[3] for x in rows))


FINISHERS = {RUPTURE: ("Eviscerate", 1), "Rip": ("Ferocious Bite", 32)}  # and the level it needs


def least_level(ranks):
    """The level you must have to cast what you cast."""
    return max((needs for key, casts in ranks.items() for rank, needs, _ in _rows(key) if str(rank) in casts), default=0)


def rank_tips(ranks, level, gone=()):
    """[(id, title, seen, advice, weight)]. level: from the Gear addon, 0 if unknown. gone: ids of tips the player hid.
    A spell you also cast at the newest rank never counts: then the low rank is your choice. The id names the
    spells and ranks shown, so hiding a tip hides just those, and a hidden one can still be brought back."""
    known = least_level(ranks)
    you = f"You're {'' if level >= known else 'at least '}level {max(level, known)}"
    old = {}
    for key, casts in ranks.items():
        rows = _rows(key)
        mine = max((r for r, _, _ in rows if str(r) in casts), default=0)
        best = max((r for r, n, _ in rows if n <= max(level, known)), default=0)
        n = sum(casts.values())
        if mine and best > mine and n >= CASTS:
            old[f"{key}:{best}"] = (n, key, mine if len(casts) == 1 else f"{mine} at most", best)
    hidden = [i for i in gone if i.startswith("ranks:")]
    out = []
    for tid in hidden:
        these = {k: old.pop(k) for k in tid[6:].split("|") if k in old}
        if these:
            out.append(_ranks(tid, you, these))
    if old:
        out.append(_ranks("", you, old))
    return out


def _ranks(tid, you, old):
    top = sorted(old, key=lambda k: (-old[k][0], k))
    shown = [old[k] for k in top[:SHOWN[1]]]
    if len(old) == 1:
        n, key, mine, best = shown[0]
        seen = (f"{you}. You recently cast {key.partition(':')[2]} {n} times, at rank {mine}, and rank {best} is available. "
                "The log can't tell if you've trained it yet.")
    else:
        seen = "\n".join([f"{you}. These recent spells have a higher rank available:"]
                         + [f"{key.partition(':')[2]}: cast {n} times at rank {mine} (rank {best} is available)"
                            for n, key, mine, best in shown]
                         + [f"...and {len(old) - len(shown)} more"] * (len(old) > len(shown))
                         + ["The log can't tell if you've trained them yet."])
    advice = ("If you haven't trained the new rank, check your class trainer next time you're in town. If you have, swap the "
              "button on your action bar, and any macro that names a rank.")
    if not all(x[1].startswith(("ROGUE:", "WARRIOR:")) for x in shown):
        advice += " Using a lower rank on purpose to save mana is fine: dismiss this tip."
    return (tid or "ranks:" + "|".join(top[:SHOWN[1]]), "Higher spell ranks available", seen, advice, sum(x[0] for x in shown))


def _rows(key):
    cls, _, name = key.partition(":")
    return RANKS.get(cls, {}).get(name, ())
