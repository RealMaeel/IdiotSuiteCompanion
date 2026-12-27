"""Play tips module: counts what went wrong with your own casts and suggests macros.

Reads the same combat logs as Mob Stats, each with its own saved position. The app does all the counting,
and every macro comes from a fixed template below, so nothing here is written by an LLM. The optional LLM
only reads a typed question into fixed choices (see read_question); the answer comes from the counts.

The log shows finished casts, failed casts and the game's reason. It doesn't show key presses, macros used
or the current target, so no tip claims to know those.
"""
import csv
import datetime
import difflib
import glob
import json
import os
import re
import time
import urllib.request

from ..core import atomic, llm, logs, paths, wowproc
from ..core.module import Module, RunResult
from ..vendor.mobstats_core import FRIENDLY, MINE, TYPE_PLAYER, flags, seconds
from .mobstats import LOG_GLOB

DAYS_USED = 10    # tips look at the last days you played, so fixed habits drop off
DAYS_KEPT = 30
EVENTS = ("SPELL_CAST_SUCCESS", "SPELL_CAST_START", "SPELL_CAST_FAILED", "SPELL_DAMAGE", "SPELL_INTERRUPT",
          "UNIT_DIED", "PARTY_KILL")
HOSTILE = 0x40
CLOSE = 0.5       # seconds: a mob's death or an enemy's interrupt this near a stopped cast explains it

MAGE_SPELLS = {"Arcane Missiles", "Arcane Blast", "Fireball", "Frostbolt", "Fire Blast", "Arcane Intellect",
               "Conjure Water", "Conjure Food", "Frost Nova", "Blink", "Polymorph"}
PROCS = {"Missile Barrage"}          # logged like casts, but they go off by themselves
GROUND = ("Blizzard", "Flamestrike")
FOCUS = ("Polymorph", "Counterspell")
CHANNELS = ("Arcane Missiles", "Blizzard", "Evocation")
NO_TARGET = ("No target", "You have no target", "Invalid target", "Your target is dead")


# ---------------------------------------------------------------- counting
class Counter:
    """Adds combat log lines to chars: {guid: {"name", "days": {"2026-12-27": counts}}}."""

    def __init__(self, chars):
        self.chars = chars
        self.fought = {}     # mob GUID -> when you last damaged it
        self.deaths = []     # recent deaths of mobs you were fighting
        self.kicks = []      # recent enemy interrupts on you: (time, your GUID)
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
        ts = seconds(stamp)
        if ev in ("UNIT_DIED", "PARTY_KILL"):
            if abs(ts - self.fought.get(f[5], -99)) < 10:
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
            return
        spell = f[10]
        if ev == "SPELL_INTERRUPT" or not spell or spell == "nil":
            return
        c = self._day(f[1], f[2], stamp)
        if ev == "SPELL_CAST_START":
            self._add(c, "started", spell)
        elif ev == "SPELL_CAST_SUCCESS":
            if spell in PROCS:
                return
            self._add(c, "cast", spell)
            to = flags(f[7])
            if to & TYPE_PLAYER and to & FRIENDLY and f[5] != f[1]:
                self._add(c, "on_friend", spell)
            elif to & HOSTILE:
                self._add(c, "on_enemy", spell)
        elif len(f) > 12:
            why = c.setdefault("failed", {}).setdefault(spell, {})
            why[f[12]] = why.get(f[12], 0) + 1
            if f[12] == "Interrupted":
                if any(g == f[1] and abs(ts - t) <= CLOSE for t, g in self.kicks):
                    self._add(c, "kicked", spell)
                elif any(abs(ts - t) <= CLOSE for t in self.deaths):
                    self._add(c, "died", spell)
                else:
                    self.open = [o for o in self.open if abs(ts - o[0]) <= CLOSE] + [(ts, f[1], c, spell)]

    def _explain(self, cause, ts, guid=None):
        rest = []
        for o in self.open:
            if 0 <= ts - o[0] <= CLOSE and guid in (None, o[1]):
                self._add(o[2], cause, o[3])
            else:
                rest.append(o)
        self.open = rest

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
    out = {k: {} for k in ("cast", "started", "on_friend", "on_enemy", "kicked", "died", "failed")}
    days = sorted(ch.get("days", {}))[-DAYS_USED:]
    for day in days:
        for kind, spells in ch["days"][day].items():
            for spell, v in spells.items():
                if kind == "failed":
                    why = out["failed"].setdefault(spell, {})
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


def tips(t, bodies=()):
    """Tips for one character, most useful first. t: totals(). bodies: macro_bodies()."""
    out = []
    failed = lambda s, *why: sum(t["failed"].get(s, {}).get(w, 0) for w in why)
    every = lambda *why: sum(failed(s, *why) for s in t["failed"])

    # stopped casts
    for s in t["failed"]:
        n, starts = failed(s, "Interrupted"), t["started"].get(s, 0)
        if s in PROCS or n < 5 or not starts or n / starts < 0.15 or not t["on_enemy"].get(s):
            continue
        died, kicked = t["died"].get(s, 0), t["kicked"].get(s, 0)
        rest = n - died - kicked
        known = [x for x in (died and f"{died} as something you were fighting died",
                             kicked and f"{kicked} to an enemy interrupt") if x]
        seen = f"{s} was stopped {times(n)} out of {starts} started casts."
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
            out.append(_tip(f"target:{s}", f"{s} without a living target",
                            f"{s} failed {times(n)} because the target was missing, dead or not an enemy.",
                            "This macro picks the nearest enemy first, but only when you have no living enemy "
                            "targeted. Careful near mobs you don't want to pull.",
                            f"#showtooltip {s}\n/targetenemy [noexists][noharm][dead]\n/cast {s}", n * 2))

    # helpful spells on other players
    for s, n in t["on_friend"].items():
        if n >= 5 and not has_macro(bodies, s, "@mouseover"):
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
                        "Idiot Check - Range shows when you're close enough.", weight=far))

    if is_mage(t):
        out += mage_tips(t, bodies, failed, every)
    out.sort(key=lambda x: (-x["weight"], x["id"]))
    return out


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
        out.append(_tip(f"channel:{s}", f"Keep {s} from restarting", f"{s} failed {times(n)} because it wasn't ready yet.",
                        "Casting it again while it's still firing can restart it and waste the missiles that are "
                        "left. This macro does nothing until the missiles are done.",
                        f"#showtooltip {s}\n/cast [nochanneling:{s}] {s}", n))
    n = every("Not enough mana")
    if n >= 5:
        evo = t["cast"].get("Evocation", 0)
        used = f"Evocation was used {times(evo)}." if evo else "Evocation wasn't used at all."
        out.append(_tip("mana", "Running out of mana", f"{n} casts failed for lack of mana. {used}",
                        "If you have Evocation or a mana gem, use it before you run dry.", weight=n))
    return out


# ---------------------------------------------------------------- questions (optional LLM)
TOPICS = {
    "stopped": "casts that were interrupted, cancelled or didn't finish",
    "failed": "casts that failed, gave an error, weren't ready, were out of range or didn't go off",
    "used": "how often a spell was cast, or which spells are used most",
    "macro": "asking for a macro or a keybind trick",
    "improve": "what to do better with the spells they cast, general advice on their play",
    "other": "anything else: damage numbers, gear, talents, leveling, bosses, other players, how the game works",
}


CLEAR = (  # words that settle the topic without the LLM; the first match wins
    ("macro", r"macros?|mouse ?over|keybinds?|bind"),
    ("other", r"dps|damage|talents?|gear|staff|wand|sword|trinket|boss|quest|gold|healer|tank"),
    ("stopped", r"interrupt\w*|cancel\w*|stop(s|ped|ping)?|finish\w*"),
    ("failed", r"fail\w*|errors?|out of range|not ready|not enough mana|too far"),
)
EXAMPLES = (("why do my casts get cut off", "stopped"), ("it says I can't do that yet", "failed"),
            ("nothing happens when I press it", "failed"), ("do I use my cooldowns enough", "used"),
            ("which spell do I rely on", "used"), ("one button for two spells", "macro"),
            ("what mistakes do I make", "improve"), ("how do I get better at this", "improve"),
            ("is spirit a good stat", "other"), ("where can I buy a mount", "other"),
            ("is my guild any good", "other"), ("what level should I be for the next zone", "other"))


def clear_topic(question):
    for topic, words in CLEAR:
        if re.search(rf"\b({words})\b", question.lower()):
            return topic
    return ""


def named_spell(question, spells):
    """The spell a question names ('' if none), allowing plurals and small typos. Done here and not by the
    LLM, because phi4-mini names spells the player never mentioned."""
    words = re.findall(r"[a-z']+", question.lower())
    best, score = "", 0.86
    for s in sorted(spells, key=lambda x: (-len(x), x)):  # the longest name wins a tie
        n = len(s.split())
        for i in range(len(words) - n + 1):
            said = " ".join(words[i:i + n])
            r = 1.0 if said in (s.lower(), s.lower() + "s") else difflib.SequenceMatcher(None, said, s.lower()).ratio()
            if r > score:
                best, score = s, r
    return best


def read_question(question, spells, url, model, keep_alive="1m", timeout=60):
    """Which spell and topic a question is about: (spell or '', topic). Clear words settle the topic; the
    local LLM picks it for the rest, from fixed choices, as phi4-mini makes things up when it writes answers."""
    if not llm.is_local_url(url):
        raise ValueError("The companion only talks to an Ollama on this PC.")
    topic = clear_topic(question)
    if topic:
        return named_spell(question, spells), topic
    schema = {"type": "object", "required": ["topic"], "properties": {
        "topic": {"type": "string", "enum": list(TOPICS)}}}
    system = ("You sort a World of Warcraft player's question about their own play. Reply with JSON only.\n"
              "topic: one of these:\n" + "\n".join(f"- {k}: {v}" for k, v in TOPICS.items()))
    shots = []
    for q, a in EXAMPLES:
        shots += [{"role": "user", "content": q}, {"role": "assistant", "content": json.dumps({"topic": a})}]
    body = {"model": model, "stream": False, "format": schema, "keep_alive": keep_alive,
            "options": {"temperature": 0, "num_ctx": 4096},
            "messages": [{"role": "system", "content": system}, *shots, {"role": "user", "content": question[:500]}]}
    req = urllib.request.Request(url.rstrip("/") + "/api/chat", data=json.dumps(body).encode("utf-8"),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        got = json.loads(json.loads(r.read().decode("utf-8"))["message"]["content"])
    topic = got.get("topic")
    return named_spell(question, spells), (topic if topic in TOPICS else "other")


def answer(t, found, spell, topic):
    """The answer to a sorted question, only from the counts and the tips."""
    if topic == "other":
        return ("The combat log counts can't answer that. Try asking about casts that failed or stopped, how "
                "often you use a spell, or a macro.")
    mine = [x for x in found if not spell or x["id"].endswith(":" + spell)]
    if topic == "macro":
        mine = [x for x in mine if x["macro"]]
        if not mine:
            return f"No macro to suggest{' for ' + spell if spell else ''} from your log."
    if topic in ("macro", "improve"):
        if not mine:
            return f"Nothing stands out{' about ' + spell if spell else ''} in your log."
        return "\n\n".join(f"{x['title']}. {x['seen']} {x['try']}" + (f"\n{x['macro']}" if x["macro"] else "")
                           for x in mine[:3])
    if topic == "used":
        if spell:
            return f"You cast {spell} {times(t['cast'].get(spell, 0))}." if t["cast"].get(spell) else \
                f"The log shows no finished casts of {spell}."
        top = sorted(t["cast"].items(), key=lambda kv: (-kv[1], kv[0]))[:5]
        return "Your most used: " + ", ".join(f"{s} ({n})" for s, n in top) + "."
    counts = {}
    for s, why in t["failed"].items():
        if spell and s != spell:
            continue
        for reason, n in why.items():
            if (reason == "Interrupted") == (topic == "stopped"):
                key = reason if spell else s if topic == "stopped" else f"{s}, {reason}"
                counts[key] = counts.get(key, 0) + n
    what = "stopped before finishing" if topic == "stopped" else "failed"
    if not counts:
        return f"The log shows no {spell + ' ' if spell else ''}casts that {what}."
    total = sum(counts.values())
    text = f"{spell or 'Your casts'} {what} {times(total)}."
    if topic == "stopped":
        if spell:
            text += (f" {t['died'].get(spell, 0)} as something you were fighting died, "
                     f"{t['kicked'].get(spell, 0)} to an enemy interrupt. The log doesn't say why the rest stopped.")
            return text
    top = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[:5]
    return text + " Most often: " + "; ".join(f"{k} ({n})" for k, n in top) + "."


# ---------------------------------------------------------------- the module
class Play(Module):
    id = "play"
    name = "Play Tips"
    addon = "IdiotCheck_MobStats"  # it turns the combat log on; the tips also work with /combatlog alone

    def addon_installed(self, ctx):
        return bool(ctx.wow_dir)  # needs only the game's combat log, not one of our addons

    def data_path(self, ctx):
        return self.state(ctx).file("play.json")

    def data(self, ctx):
        return atomic.read_json(self.data_path(ctx))

    def log_files(self, ctx):
        return sorted(glob.glob(os.path.join(glob.escape(paths.logs_dir(ctx.wow_dir)), LOG_GLOB)),
                      key=lambda p: (os.path.getmtime(p), p))

    def needs_run(self, ctx, playing=False):
        offsets = self.data(ctx).get("offsets", {})
        if not any(logs.has_new(p, offsets.get(os.path.basename(p), 0)) for p in self.log_files(ctx)):
            return False
        if playing:
            mins = max(1, float(self.cfg(ctx).get("interval_minutes", 5)))
            return time.time() - float(self.state(ctx).get("last_run", 0) or 0) >= mins * 60
        return True

    def run(self, ctx):
        say = ctx.say(self.id)
        data = self.data(ctx)
        old = data.get("offsets", {})
        offsets, n = {}, 0
        chars = data.setdefault("chars", {})
        counter = Counter(chars)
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
        data["offsets"] = offsets  # files that are gone drop out
        atomic.write_json(self.data_path(ctx), data)
        if not files:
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
        chars = self.data(ctx).get("chars", {})
        order = sorted(chars, key=lambda g: (max(chars[g]["days"], default=""), chars[g]["name"]), reverse=True)
        return [(g, chars[g]["name"]) for g in order]

    def totals(self, ctx, guid):
        return totals(self.data(ctx).get("chars", {}).get(guid, {}))

    def tips(self, ctx, guid, hidden=False):
        """Tips still to show (hidden=False), or the ones the player hid."""
        ch = self.data(ctx).get("chars", {}).get(guid)
        if not ch:
            return []
        found = tips(totals(ch), macro_bodies(ctx.wow_dir, ctx.settings.get("account"), ch["name"]))
        gone = self.state(ctx).get("hidden", {}).get(guid, [])
        return [t for t in found if (t["id"] in gone) == hidden]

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

    def ask(self, ctx, guid, question):
        """Answer a typed question. Needs the LLM; raises OSError/ValueError if it can't be reached."""
        t = self.totals(ctx, guid)
        seen = set(t["cast"]) | set(t["failed"])
        cfg = ctx.settings.llm
        keep = "10s" if wowproc.forever_running(ctx.wow_dir) else cfg.get("keep_alive", "1m")  # give WoW its memory back
        spell, topic = read_question(question, sorted(seen), cfg.get("url", ""), cfg.get("model", "phi4-mini"),
                                     keep)
        return answer(t, self.tips(ctx, guid), spell, topic)
