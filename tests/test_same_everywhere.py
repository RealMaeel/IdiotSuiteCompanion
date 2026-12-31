"""What Idiot Combat, Gear, Leveling and Professions saved is the same on all of the player's computers."""
import json
import os
import subprocess

import pytest

from idiot_suite.core import savedata as S
from idiot_suite.modules import shared
from test_sharing import LUA, REPO, START, needs_lua
from test_sharing import PC as ChatPC

ADDONS = ("IdiotCombat", "IdiotGear", "IdiotLeveling", "IdiotProfessions")
ME, ALT = "Player-1-A", "Player-1-B"


class PC(ChatPC):
    def __init__(self, *a):
        super().__init__(*a)
        for name in ADDONS:
            (self.wow / "Interface" / "AddOns" / name).mkdir(parents=True, exist_ok=True)

    def session(self, addon, at, code=""):
        docs = [f"{d[2]}={d[3]}={d[1]}" for d in shared.DOCS.values() if d[0] == addon]
        r = subprocess.run([LUA, "addon-tests/synced_session.lua", str(self.saved), str(self.wow / "Interface" / "AddOns"), addon,
                            str(int(at)), code, *docs], cwd=REPO, capture_output=True, text=True)
        assert r.returncode == 0, r.stderr
        os.utime(self.saved / (addon + ".lua"), (at, at))

    def db(self, doc):
        d = shared.DOCS[doc]
        return shared.read_saved(str(self.saved / (d[0] + ".lua")), d[2])

    def items(self):
        return {doc: S.items(doc, self.db(doc) or {}) for doc in S.DOCS}


@pytest.fixture
def pcs(tmp_path):
    drive = tmp_path / "My Drive"
    drive.mkdir()
    a, b = PC(tmp_path, "desktop", drive), PC(tmp_path, "laptop", drive)
    for pc in (a, b):
        for name in ADDONS:
            pc.session(name, START)
    a.share(START + 1), b.share(START + 2)
    a.sync(), b.sync(), a.sync()
    return a, b


@needs_lua
def test_guides_and_bag_tips_travel(pcs):
    a, b = pcs
    a.session("IdiotLeveling", START + 100, f'''
        IdiotPrepDB.learn = {{ ["{ME}"] = {{ [450] = {{ name = 'The "Dead" Fields', at = 5, hard = 12, spots = {{ [2] = {{ zone = 130, mx = 41.5, my = 12.25, n = 1, whole = true }} }} }} }} }}
        IdiotPrepDB.guides = {{ ["{ME}"] = {{ zone = 130, x = 400, options = {{ 1, 2 }}, skip = {{ [99] = true }} }} }}
        IdiotPrepDB.off, IdiotPrepDB.guide, IdiotPrepDB.windowSizes = {{ [7] = true }}, false, {{ a = 1 }}''')
    a.session("IdiotProfessions", START + 100, f'''
        IdiotStashDB.chars = {{ ["{ME}"] = {{ name = "Testy", realm = "R", faction = "Horde", seen = 50, bags = {{ [2589] = 20 }},
            leveling = {{ [197] = {{ name = "Tailoring", rank = 40, needs = {{ [2589] = {{ 12, 40 }} }} }} }} }} }}
        IdiotStashDB.plans = {{ {{ guid = "{ME}", recipe = 3, name = "Robe", want = 2, made = 0, mats = {{ {{ id = 1, need = 2 }} }} }} }}''')
    a.session("IdiotGear", START + 100, f'''
        IdiotCheckGearDB.bagAdvice = {{ on = true, limit = 2500, marks = {{ [100] = "keep" }}, chars = {{ ["{ME}"] = {{ name = "Testy", level = 20,
            worn = {{ [1] = "|cff1eff00|Hitem:1:0|h[Hat]|h|r" }}, scales = {{ {{ name = "S", values = {{ Stamina = 0.123456789012 }} }} }} }} }} }}
        IdiotCheckGearDB.chars = {{ Testy = {{ time = 60, gear = {{ {{ id = 5 }}, false, {{ id = 7 }} }} }} }}''')
    a.session("IdiotCombat", START + 100, 'IdiotCheckRangeDB.range = { style = "x" } IdiotCheckRangeDB.pos = { 1 } '
                                          'IdiotCheckMobStatsDB.settings = { hp = false } IdiotCheckMobStatsDB.mobs = { [5] = { n = 1 } }')
    a.sync(), b.sync()
    for name in ADDONS:
        b.session(name, START + 200)
    assert a.items() == b.items() and all(b.items().values())
    # what belongs to a computer stays there
    assert "windowSizes" not in b.db("leveling") and "x" not in b.db("leveling")["guides"][ME]
    assert "pos" not in b.db("range") and "mobs" not in b.db("mobstats")
    assert b.db("gear")["chars"]["Testy"]["gear"][1] is False
    # play the other way round: changes, removals and an alt
    b.session("IdiotLeveling", START + 300, f'''IdiotPrepDB.learn["{ME}"][450] = nil; IdiotPrepDB.guides["{ME}"].skip[99] = nil
        IdiotPrepDB.guides["{ME}"].skip[98] = true; IdiotPrepDB.learn["{ALT}"] = {{ [1] = {{ at = 9, dropped = true }} }}''')
    b.session("IdiotProfessions", START + 300, f'''IdiotStashDB.plans[1].made = 1; IdiotStashDB.chars["{ME}"].bags = {{}}
        table.insert(IdiotStashDB.plans, {{ guid = "{ALT}", recipe = 3, name = "Robe", want = 1, made = 0, mats = {{}} }})''')
    b.session("IdiotGear", START + 300, 'IdiotCheckGearDB.bagAdvice.marks[100] = nil; IdiotCheckGearDB.bagAdvice.marks[101] = "sell"')
    b.sync(), a.sync()
    for name in ADDONS:
        a.session(name, START + 400)
    assert a.items() == b.items()
    assert a.db("gear")["bagAdvice"]["marks"] == {101.0: "sell"} and [p["made"] for p in a.db("professions")["plans"]] == [1, 0]
    # nothing left to do, and it stays quiet
    a.sync(), b.sync(), a.sync(), b.sync()
    assert a.sync() == {} and b.sync() == {}


@needs_lua
def test_the_newer_look_at_a_character_wins_when_two_computers_meet(tmp_path):
    drive = tmp_path / "My Drive"
    drive.mkdir()
    a, b = PC(tmp_path, "desktop", drive), PC(tmp_path, "laptop", drive)
    code = 'IdiotStashDB.chars = {{ ["%s"] = {{ name = "Testy", realm = "R", seen = {}, bags = {{ [1] = {} }} }} }}' % ME
    a.session("IdiotProfessions", START, code.format(int(START) - 9000, 1))     # shared first, but played there long ago
    b.session("IdiotProfessions", START, code.format(int(START) - 10, 2))
    a.share(START + 1), b.share(START + 2)
    a.sync(), b.sync(), a.sync()
    for pc in (a, b):
        pc.session("IdiotProfessions", START + 10)
        assert pc.db("professions")["chars"][ME]["bags"] in ([2.0], {1.0: 2.0})


@needs_lua
def test_crafts_add_up_without_counting_twice(pcs):
    a, b = pcs
    a.session("IdiotProfessions", START + 100, "IdiotStashDB.skillups = { [901] = { [40] = { 10, 4 } } }")
    b.session("IdiotProfessions", START + 100, "IdiotStashDB.skillups = { [901] = { [40] = { 5, 5 }, [41] = { 1, 0 } } }")
    other = lambda pc: (pc.wow / "Interface" / "AddOns" / "IdiotProfessions" / "SyncedCrafts.lua").read_text()
    for _ in range(3):
        a.sync(), b.sync()
        a.session("IdiotProfessions", START + 200), b.session("IdiotProfessions", START + 200)
    assert "{[901]={[40]={5,5},[41]={1,0}}}" in other(a) and "{[901]={[40]={10,4}}}" in other(b)
    assert S.crafts(a.db("professions")) == {"901": {"40": [10, 4]}}
    # a wiped game folder loses nothing elsewhere
    (a.saved / "IdiotProfessions.lua").unlink()
    a.session("IdiotProfessions", START + 300)
    a.sync(), b.sync()
    assert "{[901]={[40]={10,4}}}" in other(b)


@needs_lua
def test_a_wiped_game_folder_removes_nothing(pcs):
    a, b = pcs
    a.session("IdiotGear", START + 100, 'IdiotCheckGearDB.bagAdvice = { limit = 5, marks = { [100] = "keep" } }')
    a.sync(), b.sync()
    b.session("IdiotGear", START + 200)
    b.sync()
    (b.saved / "IdiotGear.lua").unlink()
    b.session("IdiotGear", START + 300, "IdiotCheckGearDB.born = 'new'; IdiotCheckGearDB.bagAdvice = { limit = 1000 }")
    b.sync(), a.sync()
    a.session("IdiotGear", START + 400), b.session("IdiotGear", START + 400)
    assert a.items()["gear"] == b.items()["gear"] == {'bagAdvice|["limit"]': "5", 'bagAdvice|["marks",100]': '"keep"'}


def test_only_plain_data_gets_into_the_game():
    assert S.clean('{1,2,["a"]=true}') and S.clean('"x"') and S.text({2.0: "b", 1.0: "a"}) == '{"a","b"}'
    for bad in ("os.exit()", "{1} evil()", '{["a"]=print}', "{1, 2}", "nil", "", None, "{" * 5000, '"x" -- y', "0x10", 5):
        assert not S.clean(bad)
    ok = 'learn|["g",1,"did",2]'
    assert S.valid("leveling", ok, "true") and S.valid("leveling", ok, None)
    assert not S.valid("leveling", 'learn|["g",1,"hard"]', '"x"') and not S.valid("leveling", 'learn|["g",1,"spots",1]', '{["mx"]="x"}')
    for path in ('learn|["g"]', "learn|", "learn", 'learnTally|["g"]', 'learn|["g", 1,"hard"]', 'learn|["g",1]', 'learn|["g",1,"spots",1,2]', 'learn|["g",null]', 'windowSizes|[]', 'born|[]',
                 'guides|["g","x"]', 'learn|["g",NaN]'):
        assert not S.valid("leveling", path, "{}"), path
    assert not S.valid("professions", 'chars|["g","bags"]', "5") and not S.valid("range", 'pos|[]', "{}")
    line = S.change_lua("leveling", 'learn|["\\"] = x --",1]', None, "{}")
    assert json.dumps('"] = x --')[1:-1] in line


def test_what_the_companion_writes_survives_an_addon_update():
    from idiot_suite.core import addons
    for a, file, *_ in shared.DOCS.values():
        assert file in addons.GENERATED[a] and os.path.isfile(os.path.join(REPO, "addons", a, file))
    for a, file, *_ in shared.COUNTS.values():
        assert file in addons.GENERATED[a] and os.path.isfile(os.path.join(REPO, "addons", a, file))


@needs_lua
def test_what_both_learned_about_a_quest_is_put_together_when_they_meet(tmp_path):
    """The same character and quest on both, before they ever shared; the first still has the lists from before 2.5."""
    drive = tmp_path / "My Drive"
    drive.mkdir()
    a, b = PC(tmp_path, "desktop", drive), PC(tmp_path, "laptop", drive)
    a.session("IdiotLeveling", START, f'''IdiotPrepDB.learn = {{ ["{ME}"] = {{
        [450] = {{ name = "Fields", text = "t", level = 11, at = 50, hard = 12, style = "caster", spots = {{ {{ zone = 130, mx = 41.5, my = 12.25, n = 3 }} }},
                   bad = {{ [1] = {{ {{ zone = 130, mx = 10, my = 20 }} }} }} }},
        [451] = {{ name = "Only here", at = 40, dropped = true }}, [452] = {{ name = "Knife", at = 40, dropped = true }} }} }}''')
    b.session("IdiotLeveling", START, f'''IdiotPrepDB.learn = {{ ["{ME}"] = {{
        [450] = {{ name = "Fields", text = "t", level = 12, at = 60, did = {{ [3] = true }}, spots = {{ [2] = {{ zone = 130, mx = 70, my = 71, n = 2 }} }},
                   bad = {{ [1] = {{ {{ zone = 130, mx = 30, my = 40 }} }}, finish = {{ {{ zone = 1, mx = 1, my = 1 }} }} }} }},
        [452] = {{ name = "Knife", at = 70, out = "slow", done = 9, xp = 500 }} }} }}''')
    a.share(START + 1), b.share(START + 2)
    for i in range(3):
        a.sync(), b.sync(), a.sync()
        a.session("IdiotLeveling", START + 100 * (i + 1)), b.session("IdiotLeveling", START + 100 * (i + 1))
    a.sync(), b.sync(), a.sync(), b.sync()
    assert a.items()["leveling"] == b.items()["leveling"] and a.sync() == {} and b.sync() == {}
    learn = b.db("leveling")["learn"][ME]
    q = learn[450.0]
    assert q["hard"] == 12 and q["style"] == "caster" and q["level"] == 12 and q["did"] == {3.0: True}
    spots = dict(enumerate(q["spots"], 1)) if isinstance(q["spots"], list) else q["spots"]
    assert {int(k): s["mx"] for k, s in spots.items()} == {1: 41.5, 2: 70}
    assert {k if isinstance(k, str) else int(k): len(v) for k, v in q["bad"].items()} == {1: 2, "finish": 1}
    assert learn[451.0]["dropped"] is True
    assert learn[452.0]["done"] == 9 and "dropped" not in learn[452.0]
    # taking something back on one takes it back on both, and brings nothing else back
    b.session("IdiotLeveling", START + 1000, f'local r = IdiotPrepDB.learn["{ME}"][450] r.hard, r.style, r.buffs, r.bad = nil')
    b.sync(), a.sync()
    a.session("IdiotLeveling", START + 1100)
    q = a.db("leveling")["learn"][ME][450.0]
    assert "hard" not in q and "style" not in q and "bad" not in q and len(q["spots"]) == 2


@needs_lua
def test_kill_times_of_both_count_once(pcs):
    a, b = pcs
    tally = 'IdiotPrepDB.learnTally = {{ ["%s"] = {{ took = 1, pace = {{ {} }} }} }}' % ME
    a.session("IdiotLeveling", START + 100, tally.format("1.5, 0.75"))
    b.session("IdiotLeveling", START + 100, tally.format("2"))
    other = lambda pc: (pc.wow / "Interface" / "AddOns" / "IdiotLeveling" / "SyncedPace.lua").read_text()
    for _ in range(3):
        a.sync(), b.sync()
        a.session("IdiotLeveling", START + 200), b.session("IdiotLeveling", START + 200)
    assert '{["%s"]={2}}' % ME in other(a) and '{["%s"]={1.5,0.75}}' % ME in other(b)
    assert S.pace(a.db("leveling")) == {ME: [1.5, 0.75]}
    assert S.add_pace({"x": [1, "a", float("nan"), -1], "y": 5}, None, {"x": [2]}) == {"x": [1, 2]}
