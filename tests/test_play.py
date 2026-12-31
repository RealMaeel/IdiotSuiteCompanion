"""Play tips: counting the player's own casts, and the macro templates."""
import pytest

from conftest import ME, MOB, ME_DST, MOB_SRC, combat_line, mob_line, write_lines
from idiot_suite.core import atomic
from idiot_suite.engine import Engine
from idiot_suite.modules import play as P

NOBODY = "0000000000000000,nil,0x80000000,0x80000000"
FRIEND = 'Player-1-0000BBBB,"Pal",0x512,0x0'


def at(i):
    return f"20:{i // 60:02d}:{i % 60:02d}.000"


def failed(spell, why, t="20:01:00.000"):
    return combat_line("SPELL_CAST_FAILED", f'{NOBODY},1,"{spell}",0x40,"{why}"', t)


def cast(spell, to=NOBODY, t="20:01:00.000"):
    return combat_line("SPELL_CAST_SUCCESS", f'{to},1,"{spell}",0x40', t)


def start(spell, t="20:01:00.000"):
    return combat_line("SPELL_CAST_START", f'{NOBODY},1,"{spell}",0x40', t)


def count(lines):
    chars = {}
    c = P.Counter(chars)
    for ln in lines:
        c.line(ln)
    return P.totals(chars[ME]), chars


def ids(t, bodies=()):
    return [x["id"] for x in P.tips(t, bodies)]


MAGE = [cast("Arcane Blast", MOB), cast("Fire Blast", MOB)]


def test_only_your_own_casts_count():
    pal = cast("Heal").replace(f'{ME},"Me",0x511', FRIEND.rsplit(",", 1)[0])
    pet = cast("Bite").replace(ME, "Pet-0-1-2-3-4-5")
    t, chars = count(MAGE + [pal, pet, cast("Missile Barrage"), "junk", "x  SPELL_CAST_SUCCESS,1"])
    assert t["cast"] == {"Arcane Blast": 1, "Fire Blast": 1}
    assert list(chars) == [ME]


def test_why_casts_stopped():
    hit = combat_line("SPELL_DAMAGE", f'{MOB},1,"Fire Blast",0x4,5,0,4,0,0,0,nil,nil,nil,nil', at(9))
    dead = f'12/19/2026 {at(10)}-6  UNIT_DIED,{NOBODY},{MOB_SRC},0'
    kick = mob_line("SPELL_INTERRUPT", f'{ME_DST},2139,"Kick",0x1,1,"Arcane Blast",0x40', at(30))
    lines = MAGE + [start("Arcane Blast", at(i)) for i in range(20)]
    lines += [hit, failed("Arcane Blast", "Interrupted", at(10)), dead]     # the death is logged just after
    lines += [kick, failed("Arcane Blast", "Interrupted", at(30))]          # the kick is logged just before
    lines += [failed("Arcane Blast", "Interrupted", at(40 + i)) for i in range(4)]
    t, _ = count(lines)
    assert t["died"] == {"Arcane Blast": 1} and t["kicked"] == {"Arcane Blast": 1}
    tip = P.tips(t)[0]
    assert tip["id"] == "stopped:Arcane Blast" and "6 times out of 20" in tip["seen"]
    assert "1 as something you were fighting died and 1 to an enemy interrupt" in tip["seen"]
    assert "doesn't say why the rest" in tip["try"] and not tip["macro"]


def aura(ev, name, t):
    return combat_line(ev, f'{ME_DST},400589,"{name}",0x40,BUFF', t)


def stops(n, to="Arcane Missiles", proc=False, first=100, gap=0.9):
    """n stopped Arcane Blasts, each followed by another spell."""
    out = []
    for i in range(first, first + n * 10, 10):
        out += [start("Arcane Blast", at(i))]
        out += [aura("SPELL_AURA_APPLIED", "Missile Barrage", at(i)), cast("Missile Barrage", t=at(i))] if proc else []
        out += [failed("Arcane Blast", "Interrupted", at(i + 1))]
        out += [aura("SPELL_AURA_REMOVED", "Missile Barrage", at(i + 1))] if proc else []
        out += [cast(to, MOB, t=at(i + 1).replace(".000", f".{int(gap * 1000)}"))]
    return out


def test_stops_for_a_free_spell_never_count():
    t, _ = count(MAGE + stops(10, proc=True))
    assert t["proc"] == {"Arcane Blast": 10} and ids(t) == []
    # real stops still show, with what was left out
    t, _ = count(MAGE + stops(10, proc=True) + stops(6, "Fire Blast", first=300))
    seen = P.tips(t)[0]["seen"]
    assert "6 times out of 16 started casts, not counting 10 to use a free Arcane Missiles." in seen
    # without the proc, or much later, it isn't assumed
    assert ids(count(MAGE + stops(10))[0]) == ["stopped:Arcane Blast"]
    late = [ln for i in range(6) for ln in (start("Arcane Blast", at(i * 10)),
            failed("Arcane Blast", "Interrupted", at(i * 10 + 1)), cast("Fire Blast", MOB, at(i * 10 + 4)))]
    assert count(MAGE + late)[0]["switched"] == {}


def test_each_missile_is_not_a_cast():
    ms = [cast("Arcane Missiles", MOB, f"20:01:{s}") for s in
          ("10.000", "10.500", "11.000", "11.490", "20.000", "20.500")]
    assert count(MAGE + ms)[0]["cast"]["Arcane Missiles"] == 2


def test_a_comment_changes_the_count():
    t, _ = count(MAGE + stops(10) + stops(6, "Blizzard", first=300))
    tid = "stopped:Arcane Blast"
    skip = lambda s: {tid: {"text": "x", "action": "skip", "spell": s}}
    tip = P.tips(t, notes=skip("Arcane Missiles"))[0]
    assert "6 times out of 16 started casts, not counting 10 to cast Arcane Missiles." in tip["seen"]
    assert tip["note"]["text"] == "x"
    assert "10 times" in P.tips(t, notes=skip("Blizzard"))[0]["seen"]
    assert tid not in [x["id"] for x in P.tips(t, notes={tid: {"text": "", "action": "hide", "spell": ""}})]
    assert "16 times" in P.tips(t, notes={tid: {"text": "hm", "action": "note", "spell": ""}})[0]["seen"]
    assert P.switch_spells(t, tid)[:2] == ["Arcane Missiles", "Blizzard"] and P.switch_spells(t, "mana") == []
    assert P.preview(t, tid, "skip", "Arcane Missiles") == "The count goes from 16 to 6."
    assert "no other stops to cast Fire Blast" in P.preview(t, tid, "skip", "Fire Blast")
    few, _ = count(MAGE + stops(10))
    assert P.preview(few, tid, "skip", "Arcane Missiles").endswith("to 0, too few for a tip, so it goes away.")


def test_spell_named_in_a_comment():
    spells = ["Arcane Missiles", "Fire Blast", "Blizzard", "Arcane Might"]
    for text, want in (("arcane blast gets interupted to cast the free AM when it procs", "Arcane Missiles"),
                       ("arcane misiles proc", "Arcane Missiles"), ("for fire blasts", "Fire Blast"),
                       ("I am moving a lot", ""), ("on purpose", ""), ("", "")):
        assert P.named_spell(text, spells) == want, text


def test_macro_tips_and_ones_you_already_have():
    lines = MAGE + [cast("Blizzard")] * 6 + [cast("Polymorph", MOB)] * 3 + [cast("Arcane Intellect", FRIEND)] * 5
    lines += [failed("Arcane Missiles", "Not yet recovered")] * 5 + [failed("Fire Blast", "Your target is dead")] * 3
    t, _ = count(lines)
    want = {"cursor:Blizzard": "#showtooltip Blizzard\n/cast [@cursor] Blizzard",
            "focus:Polymorph": "#showtooltip Polymorph\n/cast [@focus,harm,nodead][] Polymorph",
            "mouseover:Arcane Intellect":
                "#showtooltip Arcane Intellect\n/cast [@mouseover,help,nodead][] Arcane Intellect",
            "channel:Arcane Missiles":
                "#showtooltip Arcane Missiles\n/cast [nochanneling:Arcane Missiles] Arcane Missiles",
            "target:Fire Blast":
                "#showtooltip Fire Blast\n/targetenemy [noexists][noharm][dead]\n/cast Fire Blast"}
    assert {x["id"]: x["macro"] for x in P.tips(t)} == want
    assert all(len(m) <= 255 for m in want.values())       # the game's limit
    assert ids(t, list(want.values())) == []               # each macro turns off its own tip
    assert "cursor:Blizzard" in ids(t, ["/cast Blizzard", "/cast [@cursor] Flamestrike"])


def test_no_macro_for_a_spell_you_spam():
    trouble = [failed("Arcane Missiles", "Not yet recovered")] * 5 + [failed("Fire Blast", "Your target is dead")] * 3
    # missiles closer together than MISSILE_GAP are one cast
    spam = [cast("Arcane Missiles", MOB, at(2 * i)) for i in range(20)] + [cast("Fire Blast", MOB)] * 20
    spam += [cast("Heal", FRIEND)] * 20 + [cast("Blizzard")] * 20
    found = {x["id"]: x for x in P.tips(count(MAGE + trouble + spam)[0])}
    assert set(found) == {"channel:Arcane Missiles", "target:Fire Blast", "cursor:Blizzard"}
    for i in ("channel:Arcane Missiles", "target:Fire Blast"):
        assert not found[i]["macro"] and "macro" not in found[i]["try"]
    assert found["cursor:Blizzard"]["macro"]               # placed by hand each time, so holding never helped
    # many casts, but a small share of them all: the macro stays
    rare = count(MAGE + trouble + [cast("Fire Blast", MOB)] * 20 + [cast("Arcane Blast", MOB)] * 200)[0]
    assert {x["id"]: x for x in P.tips(rare)}["target:Fire Blast"]["macro"]


def test_little_data_gives_no_tips():
    t, _ = count(MAGE + [failed("Arcane Blast", "Interrupted"), failed("Fire Blast", "Out of range")])
    assert ids(t) == []


def test_mage_tips_only_for_mages():
    t, _ = count([cast("Blizzard")] * 9)
    assert ids(t) == []


def test_only_recent_days():
    chars = {ME: {"name": "Me", "days": {f"2026-01-{d:02d}": {"cast": {"A": 1}} for d in range(1, 21)}}}
    t = P.totals(chars[ME])
    assert t["cast"] == {"A": P.DAYS_USED} and t["days"][0] == "2026-01-11"


@pytest.fixture
def eng(data_dir, fake_wow):
    e = Engine(str(data_dir))
    e.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    return e


def test_run_reads_new_lines_once_and_finds_macros(eng, fake_wow):
    log = fake_wow / "Logs" / "WoWCombatLog-121926_202228.txt"
    write_lines(log, MAGE + [cast("Blizzard")] * 5)
    play, ctx = eng.module("play"), eng.ctx
    assert play.needs_run(ctx)
    assert play.run(ctx).ok and not play.needs_run(ctx)
    write_lines(log, [cast("Flamestrike")] * 5)
    play.run(ctx)
    assert play.totals(ctx, ME)["cast"]["Blizzard"] == 5
    assert {x["id"] for x in play.tips(ctx, ME)} == {"cursor:Blizzard", "cursor:Flamestrike"}
    # hiding survives a restart, and can be undone
    play.hide(ctx, ME, "cursor:Blizzard")
    again = Engine(eng.data_dir)
    assert [x["id"] for x in again.module("play").tips(again.ctx, ME)] == ["cursor:Flamestrike"]
    play.unhide_all(ctx, ME)
    # so do comments
    play.set_note(ctx, ME, "cursor:Blizzard", "t", "I like the circle", "hide")
    again = Engine(eng.data_dir)
    assert [x["id"] for x in again.module("play").tips(again.ctx, ME)] == ["cursor:Flamestrike"]
    play.remove_note(ctx, ME, "cursor:Blizzard")
    # data counted the old way is counted again, not added to
    data = play.data(ctx)
    del data["version"]
    atomic.write_json(play.data_path(ctx), data)
    assert play.needs_run(ctx) and play.run(ctx).ok
    assert play.totals(ctx, ME)["cast"]["Blizzard"] == 5
    # the character's own macro file counts, another character's doesn't
    acct = fake_wow / "WTF" / "Account" / "TESTACCT" / "Realm"
    for who, spell in (("Me", "Blizzard"), ("Other", "Flamestrike")):
        (acct / who).mkdir(parents=True)
        (acct / who / "macros-cache.txt").write_text(f'VER 3 0000000001000001 "x" "134400"\n/cast [@cursor] {spell}\nEND\n')
    assert [x["id"] for x in play.tips(ctx, ME)] == ["cursor:Flamestrike"]


def test_macros_of_the_right_character(fake_wow):
    base = fake_wow / "WTF" / "Account" / "TESTACCT" / "4321"
    for who in ("Ann-Oak", "Ann-Elm"):
        (base / who).mkdir(parents=True)
        (base / who / "macros-cache.txt").write_text(f'VER 3 01 "x" "1"\n/say {who}\nEND\n')
    assert P.macro_bodies(str(fake_wow), "TESTACCT", "Ann-Elm-Realm-US") == ["/say Ann-Elm\n"]
    assert P.show_name("Ann-Elm-Realm-US") == "Ann Elm" and P.show_name("Ann-Realm") == "Ann"


def test_reads_logs_before_mob_stats_deletes_them(eng, fake_wow):
    log = fake_wow / "Logs" / "WoWCombatLog-121926_202228.txt"
    write_lines(log, MAGE + [cast("Blizzard")] * 5)
    eng.settings.module("mobstats")["max_log_mb"] = 0.0001
    eng.runner.run_modules()
    assert not log.exists()
    assert eng.module("play").totals(eng.ctx, ME)["cast"]["Blizzard"] == 5
