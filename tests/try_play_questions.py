"""Scores an installed model on sorting questions for the Play tab. Not run by pytest.

  python tests/try_play_questions.py [model]

Needs Ollama running on this PC. The app writes the answers itself, so what matters is that the
model picks the right spell and topic, and says "other" when the combat log can't answer.
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from idiot_suite.modules.play import read_question  # noqa: E402

SPELLS = ["Arcane Blast", "Arcane Intellect", "Arcane Missiles", "Arcane Power", "Blink", "Blizzard", "Conjure Water",
          "Counterspell", "Evocation", "Fire Blast", "Flamestrike", "Frost Nova", "Polymorph", "Shoot"]
CASES = [  # question, spell, topics that count as right
    ("why does arcane blast keep stopping?", "Arcane Blast", ("stopped",)),
    ("How many of my Arcane Blasts got interrupted", "Arcane Blast", ("stopped",)),
    ("which of my casts don't finish?", "", ("stopped",)),
    ("why does fire blast fail so much", "Fire Blast", ("failed",)),
    ("what errors do I get the most?", "", ("failed",)),
    ("arcane missiles says not ready a lot, how often?", "Arcane Missiles", ("failed",)),
    ("how often do I use counterspell", "Counterspell", ("used",)),
    ("did I ever cast evocation", "Evocation", ("used",)),
    ("what spells do I cast the most?", "", ("used",)),
    ("give me a macro for polymorph", "Polymorph", ("macro",)),
    ("is there a macro that would help me?", "", ("macro",)),
    ("blizzard macro pls", "Blizzard", ("macro",)),
    ("what should I do better?", "", ("improve",)),
    ("how can I improve my play", "", ("improve",)),
    ("any advice on using flamestrike?", "Flamestrike", ("improve", "macro")),
    ("what's my dps?", "", ("other",)),
    ("which staff should I buy", "", ("other",)),
    ("best talents for leveling?", "", ("other",)),
    ("how do I beat the last boss in Zul'Farrak", "", ("other",)),
    ("who did the most damage in my group", "", ("other",)),
]
CASES += [
    ("my polymorph never goes off, whats wrong", "Polymorph", ("failed", "stopped")),
    ("how come frost nova didnt work", "Frost Nova", ("failed",)),
    ("am I casting out of range a lot?", "", ("failed",)),
    ("do I cancel my casts too often", "", ("stopped",)),
    ("how many arcane misiles did I do", "Arcane Missiles", ("used",)),
    ("what is my favourite spell", "", ("used",)),
    ("number of blinks this week?", "Blink", ("used",)),
    ("can I put counterspell on a mouseover", "Counterspell", ("macro",)),
    ("write me something I can bind for flamestrike", "Flamestrike", ("macro",)),
    ("any tips for me?", "", ("improve",)),
    ("what am I doing wrong", "", ("improve", "failed", "stopped")),
    ("is intellect better than spell power", "", ("other",)),
    ("where do I find a better wand", "", ("other",)),
    ("how much health does Onyxia have", "", ("other",)),
    ("is my friend a good healer", "", ("other",)),
]
UNSEEN = [  # written after everything else was tuned; don't tune on these. Good enough: 17 of 20
    ("why wont my blink work sometimes", "Blink", ("failed",)),
    ("does arcane blast go off every time I try it", "Arcane Blast", ("failed", "stopped")),
    ("am I moving too much while casting", "", ("failed", "stopped")),
    ("do mobs kick me often", "", ("stopped",)),
    ("how many times have I sheeped with polymorph", "Polymorph", ("used",)),
    ("am I using evocation enough", "Evocation", ("used", "improve")),
    ("what do I press the most", "", ("used",)),
    ("do I ever shoot", "Shoot", ("used",)),
    ("list my top spells", "", ("used",)),
    ("easier way to place blizzard?", "Blizzard", ("macro", "improve")),
    ("how can I cast polymorph on my focus", "Polymorph", ("macro",)),
    ("what should I work on next", "", ("improve",)),
    ("am I bad at this game lol", "", ("improve",)),
    ("anything I should change about how I play", "", ("improve",)),
    ("is frost better than arcane for raids", "", ("other",)),
    ("how do I get to Orgrimmar", "", ("other",)),
    ("what does haste do", "", ("other",)),
    ("when is the next patch", "", ("other",)),
    ("how rich am I", "", ("other",)),
    ("what's the best food buff", "", ("other",)),
]


def main():
    model = sys.argv[1] if len(sys.argv) > 1 else "phi4-mini"
    for title, cases in (("Tuned on these", CASES), ("Unseen", UNSEEN)):
        print(title)
        score(cases, model)


def score(cases, model):
    right, t0 = 0, time.time()
    for q, spell, topics in cases:
        got = read_question(q, SPELLS, "http://127.0.0.1:11434", model)
        ok = got[0] == spell and got[1] in topics
        right += ok
        print(f"{'ok   ' if ok else 'WRONG'} {q} -> {got}" + ("" if ok else f"  (wanted {spell or 'no spell'}, "
                                                                          f"{' or '.join(topics)})"))
    print(f"{right}/{len(cases)} right with {model}, {time.time() - t0:.0f} s")


if __name__ == "__main__":
    main()
