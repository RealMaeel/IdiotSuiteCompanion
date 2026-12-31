"""The move from the seven earlier addons to the five: nothing the player chose or the companion learned gets lost."""
import os
import shutil
import subprocess

import pytest

from idiot_suite.core import addons, regroup, wowproc
from idiot_suite.modules.shared import read_saved

LUA = shutil.which("lua5.3") or shutil.which("texlua") or shutil.which("lua")
OLD = list(regroup.TITLES)
SAVED = {
    "IdiotFilter": 'IdiotFilterDB = {\n["settings"] = {\n["threshold"] = 0.97,\n["enabled"] = true,\n},\n}\nIdiotSuiteButtonDB = {\n["angle"] = 10,\n}\n',
    "IdiotFilter_Notes": 'IdiotFilterNotesDB = {\n["players"] = {\n["bob stone"] = {\n["note"] = "caf\u00e9 \\"rude\\"",\n},\n},\n}\nIdiotSuiteButtonDB = {\n["angle"] = 10,\n}\n',
    "IdiotCheck_Range": 'IdiotCheckRangeDB = {\n["pos"] = {\n},\n["range"] = {\n["enabled"] = true,\n["rowHeight"] = 12,\n},\n}\n',
    "IdiotCheck_MobStats": 'IdiotCheckMobStatsDB = {\n["settings"] = {\n["enabled"] = true,\n["iconSize"] = 30,\n},\n}\n',
    "IdiotCheck_Gear": 'IdiotCheckGearDB = {\n["chars"] = {\n},\n}\n',
    "IdiotPrep": 'IdiotPrepDB = {\n["ahead"] = 10,\n}\n',
    "IdiotStash": 'IdiotStashDB = {\n["tooltip"] = false,\n}\n',
}
LEARNED = {"IdiotFilter": "LearnedModel.lua", "IdiotFilter_Notes": "Synced.lua",
           "IdiotCheck_MobStats": "MobStatsLearned.lua", "IdiotCheck_Gear": "GearWeights.lua"}


@pytest.fixture
def pc(tmp_path):
    return make(tmp_path, OLD)


def make(tmp_path, have):
    wow = tmp_path / "_forever_"
    for acc in ("ONE", "TWO"):
        sv = wow / "WTF" / "Account" / acc / "SavedVariables"
        sv.mkdir(parents=True)
        for name in have:
            (sv / f"{name}.lua").write_bytes(("\n" + SAVED[name]).replace("\n", "\r\n").encode())
            os.utime(sv / f"{name}.lua", (1_700_000_000, 1_700_000_000))
    for name in have:
        d = wow / "Interface" / "AddOns" / name
        d.mkdir(parents=True)
        (d / f"{name}.toc").write_text("## Version: 1.0.0\n")
        if name in LEARNED:
            (d / LEARNED[name]).write_text(f"-- learned by {name}\n")
    (tmp_path / "data").mkdir()
    return wow


def names(wow):
    return sorted(p.name for p in (wow / "Interface" / "AddOns").iterdir())


def saved(wow, addon, var, acc="ONE"):
    return read_saved(str(wow / "WTF" / "Account" / acc / "SavedVariables" / f"{addon}.lua"), var)


def update(wow, **kw):
    said = []
    res = addons.install_all(str(wow), only_installed=True, say=said.append, data_dir=str(wow.parent / "data"), **kw)
    return res, " ".join(said)


def run_lua(path, code):
    """The file as the game loads it."""
    if not LUA:
        return None
    r = subprocess.run([LUA, "-e", f"dofile([[{path}]]) io.write(tostring({code}))"], capture_output=True, text=True)
    assert r.returncode == 0, r.stderr
    return r.stdout


def test_everything_moves(pc, tmp_path):
    assert {st["action"] for st in addons.status(str(pc))} == {"update"}
    assert addons.status(str(pc))[0]["installed"] == "as Idiot Filter, Idiot Filter Notes"
    res, said = update(pc)
    assert len(res) == 5 and all(v and not e for _, v, e in res)
    assert names(pc) == ["IdiotChat", "IdiotCombat", "IdiotGear", "IdiotLeveling", "IdiotProfessions"]
    for acc in ("ONE", "TWO"):
        assert saved(pc, "IdiotChat", "IdiotFilterDB", acc)["settings"]["threshold"] == 0.97
        assert "café" in saved(pc, "IdiotChat", "IdiotFilterNotesDB", acc)["players"]["bob stone"]["note"]
        assert saved(pc, "IdiotCombat", "IdiotCheckRangeDB", acc)["range"]["rowHeight"] == 12
        assert saved(pc, "IdiotCombat", "IdiotCheckMobStatsDB", acc)["settings"]["iconSize"] == 30
        assert saved(pc, "IdiotLeveling", "IdiotPrepDB", acc)["ahead"] == 10
        assert saved(pc, "IdiotProfessions", "IdiotStashDB", acc)["tooltip"] is False
    sv = pc / "WTF" / "Account" / "ONE" / "SavedVariables"
    assert os.path.getmtime(sv / "IdiotChat.lua") == 1_700_000_000   # sharing goes by when something was saved
    assert run_lua(sv / "IdiotChat.lua", "IdiotFilterDB.settings.enabled") in (None, "true")
    base = pc / "Interface" / "AddOns"
    assert (base / "IdiotChat" / "Filter" / "LearnedModel.lua").read_text() == "-- learned by IdiotFilter\n"
    assert (base / "IdiotChat" / "Notes" / "Synced.lua").read_text() == "-- learned by IdiotFilter_Notes\n"
    assert (base / "IdiotCombat" / "MobStats" / "MobStatsLearned.lua").read_text() == "-- learned by IdiotCheck_MobStats\n"
    assert (base / "IdiotGear" / "GearWeights.lua").read_text() == "-- learned by IdiotCheck_Gear\n"
    assert "turned off" not in said and "backup" in said
    # the backup has both, and nothing is left to do
    b, = (tmp_path / "data" / "backup").iterdir()
    assert sorted(p.name for p in (b / "AddOns").iterdir()) == sorted(OLD)
    assert (b / "WTF" / "Account" / "TWO" / "SavedVariables" / "IdiotStash.lua").exists()
    assert update(pc) == ([], "")


def test_parts_you_did_not_have_start_off(tmp_path):
    wow = make(tmp_path, ["IdiotFilter", "IdiotCheck_Range", "IdiotPrep"])
    # Mob Stats was removed long ago, its data is still there
    (wow / "WTF" / "Account" / "ONE" / "SavedVariables" / "IdiotCheck_MobStats.lua").write_text(SAVED["IdiotCheck_MobStats"])
    res, said = update(wow)
    assert [n for n, _, _ in res] == ["IdiotChat", "IdiotCombat", "IdiotLeveling"]
    assert names(wow) == ["IdiotChat", "IdiotCombat", "IdiotLeveling"]
    assert "Mob Stats" in said and "quest icons" in said
    assert "player notes" in said and "Idiot Suite" in said
    assert saved(wow, "IdiotChat", "IdiotFilterNotesDB") == {"parts": {"notes": False}}
    new = saved(wow, "IdiotCombat", "IdiotCheckMobStatsDB", "TWO")["settings"]
    assert new == {"enabled": False, "autoCombatLog": False, "recordBags": False}
    one = wow / "WTF" / "Account" / "ONE" / "SavedVariables"
    assert run_lua(one / "IdiotCombat.lua", "IdiotCheckMobStatsDB.settings.enabled") in (None, "false")
    assert run_lua(one / "IdiotCombat.lua", "IdiotCheckMobStatsDB.settings.iconSize") in (None, "30")
    assert run_lua(one / "IdiotCombat.lua", "IdiotCheckRangeDB.range.enabled") in (None, "true")
    assert run_lua(one / "IdiotLeveling.lua", "IdiotPrepDB.marks.questIcons") in (None, "false")


def test_mob_stats_alone_brings_the_quest_icons(tmp_path):
    wow = make(tmp_path, ["IdiotCheck_MobStats"])
    update(wow)
    assert names(wow) == ["IdiotCombat", "IdiotLeveling"]
    sv = wow / "WTF" / "Account" / "ONE" / "SavedVariables"
    assert run_lua(sv / "IdiotCombat.lua", "IdiotCheckRangeDB.range.enabled") in (None, "false")
    assert not (sv / "IdiotLeveling.lua").exists()   # its defaults, and Mob Stats' choices at login


def test_nothing_moves_while_wow_runs(pc):
    wowproc.set_override(lambda d: True)
    res, said = update(pc)
    assert res == [("addons", None, "close WoW first.")] and "close WoW" in said
    assert names(pc) == sorted(OLD) and not saved(pc, "IdiotChat", "IdiotFilterDB")


def test_a_failure_puts_the_old_ones_back(pc, monkeypatch):
    real, calls = addons._install, []

    def fails(wow, name, bundle):
        calls.append(name)
        if len(calls) == 3:
            raise PermissionError("in use")
        return real(wow, name, bundle)
    monkeypatch.setattr(addons, "_install", fails)
    res, _ = update(pc)
    assert res[0][2] and names(pc) == sorted(OLD)
    # you play on with the old ones; the next try takes that along
    p = pc / "WTF" / "Account" / "ONE" / "SavedVariables" / "IdiotPrep.lua"
    p.write_text(SAVED["IdiotPrep"].replace("10", "3"))
    monkeypatch.setattr(addons, "_install", real)
    update(pc)
    assert len(names(pc)) == 5 and saved(pc, "IdiotLeveling", "IdiotPrepDB")["ahead"] == 3


def test_a_move_cut_off_halfway_is_finished(pc):
    base = pc / "Interface" / "AddOns"
    for name in OLD:
        os.replace(base / name, base / (name + regroup.ASIDE))
    update(pc)
    assert len(names(pc)) == 5 and not any(n.endswith(regroup.ASIDE) for n in names(pc))
    assert (base / "IdiotGear" / "GearWeights.lua").read_text() == "-- learned by IdiotCheck_Gear\n"


def test_an_old_addon_coming_back_never_replaces_newer_data(pc):
    update(pc)
    new = pc / "WTF" / "Account" / "ONE" / "SavedVariables" / "IdiotProfessions.lua"
    new.write_text('\nIdiotStashDB = {\n["tooltip"] = true,\n}\n')           # the game saved since
    old = pc / "Interface" / "AddOns" / "IdiotStash"
    old.mkdir()
    update(pc)
    assert "IdiotStash" not in names(pc) and saved(pc, "IdiotProfessions", "IdiotStashDB")["tooltip"] is True


def test_addons_turned_off_for_a_character_stay_off(pc):
    char = pc / "WTF" / "Account" / "ONE" / "Realm" / "Testy"
    char.mkdir(parents=True)
    (char / "AddOns.txt").write_text("IdiotStash: disabled\nIdiotCheck_Range: disabled\nIdiotCheck_MobStats: enabled\n")
    update(pc)
    assert (char / "AddOns.txt").read_text().splitlines()[-1] == "IdiotProfessions: disabled"


def test_modules_wait_until_the_addons_are_moved(pc, tmp_path):
    from idiot_suite.engine import Engine
    eng = Engine(str(tmp_path / "data"))
    eng.settings.data["wow_dir"] = str(pc)
    assert "Addons tab" in eng.module("mobstats").inactive_reason(eng.ctx)
    update(pc)
    assert eng.module("mobstats").inactive_reason(eng.ctx) == ""
