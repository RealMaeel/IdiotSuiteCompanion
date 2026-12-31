"""The same addons in the same versions on two computers, through the shared folder."""
import shutil

import pytest

from idiot_suite.core import library as L
from idiot_suite.core import samefiles, wowproc
from test_library import PC, addon


@pytest.fixture
def pcs(tmp_path, monkeypatch):
    monkeypatch.setattr(samefiles, "QUIET", 0)
    drive = tmp_path / "Drive"
    drive.mkdir()
    a, b = PC(tmp_path, "desk", drive), PC(tmp_path, "lap", drive)
    addon(a.wow, "TomTom", "4.5"), addon(b.wow, "TomTom", "4.5")
    a.drive = b.drive = drive / "Idiot Suite Sharing"
    return a, b


def on(*pcs):
    for pc in pcs:
        pc.mod.turn(pc.ctx, True, same=True)


def sync(*pcs):
    for _ in range(4):
        for pc in pcs:
            pc.look()


def lib(pc):
    return {i: a["version"] for i, a in L.installed(str(pc.wow)).items()}


def base(pc):
    return pc.wow / "Interface" / "AddOns"


def test_one_switch_makes_them_the_same(pcs):
    a, b = pcs
    addon(a.wow, "Big", "2.0", code="-- new"), addon(a.wow, "Big_Core", "2.0", "Big")
    addon(b.wow, "Big", "1.0", code="-- old"), addon(b.wow, "Big_Old", "1.0", "Big")
    addon(b.wow, "Maps", "5", interface="11509")                       # says it's for another game, but it's in use
    a.save("Big.lua", "BigDB = 2\n"), a.save("Testy/Big.lua", "c = 1\n")
    (a.acc / "91" / "Testy" / "AddOns.txt").write_text("Big: enabled\nMaps: disabled\n")
    on(a)
    sync(a, b)
    assert lib(b)["Big"] == "1.0" and not b.file("Big.lua").exists()   # both have to turn it on
    on(b)
    sync(a, b)
    assert lib(a) == lib(b) == {"TomTom": "4.5", "Big": "2.0", "Maps": "5"}
    assert (base(b) / "Big" / "Core.lua").read_text() == "-- new" and not (base(b) / "Big_Old").exists()
    assert b.file("Big.lua").read_text() == "BigDB = 2\n" and b.file("Testy/Big.lua").read_text() == "c = 1\n"
    assert "Maps: disabled" in (b.acc / "91" / "Testy" / "AddOns.txt").read_text()
    # the way back is there, the packed copies are gone, and it stays quiet
    assert [(x["id"], x["version"]) for x in L.backups(str(b.data))] == [("Big", "1.0")]
    assert not list(a.drive.rglob("*.zip")) and not a.mod.needs_run(a.ctx) and not b.mod.needs_run(b.ctx)
    # an update on either one goes to the other
    addon(b.wow, "TomTom", "4.6")
    b.mod.state(b.ctx).set("signature", None)
    sync(b, a)
    assert lib(a)["TomTom"] == "4.6"


def test_one_pick_for_all_settings(pcs):
    a, b = pcs
    for n in ("A", "B", "C"):
        for pc in pcs:
            addon(pc.wow, n)
            pc.save(f"{n}.lua", f"x = '{pc.data.parent.name}'\n")
    a.save("C.lua", 'x = "|Hplayer:Bob|h"\n'), b.save("C.lua", "mine\n")
    on(a, b)
    a.mod.pick(a.ctx, "B", False, L.installed(str(a.wow))["B"])        # the player's own no counts
    sync(a, b)
    wowproc.set_override(lambda d: True)                               # the game is saving right now: the question stays
    b.file("A.lua").touch()
    b.mod.run(b.ctx)
    wowproc.set_override(lambda d: False)
    assert set(b.clashes()) == {"A"} and "chat" in a.mod.state(a.ctx).get("problems")["C"]
    b.mod.settle_all(b.ctx, next(iter(b.clashes()["A"]["with"])))
    sync(a, b)
    assert b.file("A.lua").read_text() == "x = 'desk'\n" and not a.clashes() and not b.clashes()
    assert b.file("B.lua").read_text() == "x = 'lap'\n" and b.file("C.lua").read_text() == "mine\n"
    a.mod.turn(a.ctx, True)                                            # off again: only what was picked by hand is left
    assert not any(p["on"] for p in a.mod.picks(a.ctx).values())


def test_removing_is_asked_never_done(pcs):
    a, b = pcs
    addon(a.wow, "Maps"), addon(b.wow, "Maps")
    on(a, b)
    sync(a, b)
    L.remove(str(a.wow), str(a.data), "Maps")
    sync(a, b)
    ask = lambda pc: samefiles.asked(pc.ctx, pc.mod.state(pc.ctx), L.installed(str(pc.wow)))
    assert "Maps" not in lib(a) and "Maps" in lib(b)
    assert ask(b) == {"Maps": {"name": "Maps", "computer": "desk"}} and ask(a) == {}
    samefiles.keep(b.mod.state(b.ctx), "Maps")
    sync(a, b)
    assert "Maps" in lib(a) and ask(b) == {}
    L.remove(str(a.wow), str(a.data), "Maps")
    sync(a, b)
    L.remove(str(b.wow), str(b.data), "Maps")
    sync(a, b)
    assert "Maps" not in lib(a) and "Maps" not in lib(b) and ask(a) == ask(b) == {}
    addon(b.wow, "Maps", "2")                                          # wanted after all
    sync(a, b)
    assert lib(a)["Maps"] == "2"


def test_a_reinstalled_game_gets_its_addons_back(pcs):
    a, b = pcs
    for i in range(6):
        addon(a.wow, f"Addon{i}"), addon(b.wow, f"Addon{i}")
    on(a, b)
    sync(a, b)
    shutil.rmtree(base(a))
    base(a).mkdir()
    sync(a, b)
    assert len(lib(a)) == len(lib(b)) == 7 and not samefiles.asked(b.ctx, b.mod.state(b.ctx), L.installed(str(b.wow)))


def test_waits_for_wow_and_for_the_newer_version(pcs):
    a, b = pcs
    a.save("TomTom.lua", "v = 1\n")
    on(a, b)
    sync(a, b)
    addon(a.wow, "TomTom", "5.0")
    a.save("TomTom.lua", "v = 555\n")
    a.mod.state(a.ctx).set("signature", None)
    wowproc.set_override(lambda d: d == str(b.wow))
    b.file("TomTom.lua").touch()
    sync(a, b)
    assert lib(b)["TomTom"] == "4.5" and b.file("TomTom.lua").read_text() == "v = 1\n"
    assert b.mod.state(b.ctx).get("coming")[0][2:] == ["TomTom", "desk"]
    wowproc.set_override(lambda d: False)
    assert b.mod.needs_run(b.ctx)
    b.look()
    assert lib(b)["TomTom"] == "5.0" and b.file("TomTom.lua").read_text() == "v = 555\n"


def test_half_synced_and_damaged_copies(pcs):
    a, b = pcs
    addon(a.wow, "Maps", "3")
    on(a, b)
    b.look(), a.look(), a.look()
    z, = a.drive.rglob("*.zip")
    whole = z.read_bytes()
    z.write_bytes(whole[:-9])                                          # still being downloaded
    b.look()
    assert "Maps" not in lib(b) and not b.mod.needs_run(b.ctx)
    z.write_bytes(whole[:-1] + b"x")
    b.look()
    assert "Maps" not in lib(b) and "damaged" in b.mod.state(b.ctx).get("bad")["Maps"]["text"]
    assert not b.mod.needs_run(b.ctx)
    assert not list((b.data / "downloads").iterdir())


def test_what_cant_be_copied_is_said(pcs):
    a, b = pcs
    (addon(a.wow, "Tool") / "helper.exe").write_text("x")
    on(a, b)
    sync(a, b)
    assert "Tool" not in lib(b) and "helper.exe" in a.mod.state(a.ctx).get("cant")["Tool"]


def test_a_shared_list_can_only_name_files_in_that_computers_folder(pcs):
    a, b = pcs
    on(a, b)
    evil = {"file": "../../x.zip", "sha256": "0", "size": 1}
    a.ctx.sharing.put("addons", {"same": True, "list": {"X": {"version": "1"}, "IdiotGear": {"version": "99"}, "..": {}},
                                 "files": {"X": evil, "IdiotGear": evil}, "gone": 5, "want": {"X": 1}})
    b.look()
    assert lib(b) == {"TomTom": "4.5"} and not b.mod.state(b.ctx).get("coming")


def test_still_being_installed_waits(pcs, monkeypatch):
    a, b = pcs
    addon(a.wow, "Maps", "3")
    on(a, b)
    b.look()
    monkeypatch.setattr(samefiles, "QUIET", 60)
    a.look()
    assert not list(a.drive.rglob("*.zip")) and a.mod.state(a.ctx).get("retry") and not a.mod.needs_run(a.ctx)
    monkeypatch.setattr(samefiles, "QUIET", 0)
    a.mod.state(a.ctx).set("retry", 1)
    sync(a, b)
    assert lib(b)["Maps"] == "3"
