"""Leveling guide: the local LLM picks the next zone out of the good ones Idiot Leveling worked out.

The addon does the arithmetic (quests, trips, mobs, gear) and saves up to five zones that are all good for the
character, with plain facts about each. Zones that are clearly worse are taken out here too (close_calls), so the LLM
only decides what is close, and only when it gives the same answer whichever zone it reads first. It chooses a zone
from that list, and which of the listed reasons speak for it. It can't name a zone, an item or a reason of its own, and the addon checks the pick against its own
calculation again before using it. Without the LLM the guide uses the calculation alone.

Its other jobs are guide_notes.py, quests that were dropped once, and guide_words.py, notes the player typed about a step.

Input: IdiotLeveling's saved data. Output: IdiotLeveling\\GuidePicks.lua and GuideFixes.lua.
"""
import json
import os
import re
import time

from ..core import addons, atomic, choices, paths
from ..core.module import Module, RunResult
from .gear_advice import chat
from . import guide_notes as N
from . import guide_words as W
from .shared import read_saved

OUT = "GuidePicks.lua"
KEEP_DAYS = 30
READY = False    # off until a model has done well in tests/try_guide_llm.py; the guide uses its own calculation meanwhile
STYLES = {"caster": "a caster who fights with {school} spells", "melee": "a melee fighter", "ranged": "a ranged fighter"}
REASONS = {"xp": "most XP an hour", "long": "enough quests for a long stay", "near": "close by",
           "rewards": "quest rewards that are upgrades", "easy": "no mobs that are bad for this class"}

SYSTEM = """You help a World of Warcraft player choose the next zone to level in. Every zone on the list is possible.
Weigh, in this order:
1. Few mobs that are bad for the class. More than 20% is a real problem.
2. XP an hour. Zones within 10% of each other count as equal.
3. Gear upgrades from quests. They decide between zones with about equal XP.
4. A short trip and enough quests to stay a while.
Answer with the letter of one zone, and the one or two reasons that count most for it. Take reasons only from that zone's own list."""


def _num(v, low=0.0, high=1e9):
    return min(max(float(v), low), high) if isinstance(v, (int, float)) and not isinstance(v, bool) else 0.0


def _text(v, most=60):
    """A name from the game, without anything that could look like more prompt."""
    return re.sub(r"[^\w' ,.%()-]", "", v)[:most] if isinstance(v, str) else ""


def _list(v):
    return list(v) if isinstance(v, list) else [v[k] for k in sorted(v, key=str)] if isinstance(v, dict) else []


def read_character(c):
    """What the addon saved for one character, checked; None if there is nothing to choose between."""
    if not isinstance(c, dict):
        return None
    zones = []
    for o in _list(c.get("options"))[:5]:
        if isinstance(o, dict) and _num(o.get("zone")) and _text(o.get("name")):
            zones.append({"zone": int(_num(o["zone"])), "name": _text(o["name"]), "xp": round(_num(o.get("xp"))),
                          "levels": round(_num(o.get("levels"), 0, 60), 1), "trip": round(_num(o.get("trip"), 0, 600)),
                          "bad": round(_num(o.get("bad"), 0, 100)),
                          "upgrades": [_text(u) for u in _list(o.get("upgrades"))[:4] if _text(u)],
                          "reasons": [r for r in _list(o.get("reasons")) if r in REASONS]})
    if len(zones) < 2 or not _num(c.get("level")):
        return None
    return {"class": _text(c.get("class"), 20).lower(), "level": int(_num(c["level"], 1, 60)), "at": _num(c.get("at"), 0, 1e11),
            "style": c.get("style") if c.get("style") in STYLES else "melee", "school": _text(c.get("school"), 12), "zones": zones}


def close_calls(zones):
    """The zones that are worth a second opinion: few bad mobs if there is such a zone, and about the best XP of those."""
    calm = [z for z in zones if z["bad"] <= 20] or zones
    most = max(z["xp"] for z in calm)
    return [z for z in calm if z["xp"] >= 0.9 * most]


def question(c):
    """The facts as the model gets them. Zones are lettered A, B, C in the order given."""
    most = max(z["xp"] for z in c["zones"]) or 1
    lines = [f"Level {c['level']} {c['class']}, {STYLES[c['style']].format(school=c['school'])}."]
    for letter, z in zip("ABCDE", c["zones"]):
        up = ", ".join(z["upgrades"]) or "none"
        lines.append(f"{letter}: {z['name']}. XP an hour: {round(100 * z['xp'] / most)}% of the best. Mobs bad for this class: "
                     f"{z['bad']}%. Upgrades: {up}. Trip: {z['trip']} minutes. Quests for {z['levels']:g} levels. "
                     f"Reasons: {', '.join(z['reasons']) or 'none'}.")
    return "\n".join(lines)


def schema(c):
    return {"type": "object", "required": ["zone", "why"], "properties": {
        "zone": {"type": "string", "enum": list("ABCDE"[:len(c["zones"])])},
        "why": {"type": "array", "maxItems": 2, "items": {"type": "string", "enum": list(REASONS)}}}}


def ask(llm, c):
    """The model's answer: (index of the zone, reasons as given). Raises ValueError for anything off the lists."""
    raw = chat(llm, SYSTEM, question(c), schema(c))
    letter = raw.get("zone")
    if not isinstance(letter, str) or len(letter) != 1 or letter not in "ABCDE"[:len(c["zones"])]:
        raise ValueError("The model didn't choose one of the zones.")
    why = raw.get("why")
    return "ABCDE".index(letter), [w for w in dict.fromkeys(why if isinstance(why, list) else []) if w in REASONS]


def true_reasons(zone, why):
    return [w for w in why if w in zone["reasons"]]


def decide(llm, c):
    """(zone, its true reasons), or None when the model isn't sure. A small model leans towards what it reads first, so
    it is asked once with each zone first, and only a zone it picks every time counts."""
    zones, chosen, why = c["zones"], None, []
    for turn in range(len(zones)):
        order = zones[turn:] + zones[:turn]
        at, said = ask(llm, {**c, "zones": order})
        if chosen is not None and order[at]["zone"] != chosen["zone"]:
            return None
        chosen = order[at]
        why += true_reasons(chosen, said)
    return chosen, sorted(dict.fromkeys(why), key=lambda w: -why.count(w))[:2]


def picks_lua(picks):
    lines = ["-- Written by the Idiot Suite Companion: the zone the local AI picked for each character, out of the ones",
             "-- Idiot Leveling worked out. Read at login or /reload.",
             f"IdiotLeveling_Picks = {{ format = 1, generated = {int(time.time())}, chars = {{"]
    for guid, p in sorted(picks.items()):
        if not p["zone"]:
            continue
        body = {"level": p["level"], "zone": p["zone"], "why": p["why"]}
        lines.append(f"  [{choices.lua(guid)}] = {choices.lua(body)},")
    return "\n".join(lines + ["} }", ""])


class Guide(Module):
    id = "guide"
    name = "Leveling Guide"
    addon = "IdiotLeveling"
    needs_llm = True
    llm_part = "guide"
    listed = False               # its one switch is in the game
    run_while_wow_open = True    # saved data is written at logout or /reload, and the picks are only read then

    def inactive_reason(self, ctx):
        return super().inactive_reason(ctx) if READY or N.READY or W.ready(ctx.settings.llm) else "Not in use yet."

    def _saved(self, ctx):
        found = [p for p in paths.saved_variables(ctx.wow_dir, ctx.settings.get("account"), self.addon + ".lua") if os.path.isfile(p)]
        return max(found, key=os.path.getmtime) if found else ""

    def _signature(self, ctx):
        p = self._saved(ctx)
        return [p, os.stat(p).st_mtime_ns if p else 0, ctx.settings.llm.get("model")]

    def needs_run(self, ctx, playing=False):
        sig = self._signature(ctx)
        return bool(sig[0]) and self.state(ctx).get("signature") != sig

    def _notes(self, ctx, st, db):
        """Has the unclear quests judged and writes GuideFixes.lua. Returns how many corrections are new."""
        old, now = st.get("fixes") or {}, {}
        on = isinstance(db, dict) and db.get("guide") is not False
        read, words, reads = st.get("words") or {}, {}, W.ready(ctx.settings.llm)
        for note in W.waiting(db.get("notes") if on and reads else None):
            words[note["key"]] = read.get(note["key"]) or W.read(ctx.settings.llm, note)
        for note in N.unclear(db.get("learn") if on and N.READY else None):
            facts = json.dumps([ctx.settings.llm.get("model"), note], sort_keys=True)
            was = old.get(str(note["id"])) or {}
            if was.get("facts") != facts:
                was = {"facts": facts, "say": N.decide(ctx.settings.llm, note)}
            now[str(note["id"])] = was
        if now != old or words != read or reads != bool(st.get("reads")):
            with addons.LOCK:
                atomic.write_text(os.path.join(paths.addon_dir(ctx.wow_dir, self.addon), N.OUT), N.fixes_lua(now, words, reads))
            st.set("fixes", now)
            st.set("words", words)
            st.set("reads", reads)
        return (sum(1 for k, v in now.items() if v["say"] and (old.get(k) or {}).get("say") != v["say"])
                + sum(1 for k, v in words.items() if v != "other" and k not in read))

    def run(self, ctx):
        st, say, sig = self.state(ctx), ctx.say(self.id), self._signature(ctx)
        db = read_saved(sig[0], "IdiotPrepDB") if sig[0] else None
        if N.READY or W.ready(ctx.settings.llm):
            try:
                fixed = self._notes(ctx, st, db)
            except (OSError, ValueError) as ex:
                return RunResult(False, f"The local LLM didn't get through your quests and notes ({ex}). The guide uses its own rules.")
            if fixed:
                say(f"Corrected the leveling guide for {fixed} quest{'' if fixed == 1 else 's'}, from how you played. It's used at your next login or /reload.")
        if not READY:
            st.set("signature", sig)
            return RunResult(True, "Looked at the quests where you didn't follow the guide.")
        chars = db.get("guides") if isinstance(db, dict) and db.get("guide") is not False else None
        old, picks, asked = st.get("picks") or {}, {}, 0
        for guid, raw in (chars.items() if isinstance(chars, dict) else ()):
            c = read_character(raw)
            if not c or not isinstance(guid, str) or c["at"] < time.time() - KEEP_DAYS * 86400:
                continue
            c["zones"] = close_calls(c["zones"])
            if len(c["zones"]) < 2:      # one is clearly best: the addon's calculation is enough
                continue
            facts = json.dumps([ctx.settings.llm.get("model"), {k: v for k, v in c.items() if k != "at"}], sort_keys=True)
            if (old.get(guid) or {}).get("facts") == facts:
                picks[guid] = old[guid]
                continue
            try:
                sure = decide(ctx.settings.llm, c)
            except (OSError, ValueError) as ex:   # try again next time; the guide goes on with its own calculation
                return RunResult(False, f"The local LLM didn't pick a zone ({ex}). The guide uses its own calculation.")
            picks[guid] = {"facts": facts, "level": c["level"], "zone": sure[0]["zone"] if sure else 0, "why": sure[1] if sure else []}
            asked += bool(sure)
        if picks != old:
            with addons.LOCK:
                atomic.write_text(os.path.join(paths.addon_dir(ctx.wow_dir, self.addon), OUT), picks_lua(picks))
            st.set("picks", picks)
        st.set("signature", sig)
        if asked:
            say(f"Picked the next zone for {asked} character{'' if asked == 1 else 's'}. It shows in the leveling guide at your next login or /reload.")
        return RunResult(True, f"Picked a zone for {sum(bool(p['zone']) for p in picks.values())} character(s)." if picks else "Nothing to choose between.")
