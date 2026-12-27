import json
import os
import stat
import sys
import zipfile

import pytest

from idiot_suite.core import atomic, wowsims
from idiot_suite.engine import Engine
from idiot_suite.modules import gear as G

HERE = os.path.dirname(os.path.abspath(__file__))

SV = '''
IdiotCheckGearDB = {
["pawnShown"] = {},
["chars"] = {
["Testy Shaman"] = {
["name"] = "Testy Shaman", ["class"] = "SHAMAN", ["race"] = "Tauren", ["level"] = 22,
["talents"] = "-052030012", ["tree"] = 2, ["time"] = 1797700000,
["gear"] = {
{ ["id"] = 10657, }, -- [1]
false, -- [2]
{ ["id"] = 15501, ["enchant"] = 803, ["random_suffix"] = 1017, }, -- [3]
false, false, false, false, false, false, false, false, false, false, false,
{ ["id"] = 15222, }, -- [15]
false,
{ ["id"] = 263412, }, -- [17]
},
},
["Healy"] = { ["name"] = "Healy", ["class"] = "PRIEST", ["race"] = "Scourge", ["level"] = 60,
  ["talents"] = "5-5", ["tree"] = 2, ["gear"] = { { ["id"] = 1, }, }, },
},
}
'''


@pytest.fixture
def fake_cli(tmp_path):
    if os.name == "nt":
        pytest.skip("uses a script as the engine")
    path = tmp_path / "wowsimcli"
    path.write_text(f"#!{sys.executable}\n" + open(os.path.join(HERE, "fake_wowsimcli.py")).read())
    path.chmod(path.stat().st_mode | stat.S_IEXEC)
    return str(path)


def gear_engine(data_dir, wow, cli):
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(wow), account="TESTACCT")
    eng.settings.module("gear").update(cli_path=cli, downloads_ok=False)
    eng.settings.save()
    (wow / "Interface" / "AddOns" / "IdiotCheck_Gear").mkdir(parents=True, exist_ok=True)
    (wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / "IdiotCheck_Gear.lua").write_text(SV)
    spec = wowsims.specs_root(str(data_dir), "v1.0.104")
    os.makedirs(os.path.join(spec, "ui", "specs", "shaman", "enhancement"))
    open(os.path.join(spec, "ui", "specs", "shaman", "enhancement", "defaults.siml"), "w").write("siml 1\n")
    return eng


def test_read_snapshots(fake_wow):
    p = fake_wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables"
    (p / "IdiotCheck_Gear.lua").write_text(SV)
    snaps = G.read_snapshots(str(fake_wow), "TESTACCT")
    g = snaps["Testy Shaman"]
    assert g["level"] == 22 and g["tree"] == 2 and len(g["gear"]) == 17
    assert g["gear"][1] is False and g["gear"][2]["enchant"] == 803


def test_build_request_leveling():
    setup = json.loads(os.popen(f'{sys.executable} {os.path.join(HERE, "fake_wowsimcli.py")} siml parse -json x').read())
    snap = {"name": "G", "race": "Scourge", "level": 22, "talents": "-05", "tree": 2,
            "gear": [{"id": 5, "enchant": 9}, False] + [False] * 15}
    req = G.build_request(setup, snap, 1000)
    p = req["raid"]["parties"][0]["players"][0]
    assert p["race"] == "RaceUndead" and p["level"] == 22 and p["talentsString"] == "-05"
    assert p["equipment"]["items"][0] == {"id": 5, "enchant": 9} and p["equipment"]["items"][1] == {}
    assert "itemSwap" not in p and p["consumables"] == {}
    assert req["encounter"]["targets"][0]["level"] == 24
    assert req["raid"]["buffs"] == {"battleShout": 1} and req["raid"]["parties"][0]["buffs"] == {"x": 1}
    assert req["simOptions"]["randomSeed"] == 1


def test_normalize_and_pawn_tag():
    sc = G.normalize({"Strength": 0.5, "Ap": 0.25, "HitRating": 0.0, "Intellect": -0.01, "MainHandDps": 3})
    assert sc == {"Strength": 1.0, "Ap": 0.5, "MainHandDps": 6.0}
    tag = G.pawn_tag('Idiot Suite - G "x"', sc)
    assert tag == "( Pawn: v1: \"Idiot Suite - G 'x'\": MainHandDps=6, Strength=1, Ap=0.5 )"


def test_gear_run_end_to_end(data_dir, fake_wow, fake_cli):
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    m = eng.module("gear")
    assert m.inactive_reason(eng.ctx) == ""
    assert m.needs_run(eng.ctx)
    res = eng.runner.run_modules()
    assert res["gear"].ok, res["gear"].summary
    r = m.results(eng.ctx)
    g = r["Testy Shaman"]
    assert g["raw"]["Strength"] == pytest.approx(0.5) and g["raw"]["HitRating"] == 0
    # per Pawn point: crit and haste per 1% (haste = 10 rating), the rest per point
    assert g["raw"]["CritRating"] == pytest.approx(2.0) and g["raw"]["HasteRating"] == pytest.approx(3.0)
    assert g["scale"] == {"Strength": 1.0, "Ap": 0.5, "CritRating": 4.0, "HasteRating": 6.0, "MainHandDps": 6.0}
    assert "keep Pawn" in g["note"]
    assert "Stamina" not in g["pawn"]                         # survival comes from Pawn's own scale in game
    assert g["pawn"].startswith('( Pawn: v1: "Idiot Check - Testy Shaman (Enhancement Shaman)": ')
    assert "Ap=0.5" in g["pawn"] and "HitRating" not in g["pawn"]
    assert r["Healy"]["scale"] == {} and "healer" in r["Healy"]["note"]
    lua = (fake_wow / "Interface" / "AddOns" / "IdiotCheck_Gear" / "GearWeights.lua").read_text()
    assert '["Testy Shaman"]' in lua and "Strength = 1" in lua and "MainHandDps = 6" in lua
    assert 'class = "SHAMAN", tree = 2' in lua
    assert "raw = { " in lua and "Strength = 0.5" in lua and "HitRating" not in lua.split("raw = ")[1].split("}")[0]
    assert "survival = {  }" in lua
    assert "Healy" not in lua and "WoWSims Forever" in lua
    # nothing changed -> not due; new gear -> due again
    assert not m.needs_run(eng.ctx)
    sv = fake_wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / "IdiotCheck_Gear.lua"
    sv.write_text(SV.replace("10657", "10658"))
    assert m.needs_run(eng.ctx)
    # accuracy change re-sims too
    eng.runner.run_modules()
    eng.settings.module("gear")["accuracy"] = "fast"
    assert m.needs_run(eng.ctx)


def test_gear_without_engine_or_downloads(data_dir, fake_wow, fake_cli):
    eng = gear_engine(data_dir, fake_wow, "")
    assert "Sim engine not installed" in eng.module("gear").inactive_reason(eng.ctx)
    eng.settings.module("gear")["cli_path"] = fake_cli
    # a spec with no local setup and downloads off: clear message, other characters unaffected
    sv = fake_wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / "IdiotCheck_Gear.lua"
    sv.write_text(SV.replace('["class"] = "SHAMAN"', '["class"] = "MAGE"'))
    res = eng.runner.run_modules()
    assert not res["gear"].ok and "downloads are off" in res["gear"].summary


def test_install_from_zip(tmp_path, data_dir):
    z = tmp_path / "wowsimcli_windows_amd64.zip"
    with zipfile.ZipFile(z, "w") as f:
        f.writestr(wowsims.cli_name(), b"binary")
    path = wowsims.install_from_zip(str(z), str(data_dir))
    assert os.path.isfile(path) and open(path, "rb").read() == b"binary"
    bad = tmp_path / "other.zip"
    with zipfile.ZipFile(bad, "w") as f:
        f.writestr("readme.txt", b"x")
    with pytest.raises(ValueError):
        wowsims.install_from_zip(str(bad), str(data_dir))


def test_use_paths():
    assert wowsims._repo_path("ui/specs/shaman/enhancement/defaults.siml", "../shared/buffs.siml") == \
        "ui/specs/shaman/shared/buffs.siml"
    assert wowsims._repo_path("ui/specs/a/b/defaults.siml", "ui/specs/common.siml") == "ui/specs/common.siml"


def test_gear_runs_while_wow_open_but_others_wait(data_dir, fake_wow, fake_cli):
    from conftest import COMBAT_LINES, write_lines
    from idiot_suite.core import wowproc
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    write_lines(fake_wow / "Logs" / "WoWCombatLog.txt", COMBAT_LINES)
    wowproc.set_override(lambda d: True)          # WoW open (e.g. at character select)
    res = eng.runner.step()
    assert "gear" in res and "mobstats" not in res
    assert eng.runner.step() == {}                # gear caught up; mobstats still waits for WoW to close
    wowproc.set_override(lambda d: False)
    assert "mobstats" in eng.runner.step()


def test_gear_skips_empty_snapshot(data_dir, fake_wow, fake_cli):
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    sv = fake_wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / "IdiotCheck_Gear.lua"
    sv.write_text('IdiotCheckGearDB = { ["chars"] = { ["Testy"] = { ["name"] = "Testy", ["class"] = "SHAMAN", '
                  '["race"] = "Tauren", ["level"] = 23, ["talents"] = "", ["tree"] = 1, '
                  '["gear"] = { false, false, false, }, }, }, }')
    res = eng.runner.run_modules()
    assert res["gear"].ok
    r = eng.module("gear").results(eng.ctx)["Testy"]
    assert r["scale"] == {} and "No gear saved yet" in r["note"]
    assert not eng.module("gear").needs_run(eng.ctx)   # not retried until the snapshot changes


def test_survival_weights_merge_without_resim(data_dir, fake_wow, fake_cli):
    eng = gear_engine(data_dir, fake_wow, fake_cli)
    m = eng.module("gear")
    eng.runner.run_modules()
    assert not m.needs_run(eng.ctx)
    eng.settings.module("gear").update(survival={"Stamina": 0.3, "Armor": 0.005, "Bogus": 5, "Hp5": 0},
                                       survival_custom=True)
    assert m.needs_run(eng.ctx)                                  # survival changed -> rewrite
    res = eng.runner.run_modules()
    assert res["gear"].ok and res["gear"].summary == "Weights file updated."   # no re-sim
    lua = (fake_wow / "Interface" / "AddOns" / "IdiotCheck_Gear" / "GearWeights.lua").read_text()
    assert "Stamina = 0.3" in lua and "Armor = 0.005" in lua and "Bogus" not in lua and "Hp5" not in lua
    r = m.results(eng.ctx)["Testy Shaman"]
    assert "Stamina" not in r["scale"]                           # simmed weights kept separate
    assert "Stamina=0.3" in r["pawn"]
    assert not m.needs_run(eng.ctx)
    assert G.final_scale({"scale": {}}, {"Stamina": 1}) == {}    # nothing simmed -> nothing to add to


def test_survival_defaults_and_clear():
    assert G.survival_weights({}) == {}                                   # Pawn's own values by default
    assert G.survival_weights({"survival": {}, "survival_custom": True}) == {}   # Clear sticks


def test_measured_leaves_hit_to_pawn_below_60():
    r = {"level": 23, "raw": {"Strength": 0.33, "HitRating": 0.0, "ExpertiseRating": 0.0, "CritRating": 2.1}}
    assert G.measured(r) == {"Strength": 0.33, "CritRating": 2.1}
    r["level"] = 60
    assert "HitRating" in G.measured(r)
    assert G.survival_weights({"survival": {"Stamina": 1.5}, "survival_custom": True}) == {"Stamina": 1.5}


def test_unknown_items_are_left_out(tmp_path, fake_cli):
    cli = fake_cli
    req = {"raid": {"parties": [{"players": [{"equipment": {"items": [{"id": 1376}, {"id": 25}, {}]}}]}]},
           "encounter": {}, "simOptions": {"iterations": 10}}
    dps, skipped = G.sim_known_items(cli, req, str(tmp_path))
    assert dps > 0 and skipped == [1376]
    assert req["raid"]["parties"][0]["players"][0]["equipment"]["items"] == [{}, {"id": 25}, {}]


def test_engine_never_reports_home(monkeypatch):
    seen = {}
    monkeypatch.setattr(wowsims.subprocess, "run", lambda args, **k: seen.update(k))
    wowsims._run(["x"])
    assert seen["env"]["DO_NOT_TRACK"] == "1"
