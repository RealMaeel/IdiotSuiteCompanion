"""Asks a real local model the kind of questions players type, and checks how it reads them.

Needs Ollama on this PC, so it only runs when GEAR_LLM names an installed model (e.g. GEAR_LLM=phi4-mini)."""
import os
import time

import pytest

from idiot_suite.modules import gear_advice as A

MODEL = os.environ.get("GEAR_LLM", "")
pytestmark = pytest.mark.skipif(not MODEL, reason="needs a local model (GEAR_LLM)")

# question, slots, skip, only: what a person would understand
CASES = [
    ("something for my feet but I can't raid", {"feet"}, {"raid"}, set()),
    ("i hate pugs, what should i get next", set(), {"dungeon", "raid"}, set()),
    ("what can i buy without doing dungeons or raids", set(), {"dungeon", "raid"}, {"vendor", "random"}),
    ("any quest rewards that help me", set(), set(), {"quest"}),
    ("got no friends online, best upgrade i can get solo", set(), {"dungeon", "raid"}, set()),
    ("I'm not doing pvp. best trinket?", {"trinket"}, {"pvp"}, set()),
    ("whats the best thing for me in SFK", set(), set(), set()),
    ("is teh reef ax any good", set(), set(), set()),
    ("should i get a new belt", {"waist"}, set(), set()),
    ("what should I do first", set(), set(), set()),
    ("are there good boots from deadmines", {"feet"}, set(), set()),
    ("something to put on my fingers", {"ring"}, set(), set()),
    ("only crafted stuff please, legs or chest", {"legs", "chest"}, set(), {"crafted"}),
    ("no crafting and no rep grinds", set(), {"crafted", "reputation"}, set()),
    ("my hat sucks", {"head"}, set(), set()),
    ("anything from battlegrounds worth it", set(), set(), {"pvp"}),
    ("I need a better cloak, don't care how", {"back"}, set(), set()),
    ("can the auction house or a vendor sell me something better", set(), set(), {"vendor", "random"}),
    ("no quests please, what else upgrades me", set(), {"quest"}, set()),
    ("bracers from reputation only", {"wrists"}, set(), {"reputation"}),
    ("which ring should I get, raiding is fine", {"ring"}, set(), set()),
    ("my guild never raids, what about my shoulders", {"shoulders"}, {"raid"}, set()),
    ("is Shadowfang Keep any use to me", set(), set(), set()),
    ("got a necklace idea? I'm not grinding honor", {"neck"}, {"pvp"}, set()),
]
# written after the prompt was final, and never used to change it: the fair score
FRESH = [
    ("I only have twenty minutes a night so no dungeons", set(), {"dungeon"}, set()),
    ("what would a leatherworker make for my legs", {"legs"}, set(), {"crafted"}),
    ("battlegrounds bore me, any better gloves", {"hands"}, {"pvp"}, set()),
    ("is my staff still fine", {"weapon"}, set(), set()),
    ("which faction should I grind rep with for gear", set(), set(), {"reputation"}),
    ("my raid group broke up, what now", set(), {"raid"}, set()),
    ("whats a good bow", {"ranged"}, set(), set()),
    ("where do I go after this", set(), set(), set()),
    ("I have gold to burn at the auction house", set(), set(), {"random"}),
    ("anything in Zul'Farrak for my chest", {"chest"}, set(), set()),
]


def ask_all(cases):
    llm, right = {"url": "http://127.0.0.1:11434", "model": MODEL}, 0
    for q, slots, skip, only in cases:
        t = time.time()
        got = A.read_question(llm, q)
        named = {A.SLOT_WORDS[w] for w in A._words(q) if w in A.SLOT_WORDS}  # the app looks for these itself
        seen = named or {A.SLOTS[s] for s in got["slots"]}
        # buying: the auction house and vendors go together
        buy = lambda ways: {"buy" if w in ("vendor", "random") else w for w in ways}
        ok = (seen, set(got["skip"]), buy(got["only"])) == ({A.SLOTS[s] for s in slots}, skip, buy(only))
        right += ok
        print(f"{'ok ' if ok else 'BAD'} {time.time() - t:4.1f}s {q!r} -> {got}")
    print(f"{right} of {len(cases)} right")
    return right


def test_reads_questions():
    assert ask_all(CASES) >= len(CASES) * 0.75


def test_reads_fresh_questions():
    assert ask_all(FRESH) >= len(FRESH) * 0.6
