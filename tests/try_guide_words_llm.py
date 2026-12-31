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
    ("where", KILL, "killed one and then nothing, they only spawn over by the ruins"),
    ("where", KILL, "crawlers are along the coast, not in the hills"), ("where", TAKE, "there is no wolf quest guy in this house"),
    ("where", LOOT, "empty field"), ("where", HAND, "hes upstairs, the arrow says outside"), ("where", KILL, "map marker is in the wrong spot"),
    ("where", TAKE, "had to go to the other village to get it"), ("where", LOOT, "zero bears in this valley"),
    ("here", KILL, "got them, they are all around me"), ("here", LOOT, "this cave is full of bears, use this spot"), ("here", HAND, "he is here where im standing"),
    ("hard", KILL, "died twice"), ("hard", KILL, "cant beat them by myself"), ("hard", LOOT, "3 at once is too much for me"),
    ("hard", KILL, "need 2 more levels"), ("hard", LOOT, "bring friends"), ("hard", TAKE, "not doable at my level"),
    ("caster", KILL, "rough as a priest, they resist everything and kill me"), ("caster", LOOT, "too hard for clothies"), ("melee", KILL, "no chance as a warrior"),
    ("buffs", KILL, "with world buffs this was a breeze"), ("buffs", LOOT, "ok if you have songflower"), ("buffs", KILL, "wait for dragonslayer, then its fine"),
    ("hard", LOOT, "even with rallying cry i couldnt do it"),
    ("long", LOOT, "terrible drop chance"), ("long", KILL, "had to wait 10 minutes for each one to respawn"), ("long", KILL, "everyone is farming these, cant get a tag"),
    ("long", LOOT, "one hour and still 2 of 6"), ("long", HAND, "thats a 15 minute run, not worth it"),
    ("done", KILL, "killed all of them already"), ("done", HAND, "gave it to him earlier"), ("done", LOOT, "i have enough hides"), ("done", TAKE, "its in my log already"),
    ("skip", KILL, "im not doing this"), ("skip", TAKE, "boring, skip"), ("skip", HAND, "dont show me this again"),
    ("other", KILL, "haha these look funny"), ("other", LOOT, "what can i make from the hides"), ("other", HAND, "great story"),
    ("other", TAKE, "how much xp does it give"), ("other", KILL, "brb food"), ("other", LOOT, "where do i train skinning"), ("other", KILL, "test"),
]
NEW = [
    ("where", KILL, "only turtles at this beach"), ("where", LOOT, "try the woods west of the road instead"), ("where", TAKE, "couldnt find who gives this"),
    ("where", HAND, "nobody by that name in town"), ("where", KILL, "the spot on the map is a lake"), ("where", LOOT, "moved to the farm further east and found them"),
    ("here", KILL, "standing in the middle of them right now"), ("here", TAKE, "this is him, right in front of me"), ("here", LOOT, "lots of them where i am"),
    ("hard", KILL, "got killed again"), ("hard", KILL, "they do too much damage"), ("hard", LOOT, "couldnt solo it"), ("hard", KILL, "suicide without a healer"),
    ("hard", KILL, "come back at 20"), ("hard", LOOT, "elite, no thanks"), ("hard", KILL, "cant survive two of them"),
    ("caster", KILL, "impossible for mages"), ("caster", LOOT, "too many adds for a warlock"), ("melee", KILL, "bad idea for melee, they cleave"),
    ("buffs", KILL, "had world buffs and it was easy"), ("buffs", LOOT, "warchiefs blessing makes this one possible"), ("buffs", KILL, "leave for when i have world buffs"),
    ("long", LOOT, "these never drop"), ("long", KILL, "only one spawns every 5 minutes"), ("long", KILL, "ten people fighting over the same mobs"),
    ("long", HAND, "takes ages to get there"), ("long", LOOT, "been farming this all evening"),
    ("done", KILL, "all 8 are dead"), ("done", HAND, "delivered it already"), ("done", TAKE, "accepted it an hour ago"), ("done", LOOT, "have all six in my bag"),
    ("skip", KILL, "dont feel like it"), ("skip", TAKE, "not this one please"), ("skip", LOOT, "i never do these quests, hide it"),
    ("other", KILL, "rofl"), ("other", HAND, "whats in the letter"), ("other", TAKE, "does this give a good reward"), ("other", LOOT, "i need to sell stuff"),
    ("other", KILL, "music here is nice"), ("other", TAKE, "who made this guide"), ("other", KILL, "asdf"), ("other", HAND, "logging off for today"),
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
