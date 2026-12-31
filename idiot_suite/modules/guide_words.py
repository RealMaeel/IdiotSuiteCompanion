"""Leveling guide: the local LLM reads the notes a player typed about a step of the guide.

In the game a step has a menu of things that can be wrong with it, and "Something else..." for own words. The LLM says which entry
of that menu a note means, or that it's none of them. It can't do anything a click on the menu couldn't, and the addon tells the
player how the note was read and lets them undo it.
"""
import re

from .gear_advice import chat

MOST = 30
READY = False    # off until a model has done well in tests/try_guide_words_llm.py
KINDS = {"where": "the monster, item or person isn't at the place the guide shows, or is somewhere else",
         "here": "the player found it and is standing right at it now",
         "hard": "the fight is too difficult or deadly, needs a group or a higher level",
         "buffs": "the fight is fine or easy with world buffs, such as Rallying Cry, Warchief's Blessing or Songflower",
         "long": "it can be done but costs too much time: a rare drop, few of them, a long walk, crowded",
         "done": "the player has already finished this step or handed it in",
         "skip": "the player doesn't want to do it, without saying why",
         "other": "a question, a joke, praise, or anything about something else"}
SYSTEM = ("A World of Warcraft player follows a leveling guide and wrote a note about one step of it. Sort the note into one kind.\n"
          + "\n".join(f"{k}: {v}" for k, v in KINDS.items())
          + """
Examples:
"no boars around this spot" where
"theyre further south by the lake" where
"found him, right where im standing" here
"got wrecked three times" hard
"these are elites" hard
"no way a mage can do this" hard
"easy once i had world buffs" buffs
"been at it for half an hour and only one dropped" long
"i turned this in yesterday" done
"not interested" skip
"what does this item do" other""")
# "Too hard" for whom: said outright, so no model has to guess. Paladins, shamans, druids and hunters can be either.
_WHO = r"\b(?:for|as|on|a|my) (?:a |an |any |my |us |me as a )?(?:squishy |low |lowbie )?"
_CASTER = re.compile(_WHO + r"(?:casters?|clothies|clothie|mages?|warlocks?|locks?|priests?)\b", re.I)
_MELEE = re.compile(_WHO + r"(?:melee|warriors?|rogues?)\b", re.I)
SCHEMA = {"type": "object", "required": ["kind"], "properties": {"kind": {"type": "string", "enum": list(KINDS)}}}


def _line(v, most):
    """One line of plain text: colour codes and pictures of the game taken out, and nothing that could look like more prompt."""
    v = re.sub(r"\|T.*?\|t|\|c[0-9a-fA-F]{8}|\|r", "", v) if isinstance(v, str) else ""
    return " ".join("".join(c if c.isalnum() or c in ",.'!?%()/:-" else " " for c in v).split())[:most]


def waiting(notes):
    """The notes still in the saved data: [{key, step, said}]"""
    out = []
    for n in (notes if isinstance(notes, list) else notes.values() if isinstance(notes, dict) else ()):
        if isinstance(n, dict) and re.fullmatch(r"\d+:\d+:\d+", str(n.get("key"))) and _line(n.get("said"), 200):
            out.append({"key": n["key"], "step": _line(n.get("step"), 120), "said": _line(n["said"], 200)})
    return out[-MOST:]


def read(llm, n):
    """Which entry of the menu the note means, or "other"."""
    kind = chat(llm, SYSTEM, f"Step: {n['step']}\nNote: \"{n['said']}\"", SCHEMA).get("kind")
    if kind not in KINDS:
        raise ValueError("The model didn't choose one of the kinds.")
    if kind == "hard":
        caster, melee = _CASTER.search(n["said"]), _MELEE.search(n["said"])
        if bool(caster) != bool(melee):
            return "caster" if caster else "melee"
    return kind
