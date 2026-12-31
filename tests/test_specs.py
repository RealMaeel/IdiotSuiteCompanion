"""The AI model advice: what it reads from WoW's settings, and what it recommends for which PC."""
import os

import pytest

from idiot_suite.core import specs as S
from idiot_suite.core.llm import pick_installed
from idiot_suite.core.settings import Settings

CONFIG = ('SET graphicsQuality "7"\nSET RAIDgraphicsQuality "4"\nSET GxWindowedResolution "1920x1200"\nSET GxMaximize "1"\n'
          'SET RenderScale "1"\n')


def pc(vram, ram=16, screen=(1920, 1200), card="Card"):
    return {"card": card, "vram": vram, "ram": ram, "screen": screen}


def wow(tmp_path, text=CONFIG):
    (tmp_path / "WTF").mkdir(exist_ok=True)
    (tmp_path / "WTF" / "Config.wtf").write_text(text)
    return S.read_wow(str(tmp_path))


def test_reads_wow_settings(tmp_path):
    none = {"quality": None, "size": None, "scale": None}
    assert S.read_wow(str(tmp_path)) == S.read_wow("") == none
    got = wow(tmp_path)
    assert got == {"quality": 7, "size": None, "scale": 1}          # maximized: the screen's size counts
    assert (tmp_path / "WTF" / "Config.wtf").read_text() == CONFIG
    assert wow(tmp_path, CONFIG.replace('GxMaximize "1"', 'GxMaximize "0"'))["size"] == (1920, 1200)
    assert wow(tmp_path, 'SET graphicsQuality "x"\nSET RenderScale "99"\nSET GxWindowedResolution "big"\n') == none


def test_advice_per_pc(tmp_path):
    w = wow(tmp_path)
    phi = [m for m in S.MODELS if m["name"] == "phi4-mini"]
    advise = lambda pc, wow: S.advise(pc, wow, phi)
    assert S.game_needs(w, (1920, 1200)) == pytest.approx(3.9, abs=0.1)     # as measured
    a = advise(pc(8), w)
    assert (a["model"], a["playing"]) == ("phi4-mini", True)
    assert a["facts"] == "Card (8 GB), 16 GB RAM, WoW at 1920x1200, high graphics"
    a = advise(pc(6), w)
    assert (a["model"], a["playing"]) == ("phi4-mini", False) and "leaves about 2" in a["why"]
    assert not advise(pc(8, screen=(3840, 2160)), w)["playing"]           # 4K takes the room
    assert advise(pc(6), dict(w, quality=1, scale=0.5))["playing"]        # low settings give room
    a = advise(pc(0.1), w)                                                # built-in graphics
    assert a["model"] == "phi4-mini" and "slowly" in a["why"] and "0 GB" not in a["facts"]
    assert advise(pc(0.1, ram=8), w)["model"] is None
    assert advise(pc(8, ram=4), w)["model"] is None
    a = advise(pc(None, card=""), w)                                      # unknown: the careful choice
    assert (a["model"], a["playing"]) == ("phi4-mini", False)


def test_best_model_that_fits_beside_the_game(tmp_path):
    w = wow(tmp_path)
    models = [{"name": "big", "gpu": 7, "ram": 32}, {"name": "mid", "gpu": 3.2, "ram": 16}, {"name": "small", "gpu": 1.2, "ram": 8}]
    fits = lambda *a, **k: [m["fits"] for m in S.advise(pc(*a, **k), w, models)["models"]]
    pick = lambda *a, **k: (lambda r: (r["model"], r["playing"]))(S.advise(pc(*a, **k), w, models))
    assert pick(16) == ("big", True)
    assert pick(8) == ("mid", True)
    assert pick(6) == ("small", True)
    assert pick(4) == ("mid", False)
    assert pick(0.1, ram=8) == ("small", False)
    assert fits(8) == ["logout", "play", "play"] and fits(4) == ["no", "logout", "logout"]
    assert fits(0.1) == ["no", "slow", "slow"] and fits(8, ram=4) == ["no", "no", "no"]


def test_every_model_says_who_makes_it():
    for m in S.MODELS:
        assert S.row_text(dict(m, fits="play"), True) == f"{m['name']}, by {m['maker']} ({m['download']:.1f} GB): can work while you play (recommended)"
        assert "," in m["maker"]


def test_another_size_is_another_model():
    have = ["ministral-3:3b", "phi4-mini:latest"]
    assert pick_installed(have, "ministral-3:8b") == "ministral-3:8b"
    assert pick_installed(have, "phi4-mini") == pick_installed(have, "phi4-mini:latest") == "phi4-mini:latest"
    assert pick_installed(have, "ministral-3") == "ministral-3:3b"


def test_use_keeps_what_the_player_turned_off(tmp_path):
    st = Settings(str(tmp_path))
    fits, tight = {"model": "phi4-mini", "playing": True}, {"model": "phi4-mini", "playing": False}
    assert not S.in_use(st, tight)                      # the guide works while playing unless told otherwise
    S.use(st, tight)
    assert st.llm["parts"] == {"chat": "logout", "guide": "logout"} and S.in_use(st, tight) and not S.in_use(st, fits)
    assert st.llm["enabled"] is False                   # never turned on by itself
    st.llm.update(enabled=True, model="phi4-mini:latest", parts={"guide": "off", "gear": "off"})
    S.use(st, fits)
    assert st.llm["parts"] == {"chat": "play", "guide": "off", "gear": "off"}
    assert st.llm["model"] == "phi4-mini:latest" and st.llm["enabled"] is True
    S.use(st, {"model": None, "playing": False})
    assert st.llm["enabled"] is False and S.in_use(st, {"model": None, "playing": False})


@pytest.mark.skipif(os.name != "nt", reason="asks Windows")
def test_reads_this_pc():
    got = S.read_pc()
    assert got["ram"] > 1 and got["screen"][0] >= 640
    S._dxgi_cards()     # must not raise; a build machine may have no card
