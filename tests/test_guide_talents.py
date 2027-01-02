"""A talent order the player takes from a guide: reading pasted text, and the file the addon gets. All orders here are made up."""
import os
import shutil
import subprocess

import pytest

from idiot_suite.core import addons, wowproc
from idiot_suite.modules import guide_talents as T
from test_engine import make_engine

LUA = shutil.which("lua5.3") or shutil.which("texlua") or shutil.which("lua")


def test_every_class_has_its_specs_and_trees():
    known = T.classes()
    assert len(known) == 9 and all(len(k["trees"]) == 3 and len(k["specs"]) >= 3 for k in known.values())
    assert ("retribution", "Retribution") in known["PALADIN"]["specs"]


@pytest.mark.parametrize("text, steps", [
    ("Levels 10-14: Benediction\nlevel 15 \u2013 divine  strength", [[3, "Benediction", 5], [1, "Divine Strength", 1]]),
    ("Benediction 3/5, Divine Strength x2 -> Benediction 5/5", [[3, "Benediction", 3], [1, "Divine Strength", 2], [3, "Benediction", 2]]),
    ("Benediction\nConviction", [[3, "Benediction", 5], [3, "Conviction", 3]]),
    ("Benediction\nBenediction\nDivine Strength", [[3, "Benediction", 2], [1, "Divine Strength", 5]]),
    ("10 Benediction\n11 Benediction", [[3, "Benediction", 2]]),
    ("2 points in Benediction", [[3, "Benediction", 2]]),
    ("", []), ("Nothing here", []),
])
def test_ways_to_write_an_order(text, steps):
    assert T.read("PALADIN", text)[0] == steps


def test_a_curly_apostrophe_is_the_same_talent():
    assert T.read("DRUID", "Nature\u2019s Grace")[0] == [[1, "Nature's Grace", 1]]


def test_what_doesnt_fit_is_said():
    steps, said = T.read("PALADIN", "Benediction x9\nMade Up Talent\nBenediction or Conviction")
    assert steps == [[3, "Benediction", 5]] and len(said) == 3
    everything = "\n".join(n for _, tree in T.classes()["PALADIN"]["trees"] for n, _ in tree)
    steps, said = T.read("PALADIN", everything)
    assert sum(s[2] for s in steps) == T.TOTAL and "51 points" in said[-1]
    assert T.preview(steps)[-1].split(":")[0].endswith("60")


def test_clicking_an_order_in():
    text = ""
    for name in ("Benediction", "Benediction", "Conviction"):
        text = T.add_point(text, name)
    assert text == "Benediction x2\nConviction x1" and T.take_back(text) == "Benediction x2"
    assert T.take_back("Benediction x2") == "Benediction x1" and T.take_back("Benediction x1") == T.take_back("") == ""


def test_a_whole_pasted_page():
    prose = "\n".join(f"Paragraph {i} tells why Conviction is a strong talent for you" for i in range(20))
    steps, said = T.read("PALADIN", "Benediction\n" + prose)
    assert steps == [] and len(said) == 1 and "click the talents" in said[0].lower()
    steps, said = T.read("PALADIN", prose + "\nConviction\nLevels 10-14: Benediction\n" + prose)
    assert steps == [[3, "Benediction", 5]] and said == []


def page(order="bba", url="https://guide.test/game/holy-paladin-leveling"):
    """A made-up page with a talent calculator in it."""
    cell = '<input data-talenturlid="{}"><label><div><h3 class="x-talent-details-name">{}</h3><p>Words</p></div></label>'
    return (f'<html><body><a href="{url}#intro">Intro</a><p>Conviction is nice.</p><a href="https://guide.test/calc#tc-{order}~1-2">Open</a>'
            + cell.format("a", "Conviction") + cell.format("b", "Benediction") + "</body></html>")


def test_a_copied_guide_page():
    assert T.from_page(page()) == ("PALADIN", "holy", "https://guide.test/game/holy-paladin-leveling", [[3, "Benediction", 2], [3, "Conviction", 1]])
    assert T.as_text([[3, "Benediction", 2]]) == "Benediction x2"
    assert T.from_page(page(order="bZ")) is None and T.from_page("<p>Benediction</p>") is None and T.from_page("") is None
    assert T.from_page(page(url="https://guide.test/p"))[1] == ""          # doesn't say which spec


def test_a_saved_page(tmp_path):
    (tmp_path / "a.html").write_text(page(), encoding="utf-8")
    assert T.from_page(T.open_page(str(tmp_path / "a.html")))[0] == "PALADIN"
    import quopri
    (tmp_path / "a.mhtml").write_bytes(b'MIME-Version: 1.0\nContent-Type: multipart/related; boundary="X"\n\n--X\nContent-Type: text/html\n'
                                       b"Content-Transfer-Encoding: quoted-printable\n\n" + quopri.encodestring(page().encode()) + b"\n--X--\n")
    assert T.from_page(T.open_page(str(tmp_path / "a.mhtml")))[3][0] == [3, "Benediction", 2]


def test_a_sentence_is_no_order():
    steps, said = T.read("PALADIN", "Benediction makes your seals cheaper\nthen put 2 points into Benediction")
    assert steps == [[3, "Benediction", 2]] and "sentence" in said[0]


def test_links():
    assert T.link("www.guide.test/a") == "https://www.guide.test/a" and T.title("https://www.guide.test/a") == "guide.test"
    assert not any(T.link(x) for x in ("", "file:///c:/x", "javascript:alert(1)", "https://a b.test", "https://me:pw@guide.test", "hello", "https://a.test/|cff"))


@pytest.fixture
def eng(fake_wow, data_dir):
    (fake_wow / "Interface" / "AddOns" / "IdiotLeveling").mkdir()
    return make_engine(data_dir, fake_wow)


def test_the_addon_gets_it_and_an_empty_file_after(eng, fake_wow):
    out = fake_wow / "Interface" / "AddOns" / "IdiotLeveling" / "GuideTalents.lua"
    orders = T.saved(eng.settings)
    orders["PALADIN/retribution"] = {"url": "https://guide.test/x", "text": "", "talents": [[3, "Benediction", 5]]}
    orders["PALADIN/holy"] = {"url": "", "text": "", "talents": [[3, "Benediction", 6]]}      # can't be: left out
    assert "Addons tab" in T.sync(eng.settings) and not out.exists()                         # an addon without the file
    wowproc.set_override(lambda d: True)
    assert "Close WoW completely" in T.sync(eng.settings)
    wowproc.set_override(None)
    eng.put_talents()
    assert not out.exists()
    out.write_text(T.EMPTY)
    assert T.sync(eng.settings) == "written" and T.sync(eng.settings) == "same"
    assert "holy" not in out.read_text()
    if LUA:
        code = (f"dofile([[{out}]]) local o = IdiotLeveling_Talents.orders['PALADIN/retribution'] "
                "print(IdiotLeveling_Talents.format, o.title, o.url, o.talents[1][1], o.talents[1][2], o.talents[1][3])")
        assert subprocess.run([LUA, "-e", code], capture_output=True, text=True).stdout.split("\t") == \
            ["1", "guide.test", "https://guide.test/x", "3", "Benediction", "5\n"]
    orders.clear()
    assert T.sync(eng.settings) == "written" and out.read_text() == T.EMPTY


def test_an_order_goes_in_right_after_the_update(eng, fake_wow):
    """Saved while WoW was open with an older Idiot Leveling: the update brings the file, the same check fills it."""
    folder = fake_wow / "Interface" / "AddOns" / "IdiotLeveling"
    (folder / "IdiotLeveling.toc").write_text("## Version: 2.5.1\n")
    T.saved(eng.settings)["PALADIN/holy"] = {"url": "", "text": "", "talents": [[3, "Benediction", 2]]}
    running = {"v": True}
    wowproc.set_override(lambda d: running["v"])
    eng.runner.when_closed = lambda: addons.install_all(eng.settings.wow_dir, only_installed=True, data_dir=eng.data_dir)
    eng.runner.check_closed()
    assert not (folder / T.OUT).exists()
    running["v"] = False
    eng.runner.check_closed()
    assert "Benediction" in (folder / T.OUT).read_text()
    assert any("talent order is in" in e.get("text", "") for e in eng.activity.recent(5))


def test_updates_keep_it_and_the_shipped_one_is_empty():
    assert T.OUT in addons.GENERATED["IdiotLeveling"]
    with open(os.path.join(addons.bundle_dir(), "IdiotLeveling", T.OUT), encoding="utf-8") as f:
        assert f.read() == T.EMPTY
