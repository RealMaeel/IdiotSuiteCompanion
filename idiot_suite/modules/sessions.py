"""Play sessions for the "what next" card: when you last played, and the biggest fight you won.

Counted by Play Tips from the same combat log lines, per character. A session ends when an hour goes by without
anything in a fight. Your deaths in it come from the death recaps, and the one thing to work on from those and the tips.

A fight goes on until nobody hits anyone for QUIET seconds. Its size is the damage you did to the enemies that died in
it, so a big pull or an elite beats an easy kill, and a boss others killed for you doesn't. A fight you die in is no win.
"""
import datetime

from ..vendor.mobstats_core import FRIENDLY, MINE, TYPE_PLAYER, flags, npc_id
from . import deaths
from .danger import read_hit, times

GAP = 3600.0   # seconds without a fight that end a session
QUIET = 8.0    # seconds without a hit that end a fight
KEPT = 5       # sessions kept per character
HITS = tuple(e for e in deaths.HITS if e != "ENVIRONMENTAL_DAMAGE")
EVENTS = HITS + ("UNIT_DIED",)
# tips that only offer a handier macro come after the ones about something that went wrong
HANDY = ("cursor:", "focus:", "mouseover:")


class Watch:
    """Adds sessions to chars[guid]["sessions"]: {start: {"end", "best"}}, best being the biggest fight won or {}.
    live: what to remember until the next run, in case it starts mid-session."""

    def __init__(self, chars, live=None):
        self.chars = chars
        self.live = live if isinstance(live, dict) else {}
        self.others = set()  # mobs another player or their pet has hit, before you did or after

    def line(self, ev, f, at):
        if len(f) > 8 and f[1].startswith("Player-") and flags(f[3]) & MINE:
            self.live["me"] = f[1]  # any line of yours will do: after a switch, your pet may hit first
        if ev not in EVENTS or not at or len(f) < 9:
            return
        if ev == "UNIT_DIED":
            self._died(f, at)
            return
        source, target = flags(f[3]), flags(f[7])
        if source & MINE and npc_id(f[5]) and not target & FRIENDLY:
            me = f[1] if f[1].startswith("Player-") else self.live.get("me", "")  # your pet's hits are yours
            if me:
                self._hit(me, f[2] if f[1] == me else "", at, f[5], f[6], (read_hit(ev, f) or (0, 0))[1])
        elif target & MINE and target & TYPE_PLAYER and f[5].startswith("Player-") and npc_id(f[1]) and not source & FRIENDLY:
            self.live["me"] = f[5]
            fight = self._hit(f[5], f[6], at, f[1], f[2], 0)
            hit = read_hit(ev, f)
            if hit:
                fight["low"] = min(fight["low"], round(100 * hit[2] / hit[3]))
                self._won(f[5], fight)
        elif f[1].startswith(("Player-", "Pet-")) and not source & MINE:
            self.others.add(f[5])
            fight = self.live.get("fight")
            if fight and f[5] in fight["mobs"] and 0 <= at - fight["last"] <= QUIET:
                fight["helped"] = 1
                self._won(fight["me"], fight)

    def _touch(self, me, name, at):
        """The session this moment belongs to, a new one after an hour without a fight."""
        ch = self.chars.setdefault(me, {"name": name, "days": {}})
        if not ch["name"]:
            ch["name"] = name  # your pet came first, and its lines don't have your name
        found = ch.setdefault("sessions", {})
        now = self.live.setdefault("now", {}).get(me)  # per character: you may switch and come back
        if not now or now["start"] not in found or not 0 <= at - now["last"] <= GAP:
            now = self.live["now"][me] = {"start": deaths.when(at)}
            found.setdefault(now["start"], {"best": {}})
            for old in sorted(found)[:-KEPT]:
                del found[old]
        now["last"] = at
        session = found.setdefault(now["start"], {"best": {}})
        session["end"] = deaths.when(at)
        return session

    def _hit(self, me, name, at, mob, mob_name, damage):
        session = self._touch(me, name, at)
        fight = self.live.get("fight")
        if not fight or fight["me"] != me or not 0 <= at - fight["last"] <= QUIET:
            fight = self.live["fight"] = {"me": me, "at": at, "mobs": {}, "dead": [], "low": 100, "helped": 0,
                                          "before": session["best"]}  # what counts again if you die in this one
        fight["last"] = at
        if mob in self.others:
            fight["helped"] = 1
        if mob not in fight["dead"]:
            fight["mobs"][mob] = [mob_name, max(0, damage) + fight["mobs"].get(mob, ["", 0])[1]]
        return fight

    def _died(self, f, at):
        fight = self.live.get("fight")
        if fight and not 0 <= at - fight["last"] <= QUIET:
            fight = None
        if f[5].startswith("Player-"):
            # not for Feign Death. A fall or another player can kill you long after your last fight with a mob
            if flags(f[7]) & MINE and deaths.when(at) in self.chars.get(f[5], {}).get("deaths", {}):
                session = self._touch(f[5], f[6], at)
                if fight and fight["me"] == f[5]:
                    session["best"] = fight["before"]
                    fight["lost"] = 1  # it goes on: what your poison or pet still kills is no win either
        elif not fight:
            return
        elif f[5] in fight["mobs"] and f[5] not in fight["dead"]:
            fight["dead"].append(f[5])
            fight["secs"] = round(at - fight["at"])
            self._won(fight["me"], fight)

    def _session(self, me):
        return self.chars[me]["sessions"][self.live["now"][me]["start"]]

    def _won(self, me, fight):
        """Keep this fight if it's the session's biggest so far. Called again while it goes on."""
        size = 0 if fight.get("lost") else sum(fight["mobs"][m][1] for m in fight["dead"])
        if size and size > fight["before"].get("size", 0):
            names = {}
            for m in fight["dead"]:
                names[fight["mobs"][m][0]] = names.get(fight["mobs"][m][0], 0) + 1
            order = sorted(names, key=lambda n: (-max(fight["mobs"][m][1] for m in fight["dead"] if fight["mobs"][m][0] == n), n))
            self._session(me)["best"] = {"at": deaths.when(fight["at"]), "size": size, "low": fight["low"],
                                         "secs": fight["secs"], "helped": fight["helped"],
                                         "mobs": [[n, names[n]] for n in order]}


def sound(found):
    """True if this looks like sessions (they can come from a shared file)."""
    text = lambda v: isinstance(v, str)
    num = lambda v: type(v) is int and 0 <= v < 10 ** 12
    mobs = lambda v: isinstance(v, list) and len(v) > 0 and all(
        isinstance(m, list) and len(m) == 2 and text(m[0]) and num(m[1]) for m in v)
    kinds = {"at": deaths.is_date, "size": num, "low": num, "secs": num, "helped": num, "mobs": mobs}
    return isinstance(found, dict) and all(
        deaths.is_date(at) and isinstance(s, dict) and set(s) == {"end", "best"} and deaths.is_date(s["end"])
        and isinstance(s["best"], dict) and (not s["best"] or set(s["best"]) == set(kinds)
                                             and all(ok(s["best"][k]) for k, ok in kinds.items()))
        for at, s in found.items())


# ---------------------------------------------------------------- the card
def last(ch):
    """The last session with a won fight or a death: {"start", "end", "best", "deaths": recaps, oldest first}, or None."""
    for start in sorted(ch.get("sessions", {}), reverse=True):
        s = ch["sessions"][start]
        # a death is logged just after the last hit, so its second can be the next one
        end = str(datetime.datetime.strptime(s["end"], "%Y-%m-%d %H:%M:%S") + datetime.timedelta(seconds=2))
        died = [dict(d, at=at) for at, d in sorted(ch.get("deaths", {}).items()) if start <= at <= end]
        if s["best"] or died:
            return dict(s, start=start, deaths=died)
    return None


def work_on(session, tips):
    """The one thing to work on: {"kind": "death", "mob", "tip" or "", "title", "text", "at": which recap, "id": which tip}.
    tips: the ones that came up in this session too, most useful first."""
    died = session["deaths"]
    out = {"kind": "", "title": "", "text": "Nothing stands out from this session.", "at": died[-1]["at"] if died else "", "id": ""}
    count, newest = {}, {}
    for d in died:
        for s in deaths.ready(d) + [item[0] for item in (d["bags"] or [])[:1]]:
            count[s] = count.get(s, 0) + 1
            newest[s] = d
    if count:
        s = max(count, key=lambda x: (count[x], newest[x]["at"]))
        d = newest[s]
        when = f"in {count[s]} of your {len(died)} deaths" if len(died) > 1 else "when you died"
        maybe = " (if you had one)" * (s == deaths.POTION and d["bags"] is None)
        if d["bags"] and d["bags"][0][0] == s and d["bags"][0][2] == "bandage":
            return dict(out, kind="death", at=d["at"], title=f"Use {s} in a quiet moment",
                        text=f"{s} looked ready {when}. Hits interrupt it, so use it when nothing is hitting you.")
        return dict(out, kind="death", at=d["at"], title=f"Use {s} sooner",
                    text=f"{s}{maybe} looked ready {when}. Try it as soon as a fight turns bad.")
    killers = {}
    for d in died:
        if d["who"] not in ("", "Yourself", "Another player", "Something unseen"):
            killers.setdefault(d["who"], []).append(d["at"])
    who = max(killers, key=lambda k: (len(killers[k]), killers[k][-1]), default="")
    if who and len(killers[who]) > 1:
        return dict(out, kind="mob", at=killers[who][-1], title=f"Watch out for {who}",
                    text=f"It killed you {times(len(killers[who]))}. Fight one at a time, bring help, or come back later.")
    if tips:
        t = min(tips, key=lambda t: t["id"].startswith(HANDY))  # the first one that isn't just handy
        return dict(out, kind="tip", id=t["id"], title=t["title"], text=_first(t["seen"]))
    return out


def _first(seen):
    """The first line that says something: with several spells, the one before the list is only a header."""
    lines = seen.split("\n")
    return f"{lines[0]} {lines[1].strip()}" if lines[0].endswith(":") and len(lines) > 1 else lines[0]


def _clock(at):
    t = datetime.datetime.strptime(at, "%Y-%m-%d %H:%M:%S")
    return f"{t:%b} {t.day}", f"{t.hour % 12 or 12}:{t:%M %p}"


def when_line(s):
    """"Dec 19, 8:01 PM to 11:15 PM"."""
    (day, start), (day2, end) = _clock(s["start"]), _clock(s["end"])
    if (day, start) == (day2, end):
        return f"{day}, {start}"
    return f"{day}, {start} to {f'{day2}, ' if day2 != day else ''}{end}"


def deaths_line(s):
    died = s["deaths"]
    if not died:
        return "Deaths: none"
    by = {}
    for d in reversed(died):  # the newest first
        who = d["who"] or d["what"]
        by[who] = by.get(who, 0) + 1
    top = sorted(by.items(), key=lambda x: -x[1])
    names = [who + f" x{n}" * (n > 1) for who, n in top]
    more = f" and {sum(n for _, n in top[3:])} more" if len(top) > 3 else ""
    return f"Deaths: {len(died)} ({', '.join(names[:3])}{more})"


def best_line(s):
    b = s["best"]
    if not b:
        return "Best fight: no wins this session"
    names = [name + f" x{n}" * (n > 1) for name, n in b["mobs"]]
    more = sum(n for _, n in b["mobs"][2:])
    mins, secs = divmod(max(1, b["secs"]), 60)
    secs = " ".join([f"{mins} min"] * (mins > 0) + [f"{secs} s"] * (secs > 0))
    health = f"lowest health {max(1, b['low'])}%" if b["low"] < 100 else "full health"
    return (f"Best fight: {', '.join(names[:2])}{f' and {more} more' if more else ''} "
            f"({secs}, {'with help' if b['helped'] else 'solo'}, {health})")
