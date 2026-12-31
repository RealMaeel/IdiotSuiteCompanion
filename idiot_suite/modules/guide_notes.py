"""Leveling guide: the local LLM judges quests the guide sent the player to and the player gave up.

Idiot Leveling notes where play went against the guide (Learn.lua) and puts right by itself what can be calculated: a place
that was wrong, a quest that was quicker than thought, or the same thing seen on two characters. A quest dropped once could
also be a matter of taste. The LLM reads its text and says what kind of quest it is; all but ordinary ones are bad for leveling alone. It can't name a quest or a change of its own, and the addon only
uses an answer that fits both what happened and the quest data.
"""
import re
import time

from .gear_advice import chat

OUT = "GuideFixes.lua"
MOST = 40        # quests asked about, the newest first
READY = True      # phi4-mini sorted 40 of 40 made-up quests right in tests/try_guide_notes_llm.py, a plain rule 31

KINDS = {"ordinary": "kill a few monsters, collect or deliver a few things, talk to someone, use something",
         "rare": "find something that is rare or that few monsters carry",
         "strong": "beat a boss, an elite or something so mighty that one player needs help",
         "dungeon": "go into a dungeon, or a keep or fortress full of elites",
         "escort": "walk with someone and keep them alive, or hold out against waves of attackers"}
MANY = 25        # this many of something is a long job: counted here, not by the model
SYSTEM = ("You sort World of Warcraft quests by what they ask the player to do. Answer with one kind.\n"
          + "\n".join(f"{k}: {v}" for k, v in KINDS.items())
          + """
Most quests are ordinary. Choose another kind only when the text says so.
Examples:
"Kill 7 Plains Boars." ordinary
"Take this parcel to Innkeeper Hale." ordinary
"Kill the poacher Dunn and bring me his knife." ordinary
"Hardly any of the crabs has a Black Pearl. Find one." rare
"Gather allies and slay the giant Morg." strong
"Walk with Brother Ames to the chapel and see that he gets there alive." escort""")
SCHEMA = {"type": "object", "required": ["kind"], "properties": {"kind": {"type": "string", "enum": list(KINDS)}}}


def _num(v, high=1e6):
    return min(max(float(v), 0.0), high) if isinstance(v, (int, float)) and not isinstance(v, bool) and v == v else 0.0


def _text(v, most):
    """Words from the game, without anything that could look like more prompt."""
    return "".join(c for c in v if c.isalnum() or c in " ',.%()-")[:most] if isinstance(v, str) else ""


def unclear(learn):
    """The quests dropped on one character only, as checked facts, newest first."""
    seen = {}
    for notes in (learn.values() if isinstance(learn, dict) else ()):
        for qid, r in (notes.items() if isinstance(notes, dict) else ()):
            if isinstance(r, dict) and _num(qid) and r.get("dropped") is True and _text(r.get("name"), 80) and _text(r.get("text"), 300):
                seen.setdefault(int(qid), []).append(r)
    out = [{"id": qid, "name": _text(notes[0]["name"], 80), "text": _text(notes[0]["text"], 300), "at": _num(notes[0].get("at"), 1e11)}
           for qid, notes in seen.items() if len(notes) == 1]      # two characters: the addon is certain by itself
    return sorted(out, key=lambda n: (-n["at"], n["id"]))[:MOST]


def question(n):
    return f"Quest: {n['name']}\nText: {n['text']}"


def decide(llm, n):
    """True when the guide should leave the quest out from now on."""
    if any(int(x) >= MANY for x in re.findall(r"\d+", n["text"][:300])):
        return True
    kind = chat(llm, SYSTEM, question(n), SCHEMA).get("kind")
    if kind not in KINDS:
        raise ValueError("The model didn't choose one of the kinds.")
    return kind != "ordinary"


def fixes_lua(fixes, words=(), reads=False):
    """fixes: {quest ID as text: {"say": True to leave it out}}; words: {key of a note: which entry of the step's menu it means};
    reads: can the model read notes? Without that the addon doesn't offer to type any."""
    lines = ["-- Written by the Idiot Suite Companion: quests you dropped that the local AI found bad for leveling alone.",
             "-- Read at login or /reload; Idiot Leveling checks each against the quest data.",
             f"IdiotLeveling_Fixes = {{ format = 1, generated = {int(time.time())}, reads = {str(reads).lower()}, quests = {{"]
    for qid in sorted(fixes, key=int):
        if fixes[qid]["say"]:
            lines.append(f'  [{int(qid)}] = "leave",')
    lines.append("}, notes = {")
    lines += [f'  ["{key}"] = "{words[key]}",' for key in sorted(words)]      # both come from fixed lists or patterns
    return "\n".join(lines + ["} }", ""])
