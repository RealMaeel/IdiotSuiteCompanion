#!/usr/bin/env python3
"""Stand-in for wowsimcli in tests: same commands, made-up but consistent numbers.

DPS = 100 + 0.5*Strength + 0.25*AttackPower + 2*melee crit% + 0.3*haste rating + 3*MainHandDps
(hit does nothing), plus a fixed amount for a few made-up items.
"""
import json
import sys

args = sys.argv[1:]
if args[:1] == ["version"]:
    print("v1.0.104")
elif args[:3] == ["siml", "parse", "-json"]:
    print(json.dumps({
        "settings": {"iterations": 1000},
        "player": {"class": "ClassShaman", "race": "RaceDwarf", "level": 60, "talentsString": "x",
                   "equipment": {"items": [{"id": 1}] * 17}, "itemSwap": {"items": []},
                   "consumables": {"flask": 1}, "rotation": {"type": "TypeAPL"}},
        "raidBuffs": {"battleShout": 1}, "partyBuffs": {"x": 1}, "debuffs": {"y": 1},
        "encounter": {"duration": 180, "targets": [{"name": "Raid Target", "level": 63,
                                                     "mobType": "MobTypeMechanical"}]},
    }))
elif args[:1] == ["sim"]:
    infile = args[args.index("--infile") + 1]
    outfile = args[args.index("--outfile") + 1]
    req = json.load(open(infile))
    p = req["raid"]["parties"][0]["players"][0]
    assert "itemSwap" not in p, "item swap must be removed"
    for it in p.get("equipment", {}).get("items", []):
        if it.get("id") == 1376:  # like the real sim: an item missing from its database is an error
            with open(outfile, "w") as f:
                json.dump({"error": {"message": "No item with id: 1376"}}, f)
            sys.exit(0)
    b = p.get("bonusStats") or {"stats": [0] * 40, "pseudoStats": [0] * 40}
    s, ps = b["stats"], b["pseudoStats"]
    items = p.get("equipment", {}).get("items", [])
    extra = {9001: 20, 9002: 10, 9004: 5}  # DPS from the made-up upgrades in test_gear_picks.py
    dps = sum(extra.get(it.get("id"), 0) for it in items) + 100 + 0.5 * s[0] + 0.25 * s[14] + 2 * ps[14] + 0.3 * s[19] + 3 * ps[0]
    with open(outfile, "w") as f:
        json.dump({"raidMetrics": {"parties": [{"players": [{"dps": {"avg": dps}}]}]}, "error": None}, f)
else:
    sys.exit(f"fake wowsimcli: unknown command {args}")
