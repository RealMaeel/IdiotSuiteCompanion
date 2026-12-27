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
]


def test_reads_questions():
    llm, right, started = {"url": "http://127.0.0.1:11434", "model": MODEL}, 0, time.time()
    for q, slots, skip, only in CASES:
        t = time.time()
        got = A.read_question(llm, q)
        ok = (set(got["slots"]), set(got["skip"]), set(got["only"])) == (slots, skip, only)
        right += ok
        print(f"{'ok ' if ok else 'BAD'} {time.time() - t:4.1f}s {q!r} -> {got}")
    print(f"{right} of {len(CASES)} right in {time.time() - started:.0f} s")
    assert right >= len(CASES) * 0.75
