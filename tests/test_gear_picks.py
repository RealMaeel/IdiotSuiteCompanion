"""What to get next: current gear lists, simmed upgrades, the LLM plan and questions, and engine updates."""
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
    items = P.swapped(req, 14, db.items[9010])["raid"]["parties"][0]["players"][0]["equipment"]["items"]
    assert items[14] == {"id": 9010} and items[15] == {}
    assert P.swapped(req, 0, db.items[9001])["raid"]["parties"][0]["players"][0]["equipment"]["items"][0] == \
        {"id": 9001, "enchant": 5}
    assert "Old Sword and Old Sword" == P.make_pick(14, db.items[9010], "", P.worn_names(s, db), True, db)["replaces"]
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
    assert "plan" not in r                                            # the LLM is off
    lua = (fake_wow / "Interface" / "AddOns" / "IdiotCheck_Gear" / "GearWeights.lua").read_text()
    assert "IdiotCheckGear_Picks" in lua and 'name = "Mighty Helm", slot = "Head", gain = 20' in lua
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
    assert m.needs_run(eng.ctx)


# ---------------------------------------------------------------- the LLM part
def with_llm(eng, monkeypatch, reply):
    eng.settings.llm.update(enabled=True)
    calls = []

    def chat(llm, system, user, schema, timeout=0):
        calls.append((system, user))
        out = reply(system, user)
        if isinstance(out, Exception):
            raise out
        return out
    monkeypatch.setattr(A, "chat", chat)
    return calls


def test_plan_uses_only_listed_items_and_true_numbers(data_dir, fake_wow, fake_cli, monkeypatch):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    calls = with_llm(eng, monkeypatch, lambda s, u: {
        "steps": [{"item": 2, "why": "It comes from a quest."}, {"item": 1, "why": "It gives +999 DPS."},
                  {"item": 1, "why": "again"}, {"item": 77, "why": "made up"}, {"item": 0, "why": "none"}],
        "summary": "Go get the Raid Helm first."})
    eng.runner.run_modules()
    plan = eng.module("gear").results(eng.ctx)["Testy Shaman"]["plan"]
    assert len(calls) == 1 and "1. " in calls[0][1]
    assert len(plan["steps"]) == 2 and plan["steps"][0]["why"] == "It comes from a quest."
    assert plan["steps"][1]["why"] == ""        # 999 isn't in the facts
    assert plan["summary"] == ""                # Raid Helm is a real item, but not one it was given


def test_llm_trouble_leaves_the_upgrades(data_dir, fake_wow, fake_cli, monkeypatch):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    with_llm(eng, monkeypatch, lambda s, u: ConnectionRefusedError("connection refused"))
    assert eng.runner.run_modules()["gear"].ok
    r = eng.module("gear").results(eng.ctx)["Testy Shaman"]
    assert r["advice"]["picks"] and not r.get("plan")


def test_plan_waits_until_wow_is_closed(data_dir, fake_wow, fake_cli, monkeypatch):  # noqa: F811
    from idiot_suite.core import wowproc
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    calls = with_llm(eng, monkeypatch, lambda s, u: {"steps": [{"item": 1, "why": ""}], "summary": ""})
    m = eng.module("gear")
    wowproc.set_override(lambda d: True)
    assert "gear" in eng.runner.step()                                # simmed at character select...
    assert m.results(eng.ctx)["Testy Shaman"]["advice"]["picks"] and not calls   # ...without the LLM
    assert eng.runner.step() == {}
    wowproc.set_override(lambda d: False)
    assert "gear" in eng.runner.step()
    assert len(calls) == 1 and m.results(eng.ctx)["Testy Shaman"]["plan"]["steps"]
    assert not m.needs_run(eng.ctx)                                   # once for each sim
    eng.runner.run_modules(force=True)
    assert len(calls) == 1


def test_chat_only_talks_to_this_pc():
    with pytest.raises(ValueError):
        A.chat({"url": "http://192.168.1.9:11434"}, "s", "u", {})


def test_questions(data_dir, fake_wow, fake_cli, monkeypatch):  # noqa: F811
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    put_lists(data_dir)
    eng.runner.run_modules()
    m = eng.module("gear")
    ask = lambda q: m.ask(eng.ctx, "Testy Shaman", q)
    # without the LLM: item names, dungeon short names and slots
    assert "Mighty Helm  +20 DPS" in ask("is Mighty Helm good?")
    assert "Handy Belt" in ask("any belt for me?") and "Mighty Helm" not in ask("any belt for me?")
    assert "Mighty Helm" in ask("what should I get in SFK") and "Handy Belt" in ask("what should I get in SFK")
    assert "couldn't tell" in ask("hello there")
    assert "hasn't been simmed" in m.ask(eng.ctx, "Nobody", "helm?")
    # with it: typos are understood, and the answer comes with the numbers under it
    with_llm(eng, monkeypatch, lambda s, u: {"items": ["Mihgty Helm"], "places": [], "slots": []}
             if s == A.READ_SYSTEM else {"answer": "Yes, it is worth 20 DPS."})
    out = ask("is teh mihgty hlem any good")
    assert out.startswith("Yes, it is worth 20 DPS.") and "Mighty Helm  +20 DPS" in out
    # an answer that strays from the sims is dropped; the numbers stay
    with_llm(eng, monkeypatch, lambda s, u: {"items": ["Mighty Helm"]} if s == A.READ_SYSTEM
             else {"answer": "It gives 500 DPS."})
    out = ask("mighty helm?")
    assert "500" not in out and "Mighty Helm  +20 DPS" in out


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
