"""Leveling guide: the local LLM reads the notes a player typed about a step of the guide.

In the game a step has a menu of things that can be wrong with it, and "Something else..." for own words. The LLM says which entry
of that menu a note means, or that it's none of them. It can't do anything a click on the menu couldn't, and the addon tells the
player how the note was read and lets them undo it.
"""
import re

from .gear_advice import chat

MOST = 30
# The models that did well in tests/try_guide_words_llm.py: on 42 notes that weren't used to word the question, qwen3.5:4b got 36 right and
# would have changed the wrong thing once (39 and 3 when asked only once). ministral-3:8b: 36 and 2. phi4-mini: 30 and 2, too few.
GOOD = {"qwen3.5:4b", "ministral-3:8b"}
# what the model chooses from: { its name for it: (entry of the menu, what it is) }
KINDS = {
    "wrong_place": ("where", 'the monster, item or person isn\'t there, or is somewhere else: "no boars around this spot", '
                             '"theyre further south by the lake", "arrow points the wrong way"'),
    "found_it": ("here", 'the player stands at the right place now: "found him, right where im standing", "this is the spot, im here"'),
    "too_dangerous": ("hard", 'the player dies, the fight is too strong, the enemies\' level is too high, or it needs a group: "got wrecked three times", '
                              '"these are elites", "no way a mage can do this", "im too low level", "not alone"'),
    "world_buffs": ("buffs", 'the note names world buffs and says the fight is fine or only possible with them, like Rallying Cry, Warchief\'s Blessing '
                             'or Songflower: "easy once i had world buffs"'),
    "too_slow": ("long", 'takes too much time: bad drops, slow respawns, too many players, a long walk: "half an hour and only one dropped", '
                         '"none left, others kill them all"'),
    "finished": ("done", 'already done, taken or handed in: "i turned this in yesterday", "got all of them"'),
    "unwanted": ("skip", 'the player doesn\'t want it: "not interested", "remove this"'),
    "nothing_wrong": ("other", 'a question, praise, a joke, or about something else than this step: "what does this item do", "who is this guy", '
                               '"cool", "back in 5", "my gear is broken"')}
LINES = [f"- {k}: {what}" for k, (_, what) in KINDS.items()]
SYSTEM = "A World of Warcraft player follows a leveling guide and wrote a note about one step of it. Sort the note into one kind.\n"
KIND = {"type": "string", "enum": list(KINDS)}
SCHEMA = {"type": "object", "required": ["kind"], "properties": {"kind": KIND}}
SLOW_SCHEMA = {"type": "object", "required": ["means", "kind"], "properties": {"means": {"type": "string", "maxLength": 80}, "kind": KIND}}
# Models take "above me" for a place
_LEVELS = re.compile(r"\blevels? (?:above|over|higher)|\bhigher level\b|\btoo low level\b", re.I)
# "Too hard" for whom: said outright, so no model has to guess. Paladins, shamans, druids and hunters can be either.
_WHO = r"\b(?:for|as|on|a|my) (?:a |an |any |my |us |me as a )?(?:squishy |low |lowbie )?"
_CASTER = re.compile(_WHO + r"(?:casters?|clothies|clothie|mages?|warlocks?|locks?|priests?)\b", re.I)
_MELEE = re.compile(_WHO + r"(?:melee|warriors?|rogues?)\b", re.I)


def ready(llm):
    """Can the model that is chosen now read notes?"""
    return str(llm.get("model") or "").strip().lower().removesuffix(":latest") in GOOD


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


def _ask(llm, system, user, schema):
    kind = chat(llm, system, user, schema).get("kind")
    if kind not in KINDS:
        raise ValueError("The model didn't choose one of the kinds.")
    return KINDS[kind][0]


def read(llm, n):
    """Which entry of the menu the note means, or "other".

    A small model is asked twice: with the step, saying first what the note means, and once more with the note alone and
    the kinds the other way round, as it leans to the first ones. Only what both
    say counts: a wrong change to the guide is worse than a note that has to be picked from the menu instead."""
    kind = _ask(llm, SYSTEM + "\n".join(LINES) + "\nFirst say in a few words what the note tells about the step, then the kind.",
                f"Step: {n['step']}\nNote: \"{n['said']}\"", SLOW_SCHEMA)
    if kind != "other" and _ask(llm, SYSTEM + "\n".join(LINES[::-1]), f"Note: \"{n['said']}\"", SCHEMA) != kind:
        kind = "other"
    if kind in ("where", "other") and _LEVELS.search(n["said"]) and "?" not in n["said"]:
        kind = "hard"
    if kind == "hard":
        caster, melee = _CASTER.search(n["said"]), _MELEE.search(n["said"])
        if bool(caster) != bool(melee):
            return "caster" if caster else "melee"
    return kind
