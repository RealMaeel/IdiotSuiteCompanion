"""The checkup's "Fix for me": changing an addon's saved settings, and undoing it (made-up characters)."""


import pytest

from idiot_suite.core import atomic, checkup, checkup_fix, wowproc
from idiot_suite.core.checkup_fix import CantFix, Fixes, set_addon, set_switch, told
from test_checkup import char, eqol, have, saved, wow  # noqa: F401  (wow is a fixture)


@pytest.fixture(autouse=True)
def closed():
    state = {"running": False}
    wowproc.set_override(lambda _dir: state["running"])
    yield state
    wowproc.set_override(None)


def sv(w, addon):
    return w / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / f"{addon}.lua"


def addon_list(w, name):
    return w / "WTF" / "Account" / "TESTACCT" / "91" / name / "AddOns.txt"


def test_only_the_switch_changes():
    text = ('\r\nOther = {\r\n["on"] = true,\r\n}\r\nDB = {\r\n["s"] = "a } \\" [\\"on\\"] = true",\r\n["n"] = 1.50,\r\n'
            '["list"] = {\r\n{\r\n["on"] = true,\r\n}, -- [1]\r\nfalse, -- [2]\r\n},\r\n["on"] = true,\r\n}\r\n')
    assert set_switch(text, "DB", ["on"], False) == text[:text.rindex("true")] + "false" + text[text.rindex("true") + 4:]
    inner = set_switch(text, "DB", ["list", 1, "on"], False)
    assert inner.count("true") == text.count("true") - 1 and '{\r\n["on"] = false,\r\n}, -- [1]' in inner
    # left out because it's at its default
    new = set_switch(text, "DB", ["map"], False)
    assert new == text.replace("DB = {", 'DB = {\r\n["map"] = false,')
    with pytest.raises(CantFix):
        set_switch(text, "DB", ["map", "coords"], False)
    deep = set_switch(text, "DB", ["profiles", "Default", "map"], False, create=True)
    assert '["profiles"] = {\r\n["Default"] = {\r\n["map"] = false,\r\n},\r\n},' in deep
    assert set_switch(deep, "DB", ["profiles", "Default", "map"], True, create=True) == deep.replace("= false,\r\n}", "= true,\r\n}")


@pytest.mark.parametrize("text,keys", [
    ('DB = {\n["on"] = true,\n', ["on"]), ("DB = nil\n", ["on"]), ("Else = {\n}\n", ["on"]), ('DB = {\n["on"] = 1,\n}\n', ["on"]),
    ('DB = {\n["on"] = {\n},\n}\n', ["on"]), ('DB = {\n["a"] = true,\n}\n', ["a", "on"]), ('DB = {\n["a"] true,\n}\n', ["a"]),
    ('DB = {\n}\n', [5]), ('DB = {\n}\n', ['a"b'])])
def test_anything_odd_is_left_alone(text, keys):
    with pytest.raises(CantFix):
        set_switch(text, "DB", keys, False)


def test_addon_list():
    text = "A: enabled\r\nDBM-Core: enabled\r\n"
    assert set_addon(text, "DBM-Core", False) == "A: enabled\r\nDBM-Core: disabled\r\n"
    assert set_addon(text, "B", False) == text + "B: disabled\r\n"
    assert set_addon("A: enabled", "B", False) == "A: enabled\nB: disabled\n"


def test_fix_and_undo(wow, tmp_path, closed):
    have(wow, "OpenMap", "TomTom", "Questie")
    char(wow, "Al-Tester", off=("OpenMap",))
    saved(wow, "TomTom", 'TomTomDB = {\n["profileKeys"] = {\n["Testy Tester - 91"] = "Default",\n["Al Tester - 91"] = "Default",\n},\n}\n')
    sv(wow, "Questie").write_bytes('QuestieConfig = {\r\n["who"] = "J\xf6rg \xff",\r\n["profileKeys"] = {\r\n["Testy Tester"] = "Mine",\r\n'
                                   '["Al Tester"] = "Al",\r\n},\r\n}\r\n'.encode("latin-1"))
    before = {a: sv(wow, a).read_bytes() for a in ("TomTom", "Questie")}
    f = next(x for x in checkup.check(str(wow)) if x["keep"] == "OpenMap")
    plan = f["fix"]
    assert [(c["addon"], c["chars"]) for c in plan["changes"]] == [
        ("TomTom", ["Al Tester", "Testy Tester"])] * 2 + [("Questie", ["Testy Tester"])] and not plan["left"]
    assert plan["notes"] == []                  # Al still has Questie's
    char(wow, "Al-Tester", off=("OpenMap", "Questie"))
    note, = next(x for x in checkup.check(str(wow)) if x["keep"] == "OpenMap")["fix"]["notes"]
    assert note.startswith("Al Tester shares the TomTom setting but doesn't use OpenMap")

    fixes = Fixes(str(tmp_path / "data"))
    closed["running"] = True
    one = fixes.add(f["title"], plan["changes"], f["id"])
    assert fixes.run(str(wow)) == [] and {a: sv(wow, a).read_bytes() for a in before} == before
    fixes = Fixes(str(tmp_path / "data"))       # the companion was restarted in between
    closed["running"] = False
    (got, what), = fixes.run(str(wow))
    assert what == "done" and got["id"] == one["id"]
    assert [x["id"] for x in checkup.check(str(wow))] == []
    assert b"\xf6rg \xff" in sv(wow, "Questie").read_bytes()
    kept = tmp_path / "data" / "backup" / "checkup" / one["id"] / "fix"
    assert (kept / "1-TomTom.lua").read_bytes() == before["TomTom"]
    assert fixes.run(str(wow)) == []

    fixes.undo(one["id"])
    fixes.cancel(one["id"])
    assert fixes.get(one["id"])["state"] == "done"
    fixes.undo(one["id"])
    assert [w for _, w in fixes.run(str(wow))] == ["undone"] and fixes.all == []
    assert [x["chars"] for x in checkup.check(str(wow))] == [["Testy Tester"]]


def test_whole_addon(wow, tmp_path):
    have(wow, "BigWigs", "DBM-Core", "DBM-GUI")
    toc = wow / "Interface" / "AddOns" / "DBM-GUI" / "DBM-GUI.toc"
    toc.write_text("## Interface: 16001\n## RequiredDeps: DBM-Core\n")
    char(wow, "Al-Tester", off=("DBM-Core",))
    char(wow, "Bo-Tester")
    f, = checkup.check(str(wow))
    assert told(f["fix"]["changes"]) == ["Deadly Boss Mods: the whole addon (for Bo Tester, Testy Tester)"]
    assert f["fix"]["notes"] == ["DBM-GUI can't run without Deadly Boss Mods, so that stops too."]
    fixes = Fixes(str(tmp_path / "data"))
    one = fixes.add(f["title"], f["fix"]["changes"])
    char(wow, "Bo-Tester", off=("DBM-Core",))    # the player did that one before WoW closed
    fixes.run(str(wow))
    assert "DBM-Core: disabled" in addon_list(wow, "Testy-Tester").read_text() and checkup.check(str(wow)) == []
    fixes.undo(one["id"])
    fixes.run(str(wow))
    assert "DBM-Core: enabled" in addon_list(wow, "Testy-Tester").read_text()
    assert "DBM-Core: disabled" in addon_list(wow, "Bo-Tester").read_text()     # not the companion's to undo


def test_all_or_nothing(wow, tmp_path, monkeypatch):
    have(wow, "OpenMap", "TomTom", "Questie")
    saved(wow, "TomTom", 'TomTomDB = {\n["a"] = 1,\n}\n')
    saved(wow, "Questie", 'QuestieConfig = {\n["a"] = 1,\n}\n')
    f, = checkup.check(str(wow))
    before = {a: sv(wow, a).read_bytes() for a in ("TomTom", "Questie")}
    fixes, real = Fixes(str(tmp_path / "data")), atomic.write_bytes

    def refuse(path, data):
        if path.endswith("Questie.lua"):
            raise PermissionError("in use")
        real(path, data)
    monkeypatch.setattr(checkup_fix.atomic, "write_bytes", refuse)
    fixes.add(f["title"], f["fix"]["changes"])
    (got, what), = fixes.run(str(wow))
    assert what == "failed" and "in use" in got["error"] and fixes.all == []
    assert {a: sv(wow, a).read_bytes() for a in before} == before


def test_left_to_the_player(wow):
    have(wow, "OpenMap", "TomTom", "Questie")
    saved(wow, "Questie", 'QuestieConfig = {\n["a"] = 1,\n}\n')      # TomTom has no saved settings yet
    f, = checkup.check(str(wow))
    assert [c["addon"] for c in f["fix"]["changes"]] == ["Questie"] and [n for n, _ in f["fix"]["left"]] == ["TomTom"]


def test_window_for_full_bags(wow, tmp_path):
    have(wow, "IdiotGear", "Scrap")
    saved(wow, "Scrap", 'Scrap2Account = {\n["tags"] = {\nnil,\nnil,\nnil,\nnil,\n{\n["autoClean"] = true,\n["auto"] = false,\n},\n},\n}\n')
    assert checkup.check(str(wow)) == []        # this Idiot Gear has no such window
    saved(wow, "IdiotGear", 'IdiotCheckGearDB = {\n["bagAdvice"] = {\n["on"] = true,\n["full"] = true,\n},\n}\n')
    f, = checkup.check(str(wow))
    fixes = Fixes(str(tmp_path / "data"))
    fixes.add(f["title"], f["fix"]["changes"])
    assert [w for _, w in fixes.run(str(wow))] == ["done"] and checkup.check(str(wow)) == []


def test_every_part_that_can_go_off_has_a_fix():
    for jid, _, _, parts in checkup.JOBS:
        for p in parts[1:]:
            assert p.whole or p.fix, (jid, p.name)
