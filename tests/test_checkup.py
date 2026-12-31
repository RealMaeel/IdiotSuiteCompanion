"""The addon checkup: which installed addons do the same job, from their saved settings (made-up characters)."""
import pytest

from idiot_suite.core import checkup

COORDS = ("OpenMap", "TomTom", "Questie")


@pytest.fixture
def wow(tmp_path):
    w = tmp_path / "_forever_"
    (w / "Interface" / "AddOns").mkdir(parents=True)
    char(w, "Testy-Tester")
    return w


def char(w, name, off=()):
    d = w / "WTF" / "Account" / "TESTACCT" / "91" / name
    d.mkdir(parents=True, exist_ok=True)
    (w / "WTF" / "Account" / "TESTACCT" / "SavedVariables").mkdir(exist_ok=True)
    (d / "AddOns.txt").write_bytes("".join(f"{a}: disabled\r\n" for a in off).encode() + b"Other: enabled\r\n")


def have(w, *names, interface="11509, 16001"):
    for n in names:
        d = w / "Interface" / "AddOns" / n
        d.mkdir(exist_ok=True)
        (d / f"{n}.toc").write_text(f"## Interface: {interface}\n")


def saved(w, addon, text):
    (w / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / f"{addon}.lua").write_text(text)


def ids(w):
    return [f["id"] for f in checkup.check(str(w))]


def eqol(w, inner):
    saved(w, "EnhanceQoL", 'EnhanceQoLDB = {\n["profileKeys"] = {\n["Player-1-0000AAAA"] = "Default",\n},\n'
                           f'["profiles"] = {{\n["Default"] = {{\n{inner}\n}},\n}},\n}}\n')


def test_nothing_to_check_yet(tmp_path):
    assert checkup.check("") is None
    assert checkup.check(str(tmp_path)) is None


def test_defaults_count_and_settings_turn_them_off(wow):
    have(wow, *COORDS)
    f, = checkup.check(str(wow))
    assert f["id"] == "map-coords:OpenMap:TomTom:Questie" and f["keep"] == "OpenMap" and f["chars"] == []
    assert [n for n, _ in f["off"]] == ["TomTom", "Questie"] and "Show Map Coordinates" in f["off"][1][1]
    before = checkup.stamp(str(wow))
    saved(wow, "Questie", 'QuestieConfig = {\n["profileKeys"] = {\n["Testy Tester"] = "Mine",\n["Al Tester"] = "Default",\n},\n'
                          '["profiles"] = {\n["Mine"] = {\n["mapCoordinatesEnabled"] = false,\n},\n["Default"] = {\n},\n},\n}\n')
    assert checkup.stamp(str(wow)) != before
    assert ids(wow) == ["map-coords:OpenMap:TomTom"]
    saved(wow, "TomTom", 'TomTomDB = {\n["profiles"] = {\n["Default"] = {\n["mapcoords"] = {\n["playerenable"] = false,\n'
                         '["cursorenable"] = false,\n},\n},\n},\n}\n')
    assert ids(wow) == []


def test_a_big_addon_only_counts_for_what_is_on(wow):
    have(wow, "EnhanceQoL", "EnhanceQoLBags", "EnhanceQoLVendor", "EnhanceQoLFlightTimer", "EnhanceQoLUnitFrames",
         "Baganator", "Auctionator", "InFlight", "BetterBlizzFrames")
    assert ids(wow) == []
    eqol(wow, '["vendorAuctionPriceTooltip"] = true,')   # its parent option is off, so no price shows
    assert ids(wow) == []
    eqol(wow, '["vendorAuctionSales"] = true,\n["enableBagsModule"] = true,\n["flightTimer"] = {\n["enabled"] = true,\n},\n'
              '["ufFrames"] = {\n["target"] = {\n["enabled"] = true,\n},\n},')
    assert ids(wow) == ["bags:Baganator:EnhanceQoL", "ah-tooltips:Auctionator:EnhanceQoL",
                        "unit-frames:EnhanceQoL:BetterBlizzFrames", "flight:InFlight:EnhanceQoL"]
    char(wow, "Testy-Tester", off=("EnhanceQoLBags", "Auctionator", "InFlight", "BetterBlizzFrames"))
    assert ids(wow) == []


def test_per_character(wow):
    have(wow, "BigWigs", "DBM-Core")
    char(wow, "Al-Tester", off=("DBM-Core",))
    f, = checkup.check(str(wow))
    assert f["chars"] == ["Testy Tester"] and f["off"][0][0] == "Deadly Boss Mods"


def test_two_addons_setting_the_arrow(wow):
    have(wow, "IdiotLeveling", "QuestieAutomaticArrow", "Questie", "TomTom")
    arrow = lambda: [f for f in checkup.check(str(wow)) if f["id"].startswith("quest-arrow")]
    guide = 'IdiotPrepDB = {\n["guides"] = {\n["Player-1-0000AAAA"] = {\n["arrow"] = %s,\n},\n["Player-1-0000BBBB"] = {\n},\n},\n}\n'
    char(wow, "Al-Tester")
    for name in ("Testy-Tester", "Al-Tester"):
        d = wow / "WTF" / "Account" / "TESTACCT" / "91" / name / "SavedVariables"
        d.mkdir()                           # nothing saved yet: Questie Automatic Arrow starts switched on
    saved(wow, "IdiotLeveling", guide % "true")
    assert arrow() == []                    # whose guide it is isn't known yet
    saved(wow, "Questie", 'QuestieConfig = {\n["char"] = {\n["Testy Tester"] = {\n["guid"] = "Player-1-0000AAAA",\n},\n'
                          '["Al Tester"] = {\n["guid"] = "Player-1-0000BBBB",\n},\n},\n}\n')
    f, = arrow()
    assert f["chars"] == ["Testy Tester"] and f["keep"] == "Idiot Leveling" and "/qaa off" in f["off"][0][1]
    saved(wow, "IdiotLeveling", guide % "false")
    assert arrow() == []                    # the guide's arrow is off: nothing to fight over
    saved(wow, "IdiotLeveling", 'IdiotPrepDB = {\n["guide"] = false,\n' + (guide % "true").split("{\n", 1)[1])
    assert arrow() == []                    # the whole guide is off
    saved(wow, "IdiotLeveling", guide % "true")
    before = checkup.stamp(str(wow))
    (wow / "WTF" / "Account" / "TESTACCT" / "91" / "Testy-Tester" / "SavedVariables" / "QuestieAutomaticArrow.lua").write_text(
        'QuestieAutomaticArrowDB = {\n["enabled"] = false,\n}\n')
    assert arrow() == [] and checkup.stamp(str(wow)) != before    # /qaa off


def test_silent_when_unsure(wow):
    have(wow, *COORDS)
    saved(wow, "Questie", "QuestieConfig = {\n[\"profiles\"] = {\n")                          # half a file
    saved(wow, "TomTom", 'TomTomDB = {\n["profileKeys"] = {\n["a"] = "One",\n["b"] = "Two",\n},\n}\n')  # whose profile?
    assert ids(wow) == []


def test_out_of_date_addons(wow):
    have(wow, "Bagnon", "Baganator", interface="11508")
    assert ids(wow) == []       # the game won't load them
    (wow / "WTF" / "Config.wtf").write_text('SET checkAddonVersion "0"\n')
    assert ids(wow) == ["bags:Baganator:Bagnon"]


def test_every_job_is_complete():
    assert len({j[0] for j in checkup.JOBS}) == len(checkup.JOBS)
    for _, title, what, parts in checkup.JOBS:
        assert title and what.endswith(".") and len(parts) > 1
        assert all(p.how.endswith(".") and "{" not in p.how for p in parts)


def test_mob_stats_quest_icons(wow):
    have(wow, "IdiotLeveling", "Questie", "EnhanceQoL")
    char(wow, "Testy-Mctest")
    assert ids(wow) == []  # Mob Stats hides Questie's icon itself
    eqol(wow, '["nameplateQuestMarkers"] = true,')
    assert "quest-plates-own:IdiotLeveling:EnhanceQoL" in ids(wow)
    saved(wow, "IdiotLeveling", 'IdiotPrepDB = {\n["marks"] = {\n["questIcons"] = false,\n},\n}\n')
    assert not any(i.startswith("quest-plates-own") for i in ids(wow))
