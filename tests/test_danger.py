"""Danger list: fights and deaths counted from combat log lines, and the addon's table."""
import os
import shutil
import subprocess

import pytest

from conftest import ME, write_lines
from idiot_suite.core import atomic
from idiot_suite.modules import danger as X
from idiot_suite.vendor.mobstats_core import lua_str
from test_engine import make_engine

LUA = shutil.which("lua5.3") or shutil.which("texlua") or shutil.which("lua")
BOAR, OGRE = 11, 22


def mob(npc, n=1):
    return f'Creature-0-1-2-3-{npc}-000000{n:04d},"Mob {npc}",0xa48,0x0'


def hurt(t, src, amount, left, spell="", over=-1):
    """A hit on me (100 health), with the health part Forever's log has."""
    ev = "SPELL_DAMAGE" if spell else "SWING_DAMAGE_LANDED"
    what = f'9,"{spell}",0x1,' if spell else ""
    return (f'12/19/2026 {t}-6  {ev},{src},{ME},"Me",0x511,0x0,{what}{ME},0000000000000000,{left},100,0,0,0,0,0,0,0,50,100,0,'
            f'1.0,2.0,3,4.0,20,{amount},{amount},{over},1,0,0,0,nil,nil,nil' + (",ST" if spell else ""))


def hit(t, dst):
    return f'12/19/2026 {t}-6  SPELL_DAMAGE,{ME},"Me",0x511,0x0,{dst},116,"Frostbolt",0x10,5'


def died(t, who=f'{ME},"Me",0x511,0x0'):
    return f"12/19/2026 {t}-6  UNIT_DIED,0000000000000000,nil,0x80000000,0x80000000,{who},0"


def count(*lines, data=None):
    data = {} if data is None else data
    c = X.Counter(data)
    for raw in lines:
        c.raw(raw)
    return data


def fights(data, npc):
    return [x[1:] for x in X.known(data)[ME]["mobs"][str(npc)]["fights"]]


def test_cost_per_fight():
    a, b = mob(BOAR), mob(BOAR, 2)
    data = count(hit("20:00:00.000", a), hurt("20:00:01.000", a, 20, 80), hurt("20:00:02.000", a, 30, 50, "Gore"),
                 died("20:00:03.000", a), hit("20:00:03.500", a),          # a last tick on a dead mob is no new fight
                 hit("20:00:10.000", b), died("20:00:12.000", b),          # it never touched me
                 hurt("20:00:20.000", mob(BOAR, 3), 10, 40), hurt("20:02:00.000", mob(BOAR, 3), 5, 90))  # a long pause
    assert fights(data, BOAR) == [[50, 0, {"Melee": 20, "Gore": 30}], [0, 0, {}], [10, 0, {"Melee": 10}], [5, 0, {"Melee": 5}]]


def test_who_had_a_part_in_a_death():
    data = count(hurt("20:00:01.000", mob(BOAR), 5, 95), hurt("20:00:02.000", mob(OGRE), 40, 55),
                 hurt("20:00:03.000", mob(OGRE, 2), 30, 25), hurt("20:00:04.000", mob(BOAR), 25, 0, over=0),
                 died("20:00:04.100"))
    # the ogres did it, and one death counts once; the boar's 30 of 100 counts too
    assert [x[1] for x in fights(data, OGRE)] == [1, 0] and fights(data, BOAR) == [[30, 1, {"Melee": 30}]]
    # a weak mob landing the last hit isn't what killed you
    data = count(hurt("20:00:02.000", mob(OGRE), 90, 10), hurt("20:00:04.000", mob(BOAR), 10, 0, over=0), died("20:00:04.100"))
    assert fights(data, OGRE)[0][1] == 1 and fights(data, BOAR)[0][1] == 0
    # a pack of one kind counts together, and so does the poison of a mob that just died
    data = count(*[hurt(f"20:00:0{i}.000", mob(BOAR, i), 16, 84 - 16 * i) for i in range(5)],
                 hurt("20:00:06.000", mob(BOAR, 6), 20, 0, over=0), died("20:00:06.100"))
    assert sum(x[1] for x in fights(data, BOAR)) == 1
    data = count(hurt("20:00:01.000", mob(OGRE), 70, 30), hit("20:00:01.500", mob(OGRE)), died("20:00:02.000", mob(OGRE)),
                 hurt("20:00:04.000", mob(OGRE), 30, 0, "Poison", over=0), died("20:00:04.100"))
    assert fights(data, OGRE) == [[100, 1, {"Melee": 70, "Poison": 30}]]
    # a long fight that wore you down, with little damage at the very end
    data = count(hurt("20:00:01.000", mob(OGRE), 70, 30), hurt("20:00:20.000", mob(OGRE), 12, 0, over=0), died("20:00:20.100"))
    assert fights(data, OGRE)[0][1] == 1
    # Feign Death: "died" with health left
    data = count(hurt("20:00:02.000", mob(OGRE), 50, 50), died("20:00:02.100"))
    assert fights(data, OGRE)[0][1] == 0


def test_a_run_can_start_mid_fight():
    data = count(hurt("23:59:59.000", mob(OGRE), 60, 40))
    assert fights(data, OGRE) == [[60, 0, {"Melee": 60}]]        # still open, but it shows
    data = atomic.json.loads(atomic.json.dumps(data))          # as saved and read back
    count(hurt("00:00:01.000", mob(OGRE), 40, 0, over=0).replace("12/19", "12/20"),
          died("00:00:01.100").replace("12/19", "12/20"), data=data)
    assert fights(data, OGRE) == [[100, 1, {"Melee": 100}]]


def test_what_counts_as_dangerous():
    def ch(*fights):
        return {"mobs": {"5": {"name": "Mob", "fights": [[i, cost, dead, {"Melee": cost}] for i, (cost, dead) in enumerate(fights)]}}}

    assert X.dangerous(None) == [] and X.dangerous(ch((39, 0), (40, 0))) and not X.dangerous(ch((38, 0), (40, 0)))
    assert X.dangerous(ch((60, 0))) and not X.dangerous(ch((59, 0)))
    assert X.dangerous(ch((21, 1), *[(0, 0)] * 19))[0]["deaths"] == 1
    old = ch((90, 1))
    old["mobs"]["6"] = {"name": "New", "fights": [[X.STALE + 5, 0, 0, {}]]}
    assert X.dangerous(old) == []  # not met for a month of play
    # only the last fights count, so an old death drops off
    lines = [hurt("20:00:01.000", mob(OGRE), 100, 0, over=0), died("20:00:01.100")]
    for i in range(X.KEPT):
        lines += [hit(f"20:{i + 1:02d}:00.000", mob(OGRE, i + 2)), died(f"20:{i + 1:02d}:05.000", mob(OGRE, i + 2))]
    assert X.dangerous(X.known(count(*lines[:-2]))[ME]) and not X.dangerous(X.known(count(*lines))[ME])


def test_other_computers_are_added_and_checked():
    data = count(hurt("20:00:01.000", mob(OGRE), 30, 70))
    good = {ME: {"name": "Me", "mobs": {"22": {"name": "Mob 22", "fights": [[5, 80, 1, {"Smash": 70}]]}}}}
    assert [x[1] for x in X.known(data, [good])[ME]["mobs"]["22"]["fights"]] == [80, 30]
    bad = [None, [1], {"x": 1}, {ME: {"name": "Me", "mobs": {"22": {"name": "a", "fights": [[5, "80", 1, {}]]}}}},
           {'P"]=1': good[ME]}, {ME: {"name": "Me", "mobs": {"os": good[ME]["mobs"]["22"]}}}]
    assert X.known(data, bad) == X.known(data)
    assert len(data["open"]) == 1 and "chars" in data and data["chars"] == {}  # our own count isn't touched


def test_mob_stats_writes_it_for_the_addon(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    ms = eng.module("mobstats")
    log = fake_wow / "Logs" / "WoWCombatLog-1.txt"
    write_lines(log, [hurt("20:00:01.000", mob(OGRE), 100, 0, "Big Smash", over=0), died("20:00:01.100")])
    # an older version already read this log: the list catches up once
    atomic.write_json(ms.data_path(eng.ctx), {"files": {log.name: log.stat().st_size}, "mobs": {}})
    assert ms.needs_run(eng.ctx)
    eng.runner.run_modules()
    assert not ms.needs_run(eng.ctx)
    assert X.dangerous(ms.dangers(eng.ctx)[ME])[0]["deaths"] == 1
    path = fake_wow / "Interface" / "AddOns" / "IdiotCombat" / "MobStats" / "MobStatsLearned.lua"
    assert X.to_lua({}, lua_str) == []
    if not LUA:
        pytest.skip("needs Lua")
    code = (f'dofile({lua_str(str(path))}); local d = IdiotCheckMobStats_Learned.danger["{ME}"][{OGRE}]; '
            'print(d.n, d.k, d.avg, d.worst, d.by)')
    got = subprocess.run([LUA, "-e", code], capture_output=True, text=True, env=dict(os.environ))
    assert got.stdout.split("\t") == ["1", "1", "100", "100", "Big Smash\n"], got.stderr
