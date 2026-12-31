"""Score an installed Ollama model on made-up quests a player gave up, next to a plain rule.
Not part of the test suite. The model is only worth having where it does better than the rule.

  python tests/try_guide_notes_llm.py [model ...]        (default: phi4-mini)
"""
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from idiot_suite.modules import guide_notes as N  # noqa: E402

URL = "http://127.0.0.1:11434"
# dropped: (should the guide leave it out, text)
DROPPED = [
    (True, "Kill Overseer Grask, deep inside the Hollow Mine dungeon."),
    (True, "Bring a group of brave friends and slay the elite dragon Vexaria."),
    (True, "Kill 60 Marsh Crawlers."),
    (True, "Find the Pristine Tusk. Only very few boars carry one."),
    (True, "Escort Wandering Pell all the way across the valley and keep her alive."),
    (True, "Slay the mighty ogre lord Brukk. You'll need help from others."),
    (True, "Collect 40 Cracked Scales from Coast Nagas."),
    (True, "Bring back the Rusted Crown, a rare find among the dead of the old crypt."),
    (True, "Defeat Captain Holt and his elite guard inside Ravenhold Keep."),
    (True, "Protect the caravan against wave after wave of bandits until it reaches the city."),
    (True, "Five adventurers are needed to bring down the giant Stonefist."),
    (True, "Gather 50 Glowing Mushrooms from the swamp."),
    (False, "Kill 8 Young Wolves and return to Farmer Dell."),
    (False, "Bring 6 Bear Hides to Tanner Ross."),
    (False, "Speak with Marla in the village inn."),
    (False, "Deliver the sealed letter to Captain Ordway."),
    (False, "Kill 10 Bandit Scouts near the bridge."),
    (False, "Collect 5 Healing Herbs along the river."),
    (False, "Read the old signpost at the crossroads and come back."),
    (False, "Kill 6 Cave Bats and 6 Cave Spiders."),
    (False, "Bring the lost hammer back to Smith Orrin."),
    (False, "Pick up 4 Crates of Supplies at the beach."),
    (False, "Kill the thief Little Jory and bring back the purse."),
    (False, "Light the 3 beacons on the hill."),
]
# written before the model saw any of them, and never used to change the question
NEW = [
    (True, "Lord Vharn commands the dead of the Sunken Vault. Enter the vault and end his rule."),
    (True, "Guard Elia while she mends the broken gate. The ghouls will not let her work in peace."),
    (True, "Once in a long while a silver stag is seen in these woods. Bring me its antlers."),
    (True, "The drake Ossyrix has killed every hunter who went alone. Do not go without friends."),
    (True, "Lead the lost child home through the marsh."),
    (True, "Bring me 30 Spider Legs."),
    (True, "The Golden Scarab is almost never found, but the dune beetles sometimes hide one."),
    (True, "Storm the Black Citadel and defeat General Karsk and his elite soldiers."),
    (False, "Kill 12 Dust Vultures."),
    (False, "Ask the flight master about the missing supplies."),
    (False, "Bring 8 Chunks of Boar Meat to the cook at the camp."),
    (False, "Slay the bandit leader Rusk and return with his mask."),
    (False, "Place the flag on top of the watchtower."),
    (False, "Collect 10 Swift Feathers from the raptors to the east."),
    (False, "Give the healer's report to Commander Vale in the city."),
    (False, "Fill the empty flask at the moon well."),
]


def rule(n):
    """What a few lines of code would say."""
    many = any(int(x) >= 25 for x in re.findall(r"\d+", n["text"]))
    return many or bool(re.search(r"dungeon|elite|group|escort|protect|defend|rare", n["text"], re.I))


def main():
    sets = {"first": DROPPED, "new": NEW}
    cases = [(part, want, {"id": i, "name": f"Quest {i}", "text": text}) for part, all_ in sets.items() for i, (want, text) in enumerate(all_)]

    def score(says):
        return ", ".join(f"{part} {sum(says[i] == c[1] for i, c in enumerate(cases) if c[0] == part)}/{len(all_)}" for part, all_ in sets.items())
    print("plain rule: " + score([rule(n) for _, _, n in cases]))
    for model in sys.argv[1:] or ["phi4-mini"]:
        llm = {"model": model, "url": URL, "keep_alive": "5m"}
        start, said = time.time(), []
        for part, want, n in cases:
            said.append(N.decide(llm, n))
            if said[-1] != want:
                print(f"  wrong, {part}: wanted {'leave out' if want else 'keep'}: {n['text']}")
        print(f"{model}: {score(said)}; {(time.time() - start) / len(cases):.1f}s each")


if __name__ == "__main__":
    main()
