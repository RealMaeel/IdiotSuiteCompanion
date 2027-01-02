"""Where windows are stays with each computer when an addon's settings are shared."""
import pytest

from idiot_suite.core import placement as P
from idiot_suite.core import wowproc
from idiot_suite.core.library import LibraryError
from test_library import addon, pcs, sync  # noqa: F401 (pcs is a fixture)

FILE = """
BarDB = {
	["profiles"] = {
		["Default"] = {
			["font"] = "%(font)s",
			["bar"] = {
				["x"] = %(x)s,
				["y"] = 5.5,
				["point"] = "%(point)s",
				["color"] = { 1, 0, 1, }, -- [1]
			},
			["align"] = "%(align)s",
			["barWidth"] = %(width)s,
			["max"] = %(max)s,
		},
	},
	["spot"] = {
		"CENTER", -- [1]
		nil, -- [2]
		"CENTER", -- [3]
		%(x)s, -- [4]
		-9, -- [5]
	},
	["Mover"] = "TOP,UIParent,TOP,0,-%(width)s",
}
"""
DESK = dict(font="New", x=900, point="LEFT", align="LEFT", width=300, max=5)
LAP = dict(font="Old", x=100, point="RIGHT", align="TOP", width=150, max=4)
BOTH = FILE % {**DESK, **{k: LAP[k] for k in ("x", "point", "width")}}


def test_new_settings_with_the_windows_from_here():
    assert P.keep_places(FILE % DESK, FILE % LAP) == BOTH
    assert P.rest_hash(BOTH) == P.rest_hash(FILE % DESK) != P.rest_hash(FILE % LAP)
    assert P.keep_places(BOTH, FILE % LAP) == BOTH


def test_a_window_that_only_one_has_moved():
    here, there = 'D = { ["a"] = { ["x"] = 1, ["y"] = 2, }, ["on"] = true, }', 'D = { ["on"] = false, ["b"] = { ["x"] = 3, ["y"] = 4, }, }'
    done = P.read(P.keep_places(there, here)).rows["D"][2].rows
    assert set(done) == {"a", "on"} and done["on"][2].word == "false"      # b stands where the addon puts it, a where it was moved to
    # something new comes along with its place, and nothing that was deleted there comes back
    there = 'D = { ["auras"] = { ["new"] = { ["id"] = "n", ["xOffset"] = 7, }, }, }'
    here = 'D = { ["auras"] = { ["old"] = { ["id"] = "o", ["xOffset"] = 8, }, }, }'
    assert P.keep_places(there, here) == there
    # the same number in a list, but another thing
    there, here = 'D = { { ["id"] = "a", ["x"] = 1, }, }', 'D = { { ["id"] = "b", ["x"] = 2, }, }'
    assert P.keep_places(there, here) == there


def test_places_in_the_world_are_data():
    there, here = 'D = { ["Mine"] = { ["mapID"] = 1, ["x"] = 5, }, ["size"] = 2, }', 'D = { ["Mine"] = { ["mapID"] = 1, ["x"] = 4, }, ["size"] = 2, }'
    assert P.keep_places(there, here) == there and P.rest_hash(there) != P.rest_hash(here)


def test_a_lone_w_is_something_else():
    there, here = 'D = { { ["w"] = 3, ["n"] = 1, }, ["p"] = { ["x"] = 1, ["w"] = 5, ["h"] = 6, }, }', 'D = { { ["w"] = 20, ["n"] = 1, }, ["p"] = { ["x"] = 1, ["w"] = 7, ["h"] = 8, }, }'
    assert P.keep_places(there, here) == there.replace("5", "7").replace("6", "8") and P.rest_hash(there) != P.rest_hash(here)
    # a table that only becomes a place with what would be added to it stays readable
    P.keep_places('D = { ["a"] = { ["w"] = 1, ["n"] = 2, }, }', 'D = { ["a"] = { ["w"] = 1, ["h"] = 3, ["n"] = 2, }, }')


def test_big_tables_take_no_time():
    import time
    big = "D = {" + "".join(f'["creature {i}"] = {{ ["w"] = {i}, ["g"] = {{ ["w"] = 1, }}, }}, ' for i in range(8000)) + "}"
    t = time.time()
    P.rest_hash(big)
    assert time.time() - t < 5


def test_a_window_never_moved_or_sized():
    there, here = 'D = { ["windowSize"] = false, ["on"] = false, }', 'D = { ["windowSize"] = { 813, 574, }, ["on"] = true, }'
    assert P.keep_places(there, here) == 'D = { ["windowSize"] = { 813, 574, }, ["on"] = false, }'
    assert P.keep_places(here, there) == 'D = { ["windowSize"] = false, ["on"] = true, }'


def test_order_and_empty_tables_make_no_difference():
    assert P.rest_hash('D = { ["a"] = 1, ["b"] = { 2, }, ["c"] = { }, }') == P.rest_hash('D = {\n["b"] = { 2 }, -- x\n["a"] = 1 }')
    assert P.rest_hash('D = { ["a"] = 1 }') != P.rest_hash('D = { ["a"] = "1" }') != P.rest_hash('D = { ["a"] = 2 }')


@pytest.mark.parametrize("bad", ["D = {", "D = { [1 = 2 }", "D = { f() }", "D = { 1 } evil()", "os.exit()", 'D = "x', "D = " + "{" * 999 + "}" * 999])
def test_what_cant_be_read(bad):
    with pytest.raises(P.Unreadable):
        P.rest_hash(bad)


def test_names_that_only_look_like_a_place():
    for k in ("max", "index", "texture", "size", "fontSize", "maxLevel", "offset", "expiry"):
        assert not P.NUMBER.search(k), k
    for k in ("x", "Y", "minimapAngle", "posX", "xPos", "x_offset", "offsetY", "PX", "barWidth", "height", "uiScale", "UIScale", "SCALE"):
        assert P.NUMBER.search(k), k


def test_two_computers_share_settings_but_not_places(pcs):
    a, b = pcs
    a.save("TomTom.lua", FILE % DESK), b.save("TomTom.lua", FILE % {**DESK, "x": 100, "point": "RIGHT", "width": 150})
    a.mod.turn(a.ctx, True, same=True), b.mod.turn(b.ctx, True, same=True)
    sync(a, b)
    assert not a.clashes() and not b.clashes()                             # only the windows differ: nothing to ask
    a.save("TomTom.lua", FILE % {**DESK, "font": "Newer"})
    sync(a, b)
    assert b.file("TomTom.lua").read_text() == BOTH.replace('"New"', '"Newer"') and "= 900" in a.file("TomTom.lua").read_text()
    b.save("TomTom.lua", b.file("TomTom.lua").read_text().replace("= 100", "= 77"))    # moved here: that's nobody else's business
    before = a.file("TomTom.lua").read_bytes()
    sync(a, b)
    assert a.file("TomTom.lua").read_bytes() == before and not b.clashes()
    b.save("TomTom.lua", b.file("TomTom.lua").read_text().replace('"Newer"', '"Last"'))
    sync(b, a)
    assert a.file("TomTom.lua").read_text() == FILE % {**DESK, "font": "Last"}
    # both changed: the pick brings the settings, not the places
    a.save("TomTom.lua", FILE % {**DESK, "font": "A"}), b.save("TomTom.lua", FILE % {**LAP, "font": "B"})
    sync(a, b)
    b.mod.settle(b.ctx, "TomTom", next(iter(b.clashes()["TomTom"]["with"])))
    sync(a, b)
    assert b.file("TomTom.lua").read_text() == BOTH.replace('"New"', '"A"') and not a.clashes() and not b.clashes()


def test_windows_go_back_where_they_were(pcs):
    """Up to 0.22 the places were copied as well: the oldest backup still has the ones from this computer."""
    _, b = pcs
    spot = b.data / "backup" / "settings" / "TomTom"
    for day, text in (("2026-12-31 230000", FILE % LAP), ("2027-01-01 100000", FILE % DESK)):
        (spot / day / "account").mkdir(parents=True)
        (spot / day / "account" / "TomTom.lua").write_text(text)
    b.save("TomTom.lua", FILE % {**DESK, "font": "Mine"})
    b.look()
    moved = b.mod.state(b.ctx).get("moved")
    assert set(moved) == {"TomTom"} and moved["TomTom"]["folder"] == "2026-12-31 230000"
    wowproc.set_override(lambda d: True)
    with pytest.raises(LibraryError):
        b.mod.put_back(b.ctx)
    wowproc.set_override(lambda d: False)
    assert b.mod.put_back(b.ctx) == 1
    assert b.file("TomTom.lua").read_text() == BOTH.replace('"New"', '"Mine"')
    assert len(list(spot.iterdir())) == 3 and not b.mod.state(b.ctx).get("moved")
    b.mod.run(b.ctx)
    assert not b.mod.state(b.ctx).get("moved")                             # asked once
