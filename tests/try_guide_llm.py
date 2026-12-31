"""Score an installed Ollama model on made-up leveling choices, the way the leveling guide asks it. Not part of the
test suite. Zones that are clearly worse are taken out first, as in the guide. The model is
asked once with each zone first, and only counts when its answer stays the same (guide.decide).

  python tests/try_guide_llm.py [model ...]        (default: phi4-mini)
"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from idiot_suite.modules import guide as G  # noqa: E402

URL = "http://127.0.0.1:11434"
STYLE = {"mage": ("caster", "fire"), "warlock": ("caster", "shadow"), "priest": ("caster", "holy"), "hunter": ("ranged", "physical")}


def Z(name, xp, bad=0, trip=5, levels=2.0, *up):
    """One zone. xp is in percent of the best."""
    why = [k for k, on in (("xp", xp >= 95), ("long", levels >= 1.5), ("near", trip < 5), ("rewards", up), ("easy", bad < 15)) if on]
    return {"zone": sum(map(ord, name)), "name": name, "xp": xp * 200, "bad": bad, "trip": trip, "levels": levels, "upgrades": list(up), "reasons": why}


# (kind, class, level, names of the good answers, zones). easy: one zone is best at everything. class: about equal XP,
# and the mobs or the gear decide. trap: a zone with one shiny thing and a big drawback.
CASES = [
    ("easy", "paladin", 14, "Westfall", [Z("Westfall", 100, 0, 1, 3, "Old Hammer (weapon, 6%)"), Z("Loch Modan", 78, 5, 9, 1.2), Z("Darkshore", 74, 10, 15, 1)]),
    ("easy", "mage", 20, "Redridge", [Z("Duskwood", 80, 30, 6, 1), Z("Redridge", 100, 0, 2, 2.5, "Quiet Robe (chest, 5%)"), Z("Wetlands", 75, 15, 12, 1)]),
    ("easy", "warrior", 32, "Stranglethorn Vale", [Z("Desolace", 72, 10, 15, 0.9), Z("Badlands", 76, 25, 11, 0.8), Z("Stranglethorn Vale", 100, 0, 3, 3, "Hunter's Axe (weapon, 7%)")]),
    ("easy", "priest", 41, "Tanaris", [Z("Tanaris", 100, 2, 0, 2.4), Z("Feralas", 73, 12, 15, 1.1)]),
    ("easy", "hunter", 27, "Ashenvale", [Z("Thousand Needles", 82, 8, 15, 1), Z("Ashenvale", 100, 0, 0, 2, "Long Bow (ranged, 8%)"), Z("Hillsbrad", 79, 6, 15, 1.4)]),
    ("easy", "warlock", 48, "Un'Goro Crater", [Z("Felwood", 77, 35, 10, 1), Z("Azshara", 71, 20, 15, 0.8), Z("Un'Goro Crater", 100, 3, 4, 2.2, "Dim Wand (ranged, 4%)")]),
    ("class", "mage", 25, "Hillsbrad", [Z("Wetlands", 100, 45, 5, 2), Z("Hillsbrad", 96, 0, 5, 2)]),
    ("class", "mage", 44, "Tanaris", [Z("Searing Gorge", 100, 70, 5, 1.6), Z("Tanaris", 93, 5, 6, 2), Z("Feralas", 76, 5, 15, 1.2)]),
    ("class", "warlock", 30, "Desolace", [Z("Duskwood", 98, 0, 5, 1.8), Z("Desolace", 100, 0, 5, 1.8, "Silk Hood (head, 5%)", "Bone Wand (ranged, 4%)")]),
    ("class", "priest", 35, "Arathi Highlands", [Z("Arathi Highlands", 97, 0, 6, 1.8, "Prayer Robe (chest, 8%)"), Z("Badlands", 100, 5, 6, 1.8), Z("Alterac Mountains", 95, 5, 6, 1.7)]),
    ("class", "paladin", 25, "Wetlands", [Z("Duskwood", 98, 5, 5, 2), Z("Wetlands", 100, 0, 5, 2, "Heavy Maul (weapon, 10%)")]),
    ("class", "warrior", 38, "Dustwallow Marsh", [Z("Swamp of Sorrows", 100, 50, 7, 1.7), Z("Dustwallow Marsh", 95, 5, 7, 1.7), Z("Badlands", 94, 30, 7, 1.6)]),
    ("class", "rogue", 22, "Stonetalon", [Z("Stonetalon", 96, 0, 6, 1.5, "Thin Blade (weapon, 9%)"), Z("Ashenvale", 100, 5, 6, 1.5)]),
    ("class", "druid", 52, "Felwood", [Z("Felwood", 97, 3, 5, 2, "Bark Tunic (chest, 5%)"), Z("Winterspring", 98, 28, 5, 2), Z("Burning Steppes", 100, 40, 5, 2)]),
    ("class", "mage", 55, "Western Plaguelands", [Z("Burning Steppes", 100, 80, 5, 2), Z("Western Plaguelands", 92, 4, 5, 2, "Pale Cord (waist, 2%)")]),
    ("trap", "warlock", 24, "Ashenvale", [Z("Ashenvale", 100, 5, 2, 2), Z("Wetlands", 74, 60, 14, 0.6, "Shiny Wand (ranged, 9%)")]),
    ("trap", "paladin", 40, "Stranglethorn Vale", [Z("Badlands", 75, 45, 12, 0.7, "Great Mace (weapon, 9%)"), Z("Stranglethorn Vale", 100, 0, 3, 2.6)]),
    ("trap", "hunter", 33, "Hillsbrad", [Z("Desolace", 71, 40, 15, 0.8, "Fine Gun (ranged, 7%)"), Z("Hillsbrad", 100, 3, 5, 1.6), Z("Thousand Needles", 90, 25, 8, 1.2)]),
    ("trap", "mage", 18, "Darkshore", [Z("Loch Modan", 72, 0, 0, 0.4), Z("Darkshore", 100, 0, 9, 2.8)]),
    ("trap", "shaman", 46, "Tanaris", [Z("The Hinterlands", 73, 5, 1, 0.5), Z("Feralas", 86, 35, 15, 1.4, "Storm Mail (chest, 6%)"), Z("Tanaris", 100, 5, 7, 2.3)]),
    # close: what is left to decide after guide.close_calls
    ("close", "rogue", 17, "Westfall", [Z("Westfall", 96, 0, 3, 1.8, "Bent Dagger (weapon, 8%)"), Z("Loch Modan", 100, 0, 4, 1.8)]),
    ("close", "warrior", 28, "Duskwood", [Z("Wetlands", 100, 5, 8, 1.7), Z("Duskwood", 97, 5, 8, 1.7, "Grave Blade (weapon, 7%)"), Z("Ashenvale", 98, 5, 9, 1.6)]),
    ("close", "shaman", 33, "Hillsbrad", [Z("Hillsbrad", 98, 0, 1, 2), Z("Desolace", 98, 0, 15, 2)]),
    ("close", "mage", 37, "Stranglethorn Vale", [Z("Stranglethorn Vale", 95, 2, 6, 2, "Night Staff (weapon, 9%)"), Z("Badlands", 100, 18, 6, 2)]),
    ("close", "druid", 42, "Feralas", [Z("Tanaris", 100, 4, 5, 2), Z("Feralas", 99, 4, 5, 2.1, "Leaf Leggings (legs, 6%)", "Moss Cloak (back, 3%)")]),
    ("close", "hunter", 47, "Un'Goro Crater", [Z("Un'Goro Crater", 100, 3, 6, 2.6), Z("Felwood", 92, 15, 13, 0.8)]),
    ("close", "warlock", 21, "Redridge", [Z("Darkshore", 93, 0, 14, 1.1), Z("Redridge", 100, 0, 3, 2)]),
    ("close", "priest", 53, "Winterspring", [Z("Western Plaguelands", 100, 12, 7, 2), Z("Winterspring", 97, 2, 7, 2, "Snow Mantle (shoulder, 7%)"), Z("Felwood", 91, 16, 9, 1.2)]),
    ("close", "paladin", 31, "Arathi Highlands", [Z("Thousand Needles", 99, 5, 13, 1.4), Z("Arathi Highlands", 100, 5, 4, 2.2, "Stout Shield (shield, 5%)")]),
    ("close", "mage", 58, "Silithus", [Z("Silithus", 98, 1, 6, 2, "Sand Orb (off hand, 6%)"), Z("Winterspring", 100, 17, 6, 2)]),
    ("new", "rogue", 26, "Duskwood", [Z("Duskwood", 99, 5, 4, 2, "Quick Knife (weapon, 8%)"), Z("Wetlands", 100, 5, 4, 2)]),
    ("new", "hunter", 19, "Darkshore", [Z("Westfall", 100, 0, 9, 1.6), Z("Darkshore", 97, 0, 2, 2.2)]),
    ("new", "warlock", 36, "Desolace", [Z("Badlands", 100, 14, 6, 2), Z("Desolace", 98, 0, 6, 2, "Dark Sash (waist, 5%)"), Z("Arathi Highlands", 94, 8, 9, 1.4)]),
    ("new", "druid", 23, "Ashenvale", [Z("Ashenvale", 98, 2, 3, 2.3, "Root Staff (weapon, 8%)"), Z("Hillsbrad", 100, 2, 12, 2)]),
    ("new", "warrior", 50, "Felwood", [Z("Azshara", 96, 6, 14, 1.1), Z("Felwood", 100, 6, 3, 2.4)]),
    ("new", "priest", 28, "Hillsbrad", [Z("Duskwood", 100, 16, 5, 2), Z("Hillsbrad", 99, 1, 5, 2, "Calm Wand (ranged, 9%)")]),
    ("new", "shaman", 40, "Stranglethorn Vale", [Z("Stranglethorn Vale", 100, 3, 5, 2.5, "Storm Axe (weapon, 6%)"), Z("Dustwallow Marsh", 95, 3, 8, 1.3), Z("Desolace", 92, 9, 12, 1)]),
    ("new", "paladin", 56, "Western Plaguelands", [Z("Winterspring", 100, 3, 13, 2), Z("Western Plaguelands", 100, 3, 2, 2)]),
]


def main():
    cases = [(kind, cls, level, good, G.close_calls(zones)) for kind, cls, level, good, zones in CASES]
    cases = [c for c in cases if len(c[4]) > 1]
    for model in sys.argv[1:] or ["phi4-mini"]:
        llm = {"model": model, "url": URL, "keep_alive": "5m"}
        G.ask(llm, dict(zip(("class", "level", "style", "school", "zones"), ("mage", 20, "caster", "fire", CASES[1][4]))))
        score, start = {}, time.time()
        for kind, cls, level, good, zones in cases:
            style, school = STYLE.get(cls, ("melee", "physical"))
            sure = G.decide(llm, {"class": cls, "level": level, "style": style, "school": school, "zones": zones})
            result = "unsure" if not sure else "right" if sure[0]["name"] == good else "wrong"
            score.setdefault(kind, []).append(result)
            print(f"  {kind}, {cls} {level}: {result}" + (f" ({sure[0]['name']}: {', '.join(sure[1])})" if sure else f" (wanted {good})"))
        print(f"{model}: " + "; ".join(f"{k}: " + ", ".join(f"{v.count(r)} {r}" for r in ("right", "wrong", "unsure")) for k, v in score.items())
              + f"; {(time.time() - start) / len(cases):.1f}s per choice. Unsure means the guide's own calculation decides.")


if __name__ == "__main__":
    main()
