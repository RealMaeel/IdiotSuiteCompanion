"""The AI model advice: what it reads from WoW's settings, and what it recommends for which PC."""
import os

import pytest

from idiot_suite.core import specs as S

CONFIG = ('SET graphicsQuality "7"\nSET RAIDgraphicsQuality "4"\nSET GxWindowedResolution "1920x1200"\nSET GxMaximize "1"\n'
          'SET RenderScale "1"\n')


def pc(vram, ram=15.7, screen=(1920, 1200), card="Card"):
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
    assert S.game_needs(w, (1920, 1200)) == pytest.approx(3.9, abs=0.1)     # as measured
    a = S.advise(pc(8), w)
    assert (a["model"], a["playing"]) == ("phi4-mini", True)
    assert a["facts"] == "Card (8 GB), 16 GB RAM, WoW at 1920x1200, high graphics"
    a = S.advise(pc(6), w)
    assert (a["model"], a["playing"]) == ("phi4-mini", False) and "leaves about 2" in a["why"]
    assert not S.advise(pc(8, screen=(3840, 2160)), w)["playing"]           # 4K takes the room
    assert S.advise(pc(6), dict(w, quality=1, scale=0.5))["playing"]        # low settings give room
    a = S.advise(pc(0.1), w)                                                # built-in graphics
    assert a["model"] == "phi4-mini" and "slowly" in a["why"] and "0 GB" not in a["facts"]
    assert S.advise(pc(0.1, ram=7.8), w)["model"] is None
    assert S.advise(pc(8, ram=3.9), w)["model"] is None
    a = S.advise(pc(None, card=""), w)                                      # unknown: the careful choice
    assert (a["model"], a["playing"]) == ("phi4-mini", False)


def test_best_model_that_fits_beside_the_game(tmp_path):
    w = wow(tmp_path)
    models = [{"name": "big", "gpu": 7, "ram": 32}, {"name": "mid", "gpu": 3.2, "ram": 16}, {"name": "small", "gpu": 1.2, "ram": 8}]
    pick = lambda *a, **k: (lambda r: (r["model"], r["playing"]))(S.advise(pc(*a, **k), w, models))
    assert pick(16) == ("big", True)
    assert pick(8) == ("mid", True)
    assert pick(6) == ("small", True)
    assert pick(4) == ("mid", False)
    assert pick(0.1, ram=7.8) == ("small", False)


@pytest.mark.skipif(os.name != "nt", reason="asks Windows")
def test_reads_this_pc():
    got = S.read_pc()
    assert got["ram"] > 1 and got["screen"][0] >= 640
    S._dxgi_cards()     # must not raise; a build machine may have no card
