"""Consumables that stayed in your bags: deaths and running out of mana."""
import os

import pytest

from conftest import ME, MOB, combat_line, write_lines
from idiot_suite.engine import Engine
from idiot_suite.modules import consumables as C
from idiot_suite.modules import deaths as D
from idiot_suite.modules import play as P
from test_deaths import FIGHT, NOBODY, at, cast, died, failed, read, swing

DAY = "2026-12-19 "


def bags(*lines):
    """The addon's lines; times are seconds past 20:00."""
    out = []
    for t, kind, items in lines:
        out.append((DAY + at(t)[:8], kind, items))
    return out


def death(*before, lines=(), fight=FIGHT):
    ch = read(list(before) + fight)
    C.fill({ME: ch}, {ME: bags(*lines)})
    d, = ch["deaths"].values()
    return d


ALL = {0: 13, 118: 1, 858: 3, 929: 2, 1710: 1, 5512: 1, 1251: 4, 2455: 5, 2459: 1}
OPEN = [(10, "=", ALL), (200, ".", {})]


def test_what_was_left_in_your_bags():
    d = death(lines=OPEN)
    # no Greater Healing Potion at level 13, no mana potion, no Swiftness Potion
    assert d["bags"] == [["Healing Potion", 2, "potion"], ["Minor Healthstone", 1, "stone"]]  # the best of each
    assert D.body(d).endswith("In your bags (looked ready): Healing Potion (2), Minor Healthstone")


def test_a_bandage_needs_a_quiet_moment():
    quiet = [swing(100, 900, 600), swing(108.5, 600, 0), died(108.6)]
    used, few = cast("First Aid", 10, sid=746), [(1, "=", {1251: 4, 6450: 2}), (200, ".", {})]
    d = death(used, lines=few, fight=quiet)
    assert death(lines=few, fight=quiet)["bags"] == []  # never used one: maybe no First Aid
    assert death(used, lines=few, fight=quiet[:1] + [swing(104, 50, 600, over=50)] + quiet[1:])["bags"] == []  # absorbed
    assert death(used, failed("Blink", "Can't do that while feared", 103), lines=few, fight=quiet)["bags"] == []
    assert d["bags"] == [["Silk Bandage", 2, "bandage"]] and "Silk Bandage (2) (no damage for 8 seconds)" in D.body(d)
    assert death(cast("First Aid", 60, sid=746), lines=[(1, "=", {1251: 4}), (200, ".", {})], fight=quiet)["bags"] == []
    full = [swing(100, 10, 1990), swing(108.5, 1990, 0), died(108.6)]
    assert death(used, lines=few, fight=full)["bags"] == []


def test_the_best_potion():
    best = lambda what, *ids, lvl=60: C.unused({0: lvl, **dict.fromkeys(ids, 1)}, ["potion"], what)[0][0]
    assert best("health", 118, 858) == "Lesser Healing Potion" and best("health", 118, 858, lvl=2) == "Minor Healing Potion"
    assert best("health", 2456, 858) == "Lesser Healing Potion" and best("mana", 18253, 13444) == "Major Mana Potion"
    assert best("health", 18253, 3928) == "Major Rejuvenation Potion"


def test_after_the_kill_is_not_a_fight():
    hit = combat_line("SPELL_DAMAGE", f'{MOB},10,"Fireball",0x4,5,0,16,0,0,0,nil,nil,nil,nil', at(100))
    dead = f"12/19/2026 {at(101)}-6  UNIT_DIED,{NOBODY},{MOB},0"
    refused = failed("Frostbolt", C.NO_MANA, 104)
    assert "no_mana" not in read([hit, dead, refused]) and "no_mana" in read([hit, refused])


def test_tip_with_two_kinds_of_potion():
    spell = lambda *names: {"casts": 2, "used": False, "bags": [[n, 1, g] for n, g in names]}
    seen = C.tip([spell(("Mana Potion", "potion")), spell(("Lesser Mana Potion", "potion"), ("Mana Agate", "stone"))])[1]
    assert seen.endswith("looked ready: a mana potion in 2 and Mana Agate in 1.")


def test_versions_of_one_healthstone_add_up():
    assert C.unused({0: 40, 5509: 1, 19008: 1, 5511: 1}, ["stone"], "health") == [["Healthstone", 2, "stone"]]


def test_cooldowns():
    names = lambda d: [x[0] for x in d["bags"]]
    few = [(1, "=", {0: 49, 929: 1, 5509: 1, 1251: 1}), (200, ".", {})]
    assert names(death(cast("Healing Potion", 2, sid=441), lines=few)) == ["Healthstone"]
    assert names(death(cast("Speed", 2, sid=2380), lines=few)) == ["Healthstone"]                      # any potion
    assert names(death(cast("Healing Potion", 2, sid=1244433), lines=few)) == ["Healing Potion", "Healthstone"]   # making one
    assert "Healthstone" not in names(death(cast("Replenish Mana", 2, sid=10052), lines=few))
    d = death(cast("Healthstone", 102, sid=5720), lines=few)
    assert ["Healthstone", 3] in d["used"] and "Healthstone" not in names(d)
    tried = failed("Healing Potion", "Item is not ready yet", 102).replace(',1,"Healing', ',441,"Healing')
    assert "Healing Potion" not in names(death(tried, lines=few))


def test_no_blame():
    fast = [swing(104, 700, 300), swing(105, 300, 0), died(105.01)]
    assert death(lines=OPEN, fight=fast)["bags"] == []
    for lines in ([], [(110, "=", ALL), (200, ".", {})], [(10, "=", ALL), (50, ".", {})],
                  [(10, "=", ALL), (50, ".", {}), (150, "=", ALL), (200, ".", {})], [(10, " ", ALL), (200, ".", {})]):
        d = death(cast("Healing Potion", 1, sid=441).replace("12/19/2026", "12/18/2026"), lines=lines)
        assert d["bags"] is None and "bags" not in D.body(d) and "Healing Potion (if you had one)" in D.body(d)
    d = death(cast("Healing Potion", 1, sid=441).replace("12/19/2026", "12/18/2026"), lines=[(10, "=", {4540: 1}), (200, ".", {})])
    assert d["bags"] == [] and "Healing Potion" not in D.body(d)  # we know you had none


def test_changes_add_up():
    lines = bags((10, "=", {118: 2, 1251: 3}), (20, " ", {118: 1}), (30, " ", {1251: 0, 858: 1}), (40, ".", {}))
    assert C.bags_at(lines, DAY + "20:00:25") == {118: 1, 1251: 3} and C.bags_at(lines, DAY + "20:00:35") == {118: 1, 858: 1}
    assert C.bags_at(lines, DAY + "20:00:05") is None and C.bags_at(lines, DAY + "20:00:41") is None


def dry(t, *, used=0, n=2):
    out = [cast("Fireball", t, MOB)] + [failed("Fireball", C.NO_MANA, t + 1 + i) for i in range(n)]
    return out + ([cast("Restore Mana", t + 5, sid=438)] if used else [])


def test_running_out_of_mana():
    lines = dry(100) + dry(300) + dry(500) + dry(700, used=1) + [failed("Fireball", C.NO_MANA, 900)]  # not fighting
    ch = read(lines)
    assert [d["casts"] for d in ch["no_mana"].values()] == [2, 2, 2, 2] and C.sound(ch["no_mana"])
    assert [d["used"] for d in ch["no_mana"].values()] == [False] * 3 + [True]
    assert C.tip(P.dry_spells(ch)) is None  # nothing known about the bags
    C.fill({ME: ch}, {ME: bags((1, "=", {0: 30, 3385: 2, 3827: 1, 5514: 1, 6149: 1, 118: 9}), (1000, ".", {}))})
    first = ch["no_mana"][DAY + "20:01:41"]
    assert [x[0] for x in first["bags"]] == ["Mana Potion", "Mana Agate"]
    title, seen, advice, _ = C.tip(P.dry_spells(ch))
    assert "In 3 fights, 6 casts" in seen and "Mana Potion in 3 and Mana Agate in 3." in seen and "share" in advice
    t = P.totals(ch)
    assert "consumables" in [x["id"] for x in P.tips(t, dry=P.dry_spells(ch))]


def test_the_addons_file(data_dir, fake_wow):
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    play, ctx, log = eng.module("play"), eng.ctx, fake_wow / "Logs" / "WoWCombatLog-121926_202228.txt"
    sv = fake_wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / "IdiotCheck_MobStats.lua"
    sv.write_text("broken = {", encoding="utf-8")
    write_lines(log, FIGHT)
    assert play.run(ctx).ok and play.deaths(ctx, ME)[0]["bags"] is None
    assert not play._bags_due(ctx, play.data(ctx))
    sv.write_text('\nIdiotCheckMobStatsDB = {\n["bags"] = {\n["%s"] = {\n"%s=0:20 118:2 1251:1", -- [1]\n"%s.", -- [2]\n"junk", -- [3]\n},\n},\n'
                  '["settings"] = {\n["recordBags"] = true,\n},\n}\n' % (ME, DAY + "20:00:01", DAY + "20:30:00"), encoding="utf-8")
    os.utime(sv, (os.path.getmtime(sv) + 5,) * 2)
    data = play.data(ctx)
    assert C.waiting(data["chars"], "2026-12-01") and play._saved(ctx) > data["bags_read"]
    assert play.run(ctx).ok
    assert [x[0] for x in play.deaths(ctx, ME)[0]["bags"]] == ["Minor Healing Potion"]


def test_counts_from_0_10_0_are_kept():
    d = death()
    for k in ("free", "bags"):
        del d[k]
    data = P.upgrade({"version": 5, "chars": {ME: {"name": "Me", "days": {}, "deaths": {DAY + "20:00:00": d}}}})
    assert data["version"] == P.VERSION and P.Play._sound(data["chars"][ME])


@pytest.mark.parametrize("change", [{"bags": [["x", 1, "sword"]]}, {"free": 3}, {"casts": "1"}, {"extra": 1}])
def test_odd_shared_dry_spells_are_refused(change):
    good = {"casts": 2, "free": ["potion"], "used": False, "bags": [["Mana Potion", 1, "potion"]]}
    assert C.sound({DAY + "20:00:00": good}) and not C.sound({DAY + "20:00:00": dict(good, **change)})
