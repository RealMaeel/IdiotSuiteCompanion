"""The "what next" card: play sessions, the best fight and the one thing to work on."""
import pytest

from conftest import ME, ME_DST, write_lines
from idiot_suite.core import atomic
from idiot_suite.engine import Engine
from idiot_suite.modules import play as P
from idiot_suite.modules import sessions as S

PAL = 'Player-1-0000BBBB,"Pal-Of-Realm-US",0x512,0x0'
PET = 'Pet-0-1-2-3-4-0000CCCC,"Rex",0x1111,0x0'


def at(m, s=0):
    return f"{20 + m // 60}:{m % 60:02d}:{s:06.3f}"


def mob(n, name="Boar"):
    return f'Creature-0-1-2-3-77-{n:010d},"{name}",0xa48,0x0'


def hit(t, src, dst, amount, left=500, over=-1, most=1000):
    guid = dst.split(",")[0]
    return (f"12/19/2026 {t}-6  SWING_DAMAGE_LANDED,{src},{dst},{guid},0000000000000000,{left},{most},1,1,1,0,0,0,0,900,1000,0,"
            f"1.0,2.0,1435,3.0,49,{amount},{amount},{over},1,0,0,0,nil,nil,nil")


def died(t, who):
    return f"12/19/2026 {t}-6  UNIT_DIED,0000000000000000,nil,0x80000000,0x80000000,{who},0"


def kill(m, n, amount=300, name="Boar", src=ME_DST, extra=()):
    return [hit(at(m, 1), src, mob(n, name), amount), *extra, died(at(m, 3), mob(n, name))]


def read(*parts, chars=None, live=None):
    chars = {} if chars is None else chars
    c = P.Counter(chars, live)
    for part in parts:
        for ln in [part] if isinstance(part, str) else part:
            c.line(ln)
    assert S.sound(chars[ME].get("sessions", {}))
    return chars[ME]


def best(*parts):
    return S.last(read(*parts))["best"]


def death(m, by="Ogre", n=900):
    return [hit(at(m, 4), mob(n, by), ME_DST, 400, 400), hit(at(m, 5), mob(n, by), ME_DST, 430, 0, over=30), died(at(m, 5.01), ME_DST)]


def test_an_hour_without_a_fight_ends_a_session():
    ch = read(kill(0, 1), kill(59, 2), kill(125, 3))
    assert list(ch["sessions"]) == ["2026-12-19 20:00:01", "2026-12-19 22:05:01"]
    assert ch["sessions"]["2026-12-19 20:00:01"]["end"] == "2026-12-19 20:59:01"
    assert S.when_line(S.last(ch)) == "Dec 19, 10:05 PM"
    assert len(read(*[kill(i * 61, i) for i in range(3)], *[
        [ln.replace("12/19", f"12/{d}") for ln in kill(0, d)] for d in range(20, 26)])["sessions"]) == S.KEPT


def test_the_best_fight_is_the_one_you_did_the_most_damage_in():
    assert best(kill(0, 1, 300), kill(5, 2, 900, "Ogre"), kill(9, 3, 400))["mobs"] == [["Ogre", 1]]
    pull = [hit(at(3, 1), ME_DST, mob(5), 400), hit(at(3, 2), ME_DST, mob(6), 400), hit(at(3, 2), mob(6), ME_DST, 50, 240),
            hit(at(3, 3), ME_DST, mob(7), 9000), died(at(3, 4), mob(5)), died(at(3, 6), mob(6))]  # the third got away
    b = best(kill(0, 1, 700), pull)
    assert (b["mobs"], b["size"], b["low"], b["secs"], b["helped"]) == ([["Boar", 2]], 800, 24, 5, 0)
    # a boss others killed counts only for what you did, and the overkill of your last hit doesn't
    boss = [hit(at(5, 1), PAL, mob(9, "Boss"), 90000), *kill(5, 9, 100, "Boss")]
    assert best(kill(0, 1, 700), boss)["mobs"] == [["Boar", 1]]
    assert best(boss)["helped"] == 1  # the other player hit it first
    assert best([hit(at(0), ME_DST, mob(1), 900, 0, over=800), died(at(0, 1), mob(1))])["size"] == 100
    assert best(kill(0, 1), kill(1, 2, 800, "Ogre", PET))["mobs"] == [["Ogre", 1]]  # your pet's work is yours


def test_a_fight_you_die_in_is_no_win():
    lost = kill(5, 2, 900, "Ogre", extra=[hit(at(5, 2), mob(3), ME_DST, 10, 400)]) + death(5)
    s = S.last(read(kill(0, 1), lost))
    assert s["best"]["mobs"] == [["Boar", 1]] and len(s["deaths"]) == 1
    s = S.last(read(lost))
    assert s["best"] == {} and S.best_line(s) == "Best fight: no wins this session"
    # Feign Death is no death
    assert best(kill(5, 2, 900, "Ogre"), died(at(5, 4), ME_DST))["mobs"] == [["Ogre", 1]]


def test_kills_after_your_death_are_no_win():
    late = [hit(at(5, 7), PET, mob(900, "Ogre"), 500), died(at(5, 8), mob(900, "Ogre"))]
    assert S.last(read(kill(5, 2), death(5), late))["best"] == {}
    assert S.last(read(kill(5, 2), death(5), late, kill(6, 3)))["best"]["mobs"] == [["Boar", 1]]


def test_a_death_without_a_mob_counts():
    fall = [f'12/19/2026 {at(9)}-6  ENVIRONMENTAL_DAMAGE,0000000000000000,nil,0x80000000,0x80000000,{ME_DST},{ME},0000000000000000,'
            '0,1000,1,1,1,0,0,0,0,900,1000,0,1.0,2.0,1435,3.0,49,Falling,700,700,100,1,0,0,0,nil,nil,nil', died(at(9, 0.1), ME_DST)]
    s = S.last(read(kill(0, 1), fall))
    assert s["end"] == "2026-12-19 20:09:00" and S.deaths_line(s) == "Deaths: 1 (Falling)" and s["best"]
    assert S.deaths_line(S.last(read(fall))) == "Deaths: 1 (Falling)"


def test_your_pet_hits_first_after_a_switch():
    alt = 'Player-1-0000DDDD,"Alt",0x511,0x0'
    chars = {}
    aura = f'12/19/2026 {at(5)}-6  SPELL_AURA_APPLIED,{alt},{alt},1,"Aspect",0x8,BUFF'
    read(kill(0, 1), aura, kill(5, 2, 800, "Ogre", PET), chars=chars)
    assert S.last(chars[ME])["best"]["mobs"] == [["Boar", 1]]
    assert S.last(chars["Player-1-0000DDDD"])["best"]["mobs"] == [["Ogre", 1]]


def test_help_long_after_a_fight_is_no_help():
    pull = [hit(at(0, 1), ME_DST, mob(2), 5), *kill(0, 1)]
    assert best(pull, hit(at(3), PAL, mob(2), 50))["helped"] == 0
    assert best(pull, hit(at(0, 4), PAL, mob(2), 50))["helped"] == 1


def test_a_run_can_start_mid_fight():
    chars, live = {}, {}
    read(kill(0, 1), hit(at(1, 1), ME_DST, mob(2), 500), chars=chars, live=live)
    ch = read(died(at(1, 4), mob(2)), chars=chars, live=live)
    assert len(ch["sessions"]) == 1 and S.last(ch)["best"]["size"] == 500


def test_a_session_without_fights_never_hides_the_last_real_one():
    ch = read(kill(0, 1), hit(at(200), ME_DST, mob(2), 5))
    assert len(ch["sessions"]) == 2 and S.last(ch)["start"] == "2026-12-19 20:00:01"
    assert S.last({}) is None


def recap(when, who="Ogre", ready=(), bags=None):
    return {"at": when, "who": who, "what": "Melee", "ready": list(ready), "bags": bags}


def test_the_one_thing_to_work_on():
    tip = lambda i: {"id": i, "title": i.upper(), "seen": "Seen.\nMore."}
    tips = [tip("cursor:Blizzard"), tip("moving")]
    work = lambda *died: S.work_on({"deaths": list(died)}, tips)
    # what looked ready in the most deaths, then the newest
    w = work(recap("1", ready=["Blink"]), recap("2", ready=["Blink", "Ice Block"]), recap("3", ready=["Ice Block"]), recap("4"))
    assert (w["kind"], w["at"], w["title"]) == ("death", "3", "Use Ice Block sooner")
    assert w["text"].startswith("Ice Block looked ready in 2 of your 4 deaths.")
    assert work(recap("1", ready=["Healing Potion"]))["text"].startswith("Healing Potion (if you had one) looked ready when you died.")
    # with a bag record, that answers for the potion
    assert work(recap("1", ready=["Healing Potion"], bags=[["Healthstone", 1, "stone"]]))["title"] == "Use Healthstone sooner"
    w = work(recap("1"), recap("2", "Boar"), recap("3"))
    assert (w["kind"], w["at"], w["title"]) == ("mob", "3", "Watch out for Ogre")
    assert work(recap("1", ""), recap("2", ""))["kind"] == "tip"  # falls aren't an enemy
    w = work(recap("1"))
    assert (w["kind"], w["id"], w["title"], w["text"]) == ("tip", "moving", "MOVING", "Seen.")
    assert S.work_on({"deaths": []}, tips[:1])["id"] == "cursor:Blizzard"
    assert S.work_on({"deaths": []}, [])["text"] == "Nothing stands out from this session."


def test_a_bandage_and_a_list():
    w = S.work_on({"deaths": [recap("1", bags=[["Silk Bandage", 2, "bandage"]])]}, [])
    assert w["title"] == "Use Silk Bandage in a quiet moment"
    t = {"id": "dots", "title": "T", "seen": "These end early:\n  Rend: 5 of 9\n  Rip: 1 of 2"}
    assert S.work_on({"deaths": []}, [t])["text"] == "These end early: Rend: 5 of 9"


def test_the_lines():
    s = {"start": "2026-12-19 23:10:00", "end": "2026-12-20 00:05:00", "deaths": [
        recap("1", "A"), recap("2", "B"), recap("3", "B"), recap("4", "C"), recap("5", "D")],
        "best": {"mobs": [["Ogre", 1], ["Boar", 3], ["Rat", 2]], "secs": 75, "helped": 0, "low": 100}}
    assert S.when_line(s) == "Dec 19, 11:10 PM to Dec 20, 12:05 AM"
    assert S.deaths_line(s) == "Deaths: 5 (B x2, D, C and 1 more)"
    assert S.deaths_line({"deaths": []}) == "Deaths: none"
    assert S.best_line(s) == "Best fight: Ogre, Boar x3 and 2 more (1 min 15 s, solo, full health)"


@pytest.fixture
def eng(data_dir, fake_wow):
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    return eng


def test_logs_already_read_get_sessions(eng, fake_wow):
    log = fake_wow / "Logs" / "WoWCombatLog-1.txt"
    write_lines(log, kill(0, 1))
    mod, ctx = eng.module("play"), eng.ctx
    eng.runner.run_modules()
    data = atomic.read_json(mod.data_path(ctx))
    days = data["chars"][ME]["days"]
    del data["sessions"], data["chars"][ME]["sessions"], data["live"]["sessions"]  # as 0.11.1 left it
    atomic.write_json(mod.data_path(ctx), data)
    assert mod.needs_run(ctx) and not mod.needs_run(ctx, playing=True)
    write_lines(log, kill(1, 2, 800, "Ogre"))
    eng.runner.run_modules()
    s = mod.last_session(ctx)
    assert (s["start"], s["best"]["mobs"]) == ("2026-12-19 20:00:01", [["Ogre", 1]])
    assert mod.chars(ctx)[ME]["days"] == days and not mod.needs_run(ctx)


def test_catching_up_leaves_out_unknown_characters(eng, fake_wow):
    log = fake_wow / "Logs" / "WoWCombatLog-1.txt"
    write_lines(log, [hit(at(0, 1), ME_DST, mob(1), 300)])
    mod, ctx = eng.module("play"), eng.ctx
    eng.runner.run_modules()
    data = atomic.read_json(mod.data_path(ctx))
    data["chars"] = {"Player-1-0000EEEE": {"name": "Old", "days": {"2026-12-19": {}}}}
    del data["sessions"], data["live"]["sessions"]
    atomic.write_json(mod.data_path(ctx), data)
    write_lines(log, [died(at(0, 3), mob(1))])
    assert eng.runner.run_modules()["play"].ok


def test_dismissed_until_you_play_again(eng, fake_wow):
    log = fake_wow / "Logs" / "WoWCombatLog-1.txt"
    write_lines(log, kill(0, 1))
    mod, ctx = eng.module("play"), eng.ctx
    assert mod.last_session(ctx) is None
    eng.runner.run_modules()
    s = mod.last_session(ctx)
    assert (s["guid"], s["name"], s["next"]["kind"]) == (ME, "Me", "")
    mod.dismiss_session(ctx, s)
    assert mod.last_session(ctx) is None
    write_lines(log, kill(1, 2))
    eng.runner.run_modules()
    assert mod.last_session(ctx)["end"] == "2026-12-19 20:01:01"


def test_a_broken_shared_file_is_left_out():
    good = read(kill(0, 1))["sessions"]
    (start, s), = good.items()
    assert S.sound(good) and S.sound({})
    for bad in ([], {"x": s}, {start: {"end": start}}, {start: dict(s, end=5)}, {start: dict(s, best={"mobs": []})},
                {start: dict(s, best=dict(s["best"], mobs=[["Boar", "1"]]))}, {start: dict(s, best=dict(s["best"], low=-1))}):
        assert not S.sound(bad)


def test_the_card_on_the_home_tab(eng, fake_wow):
    pytest.importorskip("PySide6")
    import os
    os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
    try:
        from PySide6.QtWidgets import QApplication
    except ImportError:
        pytest.skip("Qt can't start here")
    app = QApplication.instance() or QApplication([])
    from idiot_suite.gui import common, main_window
    from test_gui_smoke import Ctl
    win = main_window.MainWindow(eng, common.Bridge(), Ctl())
    home, play = win.home, win.play
    home.refresh()
    assert home.card.isHidden()
    write_lines(fake_wow / "Logs" / "WoWCombatLog-1.txt", kill(0, 1) + death(5) + death(9))
    eng.runner.run_modules()
    home.refresh()
    assert not home.card.isHidden() and home.card.title() == "Last session: Me, Dec 19, 8:00 PM to 8:09 PM"
    assert home.card_deaths.text() == "Deaths: 2 (Ogre x2)"
    assert home.card_next.text() == "Work on next: Watch out for Ogre"
    home.card_go.click()
    assert win.tabs.currentWidget() is play and play.view == "deaths" and play._opened() == {"2026-12-19 20:09:05"}
    home._session_done()
    assert home.card.isHidden()
    app.processEvents()
