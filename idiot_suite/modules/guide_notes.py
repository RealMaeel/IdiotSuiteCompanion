"""Leveling guide: the local LLM judges quests the guide sent the player to and the player gave up.

Idiot Leveling notes where play went against the guide (Learn.lua) and puts right by itself what can be calculated: a place
that was wrong, a quest that was quicker than thought, or the same thing seen on two characters. A quest dropped once could
also be a matter of taste. The LLM reads its text and says whether it's a bad one for leveling alone. It can't name a quest or a change of its own, and the addon only
uses an answer that fits both what happened and the quest data.
"""
import time

from .gear_advice import chat

OUT = "GuideFixes.lua"
MOST = 40        # quests asked about, the newest first
READY = False    # off until a model has done well in tests/try_guide_notes_llm.py

SYSTEM = """You check a World of Warcraft leveling guide. The guide wants fast experience for a player who is alone.
It sent the player to a quest, and the player gave that quest up. Should the guide leave it out for the player's other characters?
yes: the quest's text shows something that makes it a bad quest for leveling alone: very many kills, a rare drop, a strong
boss or elite, a dungeon, a group, a long escort.
no: it's an ordinary quest, so the player probably only made room or changed plans."""
SCHEMA = {"type": "object", "required": ["leave_out"], "properties": {"leave_out": {"type": "string", "enum": ["yes", "no"]}}}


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
    said = chat(llm, SYSTEM, question(n), SCHEMA).get("leave_out")
    if said not in ("yes", "no"):
        raise ValueError("The model didn't answer yes or no.")
    return said == "yes"


def fixes_lua(fixes):
    """fixes: {quest ID as text: {"say": True to leave it out}}"""
    lines = ["-- Written by the Idiot Suite Companion: quests you dropped that the local AI found bad for leveling alone.",
             "-- Read at login or /reload; Idiot Leveling checks each against the quest data.",
             f"IdiotLeveling_Fixes = {{ format = 1, generated = {int(time.time())}, quests = {{"]
    for qid in sorted(fixes, key=int):
        if fixes[qid]["say"]:
            lines.append(f'  [{int(qid)}] = "leave",')
    return "\n".join(lines + ["} }", ""])
