"""The player's other addons: listing, removing, comparing, the same settings on two PCs, and GitHub releases."""
import hashlib
import io
import json
import os
import zipfile

import pytest

from idiot_suite.core import github_addons as GA
from idiot_suite.core import library as L
from idiot_suite.core import wowproc
from idiot_suite.engine import Engine


def addon(wow, folder, version="1.0", needs="", author="Someone", interface="16001", title=None, toc=None, code="-- x"):
    d = wow / "Interface" / "AddOns" / folder
    d.mkdir(parents=True, exist_ok=True)
    (d / f"{toc or folder}.toc").write_text(
        f"## Interface: {interface}\n## Title: {title or folder}\n## Author: {author}\n"
        + (f"## Version: {version}\n" if version else "") + (f"## Dependencies: {needs}\n" if needs else "") + "Core.lua\n")
    (d / "Core.lua").write_text(code)
    return d


@pytest.fixture
def wow(tmp_path):
    w = tmp_path / "pc" / "_forever_"
    (w / "Interface" / "AddOns").mkdir(parents=True)
    return w


def test_folders_that_belong_together_are_one_addon(wow):
    addon(wow, "BigWigs", "v434")
    addon(wow, "BigWigs_Core", "v434", "BigWigs")
    addon(wow, "BigWigs_Old", "2.0", "BigWigs", "")                 # a module with its own number
    own = addon(wow, "BigWigs_Forever", "v12.1.21", "BigWigs") / "BigWigs_Forever.toc"
    own.write_text("## X-Curse-Project-ID: 1\n" + own.read_text())  # published by itself
    addon(wow, "LittleWigs", "v12.1.37", "BigWigs")
    addon(wow, "LittleWigs_Classic", "", "BigWigs")
    addon(wow, "LayerSwap", "1.14")
    addon(wow, "LayerSwapStealth", "1.2.3", "LayerSwap", "Ben")
    addon(wow, "!LayerSwapStealthLoader", "1.2.3", "", "Ben")
    addon(wow, "Questie", "", title="Questie|cFF00FF00 v12.23.0|r", toc="Questie_Forever")
    addon(wow, "Questie", "9.0", interface="11509")                  # another game's .toc in the same folder
    addon(wow, "QuestieArrow", "2.2", "Questie, TomTom")
    addon(wow, "IdiotGear")
    addon(wow, "IdiotFilter")
    (wow / "Interface" / "AddOns" / "just a folder").mkdir()
    lib = L.installed(str(wow))
    assert set(lib) == {"BigWigs", "BigWigs_Forever", "LittleWigs", "LayerSwap", "LayerSwapStealth", "Questie", "QuestieArrow"}
    assert lib["BigWigs"]["folders"] == ["BigWigs", "BigWigs_Old", "BigWigs_Core"]
    assert lib["LayerSwapStealth"]["folders"] == ["LayerSwapStealth", "!LayerSwapStealthLoader"]
    assert (lib["Questie"]["name"], lib["Questie"]["version"]) == ("Questie", "12.23.0")
    assert L.needed_by(lib, "BigWigs") == ["BigWigs_Forever", "LittleWigs"]
    assert L.needed_by(lib, "QuestieArrow") == []


def test_versions_sort_like_people_expect():
    k = L.version_key
    assert k("v2.9.0-RC6") < k("2.9.0") < k("2.9.0b") < k("2.9.1") < k("2.10")
    assert k("2.9.0-RC6") < k("2.9.0-RC10")
    assert k("bundle/v12.23.0+v1.1.19") == k("12.23.0") and k("v4.5.0-release") == k("4.5") and k("Pawn-2.14.12") == k("2.14.12")


def test_remove_and_put_back(wow, data_dir):
    addon(wow, "Big", "1.0", code="-- one")
    addon(wow, "Big_Core", "1.0", "Big")
    base = wow / "Interface" / "AddOns"
    wowproc.set_override(lambda d: True)
    with pytest.raises(L.LibraryError, match="Close WoW"):
        L.remove(str(wow), str(data_dir), "Big")
    wowproc.set_override(lambda d: False)
    L.remove(str(wow), str(data_dir), "Big")
    assert list(base.iterdir()) == []
    b, = L.backups(str(data_dir))
    assert (b["name"], b["version"], b["why"], b["folders"]) == ("Big", "1.0", "removed", ["Big", "Big_Core"])
    L.put_back(str(wow), str(data_dir), "Big")
    assert (base / "Big" / "Core.lua").read_text() == "-- one" and (base / "Big_Core").is_dir()
    assert L.backups(str(data_dir)) == []


def test_a_failed_change_leaves_everything_as_it_was(wow, data_dir, monkeypatch):
    for n in ("A", "A_B"):
        addon(wow, n, needs="A" if n != "A" else "", code="-- old")
    new = addon(wow.parent / "new", "A", "2.0", code="-- new")
    real, calls = os.replace, []

    def flaky(a, b):
        calls.append(a)
        if str(a).endswith("A_B"):
            raise PermissionError("in use")
        return real(a, b)
    monkeypatch.setattr(L.os, "replace", flaky)
    with pytest.raises(L.LibraryError, match="nothing changed"):
        L.keep_and_swap(str(wow), str(data_dir), "A", "updated", out=["A_B"], new={"A": str(new)})
    monkeypatch.undo()
    base = wow / "Interface" / "AddOns"
    assert sorted(p.name for p in base.iterdir()) == ["A", "A_B"] and (base / "A" / "Core.lua").read_text() == "-- old"
    assert L.backups(str(data_dir)) == []
    # stopped halfway: the folder that was set aside comes back
    os.replace(base / "A", base / "A.isc-old")
    L.recover(str(wow))
    assert (base / "A" / "Core.lua").read_text() == "-- old"


def test_never_touches_our_own_or_strange_names(wow):
    addon(wow, "IdiotGear")
    for n in ("IdiotGear", "Blizzard_Console", "..", "a/b", "a\\b", "", "C:x"):
        with pytest.raises(L.LibraryError):
            L.swap(str(wow), out=[n])


def test_links_are_left_alone(wow, tmp_path):
    real = addon(tmp_path / "dev", "Mine")
    try:
        os.symlink(real, wow / "Interface" / "AddOns" / "Mine", target_is_directory=True)
    except OSError:
        pytest.skip("can't make links here")
    with pytest.raises(L.LibraryError, match="link"):
        L.swap(str(wow), out=["Mine"])
    assert (real / "Core.lua").exists()


# ------------------------------------------------------------ GitHub
def make_zip(files):
    b = io.BytesIO()
    with zipfile.ZipFile(b, "w") as z:
        for n, text in files.items():
            z.writestr(n, text)
    return b.getvalue()


def toc(version, interface="16001", needs=""):
    return f"## Interface: {interface}\n## Title: T\n## Version: {version}\n" + (f"## Dependencies: {needs}\n" if needs else "")


class Hub:
    """Stands in for GitHub."""

    def __init__(self, monkeypatch):
        self.answers, self.asked = {}, []
        monkeypatch.setattr(GA, "_open", self.open)

    def open(self, url, timeout):
        self.asked.append(url)
        if url not in self.answers:
            raise GA.urllib.error.HTTPError(url, 404, "no", {}, None)
        return io.BytesIO(self.answers[url])

    def release(self, repo, tag, zips, info=None, when="2026-12-30T00:00:00Z", spoil=False):
        assets = []
        for name, data in {**zips, **({"release.json": json.dumps(info).encode()} if info else {})}.items():
            url = f"https://github.com/{repo}/releases/download/{tag}/{name}"
            self.answers[url] = data
            assets.append({"name": name, "browser_download_url": url, "size": len(data),
                           "digest": "sha256:" + ("0" * 64 if spoil else hashlib.sha256(data).hexdigest())})
        self.answers[f"https://api.github.com/repos/{repo}/releases/latest"] = json.dumps(
            {"tag_name": tag, "published_at": when, "assets": assets}).encode()


@pytest.fixture
def hub(monkeypatch):
    return Hub(monkeypatch)


def test_pasted_links():
    assert GA.repo_from("https://github.com/Some-One/Add.On/releases/tag/v1") == "Some-One/Add.On"
    assert GA.repo_from("github.com/a/b.git") == GA.repo_from(" a/b ") == "a/b"
    for bad in ("", "https://www.curseforge.com/wow/addons/x", "https://github.com.evil.example/a/b", "a/..", "a", "a/b/c"):
        assert GA.repo_from(bad) == ""
    assert all(GA.REPO.match(r) for r in GA.KNOWN.values())
    with pytest.raises(L.LibraryError):
        GA._open("https://example.com/x.zip", 1)


def test_picks_the_file_for_forever(hub):
    z = lambda *names: {n: b"x" for n in names}
    info = {"releases": [{"filename": "A.zip", "nolib": False, "metadata": [{"flavor": "mainline", "interface": 120100}]},
                         {"filename": "A-f-nolib.zip", "nolib": True, "metadata": [{"flavor": "forever", "interface": 16001}]},
                         {"filename": "A-f.zip", "nolib": False, "metadata": [{"flavor": "forever", "interface": 16001}]}]}
    hub.release("a/a", "v1", z("A.zip", "A-f-nolib.zip", "A-f.zip"), info)
    assert GA.latest("a/a")["file"] == "A-f.zip"
    hub.release("a/b", "v1", z("P.zip", "P-Classic.zip", "P-Forever.zip"))
    assert GA.latest("a/b")["file"] == "P-Forever.zip"
    hub.release("a/c", "v1", z("P.zip", "P-Classic.zip"))
    assert GA.latest("a/c")["file"] == "P.zip"       # checked for Forever after the download
    for repo, names in (("a/d", ("One.zip", "Two.zip")), ("a/e", ())):
        hub.release(repo, "v1", z(*names))
        with pytest.raises(L.LibraryError, match="for Forever"):
            GA.latest(repo)
    with pytest.raises(L.LibraryError, match="no releases"):
        GA.latest("no/such")


def test_update_from_github_and_going_back(wow, data_dir, hub):
    base = wow / "Interface" / "AddOns"
    addon(wow, "Questie", "12.22.0", code="-- old")
    addon(wow, "QuestieDB", "9.0", code="-- mine is newer")
    addon(wow, "TomTom", "4.5")
    eng = Engine(str(data_dir))
    eng.settings.data["wow_dir"] = str(wow)
    hub.release("Questie/Questie", "bundle/v12.23.0+v1.1.19", {"Q.zip": make_zip({
        "README.md": "hi", "Questie/Questie.toc": toc("12.23.0"), "Questie/Core.lua": "-- new", "Questie/.x/a.lua": "",
        "QuestieDB/QuestieDB.toc": toc("1.1.19"), "QuestieDB/Core.lua": "-- older"})})
    found, bad = GA.look(eng.settings, str(wow))
    assert set(found) == {"Questie"} and bad == {}
    assert GA.update(eng.settings, str(wow), str(data_dir), found) == [("Questie", "12.23.0", None)]
    assert (base / "Questie" / "Core.lua").read_text() == "-- new" and (base / "Questie" / ".x" / "a.lua").exists()
    assert (base / "QuestieDB" / "Core.lua").read_text() == "-- mine is newer"
    assert not (base / "README.md").exists() and os.listdir(data_dir / "downloads") == []
    # nothing newer: nothing downloaded
    hub.asked.clear()
    assert GA.update(eng.settings, str(wow), str(data_dir), GA.look(eng.settings, str(wow))[0]) == []
    assert not any("download" in u for u in hub.asked)
    # back to the old one, and it isn't offered again until there's another release
    L.put_back(str(wow), str(data_dir), "Questie")
    assert (base / "Questie" / "Core.lua").read_text() == "-- old"
    rec = GA.records(eng.settings)["Questie"]
    assert GA.newer(found["Questie"], "12.22.0", rec)
    GA.went_back(eng.settings, "Questie")
    assert not GA.newer(found["Questie"], "12.22.0", GA.records(eng.settings)["Questie"])
    assert GA.newer(dict(found["Questie"], tag="v12.24.0"), "12.22.0", GA.records(eng.settings)["Questie"])


def test_versions_that_dont_match_the_tag():
    rel = {"tag": "r5", "published": "2026-12-30"}
    rec = {"tag": "r4", "published": "2026-12-01", "version": "20261201"}
    assert GA.newer(rel, "20261201", rec)                    # the companion's own copy: the release decides
    assert not GA.newer(dict(rel, tag="r4"), "20261201", rec)
    assert not GA.newer(rel, "20261215", rec)                # another app has updated it since


def test_bad_zips_are_refused(wow, data_dir, hub):
    addon(wow, "A", "1.0", code="-- old")
    addon(wow, "Other", "1.0")
    good = {"A/A.toc": toc("2.0"), "A/Core.lua": ""}
    link = io.BytesIO()
    with zipfile.ZipFile(link, "w") as z:
        z.writestr("A/A.toc", toc("2.0"))
        i = zipfile.ZipInfo("A/link")
        i.external_attr = 0o120777 << 16
        z.writestr(i, "/etc")
    cases = {"program": make_zip({**good, "A/run.EXE": ""}), "file names": make_zip({**good, "A/../../x.lua": ""}),
             "file names ": make_zip({**good, "A/c:x.lua": ""}), "links": link.getvalue(),
             "Forever": make_zip({"A/A.toc": toc("2.0", "11509")}), "isn't a packed addon": make_zip({**good, "docs/x.txt": ""}),
             "its own": make_zip({**good, "IdiotGear/IdiotGear.toc": toc("9")}), "unpacked": b"not a zip",
             "doesn't hold A": make_zip({"B/B.toc": toc("2.0")})}
    for why, data in cases.items():
        hub.release("a/a", "v2", {"A.zip": data})
        with pytest.raises(L.LibraryError, match=why.strip()):
            GA.Fetched(GA.latest("a/a"), str(wow), str(data_dir / "downloads"), "A")
    hub.release("a/a", "v2", {"A.zip": make_zip(good)}, spoil=True)
    with pytest.raises(L.LibraryError, match="doesn't match"):
        GA.Fetched(GA.latest("a/a"), str(wow), str(data_dir / "downloads"), "A")
    assert os.listdir(data_dir / "downloads") == []
    assert (wow / "Interface" / "AddOns" / "A" / "Core.lua").read_text() == "-- old"
    assert not (wow.parent / "x.lua").exists() and not (wow / "Interface" / "x.lua").exists()


def test_daily_updates_only_when_turned_on_and_wow_is_closed(wow, data_dir, hub):
    addon(wow, "Questie", "1.0")
    hub.release("Questie/Questie", "v2.0", {"Q.zip": make_zip({"Questie/Questie.toc": toc("2.0")})})
    s = Engine(str(data_dir)).settings
    said, clock = [], [1000.0]
    go = lambda: GA.daily(s, str(wow), str(data_dir), said.append, now=lambda: clock[0])
    assert go() is None and hub.asked == []
    s.data["addons"]["github_auto"] = True
    wowproc.set_override(lambda d: True)
    assert go() is None and hub.asked == []
    wowproc.set_override(lambda d: False)
    assert go() == [("Questie", "2.0", None)] and said == ["Updated Questie to 2.0, from GitHub."]
    hub.asked.clear()
    assert go() is None and hub.asked == []
    clock[0] += GA.DAY + 1
    assert go() == [] and len(hub.asked) == 1


# ------------------------------------------------------------ two computers
class PC:
    def __init__(self, tmp, name, folder, characters=("Testy",)):
        self.wow, self.data = tmp / name / "_forever_", tmp / name / "data"
        (self.wow / "Interface" / "AddOns").mkdir(parents=True)
        self.acc = self.wow / "WTF" / "Account" / "TESTACCT"
        (self.acc / "SavedVariables").mkdir(parents=True)
        for c in characters:
            (self.acc / "91" / c / "SavedVariables").mkdir(parents=True)
        self.eng = Engine(str(self.data))
        self.eng.settings.data.update(wow_dir=str(self.wow), account="TESTACCT", sharing={"folder": str(folder)})
        self.eng.ctx.sharing.me["name"] = name
        self.mod, self.ctx = self.eng.module("othercomputers"), self.eng.ctx
        self.mod.turn(self.ctx, True)

    def file(self, rel):
        parts = rel.split("/")
        return self.acc.joinpath("SavedVariables", parts[0]) if len(parts) == 1 \
            else self.acc.joinpath("91", parts[0], "SavedVariables", parts[1])

    def save(self, rel, text):
        self.file(rel).write_text(text)

    def look(self):
        self.ctx.sharing.push()
        self.ctx.sharing.pull()
        for _ in range(4):
            if not self.mod.needs_run(self.ctx):
                return
            self.mod.run(self.ctx)
            self.ctx.sharing.pull()

    def clashes(self):
        return self.mod.state(self.ctx).get("clashes")


@pytest.fixture
def pcs(tmp_path):
    folder = tmp_path / "Drive"
    folder.mkdir()
    a, b = PC(tmp_path, "desk", folder, ("Testy", "Alt")), PC(tmp_path, "lap", folder)
    for pc in (a, b):
        addon(pc.wow, "TomTom", "4.5")
    return a, b


def sync(*pcs):
    for _ in range(3):
        for pc in pcs:
            pc.look()


def test_compare_two_computers(pcs):
    a, b = pcs
    addon(a.wow, "Pawn", "2.14.12")
    addon(b.wow, "Pawn", "2.14.11")
    addon(b.wow, "Bags", "1")
    sync(a, b)
    (name, _, theirs), = a.mod.computers(a.ctx)
    assert name == "lap"
    assert L.compare(L.installed(str(a.wow)), theirs) == {"TomTom": "same", "Pawn": "older there", "Bags": "missing here"}
    assert L.compare(L.installed(str(b.wow)), b.mod.computers(b.ctx)[0][2])["Bags"] == "missing there"
    b.mod.turn(b.ctx, False)
    a.look()
    assert a.mod.computers(a.ctx) == []


def test_nothing_is_shared_until_its_turned_on(tmp_path):
    folder = tmp_path / "Drive"
    folder.mkdir()
    a = PC(tmp_path, "desk", folder)
    a.ctx.settings.data["addons"]["compare"] = False
    addon(a.wow, "TomTom")
    a.eng.runner.run_modules()
    out = folder / "Idiot Suite Sharing"
    assert not any("-addons" in n or "-settings" in n for n in (os.listdir(out) if out.exists() else []))


def test_settings_follow_the_player(pcs):
    a, b = pcs
    a.save("TomTom.lua", "TomTomDB = 1\n")
    a.save("Alt/TomTom.lua", "alt = 1\n")
    a.save("Pawn.lua", "PawnDB = 1\n")
    a.mod.pick(a.ctx, "TomTom", True, L.installed(str(a.wow))["TomTom"])
    sync(a, b)
    assert b.file("TomTom.lua").read_text() == "TomTomDB = 1\n" and not b.file("Pawn.lua").exists()
    assert b.file("Alt/TomTom.lua").read_text() == "alt = 1\n"           # a character not played there yet
    assert b.mod.picks(b.ctx)["TomTom"]["on"]
    # play on b, then on a, then back
    b.save("TomTom.lua", "TomTomDB = 22\n")
    sync(a, b)
    assert a.file("TomTom.lua").read_text() == "TomTomDB = 22\n"
    spot = a.data / "backup" / "settings" / "TomTom"
    assert [p.read_text() for p in spot.rglob("TomTom.lua")] == ["TomTomDB = 1\n"]
    a.save("TomTom.lua", "TomTomDB = 1\n")                               # the same content as long ago
    sync(a, b)
    assert b.file("TomTom.lua").read_text() == "TomTomDB = 1\n"
    # settled: nobody keeps writing
    assert not a.mod.needs_run(a.ctx) and not b.mod.needs_run(b.ctx)
    b.mod.pick(b.ctx, "TomTom", False, L.installed(str(b.wow))["TomTom"])
    sync(a, b)
    a.save("TomTom.lua", "TomTomDB = 333\n")
    sync(a, b)
    assert b.file("TomTom.lua").read_text() == "TomTomDB = 1\n" and not a.mod.picks(a.ctx)["TomTom"]["on"]


@pytest.mark.parametrize("keep", ["mine", "theirs"])
def test_changed_on_both_waits_for_the_player(pcs, keep):
    a, b = pcs
    a.save("TomTom.lua", "desk = 1\n")
    b.save("TomTom.lua", "lap = 1\n")
    b.save("Testy/TomTom.lua", "char = 1\n")
    a.mod.pick(a.ctx, "TomTom", True, L.installed(str(a.wow))["TomTom"])
    sync(a, b)
    assert a.file("TomTom.lua").read_text() == "desk = 1\n" and b.file("TomTom.lua").read_text() == "lap = 1\n"
    assert set(a.clashes()) == set(b.clashes()) == {"TomTom"}
    (cid, info), = a.clashes()["TomTom"]["with"].items()
    assert info["name"] == "lap"
    a.mod.settle(a.ctx, "TomTom", None if keep == "mine" else cid)
    sync(a, b)
    want = "desk = 1\n" if keep == "mine" else "lap = 1\n"
    assert a.file("TomTom.lua").read_text() == b.file("TomTom.lua").read_text() == want
    assert a.file("Testy/TomTom.lua").read_text() == "char = 1\n"
    assert a.clashes() == b.clashes() == {}


def test_waits_for_wow_to_close_and_never_overwrites_what_it_saved(pcs):
    a, b = pcs
    a.save("TomTom.lua", "v = 1\n")
    a.mod.pick(a.ctx, "TomTom", True, L.installed(str(a.wow))["TomTom"])
    sync(a, b)
    a.save("TomTom.lua", "v = 22\n")
    a.look()
    wowproc.set_override(lambda d: d == str(b.wow))
    os.utime(b.file("TomTom.lua"), (1, 1))
    b.look()
    assert b.file("TomTom.lua").read_text() == "v = 1\n" and b.mod.state(b.ctx).get("waiting") == ["TomTom"]
    b.save("TomTom.lua", "v = 333\n")                                    # the game saves as it closes
    wowproc.set_override(lambda d: False)
    sync(b, a)
    assert b.file("TomTom.lua").read_text() == "v = 333\n" and a.file("TomTom.lua").read_text() == "v = 22\n"
    assert set(b.clashes()) == {"TomTom"}
    wowproc.set_override(lambda d: True)
    with pytest.raises(L.LibraryError, match="Close WoW"):
        b.mod.settle(b.ctx, "TomTom", next(iter(b.clashes()["TomTom"]["with"])))


def test_chat_stays_home_and_bad_files_are_ignored(pcs):
    a, b = pcs
    a.save("TomTom.lua", 'log = "|Hplayer:Bob:1|h[Bob]|h: hi"\n')
    a.mod.pick(a.ctx, "TomTom", True, L.installed(str(a.wow))["TomTom"])
    sync(a, b)
    assert not b.file("TomTom.lua").exists() and "chat" in a.mod.state(a.ctx).get("problems")["TomTom"]
    # a shared file can only bring settings of that addon, inside the account's folder
    from idiot_suite.modules.othercomputers import _hash
    e = {"hash": _hash(b"x = 1"), "rest": "r", "id": "1", "old": [], "at": 1, "text": "x = 1"}
    evil = {r: e for r in ("account/../../../x.lua", "account/IdiotFilter.lua", "char/../../TomTom.lua",
                           "account/TomTom.exe", "account/C:TomTom.lua", "x")}
    evil["account/TomTom.lua"] = dict(e, hash="wrong")
    on = {"TomTom": {"on": True, "at": 9e9, "folders": ["TomTom", "../x", "IdiotFilter"], "name": "TomTom"},
          "IdiotGear": {"on": True, "at": 9e9, "folders": ["IdiotGear"]}, "..": {"on": True, "at": 9e9, "folders": []}}
    before = sorted(str(p) for p in b.wow.parent.rglob("*.lua"))
    a.ctx.sharing.put("settings", {"on": on, "apart": {"TomTom": evil}})
    b.look()
    assert sorted(str(p) for p in b.wow.parent.rglob("*.lua")) == before
    assert set(b.mod.picks(b.ctx)) == {"TomTom"} and b.mod.picks(b.ctx)["TomTom"]["folders"] == ["TomTom"]


def test_fix_for_me_and_the_same_settings_dont_get_in_each_others_way(pcs, monkeypatch):
    a, b = pcs
    running = {"on": False}
    monkeypatch.setattr(wowproc, "forever_running", lambda _dir: running["on"])
    line = 'TomTomDB = {\n["n"] = %d,\n["coords"] = %s,\n}\n'
    change = {"addon": "TomTom", "what": "Coordinates", "chars": ["Testy"], "path": str(a.file("TomTom.lua")),
              "var": "TomTomDB", "keys": ["coords"]}
    a.save("TomTom.lua", line % (1, "true"))
    a.mod.pick(a.ctx, "TomTom", True, L.installed(str(a.wow))["TomTom"])
    sync(a, b)
    # b changed it, and a fix waits on a, while WoW is open there
    b.save("TomTom.lua", line % (22, "true"))
    b.look()
    running["on"] = True
    fix = a.eng.fixes.add("Coordinates twice", [change])
    a.look()
    assert not a.eng.run_fixes() and a.file("TomTom.lua").read_text() == line % (1, "true")
    # closed: b's change comes in first, then the fix, so there's nothing to pick
    running["on"] = False
    assert [what for _, what in a.eng.run_fixes()] == ["done"]
    assert a.file("TomTom.lua").read_text() == line % (22, "false")
    sync(a, b)
    assert b.file("TomTom.lua").read_text() == line % (22, "false") and not a.clashes() and not b.clashes()
    # undo is a change like any other, on top of what b did since
    b.save("TomTom.lua", line % (333, "false"))
    sync(b, a)
    a.eng.fixes.undo(fix["id"])
    assert [what for _, what in a.eng.run_fixes()] == ["undone"]
    sync(a, b)
    assert a.file("TomTom.lua").read_text() == b.file("TomTom.lua").read_text() == line % (333, "true")
    assert not a.clashes() and not b.clashes()


def test_settings_and_fixes_take_turns(pcs):
    import threading

    from idiot_suite.core import checkup_fix
    a, b = pcs
    a.save("TomTom.lua", "TomTomDB = 1\n")
    a.mod.pick(a.ctx, "TomTom", True, L.installed(str(a.wow))["TomTom"])
    a.look()
    b.ctx.sharing.pull()
    t = threading.Thread(target=b.mod.run, args=(b.ctx,))
    with checkup_fix.LOCK:
        t.start()
        t.join(0.3)
        assert t.is_alive() and not b.file("TomTom.lua").exists()
    t.join(10)
    assert b.file("TomTom.lua").read_text() == "TomTomDB = 1\n"


def test_wow_started_halfway_keeps_the_settings_waiting(pcs, monkeypatch):
    a, b = pcs
    a.save("TomTom.lua", "TomTomDB = 1\n")
    a.mod.pick(a.ctx, "TomTom", True, L.installed(str(a.wow))["TomTom"])
    a.look()
    b.ctx.sharing.pull()
    seen = iter([False])
    monkeypatch.setattr(wowproc, "forever_running", lambda _dir: next(seen, True))
    b.mod.run(b.ctx)
    assert not b.file("TomTom.lua").exists() and b.mod.state(b.ctx).get("waiting") == ["TomTom"]
