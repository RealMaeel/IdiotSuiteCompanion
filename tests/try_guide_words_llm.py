"""Score an installed Ollama model on made-up notes about steps of the leveling guide. Not part of the test suite.
"first" was used to word the question, "new" wasn't: that's the one that counts.

  python tests/try_guide_words_llm.py [model ...]        (default: phi4-mini)
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from idiot_suite.modules import guide_words as W  # noqa: E402

URL = "http://127.0.0.1:11434"
KILL, LOOT, TAKE, HAND = "Kill 8 Marsh Crawlers", "Loot 6 Bear Hides from Old Bears", "Wolves at the Door", "The Lost Letter"
FIRST = [
    ("where", KILL, "mob isn't here"), ("where", KILL, "nothing at the marker"), ("where", TAKE, "cant find the quest giver"),
    ("where", LOOT, "they are all up north not here"), ("where", KILL, "its inside the cave, arrow points on top of the hill"),
    ("here", KILL, "they're here where i am now"), ("here", TAKE, "shes standing right next to me"), ("here", LOOT, "found the bears, this is the spot"),
    ("hard", KILL, "too hard alone"), ("hard", KILL, "keep dying"), ("hard", LOOT, "need a group for this one"), ("hard", KILL, "they are 4 levels above me"),
    ("caster", KILL, "too hard for a caster"), ("caster", KILL, "cant do this as a mage"), ("melee", LOOT, "too hard for melee"),
    ("buffs", KILL, "fine with world buffs"), ("buffs", LOOT, "doable if you have rallying cry"),
    ("long", LOOT, "drop rate is awful"), ("long", KILL, "takes forever"), ("long", LOOT, "20 kills and no hide"), ("long", KILL, "too many players here, nothing left to kill"),
    ("done", HAND, "already handed this in"), ("done", KILL, "i have all 8"), ("done", TAKE, "did this one last night"),
    ("skip", TAKE, "dont want this quest"), ("skip", KILL, "skip it"), ("skip", HAND, "leave this out please"),
    ("other", KILL, "nice"), ("other", TAKE, "what level is this quest"), ("other", HAND, "my bags are full"),
]
NEW = [
    ("where", KILL, "wrong place, there are only spiders"), ("where", LOOT, "the bears are on the other side of the river"), ("where", TAKE, "nobody there"),
    ("where", HAND, "npc moved, hes in the inn now"), ("where", KILL, "arrow is off by a lot"), ("where", LOOT, "ive looked everywhere around here and see no bears"),
    ("here", KILL, "this is where they are, im at the camp"), ("here", LOOT, "bears are right here"), ("here", TAKE, "im next to him now"),
    ("hard", KILL, "way too strong for me"), ("hard", KILL, "i get swarmed and die every time"), ("hard", LOOT, "impossible solo"),
    ("hard", KILL, "come back when im higher level"), ("hard", LOOT, "they hit like a truck"),
    ("caster", KILL, "way too dangerous for casters at this level"), ("caster", LOOT, "i die every time as a warlock"),
    ("melee", KILL, "melee get destroyed here, too hard for a rogue"), ("hard", KILL, "the casters in this camp kill me"),
    ("buffs", KILL, "only do this one with world buffs up"), ("buffs", LOOT, "went smooth with warchiefs blessing on"),
    ("hard", KILL, "died even with world buffs"),
    ("long", LOOT, "no luck with the drops, giving up"), ("long", KILL, "spawns are so slow"), ("long", TAKE, "way too far to walk for one quest"),
    ("long", LOOT, "waste of time, 1 hide in 15 minutes"), ("done", KILL, "finished that already"), ("done", HAND, "this is complete, he took the letter"),
    ("done", TAKE, "i already have this quest"), ("skip", KILL, "nah"), ("skip", TAKE, "i hate this quest, remove it"), ("skip", LOOT, "take this off my list"),
    ("other", KILL, "lol"), ("other", HAND, "who wrote this letter"), ("other", TAKE, "love the guide so far"), ("other", LOOT, "need to repair first"),
]


def main():
    for model in sys.argv[1:] or ["phi4-mini"]:
        llm = {"model": model, "url": URL, "keep_alive": "5m"}
        start, score = time.time(), []
        for part, cases in (("first", FIRST), ("new", NEW)):
            right = harm = 0
            for want, step, said in cases:
                got = W.read(llm, {"step": step, "said": said})
                right += got == want
                # a note that is read as nothing costs little; one that changes the wrong thing costs more
                harm += got not in (want, "other")
                if got != want:
                    print(f"  {part}: wanted {want}, got {got}: {said}")
            score.append(f"{part} {right}/{len(cases)} ({harm} would change the wrong thing)")
        print(f"{model}: {', '.join(score)}; {(time.time() - start) / (len(FIRST) + len(NEW)):.1f}s each")


if __name__ == "__main__":
    main()
