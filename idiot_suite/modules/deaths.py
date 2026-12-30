"""Death recaps for the Play tab: what hit you before you died, and which defensive spells looked ready.

The log gives your health after every hit, so a recap is counted, not guessed. "Ready" is worked out from your
last use and the spell's normal cooldown. A spell you never cast in a log can't show up: the log doesn't say
what you know.
"""
import datetime
import re

from ..vendor.mobstats_core import MINE, TYPE_PLAYER, flags, npc_id
from . import consumables
from .danger import moment  # noqa: F401 (Play Tips uses it from here)

WINDOW = 10.0     # seconds before the death that count
KEPT = 20         # deaths kept per character
FAIR = 3.0        # a spell has to be ready this long before the death to be worth a mention
QUICK = 2.0       # a death this fast left no time for a potion
DRY = 0.05        # under this share of your mana counts as out of mana

# Defensive spells and escapes -> cooldown in seconds, from the Forever game data in WoWSims (MIT). Talents only
# make them shorter. Short fillers (Gouge, Shield Block) and spells without a cooldown (Mana Shield) are left out.
COOLDOWNS = {
    "Blink": 15, "Frost Nova": 25, "Ice Barrier": 30, "Ice Block": 300,
    "Evasion": 300, "Sprint": 300, "Vanish": 300, "Blind": 300,
    "Shield Wall": 900, "Last Stand": 180, "Intimidating Shout": 180,
    "Divine Shield": 300, "Divine Protection": 300, "Lay on Hands": 1200, "Blessing of Protection": 300,
    "Hammer of Justice": 60,
    "Psychic Scream": 30, "Fade": 30, "Desperate Prayer": 600,
    "Barkskin": 60, "Frenzied Regeneration": 180, "Nature's Swiftness": 180, "Nature's Grasp": 60,
    "Feign Death": 30, "Deterrence": 300,
    "Death Coil": 120, "Howl of Terror": 40,
    "Healing Potion": 120,
}
POTION = "Healing Potion"
FORGET = 7 * 86400  # a spell not used for this long may be gone (new talents), so it's no longer "ready"
# spells that also lock others -> seconds. Paladins get Forbearance for a minute.
BUBBLES = ("Divine Shield", "Divine Protection", "Blessing of Protection")
LOCKS = {"potion": ((POTION,), 120), "Recklessness": (("Shield Wall",), 900), "Retaliation": (("Shield Wall",), 900),
         **{s: (BUBBLES, 60) for s in BUBBLES}}
# crowd control that ends when the target is hit. Roots aren't here: many break them on purpose
CONTROL = ("Sap", "Gouge", "Blind", "Polymorph", "Freezing Trap Effect", "Freezing Trap", "Scatter Shot", "Repentance",
           "Hibernate", "Shackle Undead", "Wyvern Sting")
CONTROL_EVENTS = ("SPELL_AURA_APPLIED", "SPELL_AURA_REFRESH", "SPELL_AURA_REMOVED", "SPELL_AURA_BROKEN",
                  "SPELL_AURA_BROKEN_SPELL")
LONGEST = 60.0    # seconds: no crowd control lasts longer
HITS = ("SWING_DAMAGE_LANDED", "SPELL_DAMAGE", "SPELL_PERIODIC_DAMAGE", "RANGE_DAMAGE", "ENVIRONMENTAL_DAMAGE")
EVENTS = HITS + ("UNIT_DIED",)


def when(at):
    """moment() -> "2026-12-19 20:01:02"."""
    day, secs = divmod(int(at), 86400)
    return f"{datetime.date.fromordinal(day)} {secs // 3600:02d}:{secs // 60 % 60:02d}:{secs % 60:02d}"


def read_hit(ev, f):
    """(ability, amount, too much, health left, most health, mana share or -1) of a damage line; None if it has
    no health in it. The end of the line is: amount, before armor, overkill, school, 6 more, and for spells ST/AOE."""
    end = f[:-1] if f[-1] in ("ST", "AOE") else f
    at = 12 if ev.startswith(("SPELL", "RANGE")) else 9  # where the details of the one who was hit start
    if len(end) < at + 26 or f[at] != f[5]:
        return None
    try:
        amount, over = int(end[-10]), max(0, int(end[-8]))
        left, most = int(f[at + 2]), int(f[at + 3])
        mana = int(f[at + 11]) / int(f[at + 12]) if f[at + 10] == "0" and int(f[at + 12]) > 0 else -1
    except ValueError:
        return None
    what = f[10] if at == 12 else end[-11] if ev.startswith("ENV") else "Melee"
    return what, amount, over, left, most, mana


class Recaps:
    """Follows your hits and spells and adds a recap to chars[guid]["deaths"] when you die.
    live: what to remember until the next run, so a death right after one isn't missing its first half."""

    def __init__(self, chars, live=None):
        self.chars = chars
        self.live = live if isinstance(live, dict) else {}

    def _me(self, guid):
        return self.live.setdefault(guid, {"hits": [], "used": {}, "fails": []})

    def items(self, guid):
        """When you last used a potion, healthstone, mana gem or bandage."""
        return consumables.Use(self._me(guid)["used"])

    def cast(self, guid, spell, at, sid=0):
        used = self._me(guid)["used"]
        self.items(guid).cast(sid, at)
        for ids, key in ((consumables.HEALING_POTIONS, POTION), (consumables.MANA_POTIONS - consumables.HEALING_POTIONS, "mana"),
                         (consumables.GEMS, "gem"), (consumables.HEALTHSTONES, "Healthstone")):
            if sid in ids:
                used[key] = at
        if spell != POTION and (spell in COOLDOWNS or spell in LOCKS):  # making a Healing Potion has the same name
            self._me(guid)["used"][spell] = at

    def failed(self, guid, spell, why, at, sid=0):
        me = self._me(guid)
        me["fails"] = [x for x in me["fails"] if 0 <= at - x[0] <= WINDOW] + [[at, spell, why, consumables.GROUP.get(sid, "")]]

    def control(self, ev, f, at):
        """Remember your crowd control on mobs, and who broke it with what. Other players are never named."""
        if ev not in CONTROL_EVENTS or not at or len(f) < 12 or not npc_id(f[5]) or f[10].split(":")[0] not in CONTROL:
            return
        key, mine = f"{f[5]} {f[10]}", flags(f[3]) & MINE
        on = self.live.setdefault("control", {})
        if ev == "SPELL_AURA_REMOVED":  # a break is logged before this
            if on.get(key, ("",))[0] == f[1]:
                del on[key]
            return
        if "BROKEN" not in ev:
            on.pop(key, None)  # someone else's takes the place of yours
            if mine and f[1].startswith("Player-"):
                for k in [k for k, (_, since) in on.items() if not 0 <= at - since <= LONGEST]:
                    del on[k]
                on[key] = [f[1], at]
            return
        guid, since = on.pop(key, (None, 0))
        if guid is None or not 0 <= at - since <= LONGEST:
            return
        by = "your" if mine and f[1] == guid else "your pet" if mine else "another player" if f[1].startswith("Player-") \
            else "another player's pet" if f[1].startswith("Pet-") else ""
        what = f[13] if ev.endswith("_SPELL") and len(f) > 13 else "melee hit"
        me = self._me(guid)
        me["broken"] = [b for b in me.get("broken", []) if 0 <= at - b[0] <= WINDOW] + [[at, f[5], f[10].replace(" Effect", ""), f[6], round(at - since, 1), by, what]]

    def line(self, ev, f, at):
        if not at or not flags(f[7]) & MINE or not flags(f[7]) & TYPE_PLAYER or not f[5].startswith("Player-"):
            return
        me = self._me(f[5])
        if ev == "UNIT_DIED":
            self._died(f[5], f[6], me, at)
            me["hits"], me["fails"] = [], []
            return
        hit = read_hit(ev, f)
        if hit:
            me["seen"] = [t for t in me.get("seen", []) if 0 <= at - t <= WINDOW] + [at]  # absorbed ones too
        if hit and hit[1] > hit[2]:  # not fully absorbed, and not after the killing blow
            who = "" if ev.startswith("ENV") else "Yourself" if f[1] == f[5] else "Another player" if f[1].startswith("Player-") \
                else f[2] if f[2] and f[2] != "nil" else "Something unseen"
            me["hits"] = [h for h in me["hits"] if 0 <= at - h[0] <= WINDOW] + [[at, f[1], who, *hit]]

    def _died(self, guid, name, me, at):
        hits = [h for h in me["hits"] if 0 <= at - h[0] <= WINDOW]
        if not hits or hits[-1][6] > 0 or at - hits[-1][0] > 1:
            return  # no killing blow: Feign Death, or a line is missing
        by = {}
        for _, _, who, what, amount, over, *_ in hits:
            total, n = by.get((who, what), (0, 0))
            by[who, what] = total + amount - over, n + 1
        last, first = hits[-1], hits[0]
        mana = [h[8] for h in hits if h[6] > 0]  # the killing blow already shows none left
        dry = bool(mana) and 0 <= mana[-1] < DRY
        fails = [x for x in me["fails"] if 0 <= at - x[0] <= WINDOW]
        no_mana = {s for _, s, why, *_ in fails if why == "Not enough mana"}
        waiting = {s for _, s, *_ in fails}  # tried and refused, whatever the reason
        for s, (others, secs) in LOCKS.items():
            if at - me["used"].get(s, -1e9) < secs + FAIR:
                waiting |= set(others)
        ready, used = [], []
        for s, cd in COOLDOWNS.items():
            ago = at - me["used"][s] if s in me["used"] else None
            if ago is None:
                continue
            if 0 <= ago <= WINDOW + 5:
                used.append([s, round(ago)])
            elif ago - cd >= FAIR and ago < FORGET and s not in waiting and not (s == POTION and at - first[0] < QUICK) \
                    and not (dry and s != POTION):
                ready.append(s)
        for key, name in (("mana", "Mana Potion"), ("gem", "Mana gem"), ("Healthstone", "Healthstone"), ("bandage", "Bandage")):
            if 0 <= at - me["used"].get(key, -1e9) <= WINDOW + 5:
                used.append([name, round(at - me["used"][key])])
        tried = {x[3] for x in fails if len(x) > 3}
        held = sorted({why.rsplit(" ", 1)[1] for _, _, why, *_ in fails
                       if re.fullmatch(r"Can't do that while (stunned|silenced|feared|asleep|charmed)", why)})
        seen = me.get("seen", [])
        # a bandage needs a quiet moment while hurt, and only counts if you've used one before
        calm = "bandage" in me["used"] and not set(held) - {"silenced"} and any(
            h[6] < h[7] * 0.8 and at - h[0] >= consumables.CALM and not any(0 < t - h[0] < consumables.CALM for t in seen)
            for h in hits)
        free = [g for g in self.items(guid).free(at) if g not in tried and (calm or g != "bandage")] \
            if at - first[0] >= QUICK else []
        ch = self.chars.setdefault(guid, {"name": name, "days": {}})
        deaths = ch.setdefault("deaths", {})
        deaths[when(at)] = {
            "who": last[2], "what": last[3], "hit": last[4], "from": min(first[7], first[6] + first[4] - first[5]), "max": first[7],
            "secs": round(at - first[0], 1), "enemies": len({h[1] for h in hits if h[2] and h[1] != guid}),
            "by": [[who, what, *v] for (who, what), v in sorted(by.items(), key=lambda x: (-x[1][0], x[0]))],
            "held": held,
            "dry": dry, "no_mana": sorted(no_mana),
            "ready": ready, "used": sorted(used, key=lambda x: x[1]),
            "free": free, "bags": None,
            "broken": self._broken(me, hits, at)}
        for old in sorted(deaths)[:-KEPT]:
            del deaths[old]


    @staticmethod
    def _broken(me, hits, at):
        """Your last crowd control that broke, if that mob then hit you:
        [[spell, mob, seconds it held, who, with what, seconds before the death]]"""
        found = [b for b in me.pop("broken", []) if 0 <= at - b[0] <= WINDOW and any(h[1] == b[1] and h[0] >= b[0] for h in hits)]
        return [[*b[2:], round(at - b[0], 1)] for b in found[-1:]]


# ---------------------------------------------------------------- in words
def _source(who, what):
    return f"{who} ({what})" if who else what  # falling, fire and drowning have no "who"


def title(d):
    """One line for a death: when, and what landed the killing blow."""
    t = datetime.datetime.strptime(d["at"], "%Y-%m-%d %H:%M:%S")
    text = f"{t:%b} {t.day}, {t.hour % 12 or 12}:{t:%M %p}: {_source(d['who'], d['what'])}"
    if d["enemies"] > 1:
        text += f", {d['enemies']} enemies"
    return text + "".join(f", {x}" for x in d["held"])


def _secs(n):
    return f"{n:g} second{'' if n == 1 else 's'}"


def _broke(spell, mob, held, who, what, before):
    by = f" by your {what}" if who == "your" else f" by {who} ({what})" if who else ""
    return (f"Your {spell} on {mob} was broken {f'after {_secs(held)}' if held >= 0.1 else 'right away'}{by}, "
            f"{f'{_secs(before)} before' if before >= 0.1 else 'right before'} you died.")


def body(d):
    """The recap as lines of plain text."""
    before = "right before the killing blow" if d["secs"] < 0.1 else \
        f"{d['secs']:g} second{'' if d['secs'] == 1 else 's'} before you died"
    out = [f"You had {d['from']:,} of {d['max']:,} health {before}."]
    if d["held"]:
        out.append(f"You were {' and '.join(d['held'])} for part of it.")
    if d["dry"]:
        out.append("You were almost out of mana.")
    out += [_broke(*b) for b in d["broken"]]
    out += ["", "What hit you:"]
    for who, what, total, n in d["by"]:
        last = ", with the killing blow" if (who, what) == (d["who"], d["what"]) else ""
        out.append(f"  {_source(who, what)}: {total:,} in {n} hit{'' if n == 1 else 's'}{last}")
    more = []
    if d["used"]:
        more.append("Used: " + ", ".join(f"{s} ({n:g} s before)" for s, n in d["used"]))
    if d["no_mana"]:
        more.append("Not enough mana for: " + ", ".join(d["no_mana"]))
    if ready(d):
        more.append("Looked ready: " + ", ".join(s + " (if you had one)" * (s == POTION) for s in ready(d)))
    if d["bags"]:
        more.append("In your bags (looked ready): " + consumables.listed(d["bags"])
                    + " (no damage for 8 seconds)" * (d["bags"][-1][2] == "bandage"))
    return "\n".join(out + [""] * bool(more) + more)


def ready(d):
    """Spells that looked ready. When the addon knows your bags, they answer for the potion."""
    return [s for s in d["ready"] if s != POTION or d["bags"] is None]


def often_ready(found):
    """What looked ready in several of these deaths, most often first; "" if nothing did."""
    count = {}
    for d in found:
        potion = bool(d["bags"])
        for s in ready(d) + ["a healing item in your bags"] * potion:
            count[s] = count.get(s, 0) + 1
    top = [f"{s} in {n}" for s, n in sorted(count.items(), key=lambda x: (-x[1], x[0])) if n >= 2]
    return f"Looked ready in your last {len(found)} deaths: {', '.join(top)}." if top else ""


def is_date(at):
    """True for text like "2026-12-19 20:01:02"."""
    try:
        return at == datetime.datetime.strptime(at, "%Y-%m-%d %H:%M:%S").strftime("%Y-%m-%d %H:%M:%S")
    except (TypeError, ValueError):
        return False


def sound(deaths):
    """True if this looks like recaps (they can come from a shared file)."""
    text = lambda v: isinstance(v, str)
    num = lambda v: type(v) in (int, float) and 0 <= v < 1e9
    rows = lambda v, *kinds: isinstance(v, list) and all(
        isinstance(r, list) and len(r) == len(kinds) and all(k(x) for k, x in zip(kinds, r)) for r in v)
    texts = lambda v: isinstance(v, list) and all(text(x) for x in v)
    kinds = {"who": text, "what": text, "hit": num, "from": num, "max": num, "secs": num, "enemies": num,
             "by": lambda v: rows(v, text, text, num, num), "held": texts, "dry": lambda v: isinstance(v, bool),
             "no_mana": texts, "ready": texts, "free": consumables.sound_free, "bags": consumables.sound_items, "used": lambda v: rows(v, text, num),
             "broken": lambda v: rows(v, text, text, num, text, text, num)}

    return isinstance(deaths, dict) and all(
        is_date(at) and isinstance(d, dict) and set(d) == set(kinds)
        and all(ok(d[k]) for k, ok in kinds.items()) for at, d in deaths.items())
