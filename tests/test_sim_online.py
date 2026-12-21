"""Runs every simmed spec through the real WoWSims engine, at level 25 and 60.

Needs the internet and the real wowsimcli, so it only runs where WOWSIMCLI points at one (the GitHub build
downloads it). Locally it's skipped."""
import json
import os

import pytest

from idiot_suite.core import wowsims
from idiot_suite.modules import gear as G

CLI = os.environ.get("WOWSIMCLI", "")
pytestmark = pytest.mark.skipif(not (CLI and os.path.isfile(CLI)), reason="needs the real wowsimcli (WOWSIMCLI)")

RACE = {"SHAMAN": "Orc", "HUNTER": "NightElf", "DRUID": "NightElf", "PALADIN": "Human", "PRIEST": "Human",
        "MAGE": "Human", "WARLOCK": "Human", "ROGUE": "Human", "WARRIOR": "Human"}
# a plain weapon so melee and hunters have something to swing or shoot: Worn Shortsword, Worn Shortbow
WEAPON, BOW = 25, 2504


def every_spec():
    seen = {}
    for (cls, tree), (spec_dir, name, _stats) in G.SPECS.items():
        seen.setdefault(spec_dir, (cls, name))
    return sorted(seen.items())


@pytest.fixture(scope="module")
def tag():
    return wowsims.cli_version(CLI) or "master"


@pytest.mark.parametrize("level", [25, 60])
@pytest.mark.parametrize("spec_dir,info", every_spec(), ids=[s for s, _ in every_spec()])
def test_spec_sims(spec_dir, info, level, tag, tmp_path_factory):
    cls, name = info
    data = tmp_path_factory.getbasetemp() / "data"
    setup = G.load_setup(spec_dir, CLI, str(data), tag, True, print)
    gear = [{}] * 17          # WoWSims slot order: ... 15 main hand, 16 off hand, 17 ranged
    gear[14] = {"id": WEAPON}
    if cls == "HUNTER":
        gear[16] = {"id": BOW}
    snap = {"name": "Test", "race": RACE[cls], "level": level, "talents": "", "gear": gear}
    request = G.build_request(setup, snap, 30)
    work = tmp_path_factory.mktemp(spec_dir.replace("/", "_") + str(level))
    dps = wowsims.run_sim(CLI, request, str(work))
    print(f"{name} level {level}: {dps:.1f} DPS")
    assert dps > 0, f"{name} did no damage at level {level}"
