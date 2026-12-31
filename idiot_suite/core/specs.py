"""Which local AI model suits this PC, and whether it can work beside the game.

Reads the graphics card, its memory and the RAM from Windows, and WoW's graphics settings from WTF\\Config.wtf (never changed).
Nothing is measured or sent anywhere. What WoW uses is an estimate, so the texts say "about".
"""
import os
import re

GB = 1 << 30
# Best first. Only models that did well in tests/try_*_llm.py belong here: the prompts are tuned for them.
# gpu: graphics memory while working, in GB. ram: what the PC needs to run it without a graphics card.
MODELS = [
    {"name": "phi4-mini", "gpu": 3.2, "ram": 16},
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
    """{model: name or None, playing: may it work beside the game, facts: what was found, why: the reason}"""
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

    def say(model, playing, why):
        return {"model": model, "playing": playing, "facts": ", ".join(facts), "why": why}

    if vram is None or ram is None:
        return say(models[0]["name"], False, "Windows didn't say enough about this PC, so this is the careful choice.")
    if ram < MIN_RAM:
        return say(None, False, "This PC has little memory for an AI model. Everything else works without one.")
    left = vram - game_needs(wow, pc["screen"])
    for m in models:
        if m["gpu"] + SPARE <= left:
            return say(m["name"], True, f"WoW leaves about {left:.0f} GB of graphics memory free, and {m['name']} needs about "
                                        f"{m['gpu']:.0f} GB, so it can work while you play.")
    for m in models:
        if m["gpu"] + SPARE <= vram:
            return say(m["name"], False, f"{m['name']} fits on your graphics card, but not beside WoW: it needs about {m['gpu']:.0f} GB "
                                         f"and WoW leaves about {max(0, left):.0f}. So it works after you log out.")
    for m in models:
        if ram >= m["ram"]:
            return say(m["name"], False, f"Your graphics card is too small for {m['name']}, so the processor runs it: slowly, and only "
                                         "after you log out.")
    return say(None, False, "This PC is too small for an AI model that works well here. Everything else works without one.")


def advice_for(wow_dir):
    return advise(read_pc(), read_wow(wow_dir))


def text(advice):
    """The recommendation in words, for setup and Settings."""
    head = f"Recommended for this PC: {advice['model']}." if advice["model"] else "Recommended for this PC: no AI model."
    return (f"This PC: {advice['facts']}.\n" if advice["facts"] else "") + f"{head} {advice['why']}"


def _same(a, b):
    return a.removesuffix(":latest") == b.removesuffix(":latest")


def in_use(settings, advice):
    if not advice["model"]:
        return not settings.llm["enabled"]
    return _same(settings.llm["model"], advice["model"])


def use(settings, advice):
    """Put the recommendation into the settings (the caller saves). Only ever turns the LLM off, never on."""
    if not advice["model"]:
        settings.llm["enabled"] = False
    elif not _same(settings.llm["model"], advice["model"]):
        settings.llm["model"] = advice["model"]
