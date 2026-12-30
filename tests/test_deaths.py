"""Death recaps and unused procs, from lines in the shape WoW Forever writes them."""
import pytest

from conftest import ME, ME_DST, MOB, MOB_SRC, combat_line, mob_line, write_lines
from idiot_suite.engine import Engine
from idiot_suite.modules import deaths as D
from idiot_suite.modules import play as P

NOBODY = "0000000000000000,nil,0x80000000,0x80000000"


def at(s):
    return f"20:{int(s) // 60:02d}:{s % 60:06.3f}"


def details(left, mana=900, most=2000):
    return f"{ME},0000000000000000,{left},{most},1,1,1,0,0,0,0,{mana},1000,0,1.0,2.0,1435,3.0,49"


def tail(amount, over=-1):
    return f"{amount},{amount},{over},1,0,0,0,nil,nil,nil"


def swing(t, amount, left, over=-1, mana=900, src=MOB_SRC):
    return mob_line("SWING_DAMAGE_LANDED", f"{ME_DST},{details(left, mana)},{tail(amount, over)}", at(t)).replace(MOB_SRC, src)


def bolt(t, amount, left, over=-1):
    return mob_line("SPELL_DAMAGE", f'{ME_DST},9532,"Lightning Bolt",0x8,{details(left)},{tail(amount, over)},ST', at(t))


def died(t):
    return f"12/19/2026 {at(t)}-6  UNIT_DIED,{NOBODY},{ME_DST},0"


def cast(spell, t, to=NOBODY, sid=1):
    return combat_line("SPELL_CAST_SUCCESS", f'{to},{sid},"{spell}",0x40', at(t))


def failed(spell, why, t):
    return combat_line("SPELL_CAST_FAILED", f'{NOBODY},1,"{spell}",0x40,"{why}"', at(t))


def proc(ev, t):
    return combat_line(f"SPELL_AURA_{ev}", f'{ME_DST},400589,"Missile Barrage",0x40,BUFF', at(t))


def read(lines, live=None, chars=None):
    chars = {} if chars is None else chars
    c = P.Counter(chars, live)
    for ln in lines:
        c.line(ln)
    return chars.get(ME, {})


FIGHT = [swing(101, 200, 800), bolt(103, 500, 300), swing(105, 330, 0, over=30), died(105.01)]


def test_a_recap():
    d, = P.recaps(dict(read([swing(90, 1000, 1000)] + FIGHT), days={"2026-12-19": {}}))
    assert D.sound({d.pop("at"): dict(d)})
    assert (d["who"], d["what"], d["hit"], d["from"], d["max"], d["secs"]) == ("Training Mob", "Melee", 330, 1000, 2000, 4.0)
    assert d["by"] == [["Training Mob", "Lightning Bolt", 500, 1], ["Training Mob", "Melee", 500, 2]]
    text = D.body(d)
    assert "You had 1,000 of 2,000 health 4 seconds before you died." in text
    assert "Training Mob (Melee): 500 in 2 hits, with the killing blow" in text
    assert D.title(dict(d, at="2026-12-19 00:05:09")) == "Dec 19, 12:05 AM: Training Mob (Melee)"
    assert D.title(dict(d, at="2026-12-19 13:05:09", enemies=3, held=["stunned"])).endswith("(Melee), 3 enemies, stunned")


def recap(*before):
    return list(read(list(before) + FIGHT)["deaths"].values())[0]


def test_what_looked_ready():
    assert recap()["ready"] == [] == recap()["used"]             # never cast in a log: not claimed
    assert recap(cast("Blink", 10))["ready"] == ["Blink"]
    assert recap(cast("Blink", 88.5))["ready"] == []             # ready, but only just
    assert recap(cast("Blink", 99))["used"] == [["Blink", 6]]
    assert recap(cast("Ice Block", 10))["ready"] == []           # 5 minutes
    assert recap(cast("Blink", 10), failed("Blink", "Not yet recovered", 102))["ready"] == []
    d = recap(cast("Frost Nova", 10), failed("Frost Nova", "Not enough mana", 102),
              failed("Blink", "Can't do that while stunned", 103), failed("Blink", "Can't do that while moving", 103))
    assert d["ready"] == [] and d["no_mana"] == ["Frost Nova"] and d["held"] == ["stunned"]
    assert recap(cast("Blink", 10), failed("Blink", "Can't do that while stunned", 103))["ready"] == []
    # a mana potion shares the healing potion's cooldown, and is named as what it is
    d = recap(cast("Healing Potion", 5, sid=441), cast("Restore Mana", 95, sid=438))
    assert d["ready"] == [] and d["used"] == [["Mana Potion", 10]]
    # Forbearance: one bubble blocks the others for a minute
    shield = [cast("Divine Shield", 5)]
    late = [swing(401, 200, 800), swing(405, 800, 0), died(405.01)]
    ready = lambda *x: list(read(shield + list(x) + late)["deaths"].values())[0]["ready"]
    assert ready() == ["Divine Shield"] and ready(cast("Blessing of Protection", 360)) == []


def test_spells_from_an_old_spec_drop_off():
    old = cast("Ice Barrier", 10).replace("12/19/2026", "12/09/2026")
    assert recap(old)["ready"] == []


def test_odd_hits():
    # your own rune isn't an enemy, absorbed hits don't count, and a heal in between can't push you past full health
    d, = read([swing(97, 0, 900), swing(101, 300, 1900, src=ME_DST), swing(103, 1900, 0), swing(103, 50, 0, over=50),
               died(103.01)])["deaths"].values()
    assert (d["secs"], d["from"], d["enemies"], d["hit"]) == (2.0, 2000, 1, 1900)
    assert d["by"][1] == ["Yourself", "Melee", 300, 1]
    one, = read([swing(105, 400, 0), died(105.01)])["deaths"].values()
    assert "health right before the killing blow." in D.body(one)
    # a death on a day without a single cast still shows
    assert len(P.recaps({"days": {"2026-12-18": {}}, "deaths": {"2026-12-19 20:00:00": one}})) == 1


def test_out_of_mana_leaves_only_the_potion():
    lines = [cast("Blink", 10), swing(303, 100, 200, mana=10), swing(305, 200, 0, mana=0), died(305.01)]
    lines.insert(0, cast("Healing Potion", 5, sid=441))
    d, = read(lines)["deaths"].values()
    assert d["dry"] and d["ready"] == ["Healing Potion"]
    # the killing blow always shows no mana, so alone it says nothing
    d, = read([swing(305, 200, 0, mana=0), died(305.01)])["deaths"].values()
    assert not d["dry"]


def test_not_every_death_line_is_a_death():
    assert "deaths" not in read([cast("Fireball", 1), swing(100, 5, 900), died(100.5)])   # Feign Death
    assert "deaths" not in read([cast("Fireball", 1), died(100)])
    mob = f"12/19/2026 {at(105.01)}-6  UNIT_DIED,{NOBODY},{MOB_SRC},0"
    assert "deaths" not in read([cast("Fireball", 1)] + FIGHT[:-1] + [mob])


def test_other_players_and_falls():
    d, = read([swing(105, 200, 0, src='Player-1-0000CCCC,"Grief-Er-Realm-US",0x548,0x0'), died(105.01)])["deaths"].values()
    assert d["who"] == "Another player" and "Grief" not in str(d)
    fall = (f"12/19/2026 {at(105)}-6  ENVIRONMENTAL_DAMAGE,{NOBODY},{ME_DST},{details(0)},Falling,{tail(500, 100)}")
    d, = read([fall, died(105.01)])["deaths"].values()
    assert (d["who"], d["what"], d["from"]) == ("", "Falling", 400) and D.title(dict(d, at="2026-12-19 13:05:09")).endswith("PM: Falling")


def test_how_procs_end():
    lines = [cast("Arcane Blast", 100, MOB), proc("APPLIED", 100), proc("REMOVED", 101)]                     # used
    lines += [proc("APPLIED", 200), cast("Arcane Blast", 205, MOB), proc("REMOVED", 215)]                      # in a fight
    lines += [cast("Arcane Blast", 300, MOB), proc("APPLIED", 300), proc("REMOVED", 315)]                      # after it
    lines += [proc("APPLIED", 400), proc("REFRESH", 405), proc("REMOVED", 406)]                                # replaced, used
    lines += [proc("APPLIED", 500), proc("REMOVED", 502), swing(502.001, 5, 0), died(502.01)]                  # you died
    t = P.totals(read(lines))
    assert t["procs"] == {"used": 2, "ran_out": 1, "after": 1, "replaced": 1}
    assert P.proc_line(t) == ("Free Arcane Missiles: you used 2 of 5 (1 ran out during a fight, 1 replaced by a new one, "
                              "1 ran out after the fight).")
    assert P.proc_tips(t) == [] and P.proc_line(P.totals({})) == ""


def test_blizzard_keeps_a_fight_going():
    hit = combat_line("SPELL_DAMAGE", f'{MOB},10,"Blizzard",0x10,5,0,16,0,0,0,nil,nil,nil,nil', at(207))
    t = P.totals(read([cast("Blizzard", 199), proc("APPLIED", 200), hit, proc("REMOVED", 215)]))
    assert t["procs"] == {"ran_out": 1}


def test_proc_tip_only_when_it_matters():
    tip = lambda **p: P.proc_tips(dict(P.totals({}), procs=p))
    assert tip(used=400, ran_out=9, after=90) == []
    assert "15 seconds" in tip(used=20, ran_out=6)[0]["try"] and "replaces" in tip(used=20, replaced=6)[0]["try"]


def test_a_run_in_the_middle_of_a_fight(data_dir, fake_wow):
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    play, ctx, log = eng.module("play"), eng.ctx, fake_wow / "Logs" / "WoWCombatLog-121926_202228.txt"
    write_lines(log, [cast("Blink", 10), proc("APPLIED", 100)] + FIGHT[:2])
    assert play.run(ctx).ok
    write_lines(log, FIGHT[2:])
    assert play.run(ctx).ok
    d, = play.deaths(ctx, ME)
    assert d["from"] == 1000 and d["ready"] == ["Blink"]


@pytest.mark.parametrize("change", [{"who": 5}, {"hit": "x"}, {"by": [["a"]]}, {"ready": [1]}, {"extra": 1}, {"hit": float("inf")}])
def test_odd_shared_recaps_are_refused(change):
    good = recap()
    ch = {"name": "x", "days": {}, "deaths": {"2026-12-19 20:00:00": good}}
    assert P.Play._sound(ch)
    assert not P.Play._sound(dict(ch, deaths={"2026-12-19 20:00:00": dict(good, **change)}))
    assert not P.Play._sound(dict(ch, deaths={"soon": good}))
    assert not P.Play._sound(dict(ch, deaths={"2026-99-99 20:00:00": good}))


def test_only_the_last_deaths_are_kept():
    lines = [ln for i in range(25) for ln in (swing(100 + i * 60, 10, 0), died(100.01 + i * 60))]
    assert len(read(lines)["deaths"]) == D.KEPT
