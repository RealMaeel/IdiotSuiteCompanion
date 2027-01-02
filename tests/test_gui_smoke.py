"""Runs the window code against a stand-in Qt when PySide6 isn't installed.

It can't check Qt itself, but it does execute every tab, the setup wizard and the controller's
actions, which catches typos, wrong names and logic errors in our own code. With PySide6
installed (as in the GitHub build), the real library is used with an offscreen display.
"""
import importlib
import os
import sys
import types

import pytest

from conftest import COMBAT_LINES, write_lines


class _Meta(type):
    def __getattr__(cls, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return Magic()


class Magic(metaclass=_Meta):
    def __init__(self, *a, **k):
        pass

    def __getattr__(self, name):
        if name.startswith("__"):
            raise AttributeError(name)
        return Magic()

    def __call__(self, *a, **k):
        return Magic()

    def __getitem__(self, k):
        return Magic()

    def __iter__(self):
        return iter([])

    def __bool__(self):
        return True

    def __int__(self):
        return 0

    def __float__(self):
        return 0.0

    def __str__(self):
        return ""

    def __add__(self, o):
        return o

    __radd__ = __add__

    def __or__(self, o):
        return self

    def __lt__(self, o):
        return False

    __gt__ = __le__ = __ge__ = __lt__

    def __index__(self):
        return 0

    # methods our subclasses call through super()
    def accept(self):
        pass

    def showEvent(self, e):
        pass

    def strip(self):
        return "phi4-mini"

    def split(self, *a):
        return ["phi4-mini"]


def _stub_qt():
    pkg = types.ModuleType("PySide6")
    for sub in ("QtCore", "QtGui", "QtWidgets", "QtNetwork"):
        m = types.ModuleType(f"PySide6.{sub}")

        def _ga(name, _cache={}):
            if name.startswith("__"):
                raise AttributeError(name)
            if name not in _cache:
                _cache[name] = type(name, (Magic,), {})
            return _cache[name]

        m.__getattr__ = _ga
        setattr(pkg, sub, m)
        sys.modules[f"PySide6.{sub}"] = m
    sys.modules["PySide6"] = pkg


@pytest.fixture
def qt():
    try:
        import PySide6  # noqa: F401
        os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
        from PySide6.QtWidgets import QApplication
        app = QApplication.instance() or QApplication([])
        yield "real"
        return
    except ImportError:
        saved = {k: v for k, v in sys.modules.items() if k.startswith("PySide6")}
        _stub_qt()
        for k in [k for k in sys.modules if k.startswith("idiot_suite.gui")]:
            del sys.modules[k]
        yield "stub"
        for k in [k for k in sys.modules if k.startswith("PySide6") or k.startswith("idiot_suite.gui")]:
            del sys.modules[k]
        sys.modules.update(saved)


class Ctl:
    def __init__(self):
        self.calls = []

    def run_now(self):
        self.calls.append("run_now")

    def run_setup(self, parent):
        self.calls.append("setup")

    def tray_message(self, t):
        self.calls.append(("msg", t))


def test_window_and_wizard(qt, data_dir, fake_wow, tmp_path, monkeypatch):
    from idiot_suite.engine import Engine
    from idiot_suite.gui import common, main_window, setup_wizard

    eng = Engine(str(data_dir))
    eng.settings.data["wow_dir"] = str(fake_wow)
    eng.settings.save()
    write_lines(fake_wow / "Logs" / "WoWCombatLog.txt", COMBAT_LINES)
    eng.runner.run_modules()

    bridge = common.Bridge()
    ctl = Ctl()
    win = main_window.MainWindow(eng, bridge, ctl)
    win.refresh()
    for t in (win.home, win.chat, win.mob, win.settings_tab, win.activity_tab, win.about):
        t.refresh()
    win.on_state("working", "Mob Stats: working")
    win.changed()
    win.run_now()
    assert "run_now" in ctl.calls

    # settings actions
    st = win.settings_tab
    st._set("settle_seconds", 5)
    assert eng.settings.get("settle_seconds") == 5
    st._set_llm("keep_alive", "5m")
    assert eng.settings.llm["keep_alive"] == "5m"
    st._wow_note()
    st._fill_accounts()
    st._account_changed("TESTACCT")
    assert eng.settings.get("account") == "TESTACCT"
    st.check_llm()  # Ollama not running here: must not raise
    # installing Ollama: refused until allowed, then runs in the background
    from idiot_suite.core import ollama_setup
    assert st.setup_ollama() is False
    st._allow_install(True)
    assert eng.settings.llm["allow_install"] is True
    calls = []
    orig = ollama_setup.ensure
    ollama_setup.ensure = lambda url, model, work, progress=None: (calls.append(model), progress("fake", 1, 2),
                                                                   ["Downloaded phi4-mini"])[2]
    try:
        assert st.setup_ollama(ask=False) is True
        import time as _t
        for _ in range(50):
            if st._job["done"]:
                break
            _t.sleep(0.05)
        st._job_tick()
    finally:
        ollama_setup.ensure = orig
    assert calls and st._job is None
    assert any("Downloaded phi4-mini" in e.get("text", "") for e in eng.activity.recent(50))
    win.chat._set("every_lines", 300)
    assert eng.settings.module("chatfilter")["every_lines"] == 300
    win.mob._set("interval_minutes", 9)
    assert eng.settings.module("mobstats")["interval_minutes"] == 9
    win.activity_tab.mark()
    win.activity_tab.refresh()
    # gear tab with a simmed character
    from idiot_suite.core import atomic
    atomic.write_json(eng.ctx.states["gear"].file("results.json"), {"Testy": {
        "spec_name": "Enhancement Shaman", "level": 22, "generated": "x", "base_dps": 295.2,
        "scale": {"Strength": 1.0, "Ap": 0.45}, "note": "n", "pawn": "( Pawn: v1: \"x\": Strength=1 )"}})
    win.gear.refresh()
    win.gear._show_char(0)
    win.gear._copy()
    win.gear._accuracy(0)
    # automatic updates mean downloads: nothing is turned on without a yes
    cfg = eng.settings.module("gear")
    cfg["downloads_ok"] = False
    win.gear._agree = lambda: False
    win.gear._auto(True)
    assert not cfg["auto_update"] and not cfg["downloads_ok"]
    win.gear._agree = lambda: True
    win.gear._auto(True)
    assert cfg["auto_update"]
    win.gear._auto(False)
    win.gear._fill_survival({"Stamina": 0.3, "Armor": 0.005})
    assert eng.settings.module("gear")["survival"] == {"Stamina": 0.3, "Armor": 0.005}
    win.gear._fill_survival({})
    from idiot_suite.modules import gear as G
    assert G.survival_weights(eng.settings.module("gear")) == {}
    win.gear._fill_survival({"Stamina": 0.3, "Armor": 0.005})
    win.gear._set_survival("Stamina", 0)
    assert "Stamina" not in eng.settings.module("gear")["survival"]
    win.gear._show_char(0)

    # updates on the About tab, and "closing the window quits"
    win.about.show_update("Version v9.9.9 is available.", True)
    quits = []
    ctl.quit = lambda *a, **k: quits.append(1)
    # with real Qt this checks the box is really on the Settings page, not just created
    assert win.settings_tab.isAncestorOf(win.settings_tab.close_quits)
    assert win.settings_tab.isAncestorOf(win.settings_tab.share_btn)
    assert win.about.isAncestorOf(win.about.check_btn)
    assert win.settings_tab.isAncestorOf(win.settings_tab.start_ollama)
    win.settings_tab.start_ollama.setChecked(False)
    win.settings_tab.close_quits.setChecked(True)
    eng.settings.data["close_quits"] = True
    class E:
        def ignore(self):
            pass
    win.closeEvent(E())
    assert quits == [1]
    eng.settings.data["close_quits"] = False
    win.closeEvent(E())
    assert quits == [1]

    # addons tab: install everything bundled into the fake WoW folder
    from idiot_suite.core import addons as A, paths as P
    win.addons_tab.refresh(force=True)
    assert not any(map(win.addons_tab.wanted, A.status(str(fake_wow))))   # nothing is ticked for you here
    win.addons_tab.choice = {"IdiotGear": True, "IdiotChat": True}
    win.addons_tab.refresh(force=True)
    if qt == "real":
        assert win.addons_tab.button.text() == "Install 2"
    win.addons_tab.apply()
    assert set(P.installed_addons(str(fake_wow))) == {"IdiotGear", "IdiotChat"}
    win.addons_tab.choice = {"IdiotGear": False}
    win.addons_tab.apply()
    assert P.installed_addons(str(fake_wow)) == ["IdiotChat"]
    if qt == "real":                                                     # a real click on a tick box
        from PySide6.QtCore import Qt
        win.addons_tab.table.item(2, 0).setCheckState(Qt.Checked)
        assert win.addons_tab.choice == {"IdiotGear": True}
    win.addons_tab.choice = {n: True for n in P.SUITE_ADDONS}
    win.addons_tab.apply()
    assert set(P.installed_addons(str(fake_wow))) == set(P.SUITE_ADDONS)
    assert {st["action"] for st in A.status(str(fake_wow))} == {"up to date"}
    win.addons_tab._auto(False)
    assert eng.settings.data["addons"]["auto_update"] is False

    # the checkup under it: found, kept on purpose, shown again
    tab = win.addons_tab
    assert tab.found is None and tab.isAncestorOf(tab.scroll)
    for a in ("BigWigs", "DBM-Core"):
        (fake_wow / "Interface" / "AddOns" / a).mkdir()
        (fake_wow / "Interface" / "AddOns" / a / f"{a}.toc").write_text("## Interface: 16001\n")
    d = fake_wow / "WTF" / "Account" / "TESTACCT" / "91" / "Testy-Tester"
    d.mkdir(parents=True)
    (d / "AddOns.txt").write_text("BigWigs: enabled\n")
    tab.refresh(force=True)
    oid = tab.found[0]["id"]
    assert oid == "boss-mods:BigWigs:DBM-Core"
    tab._keep(oid, True)
    tab._toggle_kept()
    assert eng.settings.data["addons"]["checkup_kept"] == [oid]
    tab._keep(oid, False)
    assert eng.settings.data["addons"]["checkup_kept"] == []
    # "Fix for me": nothing without a yes, then done, then undone
    listed = (d / "AddOns.txt").read_text()
    tab._agreed = lambda f, running: False
    tab._fix(tab.found[0])
    assert (d / "AddOns.txt").read_text() == listed and not eng.fixes.all
    from idiot_suite.gui import addons_tab
    text = addons_tab.fix_text(tab.found[0], True)
    assert "Deadly Boss Mods: the whole addon" in text and "For: Testy Tester" in text and "when you close it" in text
    tab._agreed = lambda f, running: True
    tab._fix(tab.found[0])
    assert "DBM-Core: disabled" in (d / "AddOns.txt").read_text() and tab.found == []
    tab._undo(eng.fixes.all[0]["id"])
    assert [f["id"] for f in tab.found] == [oid] and not eng.fixes.all

    # what suits this PC: shown first, used on a click
    from idiot_suite.core import specs
    laptop = {"model": "phi4-mini", "playing": False, "facts": "a card", "why": "It fits.",
              "models": [dict(m, fits=f) for m, f in (({"name": "phi4-mini", "maker": "A, B", "download": 2.5}, "logout"),
                                                      ({"name": "tiny:1b", "maker": "C, D", "download": 1.0}, "play"))]}
    monkeypatch.setattr(specs, "advice_for", lambda wow_dir: laptop)
    from idiot_suite.modules import guide_words
    monkeypatch.setattr(guide_words, "GOOD", {"tiny:1b"}, raising=False)
    eng.settings.llm.update(model="other", parts={"guide": "play"})
    st.show_advice()
    assert eng.settings.llm["model"] == "other"
    st.use_advice()
    assert eng.settings.llm["model"] == "phi4-mini" and eng.settings.llm["parts"]["guide"] == "logout"
    if qt == "real":
        assert st.parts["guide"].currentData() == "logout" and "It fits." in st.advice_note.text()
        assert st.models.rows["phi4-mini"].isChecked()
        assert [n for n, r in st.models.rows.items() if "typed quest notes" in r.text()] == ["tiny:1b"]
        st.models.rows["tiny:1b"].click()               # the player's own pick from the list
        assert eng.settings.llm["model"] == "tiny:1b" and st.models.rows["tiny:1b"].isChecked()
        st.use_advice()

    # wizard
    wiz = setup_wizard.SetupWizard(eng, None)
    wiz.p_wow.edit.setText(str(fake_wow))
    for p in (wiz.p_wow, wiz.p_acct, wiz.p_addons, wiz.p_import, wiz.p_llm):
        p.initializePage()
    if qt == "stub":
        # stand-in widgets don't hold text; drive the parts that read them directly
        wiz.p_wow.wow_dir = lambda: str(fake_wow)
        wiz.p_acct.account = lambda: "TESTACCT"
        wiz.p_import.folder = lambda: ""
    else:       # the first setup starts from the recommendation
        assert wiz.p_llm.when.currentData() == "logout" and "It fits." in wiz.p_llm.pc_note.text()
        wiz.p_llm.models.rows["tiny:1b"].click()        # picking another model also sets when it can work
        assert wiz.p_llm.model.currentText() == "tiny:1b" and wiz.p_llm.when.currentData() == "play"
    wiz.accept()
    if qt == "real":
        assert eng.settings.llm["parts"]["guide"] == eng.settings.llm["parts"]["chat"] == "play"
        wiz.p_llm.initializePage()      # setup again: the player's choices stay
        assert wiz.p_llm.when.currentData() == ""
    assert eng.settings.get("first_run_done") is True
    assert eng.settings.wow_dir == str(fake_wow)
    assert common.ago(None) == "never"


def test_app_controller(qt, data_dir, fake_wow, monkeypatch):
    if qt == "real":
        pytest.skip("needs a system tray; covered by the stand-in run")
    from idiot_suite.core.lock import AlreadyRunning, InstanceLock
    from idiot_suite.engine import Engine
    from idiot_suite.gui import app as gapp

    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), first_run_done=True, check_updates=False,
                             run_mode="manual")
    eng.settings.save()
    ctl = gapp.AppController(gapp.QApplication(), str(data_dir), start_hidden=True)
    with pytest.raises(AlreadyRunning):          # the controller holds the engine lock
        InstanceLock(str(data_dir)).acquire()
    ctl._on_state("waiting", "Waiting for WoW to close")
    ctl.run_now()
    assert ctl.eng.runner.force_next
    ctl.toggle_pause()
    assert ctl.eng.runner.paused
    ctl.toggle_pause()
    ctl._tray_activated(None)
    ctl._on_update("0.2.0", "https://example.com")
    ctl._check_updates()                          # offline here: must stay quiet
    rel = {"version": "v9.9.9", "url": "https://example.com"}
    for found in (rel, None):                     # every start asks again; nothing newer: nothing to offer
        monkeypatch.setattr(gapp.updates, "check", lambda found=found: found)
        ctl._check_updates()
        assert ctl._release == (found or {})
    ctl.quit()
    InstanceLock(str(data_dir)).acquire().release()   # lock released on quit


def test_addon_update_waits_for_wow_to_close(qt, data_dir, fake_wow, monkeypatch):
    if qt == "real":
        pytest.skip("needs a system tray; covered by the stand-in run")
    from idiot_suite.core import addons, wowproc
    from idiot_suite.engine import Engine
    from idiot_suite.gui import app as gapp

    folder = fake_wow / "Interface" / "AddOns" / "IdiotGear"
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "IdiotGear.toc").write_text("## Version: 0.0.1\n")
    (folder / "GearWeights.lua").write_text("-- learned")
    version = lambda: addons.toc_version(str(folder), "IdiotGear")
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), first_run_done=True, check_updates=False, run_mode="manual")
    eng.settings.save()
    running = {"v": True}
    wowproc.set_override(lambda d: running["v"])
    monkeypatch.setattr("idiot_suite.core.runner.Runner.start", lambda self: None)   # stepped by hand
    ctl = gapp.AppController(gapp.QApplication(), str(data_dir), start_hidden=True)
    said = lambda: " ".join(e.get("text", "") for e in ctl.eng.activity.recent(50))
    ctl.eng.runner.step()
    assert version() == "0.0.1" and "Waiting for WoW to close to update Idiot Gear" in said()
    running["v"] = False
    ctl.eng.runner.step()                         # in manual mode too
    assert version() not in (None, "0.0.1") and (folder / "GearWeights.lua").read_text() == "-- learned"
    assert ctl.eng.runner.when_closed is None and "Updated Idiot Gear" in said()
    ctl.quit()


def test_play_tab(qt, data_dir, fake_wow):
    from conftest import ME, combat_line
    from idiot_suite.engine import Engine
    from idiot_suite.gui import common, main_window

    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    win = main_window.MainWindow(eng, common.Bridge(), Ctl())
    tab = win.play
    tab.refresh()
    cast = lambda s: combat_line("SPELL_CAST_SUCCESS", f'0000000000000000,nil,0x80000000,0x80000000,1,"{s}",0x40')
    write_lines(fake_wow / "Logs" / "WoWCombatLog-1.txt",
                [cast("Frost Nova"), cast("Fire Blast")] + [cast("Blizzard")] * 5)
    eng.runner.run_modules()
    tab.refresh()
    if qt == "real":
        assert [t["id"] for t in tab.shown] == ["cursor:Blizzard"]
        assert "Me" in tab.who.currentText()
        tab.guid = ME
        tab._dismiss("cursor:Blizzard")
        assert tab.shown == [] and "1 dismissed" in tab.dismissed.text()
        assert tab.empty.text().startswith("All tips dismissed")
        tab._toggle_dismissed()
        assert [t["id"] for t in tab.old] == ["cursor:Blizzard"]
        tab._restore_all()
        assert [t["id"] for t in tab.shown] == ["cursor:Blizzard"]
        # a comment: typed text survives the regular refresh, and "on purpose" hides the tip but keeps the comment
        tab._edit("cursor:Blizzard")
        tab.ed_text.setText("I like the circle")
        tab.refresh()
        assert tab.ed_text.text() == "I like the circle"
        tab.ed_what.setCurrentIndex(tab.ed_what.findData("hide:"))
        tab.ed_save.click()
        assert tab.shown == [] and tab.rest["cursor:Blizzard"]["text"] == "I like the circle"
        tab._remove_note("cursor:Blizzard")
        assert [t["id"] for t in tab.shown] == ["cursor:Blizzard"] and tab.rest == {}
        # deaths: the newest is open, the others open on request
        rec = {"who": "Boar", "what": "Melee", "hit": 5, "from": 20, "max": 90, "secs": 4.0, "enemies": 2,
               "by": [["Boar", "Melee", 20, 3]], "held": [], "dry": False, "no_mana": [], "ready": ["Blink"], "free": [], "bags": None, "broken": [], "used": []}
        old, new = "2026-12-19 20:00:00", "2026-12-19 21:00:00"
        tab.mod.deaths = lambda ctx, guid: [dict(rec, at=new), dict(rec, at=old)]
        tab._show_view("deaths")
        assert tab.tabs["deaths"].text() == "Deaths (2)" and tab._opened() == {new}
        assert tab.info.text().startswith("Looked ready in your last 2 deaths: Blink in 2.")
        assert tab.dismissed.isHidden() and tab.empty.isHidden()
        tab._open(old)
        assert tab._opened() == {new, old}
        tab._open(new)
        assert tab._opened() == {old}
        tab._show_view("tips")
        assert "Blizzard" in tab.shown[0]["title"]
    # the danger list is Mob Stats' count, so it stays when the tips are off
    fight = [1, 45, 0, {"Melee": 45}]
    eng.module("mobstats").dangers = lambda ctx: {ME: {"name": "Me", "mobs": {
        "7": {"name": "Boar", "fights": [fight, fight]}, "8": {"name": "Ogre", "fights": [[2, 90, 1, {"Smash": 80}]]}}}}
    tab._show_view("danger")
    if qt == "real":
        assert tab.tabs["danger"].text() == "Danger list (2)" and tab.dismissed.isHidden()
        table = tab.scroll.widget()
        assert [table.item(0, j).text() for j in range(6)] == ["Ogre", "1", "once", "90%", "90%", "Smash"]
        assert table.item(1, 0).text() == "Boar" and table.item(1, 2).text() == "-"
    tab._show_view("tips")
    tab._set("enabled", False)
    tab.refresh()
    assert eng.settings.module("play")["enabled"] is False


def test_last_simmed_text(qt):
    import time

    from idiot_suite.gui import gear_tab as GT

    def saved(seconds_ago):
        return time.strftime("%Y-%m-%d %H:%M", time.localtime(time.time() - seconds_ago))

    # saved times are to the minute, so stay away from the edges
    r = {"spec_name": "Arms Warrior", "level": 60, "generated": saved(3 * 3600 + 1800)}
    stamp = time.strftime("%b %d %H:%M", time.strptime(r["generated"], "%Y-%m-%d %H:%M"))
    assert GT.row_text("Testy", r) == "Testy: Arms Warrior, level 60 - last simmed 3 h ago"
    assert GT.last_simmed(r, exact=True) == f"3 h ago ({stamp})"
    assert GT.last_simmed(dict(r, generated=saved(0))) in ("just now", "1 min ago")
    # after a day: the date, once
    old = dict(r, generated="2026-01-05 13:20")
    assert GT.last_simmed(old) == GT.last_simmed(old, exact=True) == "Jan 05 13:20"
    # never simmed (the skip date is saved too), or no usable date
    healer = {"spec_name": "", "level": 60, "generated": saved(60), "note": "x"}
    assert GT.row_text("Healy", healer) == "Healy: not simmed, level 60"
    assert GT.row_text("Newy", {}) == "Newy: not simmed"
    for bad in (None, "", "soon"):
        assert GT.row_text("Testy", dict(r, generated=bad)) == "Testy: Arms Warrior, level 60"


def test_gear_list_updates_and_keeps_selection(qt, data_dir, fake_wow):
    if qt != "real":
        pytest.skip("stand-in widgets don't hold list rows")
    from idiot_suite.core import atomic
    from idiot_suite.engine import Engine
    from idiot_suite.gui import common, main_window

    eng = Engine(str(data_dir))
    eng.settings.data["wow_dir"] = str(fake_wow)
    path = eng.ctx.states["gear"].file("results.json")

    def char(date):
        return {"spec_name": "Arms Warrior", "level": 60, "generated": date, "base_dps": 100,
                "scale": {"Strength": 1.0}, "pawn": "tag"}

    res = {"Bob": char("2026-01-05 13:20"), "Cid": char("2026-01-06 13:20")}
    atomic.write_json(path, res)
    tab = main_window.MainWindow(eng, common.Bridge(), Ctl()).gear
    tab.refresh()
    tab.chars.setCurrentRow(1)
    # simmed again: same characters, new time
    res["Cid"] = char("2026-01-07 09:00")
    atomic.write_json(path, res)
    tab.refresh()
    assert tab.chars.item(1).text().endswith("last simmed Jan 07 09:00")
    assert tab.chars.currentRow() == 1
    assert "Last simmed: Jan 07 09:00" in tab.detail.toPlainText().splitlines()
    # a new character sorts first: Cid stays selected
    res["Ann"] = char("2026-01-08 09:00")
    atomic.write_json(path, res)
    tab.refresh()
    assert tab.chars.count() == 3
    assert tab.chars.currentItem().text().startswith("Cid:")


def test_all_addons(qt, data_dir, fake_wow, tmp_path, monkeypatch):
    if qt != "real":
        pytest.skip("stand-in widgets don't hold table rows")
    from test_library import PC, Hub, addon, make_zip, toc
    from idiot_suite.engine import Engine
    from idiot_suite.gui import common, library_view, main_window
    from idiot_suite.core import library as L
    from idiot_suite.gui.library_view import QInputDialog

    hub = Hub(monkeypatch)
    hub.release("Questie/Questie", "v2.0", {"Q.zip": make_zip({"Questie/Questie.toc": toc("2.0")})})
    hub.release("some/New", "v1", {"N.zip": make_zip({"New/New.toc": toc("1.0")})})
    addon(fake_wow, "Questie", "1.0")
    addon(fake_wow, "QuestieArrow", "3.0", "Questie")
    addon(fake_wow, "Bags", "1.0")
    drive = tmp_path / "Drive"
    drive.mkdir()
    other = PC(tmp_path, "laptop", drive)
    addon(other.wow, "Bags", "1.1")
    addon(other.wow, "Maps", "5")
    other.save("Bags.lua", "BagsDB = 2\n")

    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    win = main_window.MainWindow(eng, common.Bridge(), Ctl())
    tab = win.addons_tab
    tab.show_view("all")
    tab.refresh(force=True)
    view = tab.library
    asked = []
    view._ask = lambda title, text: asked.append(text) or True

    def finish():
        import time
        for _ in range(200):
            if view._job["done"]:
                break
            time.sleep(0.02)
        view._tick()

    def pick(aid):
        view.table.selectRow([r["id"] for r in view.rows].index(aid))
        assert view.selected == aid

    def row(aid):
        return next(r["cells"] for r in view.rows if r["id"] == aid)

    assert [r["name"] for r in view.rows] == ["Bags", "Questie", "QuestieArrow"] and "3 addons" in view.info.text()
    assert row("Questie") == ["Questie", "1.0", "GitHub", "-"] and row("Bags")[2] == library_view.ELSEWHERE
    pick("Bags")
    assert not view.get_btn.isEnabled() and view.remove_btn.isEnabled() and view.same_btn.isHidden()
    # updates
    view.check()
    finish()
    assert row("Questie")[2] == "v2.0 is out" and view.rows[0]["id"] == "Questie" and view.all_btn.text() == "Update all (1)"
    view.update_all()
    finish()
    assert row("Questie")[1:] == ["2.0", "Up to date", "-"]
    # a pasted link: shown first, then installed
    monkeypatch.setattr(QInputDialog, "getText", lambda *a, **k: ("https://github.com/some/New", True))
    view.add()
    finish()
    assert "from github.com/some/New" in asked[-1] and row("New")[1] == "1.0"
    monkeypatch.setattr(QInputDialog, "getText", lambda *a, **k: ("https://www.curseforge.com/wow/addons/x", True))
    assert view.add() is False and "GitHub project" in view.msg.text()
    # removing says who needs it; both ways back work
    pick("Questie")
    assert view.remove() and "QuestieArrow" in asked[-1] and "Questie" not in view.lib
    monkeypatch.setattr(QInputDialog, "getItem", lambda self, t, l, names, *a: (names[0], True))
    assert view.put_back() and view.lib["Questie"]["version"] == "2.0"
    # another computer
    assert view.compare() is False and "shared folder" in view.msg.text()
    eng.settings.data["sharing"] = {"folder": str(drive)}
    assert view.compare() and view.comparing()
    mine = lambda: (eng.ctx.sharing.pull(), eng.module("othercomputers").run(eng.ctx))
    mine()
    other.look()
    mine()
    view.refresh(force=True)
    assert row("Bags")[1:3] == ["1.0", "Newer: 1.1"] and row("Maps")[1:3] == ["Not on this PC", "Has 5"]
    assert "laptop: 3 missing there, 1 missing here, 1 older here." in view.info.text()
    # the same settings, changed on both
    sv = fake_wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / "Bags.lua"
    sv.write_text("BagsDB = 1\n")
    pick("Bags")
    assert view.toggle_same()
    mine()
    other.look()
    mine()
    view.refresh(force=True)
    assert len(view.clash_cards) == 1 and row("Bags")[-1] == "Pick which to keep"
    assert view.settle("Bags", next(iter(eng.module("othercomputers").state(eng.ctx).get("clashes")["Bags"]["with"])))
    assert sv.read_text() == "BagsDB = 2\n" and view.clash_cards == [] and row("Bags")[-1] == "Same on all PCs"
    # everything the same: one question, one pick for all, and a removed addon is asked about
    from idiot_suite.core import samefiles
    monkeypatch.setattr(samefiles, "QUIET", 0)
    for n in ("Questie", "New"):
        (sv.parent / f"{n}.lua").write_text("v = 1\n")
        other.save(f"{n}.lua", "v = 2\n")
    assert view.toggle_all() and "other PC too" in view.msg.text() and "stay on this PC" not in view.info.text()
    other.mod.turn(other.ctx, True, same=True)

    def both():
        for _ in range(4):
            mine()
            other.look()
        view.refresh(force=True)
    both()
    assert row("Maps")[1:3] == ["5", "Same"] and row("Bags")[1:3] == ["1.1", "Same"] and row("Questie")[2] == "Same"
    assert len(view.clash_cards) == 3 and view.settle_all(None)
    both()
    assert other.file("New.lua").read_text() == "v = 1\n" and view.clash_cards == []
    assert "kept the same" in view.info.text()
    L.remove(str(other.wow), str(other.data), "Maps")
    both()
    assert len(view.clash_cards) == 1 and view.keep("Maps")
    both()
    assert view.clash_cards == [] and "Maps" in L.installed(str(other.wow))
    st = eng.module("othercomputers").state(eng.ctx)
    st.set("moved", {"Bags": {"name": "Bags", "folder": "2026-12-31 230000", "at": 1}})
    view.refresh()
    assert len(view.clash_cards) == 1 and view.windows_back(True) and view.clash_cards == []
    assert view.toggle_all() and not view.mod.same_on(eng.ctx)
    # updating by itself needs a yes
    view._ask = lambda title, text: False
    view.auto.setChecked(True)
    assert not eng.settings.data["addons"]["github_auto"] and not view.auto.isChecked()
    view._ask = lambda title, text: True
    view.auto.setChecked(True)
    assert eng.settings.data["addons"]["github_auto"]
    tab.show_view("checkup")
    assert tab.pages["all"].isHidden()


def test_leveling_tab(qt, data_dir, fake_wow):
    from idiot_suite.engine import Engine
    from idiot_suite.gui import common, main_window

    folder = fake_wow / "Interface" / "AddOns" / "IdiotLeveling"
    folder.mkdir()
    (folder / "GuideTalents.lua").write_text("")
    eng = Engine(str(data_dir))
    eng.settings.data.update(wow_dir=str(fake_wow), account="TESTACCT")
    tab = main_window.MainWindow(eng, common.Bridge(), Ctl()).leveling
    tab.refresh()
    if qt != "real":
        return
    assert tab.key == "PALADIN/retribution" and not tab.use.isEnabled() and not tab.back.isEnabled()
    assert not tab.next.isHidden() and "Open guide" not in tab.next.text()
    tab.url.setText("guide.test/x")
    assert "Open guide" in tab.next.text()
    tab.url.setText("")
    first = tab.trees[2][1].item(0)
    name = first.data(256)     # Qt.UserRole
    for _ in range(9):     # no more than it takes
        tab.trees[2][1].itemClicked.emit(first)
    most = int(first.text().split()[0].split("/")[1])
    assert tab.text.toPlainText() == f"{name} x{most}" and first.text().startswith(f"{most}/{most}")
    assert tab.next.isHidden()
    tab.undo.click()
    assert first.text().startswith(f"{most - 1}/{most}")
    tab.text.setPlainText("Levels 10-14: Benediction")
    assert tab.found.toPlainText() == "Levels 10-14: Benediction x5" and tab.use.isEnabled()
    tab.url.setText("not a link")
    assert not tab.use.isEnabled() and "web address" in tab.msg.text()
    tab.url.setText("guide.test/x")
    tab.use.click()
    assert "https://guide.test/x" in (folder / "GuideTalents.lua").read_text() and "/reload" in tab.msg.text()
    tab.spec.setCurrentIndex(1)
    assert tab.text.toPlainText() == ""
    tab.spec.setCurrentIndex(0)
    assert tab.text.toPlainText() and tab.msg.text().startswith("In use")
    (folder / "GuideTalents.lua").unlink()           # an older addon: said, not "In use"
    tab.refresh()
    assert tab.msg.text().startswith("Saved, but the game doesn't use it yet")
    (folder / "GuideTalents.lua").write_text("")
    tab.refresh()
    assert tab.msg.text().startswith("In use") and "Benediction" in (folder / "GuideTalents.lua").read_text()
    from PySide6.QtCore import QMimeData
    from test_guide_talents import page
    copied = QMimeData()
    copied.setHtml(page())
    tab.text.insertFromMimeData(copied)             # a page pasted into the box
    assert tab.key == "PALADIN/holy" and tab.text.toPlainText() == "Benediction x2\nConviction x1" and tab.use.isEnabled()
    assert tab.url.text().endswith("holy-paladin-leveling") and tab.msg.text().startswith("Found 3 points for Paladin, Holy")
    words = QMimeData()
    words.setText("Conviction x1")
    tab.text.setPlainText("")
    tab.text.insertFromMimeData(words)
    assert tab.text.toPlainText() == "Conviction x1"
    tab.spec.setCurrentIndex(0)
    tab.back.click()
    assert "Benediction" not in (folder / "GuideTalents.lua").read_text() and tab.text.toPlainText() == ""
