"""Which local AI model suits this PC, and whether it can work beside the game.

Reads the graphics card, its memory and the RAM from Windows, and WoW's graphics settings from WTF\\Config.wtf (never changed).
Nothing is measured or sent anywhere. What WoW uses is an estimate, so the texts say "about".
"""
import os
import re

from .settings import LLM_PARTS

GB = 1 << 30
# Best first, by tests/try_local_llm.py and try_guide_notes_llm.py. Only models that did well there belong here: the prompts are tuned
# for small models, and not every one follows them. Too weak: gemma3:1b, llama3.2:1b and :3b, granite4:3b, ministral-3:3b.
# gpu: graphics memory while working, in GB (phi4-mini as measured on a card, the others as Ollama reports them).
# ram: what the PC needs to run it without a graphics card.
MODELS = [
    {"name": "qwen3.5:4b", "maker": "Alibaba, China", "download": 3.3, "gpu": 3.4, "ram": 16},
    {"name": "gemma3:4b", "maker": "Google, USA", "download": 3.4, "gpu": 3.1, "ram": 16},
    {"name": "phi4-mini", "maker": "Microsoft, USA", "download": 2.5, "gpu": 3.2, "ram": 16},
    {"name": "ministral-3:8b", "maker": "Mistral, France", "download": 6.0, "gpu": 6.9, "ram": 32},
]
SPARE = 0.5         # graphics memory left free on top, in GB
MIN_RAM = 8


# -- the PC ---------------------------------------------------------------
def _dxgi_cards():
    """[(name, dedicated bytes)] of the real graphics cards, through DXGI (no extra packages)."""
    import ctypes
    from ctypes import wintypes

    class GUID(ctypes.Structure):
        _fields_ = [("a", wintypes.DWORD), ("b", wintypes.WORD), ("c", wintypes.WORD), ("d", ctypes.c_ubyte * 8)]

    class Desc(ctypes.Structure):   # DXGI_ADAPTER_DESC1
        _fields_ = [("name", wintypes.WCHAR * 128), ("vendor", wintypes.UINT), ("device", wintypes.UINT),
                    ("subsys", wintypes.UINT), ("revision", wintypes.UINT), ("dedicated", ctypes.c_size_t),
                    ("system", ctypes.c_size_t), ("shared", ctypes.c_size_t), ("luid", ctypes.c_longlong),
                    ("flags", wintypes.UINT)]

    def call(obj, index, *args):    # a COM method by its place in the object's table
        table = ctypes.cast(obj, ctypes.POINTER(ctypes.POINTER(ctypes.c_void_p))).contents
        proto = ctypes.WINFUNCTYPE(ctypes.c_long, ctypes.c_void_p, *[type(a) for a in args])
        return proto(table[index])(obj, *args)

    iid = GUID(0x770aae78, 0xf26f, 0x4dba, (ctypes.c_ubyte * 8)(0xa8, 0x29, 0x25, 0x3c, 0x83, 0xd1, 0xb3, 0x87))
    create = ctypes.WinDLL("dxgi").CreateDXGIFactory1
    create.argtypes = [ctypes.POINTER(GUID), ctypes.POINTER(ctypes.c_void_p)]
    create.restype = ctypes.c_long
    factory = ctypes.c_void_p()
    if create(ctypes.byref(iid), ctypes.byref(factory)) != 0:
        return []
    out = []
    try:
        for i in range(16):
            card = ctypes.c_void_p()
            if call(factory, 12, wintypes.UINT(i), ctypes.pointer(card)) != 0:     # EnumAdapters1
                break
            try:
                d = Desc()
                if call(card, 10, ctypes.pointer(d)) == 0 and not d.flags & 2:     # GetDesc1; 2: software only
                    out.append((d.name.strip(), int(d.dedicated)))
            finally:
                call(card, 2)       # Release
    finally:
        call(factory, 2)
    return out


def _ram():
    """What is built in, in bytes."""
    import ctypes
    kb = ctypes.c_ulonglong()
    return kb.value * 1024 if ctypes.windll.kernel32.GetPhysicallyInstalledSystemMemory(ctypes.byref(kb)) else 0


def _screen():
    """The main screen in real pixels, whatever Windows' display scaling is."""
    import ctypes
    from ctypes import wintypes
    user, gdi = ctypes.WinDLL("user32"), ctypes.WinDLL("gdi32")
    user.GetDC.restype = wintypes.HDC
    user.GetDC.argtypes = [wintypes.HWND]
    user.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]
    gdi.GetDeviceCaps.argtypes = [wintypes.HDC, ctypes.c_int]
    dc = user.GetDC(None)
    try:
        return gdi.GetDeviceCaps(dc, 118), gdi.GetDeviceCaps(dc, 117)      # DESKTOPHORZRES, DESKTOPVERTRES
    finally:
        user.ReleaseDC(None, dc)


def read_pc():
    """{card, vram, ram, screen}: GB and pixels; None for what Windows doesn't say."""
    pc = {"card": "", "vram": None, "ram": None, "screen": None}
    if os.name != "nt":
        return pc
    try:
        cards = _dxgi_cards()
        if cards:
            pc["card"], size = max(cards, key=lambda c: c[1])
            pc["vram"] = size / GB
    except Exception:
        pass
    try:
        pc["ram"] = _ram() / GB or None
        pc["screen"] = _screen()
    except Exception:
        pass
    return pc


# -- WoW ------------------------------------------------------------------
def read_wow(wow_dir):
    """WoW's graphics settings: {quality 0-10, size, scale}; None for what isn't there."""
    try:
        with open(os.path.join(wow_dir or "", "WTF", "Config.wtf"), encoding="utf-8", errors="replace") as f:
            found = {k.lower(): v for k, v in re.findall(r'^SET (\w+) "([^"]*)"', f.read(), re.M)}
    except OSError:
        return {"quality": None, "size": None, "scale": None}

    def number(key, low, high):
        try:
            v = float(found[key])
        except (KeyError, ValueError):
            return None
        return v if low <= v <= high else None

    size = re.fullmatch(r"(\d{3,5})x(\d{3,5})", found.get("gxwindowedresolution", ""))
    return {"quality": number("graphicsquality", 0, 10), "scale": number("renderscale", 0.3, 2),
            # maximized, WoW fills the screen whatever the window size was
            "size": tuple(map(int, size.groups())) if size and found.get("gxmaximize") != "1" else None}


def game_needs(wow, screen=None):
    """About how much graphics memory WoW and Windows use together, in GB. An estimate: the numbers are set so that it gives the
    3.9 GB measured at 1920x1200 on quality 7."""
    w, h = wow["size"] or screen or (1920, 1080)
    quality = 7 if wow["quality"] is None else wow["quality"]
    return 1.4 + 0.2 * quality + 0.5 * w * h * (wow["scale"] or 1) ** 2 / 1e6


# -- the advice -----------------------------------------------------------
def advise(pc, wow, models=None):
    """{model: name or None, playing: may it work beside the game, facts: what was found, why: the reason,
    models: the tested ones, each with fits: "play", "logout" (on the graphics card, with WoW closed), "slow" (no card) or "no"}"""
    models = MODELS if models is None else models
    vram, ram = pc["vram"], pc["ram"]
    facts = []
    if pc["card"]:
        facts.append(pc["card"] + (f" ({vram:.0f} GB)" if vram >= 1 else ""))
    if ram:
        facts.append(f"{ram:.0f} GB RAM")
    w, h = wow["size"] or pc["screen"] or (0, 0)
    if w:
        q = wow["quality"]
        facts.append(f"WoW at {w}x{h}" + ("" if q is None else f", {'low' if q <= 3 else 'medium' if q <= 6 else 'high'} graphics"))

    known = vram is not None and ram is not None
    left = vram - game_needs(wow, pc["screen"]) if known else 0

    def fits(m):
        if not known:
            return "logout"
        if ram < MIN_RAM:
            return "no"
        need = m["gpu"] + SPARE
        return "play" if need <= left else "logout" if need <= vram else "slow" if ram >= m["ram"] else "no"

    rows = [dict(m, fits=fits(m)) for m in models]
    best = next((m for how in ("play", "logout", "slow") for m in rows if m["fits"] == how), None)
    if not known:
        why = "Windows didn't say enough about this PC, so this is the careful choice."
    elif not best:
        why = "This PC is too small for the models that work well here. Everything else works without one."
    elif best["fits"] == "play":
        why = (f"WoW leaves about {left:.0f} GB of graphics memory free, and {best['name']} needs about {best['gpu']:.0f} GB, so it can "
               "work while you play.")
    elif best["fits"] == "logout":
        why = (f"{best['name']} fits on your graphics card, but not beside WoW: it needs about {best['gpu']:.0f} GB and WoW leaves about "
               f"{max(0, left):.0f}. So it works after you log out.")
    else:
        why = f"Your graphics card is too small for {best['name']}, so the processor runs it: slowly, and only after you log out."
    return {"model": best and best["name"], "playing": bool(best) and best["fits"] == "play", "facts": ", ".join(facts), "why": why,
            "models": rows}


def advice_for(wow_dir):
    return advise(read_pc(), read_wow(wow_dir))


def text(advice):
    """The recommendation in words, for setup and Settings."""
    head = f"Recommended for this PC: {advice['model']}." if advice["model"] else "Recommended for this PC: no AI model."
    return (f"This PC: {advice['facts']}.\n" if advice["facts"] else "") + f"{head} {advice['why']}"


FITS = {"play": "can work while you play", "logout": "only after you log out", "slow": "slow on this PC", "no": "too big for this PC"}


def row_text(m, recommended=False):
    """One model of the list, with who makes it, so the player can choose."""
    return (f"{m['name']}, by {m['maker']} ({m['download']:.1f} GB): {FITS[m['fits']]}" + (" (recommended)" if recommended else ""))


def same(a, b):
    return a.removesuffix(":latest") == b.removesuffix(":latest")


def _parts(settings, advice):
    """{part: "play" or "logout"} as recommended. A part the player turned off stays off."""
    when = "play" if advice["playing"] else "logout"
    return {p: when for p, allowed in LLM_PARTS.items() if when in allowed and settings.llm_when(p) != "off"}


def in_use(settings, advice):
    if not advice["model"]:
        return not settings.llm["enabled"]
    return same(settings.llm["model"], advice["model"]) and all(
        settings.llm_when(p) == when for p, when in _parts(settings, advice).items())


def use(settings, advice):
    """Put the recommendation into the settings (the caller saves). Only ever turns the LLM off, never on."""
    if not advice["model"]:
        settings.llm["enabled"] = False
        return
    if not same(settings.llm["model"], advice["model"]):
        settings.llm["model"] = advice["model"]
    settings.llm["parts"] = {**(settings.llm.get("parts") or {}), **_parts(settings, advice)}
