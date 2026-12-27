"""Play tips: counting the player's own casts, the macro templates, and sorting questions."""
import json

import pytest

from conftest import ME, MOB, ME_DST, MOB_SRC, combat_line, mob_line, write_lines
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


def test_answers_come_from_the_counts():
    t, _ = count(MAGE + [start("Arcane Blast")] * 4 + [failed("Arcane Blast", "Interrupted")] * 3
                 + [failed("Fire Blast", "Out of range")] * 2 + [cast("Blizzard")] * 5)
    found = P.tips(t)
    assert P.answer(t, found, "Arcane Blast", "stopped").startswith("Arcane Blast stopped before finishing 3 times.")
    assert P.answer(t, found, "Fire Blast", "failed") == "Fire Blast failed twice. Most often: Out of range (2)."
    assert P.answer(t, found, "", "failed") == "Your casts failed twice. Most often: Fire Blast, Out of range (2)."
    assert "no Blizzard casts that failed" in P.answer(t, found, "Blizzard", "failed")
    assert P.answer(t, found, "Blizzard", "used") == "You cast Blizzard 5 times."
    assert "/cast [@cursor] Blizzard" in P.answer(t, found, "Blizzard", "macro")
    assert "No macro to suggest for Fire Blast" in P.answer(t, found, "Fire Blast", "macro")
    assert "can't answer" in P.answer(t, found, "", "other")


def test_question_stays_local_and_in_the_choices(monkeypatch):
    with pytest.raises(ValueError):
        P.read_question("hi", ["Fireball"], "http://192.168.1.5:11434", "m")
    sent = {}

    class R:
        def __init__(self, got):
            self.got = got

        def __enter__(self):
            return self

        def __exit__(self, *a):
            pass

        def read(self):
            return json.dumps({"message": {"content": json.dumps(self.got)}}).encode()

    def fake(got):
        def go(req, timeout=0):
            sent.update(json.loads(req.data))
            return R(got)
        monkeypatch.setattr(P.urllib.request, "urlopen", go)
        return P.read_question("whats up with fireball?", ["Fireball"], "http://127.0.0.1:11434", "m")

    assert fake({"topic": "stopped"}) == ("Fireball", "stopped")
    assert list(sent["format"]["properties"]) == ["topic"]
    assert fake({"topic": "dps"})[1] == "other"


def test_clear_words_settle_the_topic():
    for q, want in (("blizzard macro pls", "macro"), ("what's my dps?", "other"), ("do I cancel too often", "stopped"),
                    ("fire blast says out of range", "failed"), ("what should I do better?", "")):
        assert P.clear_topic(q) == want, q
    # settled without asking the model at all
    assert P.read_question("fireball macro", ["Fireball"], "http://127.0.0.1:1", "m") == ("Fireball", "macro")


def test_spell_named_in_a_question():
    spells = ["Arcane Blast", "Arcane Missiles", "Blizzard", "Fire Blast", "Shoot", "Blink"]
    for q, want in (("why do my arcane blasts stop?", "Arcane Blast"), ("arcane misiles not ready", "Arcane Missiles"),
                    ("fire blast!", "Fire Blast"), ("what errors do I get the most?", ""), ("blizard macro", "Blizzard"),
                    ("is there a macro that would help me?", ""), ("what should I do", ""), ("", "")):
        assert P.named_spell(q, spells) == want, q
