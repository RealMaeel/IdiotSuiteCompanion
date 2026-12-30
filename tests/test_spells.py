"""Damage over time on mobs that die first, outgrown spell ranks, and crowd control that broke before a death."""
import json

import pytest

from conftest import ME, ME_DST, MOB, MOB_SRC, combat_line, write_lines
from idiot_suite.engine import Engine
from idiot_suite.modules import deaths as D
from idiot_suite.modules import play as P
from idiot_suite.modules import spells as S
from idiot_suite.modules.spell_data import RANKS, TICKS
from test_deaths import FIGHT, NOBODY, at, cast, died, read, swing

PAL = 'Player-1-0000BBBB,"Pal",0x512,0x0'


def mob(i):
    return f'Creature-0-1-2-3-1234-{i:08X},"Training Mob",0xa48,0x0'


def dead(t, who):
    return f"12/19/2026 {at(t)}-6  UNIT_DIED,{NOBODY},{who},0"


def dot(t, who, spell="Corruption", sid=172, ticks=0, gap=3, ev="APPLIED"):
    end = f'{who},{sid},"{spell}",0x20'
    return [combat_line(f"SPELL_AURA_{ev}", end + ",DEBUFF", at(t))] + [
        combat_line("SPELL_PERIODIC_DAMAGE", end + ",5", at(t + gap * (i + 1))) for i in range(ticks)]


def rupture(t, who, points, ticks=0):
    end = f"{ME},0000000000000000,900,1000,1,1,1,0,0,0,3|4,40|{points},100|5,25|{points},1.0,2.0,1413,1.0,12"
    return [combat_line("SPELL_CAST_SUCCESS", f'{who},1943,"Rupture",0x1,{end}', at(t))] + dot(t, who, "Rupture", 1943, ticks, 2)


def totals(lines, live=None):
    return P.totals(read(lines, live))


def test_ticks_and_deaths():
    lines = dot(0, mob(1), ticks=4)                                   # all of it
    lines += dot(20, mob(2), ticks=1) + [dead(24, mob(2)), dead(24, mob(2))]
    lines += dot(40, mob(3), ticks=1) + dot(44, mob(3), ticks=4, ev="REFRESH") + [dead(70, mob(3))]  # recast: not a death
    assert totals(lines)["dots"] == {"Corruption": {"landed": 4, "ticks": 13, "got": 10, "died": 1}}


def test_the_tick_that_kills_counts():
    lines = dot(0, mob(1)) + [dead(3, mob(1))] + dot(0, mob(1), ticks=1)[1:]
    assert totals(lines)["dots"]["Corruption"] == {"landed": 1, "ticks": 4, "got": 1, "died": 1}
    # when that was the last tick, it did finish
    lines = dot(0, mob(1), ticks=3) + [dead(11, mob(1))] + dot(0, mob(1), ticks=4)[4:]
    assert totals(lines)["dots"]["Corruption"] == {"landed": 1, "ticks": 4, "got": 4, "died": 0}


def test_rupture_lasts_longer_with_more_combo_points():
    lines = rupture(0, mob(1), 5, 8) + rupture(30, mob(2), 1, 1) + [dead(33, mob(2))]
    assert totals(lines)["dots"]["Rupture"] == {"landed": 2, "ticks": 12, "got": 9, "died": 1}
    # a dodged one has no points and no debuff
    assert "Rupture" not in totals([cast("Rupture", 1, mob(1), 1943)])["dots"]


def test_only_your_damage_over_time_on_mobs():
    other = [ln.replace(f'{ME},"Me",0x511', PAL.rsplit(",", 1)[0]) for ln in dot(0, mob(1))]
    lines = other + dot(1, PAL) + dot(2, ME_DST) + dot(3, mob(1), "Fireball", 133) + [cast("Fire Blast", 4)]
    assert totals(lines)["dots"] == {}


def test_a_run_between_landing_and_death():
    live, chars = {}, {}
    read(dot(0, mob(1), ticks=1), live, chars)
    live = json.loads(json.dumps(live))
    read([dead(5, mob(1))], live, chars)
    assert P.totals(chars[ME])["dots"]["Corruption"]["died"] == 1


def test_dot_tip():
    row = {"landed": 94, "died": 71, "got": 312, "ticks": 571}
    title, seen, advice, _ = S.dot_tip({"Rupture": row})
    assert title == "Damage over time ending early" and "try Eviscerate instead of Rupture" in advice
    assert seen == ("Rupture landed 94 times, and 71 times the enemy died before it finished (312 of 571 ticks landed, "
                    "about 55%).")
    many = S.dot_tip({"Rend": row, "Corruption": dict(row, got=100), "Rip": row, "Siphon Life": row})[1].splitlines()
    assert len(many) == 4 and many[1].startswith("Corruption: cut short 71 of 94 times (100 of 571")
    for change in ({"landed": 9}, {"died": 30}, {"got": 400}):
        assert S.dot_tip({"Rend": dict(row, **change)}) is None
    assert S.dot_tip({}) is None
    assert "Ferocious Bite" in S.dot_tip({"Rip": row}, 32)[2] and "Ferocious Bite" not in S.dot_tip({"Rip": row}, 31)[2]


def test_ranks_you_have_outgrown():
    low = totals([cast("Sinister Strike", i, MOB, 1758) for i in range(12)])
    assert low["ranks"] == {"ROGUE:Sinister Strike": {"3": 12}}
    tip = lambda t, level: next((x for x in P.tips(t, level=level) if x["id"].startswith("ranks")), None)
    assert tip(low, 0) is None and tip(low, 21) is None
    got = tip(low, 22)
    assert got["id"] == "ranks:ROGUE:Sinister Strike:4" and got["seen"].startswith(
        "You're level 22. You recently cast Sinister Strike 12 times, at rank 3, and rank 4 is available.")
    assert "mana" not in got["try"]
    assert tip(low, 60)["id"].endswith(":8")  # hiding it lasts until the next rank
    # one cast at the newest rank and the low one is your choice
    assert tip(totals([cast("Sinister Strike", i, MOB, 1758) for i in range(12)] + [cast("Sinister Strike", 13, MOB, 1759)]), 22) is None


def test_level_from_the_ranks_you_cast():
    ranks = {"MAGE:Frostbolt": {"5": 3}, "MAGE:Fireball": {"4": 20}, "MAGE:Fire Blast": {"1": 4, "2": 6}, "MAGE:Frost Nova": {"1": 9}}
    (tid, _, seen, advice, _), = S.rank_tips(ranks, 0)
    assert seen.splitlines()[:3] == ["You're at least level 26. These recent spells have a higher rank available:",
                                     "Fireball: cast 20 times at rank 4 (rank 5 is available)",
                                     "Fire Blast: cast 10 times at rank 2 at most (rank 3 is available)"]
    assert "Frost Nova" not in seen and "to save mana is fine" in advice
    assert S.rank_tips({"MAGE:Gone": {"1": 50}, "NOBODY:X": {"1": 50}}, 60) == []
    # hiding hides just what was shown; a new spell still comes up, and the hidden one can be brought back
    new = dict(ranks, **{"MAGE:Arcane Intellect": {"1": 30}})
    first, second = S.rank_tips(new, 0, [tid, "cursor:Blizzard"])
    assert first[0] == tid and "Fireball" in first[2] and "Arcane Intellect" in second[2] and "Fireball" not in second[2]
    assert [x[0] for x in S.rank_tips(ranks, 0, [tid])] == [tid]


def test_the_spell_table():
    for spells in RANKS.values():
        for rows in spells.values():
            levels = [n for _, n, _ in rows]
            assert len(rows) > 1 and levels == sorted(set(levels)) and max(levels) < 60
    assert TICKS[1943] == (3, 2) and TICKS[589] == (6, 3)


# ---------------------------------------------------------------- crowd control
def aura(ev, t, spell="Gouge", by=f'{ME},"Me",0x511,0x0', on=MOB_SRC, end="DEBUFF"):
    return f'12/19/2026 {at(t)}-6  SPELL_AURA_{ev},{by},{on},1777,"{spell}",0x1,{end}'


def broken(*lines):
    ch = read(list(lines) + FIGHT)
    d, = P.recaps(dict(ch, days={"2026-12-19": {}}))
    assert D.sound(ch["deaths"])
    return [ln for ln in D.body(d).splitlines() if "broken" in ln]


@pytest.mark.parametrize("line, how", [
    (aura("BROKEN_SPELL", 102.6, end='1943,"Rupture",1,DEBUFF'), " by your Rupture"),
    (aura("BROKEN", 102.6), " by your melee hit"),
    (aura("BROKEN_SPELL", 102.6, by='Pet-0-1,"Rex",0x1111,0x0', end='1,"Bite",1,DEBUFF'), " by your pet (Bite)"),
    (aura("BROKEN_SPELL", 102.6, by=PAL, end='1,"Multi-Shot",1,DEBUFF'), " by another player (Multi-Shot)"),
    (aura("BROKEN", 102.6, by='Pet-0-2,"Fang",0x1112,0x0'), " by another player's pet (melee hit)"),
    (aura("BROKEN", 102.6, by=MOB_SRC), "")])
def test_who_broke_it(line, how):
    assert broken(aura("APPLIED", 101), line) == [
        f"Your Gouge on Training Mob was broken after 1.6 seconds{how}, 2.4 seconds before you died."]


def test_breaks_that_say_nothing():
    on = aura("APPLIED", 101)
    assert broken(aura("BROKEN", 102)) == []                                              # not yours
    assert broken(aura("APPLIED", 101, by=PAL), aura("BROKEN", 102)) == []
    assert broken(aura("APPLIED", 101, "Frost Nova"), aura("BROKEN", 102, "Frost Nova")) == []
    assert broken(aura("APPLIED", 80), aura("BROKEN", 90)) == []                          # too long ago
    assert broken(on.replace(MOB_SRC, mob(7)), aura("BROKEN", 102, on=mob(7))) == []      # that mob never hit you
    assert broken(on, aura("REMOVED", 101.5), aura("BROKEN", 102)) == []                  # yours was over
    assert broken(on, aura("APPLIED", 101.5, by=PAL), aura("BROKEN", 102)) == []          # replaced by someone else's
    # a later break on a mob that never reached you doesn't hide the one that mattered
    assert len(broken(on, aura("APPLIED", 101, on=mob(7)), aura("BROKEN", 102), aura("BROKEN", 102.5, on=mob(7)))) == 1
    assert broken(aura("APPLIED", 101, "Polymorph: Pig"), aura("BROKEN", 101, "Polymorph: Pig"))[0].startswith(
        "Your Polymorph: Pig on Training Mob was broken right away by your melee hit")


# ---------------------------------------------------------------- the module
@pytest.mark.parametrize("version", [5, 6])
def test_older_counts_catch_up(data_dir, fake_wow, version):
    (fake_wow / "Logs").mkdir(exist_ok=True)
    log = fake_wow / "Logs" / "WoWCombatLog-121926_200000.txt"
    lines = dot(0, mob(1), ticks=1) + [dead(5, mob(1))] + [cast("Sinister Strike", 6, MOB, 1758)] * 12
    lines += [aura("APPLIED", 101), aura("BROKEN", 102)] + FIGHT
    write_lines(log, lines)
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    ctx, mod = eng.ctx, eng.module("play")
    mod.run(ctx)
    want = mod.data(ctx)
    old = json.loads(json.dumps(want))
    old["version"] = version
    for ch in old["chars"].values():
        for day in ch["days"].values():
            day.pop("dots"), day.pop("ranks")
        for d in ch["deaths"].values():
            d.pop("broken")
    P.atomic.write_json(mod.data_path(ctx), old)
    assert mod.needs_run(ctx)
    mod.run(ctx)
    now = mod.data(ctx)
    for d in want["chars"][ME]["deaths"].values():
        assert d["broken"]
        d["free"] = [] if version == 5 else d["free"]  # 0.10.0 didn't keep what was ready
    assert now["chars"] == want["chars"] and now["version"] == P.VERSION and not now.get("catch_up")
    assert not mod.needs_run(ctx)


def test_level_comes_from_the_gear_addon(data_dir, fake_wow, monkeypatch):
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    for key in ("Ann Oak", "Ann-Oak", "Ann"):
        monkeypatch.setattr(P.gear, "read_snapshots", lambda *a, k=key: {k: {"level": 31}})
        assert P.Play.level(eng.ctx, "Ann-Oak-Realm-US") == 31
    assert P.Play.level(eng.ctx, "Bob-Elm-Realm-US") == 0
