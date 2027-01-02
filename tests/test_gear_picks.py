"""What to get next: current gear lists, simmed upgrades, questions, and engine updates."""
import hashlib
import io
import json
import os
import time
import zipfile

import pytest

from idiot_suite.core import wowsims
from idiot_suite.modules import gear as G
from idiot_suite.modules import gear_advice as A
from idiot_suite.modules import gear_picks as P
from test_gear import fake_cli, gear_engine  # noqa: F401  (fixture)

TAG = "v1.0.104"


def item(i, name, kind, stats=None, src=None, req=20, **more):
    return dict({"id": i, "name": name, "type": kind, "quality": 3, "phase": 1, "reqLvl": req, "armorType": 2,
                 "scalingOptions": {"0": {"ilvl": req + 5, "stats": stats or {}}},
                 "sources": [src or {"drop": {"npcId": 7, "zoneId": 209}}]}, **more)


ITEMS = [
    item(10657, "Old Hat", 1, {"0": 1}),
    item(9001, "Mighty Helm", 1, {"0": 40}),
    item(9002, "Handy Belt", 8, {"0": 20}, {"quest": {"name": "Belts", "zoneId": 209}}),
    item(9003, "Raid Helm", 1, {"0": 400}, req=60),
    item(9004, "Horde Gloves", 7, {"0": 10}, {"soldBy": {"npcName": "Bob", "zoneId": 209, "faction": 2}}),
    item(9005, "Alliance Boots", 10, {"0": 10}, {"soldBy": {"npcName": "Al", "zoneId": 209, "faction": 1}}),
    item(9006, "Mage Boots", 10, {"0": 10}, classAllowlist=[8]),
    item(9007, "Later Boots", 10, {"0": 10}, phase=2),
    item(9008, "Plate Boots", 10, {"0": 10}, armorType=4),
    item(9009, "Low Quest Legs", 9, {"0": 10}, {"quest": {"name": "Far away"}}, req=1),
    item(15222, "Old Sword", 13, weaponType=4, handType=2, armorType=0),
    item(9010, "Big Mace", 13, {"0": 30}, weaponType=4, handType=4, armorType=0),
]
ITEMS[9]["scalingOptions"]["0"]["ilvl"] = 54
DB = {"items": ITEMS, "zones": [{"id": 209, "name": "Shadowfang Keep"}], "npcs": [{"id": 7, "name": "Fenrus"}],
      "factions": []}


def snap(**more):
    gear = [False] * 17
    gear[0], gear[14] = {"id": 10657, "enchant": 5}, {"id": 15222}
    return dict({"name": "T", "class": "SHAMAN", "race": "Tauren", "level": 22, "tree": 2, "gear": gear}, **more)


def put_lists(data_dir, sets=None, db=DB):
    root = wowsims.specs_root(str(data_dir), TAG)
    sets = sets or {"pre_raid": [9001]}
    paths = []
    for name, ids in sets.items():
        rel = f"ui/specs/shaman/enhancement/gear_sets/{name}.gear.json"
        paths.append(rel)
        os.makedirs(os.path.dirname(os.path.join(root, rel)), exist_ok=True)
        json.dump({"items": [{"id": i} if i else {} for i in ids]}, open(os.path.join(root, rel), "w"))
    json.dump(paths, open(os.path.join(root, "gear_sets.json"), "w"))
    os.makedirs(os.path.join(root, "assets", "database"), exist_ok=True)
    json.dump(db, open(os.path.join(root, P.DB_FILE), "w"))


def test_stage_names():
    assert [P.stage(n) for n in ("prebis_fury", "preraidFire", "pre_raid_budget", "prebis_melee_cheap", "bis_arms",
                                 "aff_wrack", "default")] == \
        ["pre-raid", "pre-raid", "easier pre-raid", "easier pre-raid", "raid", "raid", "recommended"]


def test_candidates_are_things_the_character_can_get_and_wear():
    db, raw = P.ItemDb(DB), {"Strength": 0.5, "MainHandDps": 3}
    sets = [{"name": "pre_raid", "stage": "pre-raid", "ids": [9001, 9003] + [0] * 15}]
    rows = P.candidates(snap(), raw, sets, db)
    ids = {i: (slot, st) for slot, i, st in rows}
    assert ids[9001] == (0, "pre-raid")
    assert ids[9002] == (7, "") and ids[9004] == (6, "") and ids[9010] == (14, "")
    # too high level, other side's vendor, other class, later phase, plate, and a quest for much higher levels
    assert not {9003, 9005, 9006, 9007, 9008, 9009} & set(ids)
    assert 10657 not in ids
    assert P.allowed(db.items[9005], snap(race="Human"), db)


def test_two_hander_replaces_both_hands():
    db, s = P.ItemDb(DB), snap()
    s["gear"][15] = {"id": 15222}
    req = {"raid": {"parties": [{"players": [{"equipment": {"items": [g or {} for g in s["gear"]]}}]}]}}
    items = P.swapped(req, 14, db.items[9010], db)["raid"]["parties"][0]["players"][0]["equipment"]["items"]
    assert items[14] == {"id": 9010} and items[15] == {}
    assert P.swapped(req, 0, db.items[9001], db)["raid"]["parties"][0]["players"][0]["equipment"]["items"][0] == \
        {"id": 9001, "enchant": 5}
    assert "Old Sword and Old Sword" == P.make_pick(14, db.items[9010], "", P.worn_names(s, db), s, db)["replaces"]
    assert P.worn_names(snap(gear=[{"id": 3, "name": "Plain Hat"}, {"id": 4}, False]), db)[:3] == \
        ["Plain Hat", "item 4", ""]
    s["gear"][14], s["gear"][15] = {"id": 9010}, False      # wearing a two-hander: no off hands offered
    assert P.slots_for(dict(ITEMS[10], handType=3), P.worn_ids(s), db) == []


def test_set_changes():
    db = P.ItemDb(DB)
    old = [{"name": "pre_raid", "stage": "pre-raid", "ids": [10657, 9002]}]
    new = [{"name": "pre_raid", "stage": "pre-raid", "ids": [9001, 9002]}, {"name": "raid", "stage": "raid", "ids": [1]}]
    assert P.set_changes(old, new, db) == [{"set": "pre-raid", "added": ["Mighty Helm"], "removed": ["Old Hat"]}]
    assert P.set_changes(None, new, db) == []


def test_run_finds_simmed_upgrades_without_the_llm(data_dir, fake_wow, fake_cli):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    assert eng.runner.run_modules()["gear"].ok
    r = eng.module("gear").results(eng.ctx)["Testy Shaman"]
    picks = {p["name"]: p for p in r["advice"]["picks"]}
    assert picks["Mighty Helm"]["gain"] == pytest.approx(20) and picks["Mighty Helm"]["stage"] == "pre-raid"
    assert picks["Handy Belt"]["from"] == "quest: Belts (Shadowfang Keep)"
    assert r["advice"]["path"][0]["place"] == "Shadowfang Keep"
    assert r["advice"]["path"][0]["gain"] == pytest.approx(30)       # helm and belt simmed together
    lua = (fake_wow / "Interface" / "AddOns" / "IdiotGear" / "GearWeights.lua").read_text()
    assert "IdiotCheckGear_Picks" in lua and 'name = "Mighty Helm", slot = "Head", gain = 20, step = 1' in lua
    assert not eng.module("gear").needs_run(eng.ctx)


def test_missing_lists_keep_the_weights_and_retry_later(data_dir, fake_wow, fake_cli):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)                  # no lists here, and downloads are off
    m = eng.module("gear")
    assert eng.runner.run_modules()["gear"].ok
    r = m.results(eng.ctx)["Testy Shaman"]
    assert r["scale"] and "downloads are off" in r["advice"]["error"]
    assert not m.needs_run(eng.ctx)
    from idiot_suite.core import atomic
    res = m.results(eng.ctx)
    res["Testy Shaman"]["advice"]["retry_at"] = time.time() - 1
    atomic.write_json(m.state(eng.ctx).file("results.json"), res)
    assert not m.needs_run(eng.ctx)                                  # downloads still off: trying again can't help
    eng.settings.module("gear")["downloads_ok"] = True
    assert m.needs_run(eng.ctx)


def test_path_is_ordered_by_what_the_level_can_do(monkeypatch):
    zones = [{"id": 209, "name": "Shadowfang Keep"}, {"id": 1, "name": "Stratholme"}, {"id": 2, "name": "Naxxramas"}]
    at = lambda z: {"drop": {"npcId": 7, "zoneId": z}}
    extra = [item(21, "Keep Hat", 1, src=at(209)), item(22, "Keep Belt", 8, src=at(209)),
             item(23, "Strat Hat", 1, src=at(1)), item(24, "Strat Boots", 10, src=at(1)),
             item(25, "Naxx Hat", 1, src=at(2)), item(26, "Vendor Hat", 1, src={"soldBy": {"npcName": "Bob"}}),
             item(28, "Keep Boots", 10, src=at(209)),
             item(29, "Own Legs", 9, src={"crafted": {"profession": 8}}, bindType=1),
             item(27, "Lucky Ring", 11, src={"drop": {"otherName": "World Drop"}})]
    extra += [item(100 + n, f"Strat junk {n}", 5, src=at(1), req=57) for n in range(6)]
    db = P.ItemDb({"items": extra, "zones": zones, "npcs": [{"id": 7, "name": "Boss"}]})
    gains = {21: 20, 22: 5, 23: 30, 24: 10, 25: 60, 26: 12, 27: 90, 28: 4, 29: 8}

    def sim(cli, req, work, name):
        worn = req["raid"]["parties"][0]["players"][0]["equipment"]["items"]
        return 100.0 + sum(gains.get(i.get("id"), 0) for i in worn)
    monkeypatch.setattr(wowsims, "run_sim", sim)
    request = {"raid": {"parties": [{"players": [{"equipment": {"items": [{} for _ in range(17)]}}]}]}}
    rows = [(P.TYPE_SLOTS[db.items[i]["type"]][0], i, "") for i in gains]
    picks = P.sim_picks("", request, 100.0, rows, snap(level=22), db, "", keep_all=True)
    steps = P.path(picks, 22, db, "", request, 100.0, "")
    # the vendor's hat is worse than the one from step 1, the random ring can't be planned, and the legs need a
    # profession we don't know about
    assert [(s["when"], s["place"], [i["name"] for i in s["items"]], s["gain"], s["dps"]) for s in steps] == [
        ("now", "Shadowfang Keep", ["Keep Hat", "Keep Belt", "Keep Boots"], 29, 129),
        ("later", "Stratholme", ["Strat Hat", "Strat Boots"], 16, 145),
        ("raid", "Naxxramas", ["Naxx Hat"], 30, 175)]
    lines = P.path_lines(steps)
    assert lines[1] == "1. Shadowfang Keep: +29 DPS, to 129" and lines[2] == "     Head: Keep Hat - Boss"
    assert "2. Stratholme, about level 57: +16 DPS, to 145" in lines
    assert P.path(picks, 60, db, "", request, 100.0, "")[0]["place"] == "Stratholme"   # high enough: best first
    # Stratholme is three levels off: nothing for now that it replaces right after
    near = P.path(picks, 54, db, "", request, 100.0, "")
    assert [i["name"] for i in near[0]["items"]] == ["Keep Belt"] and near[1]["place"] == "Stratholme"
    luck = P.lucky(picks, steps, 100.0)
    assert [(p["name"], bool(p["own"])) for p in luck] == [("Lucky Ring", False), ("Own Legs", True)]
    drop, own = P.path_lines(steps, luck)[-2:]
    assert drop.startswith("Can't be planned, but grab it if you see it (random") and "Lucky Ring (+90 DPS)" in drop
    assert own.startswith("Only if you have the profession") and "Own Legs (" in own and "+8 DPS" in own
    assert not P.lucky([dict(p, gain=0.1) for p in picks], [], 100.0)   # too small to bother with


def fights(gains):
    """A stand-in sim: 100 DPS plus what each worn item is worth."""
    def sim(cli, req, work, name):
        worn = req["raid"]["parties"][0]["players"][0]["equipment"]["items"]
        return 100.0 + sum(gains.get(i.get("id"), 0) for i in worn)
    return sim


def test_path_never_pairs_a_two_hander_with_an_off_hand(monkeypatch):
    db = P.ItemDb({"items": [item(1, "Big Axe", 13, weaponType=1, handType=4), item(3, "Keep Shield", 13, weaponType=7,
                                                                                  handType=3)],
                   "zones": [{"id": 209, "name": "Shadowfang Keep"}], "npcs": []})
    request = {"raid": {"parties": [{"players": [{"equipment": {"items": [{} for _ in range(17)]}}]}]}}
    for big, shield, want in ((30, 10, ["Big Axe"]), (8, 10, ["Keep Shield"])):
        monkeypatch.setattr(wowsims, "run_sim", fights({1: big, 3: shield}))
        picks = P.sim_picks("", request, 100.0, [(14, 1, ""), (15, 3, "")], snap(level=60, gear=[False] * 17), db, "")
        steps = P.path(picks, 60, db, "", request, 100.0, "")
        assert [i["name"] for s in steps for i in s["items"]] == want


def test_weapons_keep_an_enchant_they_can_have():
    db = P.ItemDb({"items": [item(1, "Sword", 13, weaponType=9, handType=2), item(2, "Mace", 13, weaponType=4, handType=1),
                             item(3, "Big Mace", 13, weaponType=4, handType=4)]})
    items = [{} for _ in range(17)]
    items[14] = {"id": 1, "enchant": 77}
    req = {"raid": {"parties": [{"players": [{"equipment": {"items": items}}]}]}}
    on = lambda i: P.swapped(req, 14, db.items[i], db)["raid"]["parties"][0]["players"][0]["equipment"]["items"][14]
    assert on(2) == {"id": 2, "enchant": 77} and on(3) == {"id": 3}


def test_easier_steps_are_not_crowded_out_and_60_is_high_enough(monkeypatch):
    zones = [{"id": 2, "name": "Naxxramas"}, {"id": 3, "name": "Maraudon"}]
    raid = [item(100 + k, f"Raid {k}", k, src={"drop": {"npcId": 7, "zoneId": 2}}, req=60) for k in range(1, 11)]
    raid += [item(200 + k, f"Raid B{k}", k, src={"drop": {"npcId": 7, "zoneId": 2}}, req=60) for k in range(1, 11)]
    easy = [item(300, "Easy Hat", 1, src={"drop": {"npcId": 7, "zoneId": 3}}, req=60)]
    easy += [item(400 + n, f"Low {n}", 5, src={"drop": {"npcId": 7, "zoneId": 3}}, req=40) for n in range(4)]
    db = P.ItemDb({"items": raid + easy, "zones": zones, "npcs": [{"id": 7, "name": "Boss"}]})
    assert db.place_level("Maraudon", db.items[300]) == 60
    gains = {**{i["id"]: 20 for i in raid}, 300: 5}
    monkeypatch.setattr(wowsims, "run_sim", fights(gains))
    request = {"raid": {"parties": [{"players": [{"equipment": {"items": [{} for _ in range(17)]}}]}]}}
    s = snap(level=60, gear=[False] * 17)
    found = P.sim_picks("", request, 100.0, [(P.TYPE_SLOTS[db.items[i]["type"]][0], i, "") for i in gains], s, db, "")
    steps = P.path(found, 60, db, "", request, 100.0, "")
    assert (steps[0]["when"], steps[0]["place"]) == ("now", "Maraudon")
    shown = P.top_picks(found, steps)
    assert len(found) == 21 and len(shown) < 21 and 300 in {p["id"] for p in shown}


def test_why_not():
    db = P.ItemDb(DB)
    assert [P.why_not(db.items[i], snap(), db) for i in (9001, 9003, 9005, 9006, 9008)] == \
        ["", "it needs about level 60", "it's for the other side", "their class can't use it", "their class can't use it"]
    off = item(1, "Off Sword", 13, weaponType=4, handType=3)
    assert not P.usable(off, snap(), db) and P.usable(off, snap(**{"class": "ROGUE"}), db)


def test_gear_only_the_crafter_can_wear():
    db = P.ItemDb({"items": [item(1, "Own Legs", 9, src={"crafted": {"profession": 8}}, bindType=1),
                             item(2, "Sold Legs", 9, src={"crafted": {"profession": 8}}, bindType=2)]})
    own, sold = db.items[1], db.items[2]
    assert P.usable(own, snap(), db) and P.make_pick(8, own, "", [""] * 17, snap(), db)["maybe"]   # not known: say so
    assert P.usable(own, snap(professions=[165]), db) and not P.usable(own, snap(professions=[197]), db)
    assert not P.make_pick(8, own, "", [""] * 17, snap(professions=[165]), db)["maybe"]
    assert P.usable(sold, snap(professions=[]), db)


# ---------------------------------------------------------------- questions, with and without the LLM
def with_llm(eng, monkeypatch, reply):
    eng.settings.llm.update(enabled=True)
    calls = []

    def chat(llm, system, user, schema, timeout=0):
        calls.append(user)
        if isinstance(reply, Exception):
            raise reply
        return reply
    monkeypatch.setattr(A, "chat", chat)
    return calls


def test_chat_only_talks_to_this_pc():
    with pytest.raises(ValueError):
        A.chat({"url": "http://192.168.1.9:11434"}, "s", "u", {})


def test_llm_choices_are_limited_to_the_lists(monkeypatch):
    monkeypatch.setattr(A, "chat", lambda *a, **k: {"slots": ["feet", "tail"], "skip": ["raid", "raid", "fun"],
                                                    "only": ["raid", "quest"]})
    assert not A.is_general("is it raining") and A.is_general("What should I do first?")
    assert A.read_question({}, "x") == {"slots": ["feet"], "skip": ["raid"], "only": ["quest"]}


def test_understanding_names_without_the_llm():
    db = P.ItemDb(dict(DB, items=ITEMS + [
        item(9100, "Reef Axe", 13), item(9101, "Encarmine Boots", 10, src={"quest": {"name": "Q", "zoneId": 15}}),
        item(9102, "Defias Boots", 10, src={"drop": {"npcId": 7, "zoneId": 1581}})],
        zones=DB["zones"] + [{"id": 15, "name": "Dustwallow Marsh"}, {"id": 1581, "name": "The Deadmines"}]))
    see = lambda q, read=None: A.understand(q, db, read)
    # the questions a small model got wrong on real characters
    assert see("is teh reef ax any good")["items"] == [9100]
    w = see("are there good boots from deadmines")
    assert w["items"] == [] and w["places"] == ["The Deadmines"] and w["slots"] == [10]
    w = see("whats the best thing for me in SFK")
    assert w["places"] == ["Shadowfang Keep"] and not w["items"] and not w["slots"]
    assert see("should i get a new belt")["slots"] == [8]
    w = see("what should I do first")
    assert not w["items"] and not w["places"] and not w["slots"] and w["kinds"] is None
    assert see("how good is Encarmine")["items"] == [9101]             # part of a name
    assert see("is Reef Axe better than Defias Boots")["items"] == [9100, 9102]
    assert see("best st trinket")["places"] == []                     # single target, not Sunken Temple
    assert see("encarmine stuff", {"slots": [], "skip": ["raid"], "only": []})["items"] == []
    w = see("are there good boots from deadmines", {"slots": ["feet"], "skip": [], "only": ["vendor", "random"]})
    assert w["kinds"] is None                                         # the place already says where
    # what the LLM adds
    read = {"slots": ["feet"], "skip": ["raid"], "only": []}
    w = see("something for my toes but I can't raid", read)
    assert w["slots"] == [10] and w["kinds"] == set(P.KINDS) - {"raid"}
    assert A.scope(w) == "feet, without raids"
    assert see("reef axe", read)["kinds"] is None                     # a named item is just that item


def test_questions(data_dir, fake_wow, fake_cli, monkeypatch):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    eng.runner.run_modules()
    m = eng.module("gear")
    ask = lambda q: m.ask(eng.ctx, "Testy Shaman", q)
    assert ask("is Mighty Helm good?").startswith("Yes, Mighty Helm is an upgrade: +20 DPS")
    assert ask("is mihgty helm good?").startswith("Yes, Mighty Helm")
    assert ask("any belt for me?").startswith("Best for you (waist): Handy Belt, +10 DPS")
    out = ask("what should I get in SFK")
    assert out.startswith("Best for you (from Shadowfang Keep): Mighty Helm") and "Handy Belt" in out
    assert "1. Shadowfang Keep: +30 DPS, to 130" in ask("what should I do first")
    assert "needs about level 60" in ask("is Raid Helm good")
    out = ask("is Mage Boots good")
    assert out == "This character can't wear Mage Boots: their class can't use it."
    assert "hasn't been simmed" in m.ask(eng.ctx, "Nobody", "helm?")
    # with it: conditions in your own words
    calls = with_llm(eng, monkeypatch, {"slots": [], "skip": [], "only": ["vendor"]})
    out = ask("what can I just buy")
    assert out.startswith("What fits (only vendors):") and "Horde Gloves" in out and "Mighty Helm" not in out
    assert "1. Shadowfang Keep (vendors): +5 DPS" in out                          # and a path made of just those
    assert len(calls) == 1
    with_llm(eng, monkeypatch, ConnectionRefusedError("connection refused"))
    out = ask("any belt for me?")
    assert "Handy Belt, +10 DPS" in out and "The LLM didn't answer" in out


def test_no_llm_calls_during_a_run(data_dir, fake_wow, fake_cli, monkeypatch):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    calls = with_llm(eng, monkeypatch, {})
    assert eng.runner.run_modules()["gear"].ok and calls == []


# ---------------------------------------------------------------- staying current
def test_engine_update_brings_new_lists_and_resims(data_dir, fake_wow, fake_cli, monkeypatch):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    m, cfg = eng.module("gear"), eng.settings.module("gear")
    eng.runner.run_modules()
    assert not m.needs_run(eng.ctx) and not m.update_due(eng.ctx)     # off unless the player ticks it
    cfg.update(auto_update=True, downloads_ok=True, cli_path="")
    monkeypatch.setattr(wowsims, "find_cli", lambda d, c="": fake_cli)
    checks = []
    monkeypatch.setattr(wowsims, "download_latest", lambda d, say, have="": (checks.append(have), ("", have))[1])
    assert m.needs_run(eng.ctx)
    eng.runner.run_modules()
    assert checks == [TAG] and not m.needs_run(eng.ctx)              # asked once; nothing newer
    st = m.state(eng.ctx)
    st.set("engine_checked", time.time() - 8 * 86400)
    assert m.update_due(eng.ctx)                                      # and again a week later
    # a different engine file: everything is simmed again with it
    st.set("engine_checked", time.time())
    monkeypatch.setattr(wowsims, "cli_version", lambda c: "v1.0.200")
    os.utime(fake_cli, (1, 1))
    assert m.needs_run(eng.ctx)


def test_download_checks_the_checksum(data_dir, monkeypatch):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr(wowsims.cli_name(), b"engine")
    blob = buf.getvalue()
    plat = "windows_amd64" if os.name == "nt" else "linux_amd64"
    asset = {"name": f"wowsimcli_{plat}.zip", "browser_download_url": "zip", "digest": "sha256:" + "0" * 64}
    rel = {"tag_name": "v2.0.0", "assets": [asset]}
    monkeypatch.setattr(wowsims, "_get", lambda url, timeout=0: blob if url == "zip" else json.dumps(rel).encode())
    for wrong in (asset["digest"], "", None, "md5:1"):               # no checksum counts as a wrong one
        asset["digest"] = wrong
        with pytest.raises(ValueError):
            wowsims.download_latest(str(data_dir), lambda t: None)
    assert not wowsims.find_cli(str(data_dir))
    asset["digest"] = "sha256:" + hashlib.sha256(blob).hexdigest()
    assert wowsims.download_latest(str(data_dir), lambda t: None)[1] == "v2.0.0"
    asset["browser_download_url"] = "not fetched"                     # already newest: no download
    assert wowsims.download_latest(str(data_dir), lambda t: None, "v2.0.0")[1] == "v2.0.0"


def test_engine_never_reports_home(monkeypatch):
    seen = {}
    monkeypatch.setattr(wowsims.subprocess, "run", lambda args, **k: seen.update(k))
    wowsims._run(["x"])
    assert seen["env"]["DO_NOT_TRACK"] == "1"


def test_unknown_suffix_keeps_the_item(monkeypatch):
    req = {"raid": {"parties": [{"players": [{"equipment": {"items": [{"id": 25, "random_suffix": 1017}, {}]}}]}]}}

    def sim(cli, r, w, n):
        if any(i.get("random_suffix") for i in r["raid"]["parties"][0]["players"][0]["equipment"]["items"]):
            raise ValueError("Sim error: No random suffix with id: 1017")
        return 100.0
    monkeypatch.setattr(wowsims, "run_sim", sim)
    assert G.sim_known_items("cli", req, ".") == (100.0, [])
    assert req["raid"]["parties"][0]["players"][0]["equipment"]["items"][0] == {"id": 25}


def weapon(i, hand, dps, speed_type=4, **more):
    w = item(i, f"Weapon {i}", 13, weaponType=speed_type, handType=hand, armorType=0, req=18, **more)
    w["scalingOptions"]["0"]["unroundedDps"] = dps
    return w


def test_one_hand_or_two_is_simmed(monkeypatch):
    """A two-hander's talents and seals aren't in the weights: the difference is measured with plain weapons."""
    twos = [weapon(100 + n, 4, 20 + n) for n in range(3)]
    ones = [weapon(200 + n, 2, 14 + n) for n in range(4)]
    odd = [weapon(99, 2, 50, 2), weapon(98, 4, 50, itemEffects=[{"x": 1}])]  # a dagger, and one with a proc
    db = P.ItemDb({"items": twos + ones + odd})
    raw, asked = {"MainHandDps": 3.0, "Strength": 0.5}, []

    def sim(cli, req, workdir, name):
        g = req["raid"]["parties"][0]["players"][0]["equipment"]["items"]
        asked.append((g[14]["id"], g[15].get("id")))
        main, off = db.items[g[14]["id"]], db.items.get(g[15].get("id"))
        dps = lambda i: i["scalingOptions"]["0"]["unroundedDps"]
        return 100 + 3 * dps(main) + (1.5 * dps(off) + 4 if off else 0) + (30 if main["handType"] == 4 else 0)

    monkeypatch.setattr(wowsims, "run_sim", sim)
    req = {"raid": {"parties": [{"players": [{"equipment": {"items": [{"id": 1}] * 17}}]}]}}
    me = snap(**{"class": "WARRIOR"})
    assert P.hand_gap("", req, me, raw, db, "") == {"one": -30, "dual": -26}
    assert not {98, 99} & {i for pair in asked for i in pair}
    assert req["raid"]["parties"][0]["players"][0]["equipment"]["items"][14] == {"id": 1}   # the request is untouched
    assert P.hand_gap("", req, dict(me, **{"class": "PALADIN"}), raw, db, "") == {"one": -30}
    assert P.hand_gap("", req, dict(me, level=19), raw, db, "") == {"one": -30}             # two weapons: from 20
    assert P.hand_gap("", req, dict(me, **{"class": "MAGE"}), raw, db, "") == {}
    assert P.hand_gap("", req, me, raw, P.ItemDb({"items": ones}), "") == {}
    r = {"spec_name": "x", "generated": "x", "level": 21, "scale": {"Strength": 1}, "raw": raw}
    assert "hands = { dual = -52, one = -60 } }," in G.lua_weights({"A": dict(r, hands={"one": -60, "dual": -52})})
    assert "hands" not in G.lua_weights({"A": r})
