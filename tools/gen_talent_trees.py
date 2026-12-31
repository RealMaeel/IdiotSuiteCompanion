"""Writes addons/IdiotLeveling/TalentTrees.lua from a checkout of github.com/wowsims/forever (MIT).
Usage: python tools/gen_talent_trees.py path/to/forever"""
import json
import os
import subprocess
import sys

CLASSES = ("druid", "hunter", "mage", "paladin", "priest", "rogue", "shaman", "warlock", "warrior")


def main(repo):
    rev = subprocess.run(["git", "-C", repo, "rev-parse", "--short=12", "HEAD"], capture_output=True, text=True).stdout.strip()
    out = ["-- The talent trees of WoW: Forever, from WoWSims Forever (github.com/wowsims/forever), MIT License, see",
           f"-- LICENSE-WoWSims.txt. Made by tools/gen_talent_trees.py from {rev}. Do not edit by hand.",
           "-- Each talent: { the game's definition ID, most points, row, column, the talent it needs (its place here), name }",
           "local _, ns = ...", "ns.TREES = {"]
    for cls in CLASSES:
        with open(os.path.join(repo, "ui/sim/talents/trees", cls + ".json"), encoding="utf-8") as f:
            trees = json.load(f)
        out.append(f"    {cls.upper()} = {{")
        for tree in trees:
            at = {(t["location"]["rowIdx"], t["location"]["colIdx"]): i for i, t in enumerate(tree["talents"], 1)}
            out.append(f'        {{ name = "{tree["name"]}",')
            for t in tree["talents"]:
                loc, need = t["location"], t.get("prereqLocation")
                before = at[(need["rowIdx"], need["colIdx"])] if need else 0
                name = t["fancyName"].replace('"', "'")
                out.append(f'            {{ {t["definitionId"]}, {t["maxPoints"]}, {loc["rowIdx"] + 1}, {loc["colIdx"] + 1}, '
                           f'{before}, "{name}" }},')
            out.append("        },")
        out.append("    },")
    out.append("}")
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    with open(os.path.join(here, "addons", "IdiotLeveling", "TalentTrees.lua"), "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")


if __name__ == "__main__":
    main(sys.argv[1])
