"""Addon checkup: finds addons that do the same job at the same time, and says which one to turn off. It only reads.

An addon's name says little: big ones like EnhanceQoL can do nearly everything, with most of it off. So an addon only
counts for a job when its saved settings say that part is on. The settings and defaults below were read from the
addons' own code. If settings can't be read, the addon is left out: better to miss an overlap than to invent one."""
import os
import re

from . import paths

FOREVER = re.compile(r"\b160\d\d\b")
ALL = "Turn {name} off in the AddOns list at character select."


class Part:
    """One addon doing a job. on: does it, given a function that reads its settings (None: it always does).
    also: folders of its own parts that must be on too. how: where to turn just this off."""

    def __init__(self, folder, name=None, on=None, how=ALL, also=()):
        self.folder, self.name, self.on, self.also = folder, name or folder, on, also
        self.how = how.format(name=self.name)


class Unknown(Exception):
    """The settings can't be read, or it isn't clear which ones the character uses."""


def _at(d, *keys, default=None):
    """d[a][b]..., or default where the addon hasn't saved it (addons leave out what's still at its default)."""
    for k in keys:
        d = d.get(k) if isinstance(d, dict) else None
        if d is None:
            return default
    return d


def _eqol(key, also="", *more):
    return dict(folder="EnhanceQoL", name="EnhanceQoL", also=(also,) if also else (),
                on=lambda s: all(_at(s.profile("EnhanceQoLDB"), k) is True for k in (key, *more)))


def _plumber(*keys):
    return lambda s: any(_at(s("PlumberDB"), k) is True for k in keys)


def _tomtom(s):
    p = s.profile("TomTomDB")
    return any(_at(p, "mapcoords", k, default=True) for k in ("playerenable", "cursorenable"))


def _openmap(s, key="enabled"):
    m = _at(s("OpenMapDB"), "worldmap", default={})
    return bool(_at(m, "enabled", default=True) and _at(m, key, default=True))


def _moveany(s):
    profs = _at(s("MATAB"), "PROFILES", default={})
    if len(profs) > 1:
        raise Unknown  # which one a character uses is saved elsewhere
    return any(_at(p, "ELES", "OPTIONS", "MOVEFRAMES", "ENABLED", default=True) for p in profs.values()) or not profs


def _eqol_frames(s):
    frames = _at(s.profile("EnhanceQoLDB"), "ufFrames", default={})
    return any(_at(frames, k, "enabled") is True for k in ("player", "target"))


def _questie(*keys):
    return lambda s: any(_at(s.profile("QuestieConfig"), *k) is True for k in keys)


def _guide_arrow(s):
    """Idiot Leveling's arrow to the next stop, on for this character. It is saved under the character's id."""
    db, guid = s("IdiotPrepDB"), s.guid()
    if not guid:
        raise Unknown
    return _at(db, "guide", default=True) is not False and _at(db, "guides", guid, "arrow") is True


# (id, title, what the player notices, addons). The first addon in the list that does the job is the one to keep: the
# one made for it comes before one that does it on the side.
JOBS = (
    ("map-coords", "Coordinates on the world map", "The same numbers show more than once on your map.", (
        Part("OpenMap", on=lambda s: _openmap(s, "coords"), how="In OpenMap's map options, turn off Coordinates."),
        Part("TomTom", on=_tomtom, how="In TomTom's options, under World Map, turn off player and cursor coordinates."),
        Part("Questie", on=lambda s: _at(s.profile("QuestieConfig"), "mapCoordinatesEnabled", default=True),
             how="In Questie's options, under General, turn off Show Map Coordinates."))),
    ("world-map", "World map", "Each changes the map window, so they can fight over its size and zoom.", (
        Part("OpenMap", on=_openmap), Part("Mapster"), Part("Magnify"))),
    ("bags", "Bags", "Each replaces your bags, so two bag windows can open.", (
        Part("Baganator"), Part("Bagnon"), Part("BetterBags"), Part("AdiBags"), Part("ArkInventory"),
        Part(**_eqol("enableBagsModule", "EnhanceQoLBags"), how="In EnhanceQoL, turn off Enable Bags."))),
    ("ah-tooltips", "Auction prices in item tooltips", "Items show two auction prices, which may not match.", (
        Part("Auctionator", on=lambda s: _at(s("AUCTIONATOR_CONFIG"), "auction_tooltips", default=True),
             how="In Auctionator's options, turn off auction prices in tooltips."),
        Part("EnhanceQoL", also=("EnhanceQoLVendor",), on=lambda s: (
            _at(s.profile("EnhanceQoLDB"), "vendorAuctionSales") is True
            and _at(s.profile("EnhanceQoLDB"), "vendorAuctionPriceTooltip", default=True)),
            how="In EnhanceQoL, under Auction Sales, turn off AH prices in item tooltips."))),
    ("tooltips", "Tooltip style", "Each restyles tooltips, so the look can flicker or mix.", (
        Part("PrettyTooltip", on=lambda s: _at(s("PrettyTooltipDB"), "layout", default="pretty") != "blizzard"),
        Part("TipTac"), Part("TinyTooltip"),
        Part("BetterBlizzFrames", on=lambda s: _at(s("BetterBlizzFramesDB"), "colorTooltips") is True,
             how="In BetterBlizzFrames, turn off Tooltip Tweaks."))),
    ("unit-frames", "Player and target frames",
     "One replaces the game's frames, so what the other does to them is wasted or shows twice.", (
         Part("ShadowedUnitFrames"), Part("PitBull4"),
         Part("EnhanceQoL", also=("EnhanceQoLUnitFrames",), on=_eqol_frames,
              how="In EnhanceQoL, turn off its player and target frames."),
         Part("BetterBlizzFrames"))),
    ("boss-mods", "Boss warnings", "Every warning and sound comes twice.", (
        Part("BigWigs"), Part("DBM-Core", "Deadly Boss Mods"))),
    ("meters", "Damage meter", "Two meters count the same fights.", (
        Part("Details"), Part("Skada"), Part("Recount"),
        Part(**_eqol("damageMeterEnabled", "EnhanceQoLDamageMeter"),
             how="In EnhanceQoL, turn off Enable Damage Meter."))),
    ("flight", "Flight timer", "Two timers show on every flight.", (
        Part("InFlight"),
        Part("EnhanceQoL", also=("EnhanceQoLFlightTimer",),
             on=lambda s: _at(s.profile("EnhanceQoLDB"), "flightTimer", "enabled") is True,
             how="In EnhanceQoL, turn off Flight Timer."))),
    ("move-windows", "Moving the game's windows", "Each puts windows where it wants, so they can jump back.", (
        Part("MoveAny", on=_moveany, how="In MoveAny, turn off Move Windows."), Part("BlizzMove"),
        Part("EnhanceQoL", also=("EnhanceQoLMover",), on=lambda s: _at(s("EnhanceQoLMoverDB"), "enabled") is True,
             how="In EnhanceQoL, turn off Enable moving."))),
    ("bars", "Action bars", "Two addons place the same buttons.", (Part("Bartender4"), Part("Dominos"))),
    ("nameplates", "Nameplates", "Each restyles the same nameplates.", (
        Part("Plater"), Part("Platynator"), Part("Kui_Nameplates", "Kui Nameplates"),
        Part("TidyPlates_ThreatPlates", "Threat Plates"))),
    ("quest-plates", "Quest icons on nameplates", "Quest mobs get two icons.", (
        Part("Questie", on=lambda s: _at(s.profile("QuestieConfig"), "nameplateEnabled", default=True),
             how="In Questie's options, under Nameplates, turn off the nameplate icons."),
        Part("Plumber", on=_plumber("NameplateQuest"), how="In Plumber, turn off Nameplate: Quest Indicator."),
        Part(**_eqol("nameplateQuestMarkers"), how="In EnhanceQoL, turn off Show quest icons."))),
    # not Questie: Idiot Leveling already hides its icon while its own shows
    ("quest-plates-own", "Quest icons on nameplates", "Quest mobs get two icons.", (
        Part("IdiotLeveling", "Idiot Leveling", on=lambda s: _at(s("IdiotPrepDB"), "marks", "questIcons", default=True)),
        Part("Plumber", on=_plumber("NameplateQuest"), how="In Plumber, turn off Nameplate: Quest Indicator."),
        Part(**_eqol("nameplateQuestMarkers"), how="In EnhanceQoL, turn off Show quest icons."))),
    ("quest-arrow", "TomTom's arrow", "Both set it, so it keeps leaving your guide's next stop for another quest.", (
        Part("IdiotLeveling", "Idiot Leveling", also=("TomTom",), on=_guide_arrow),
        Part("QuestieAutomaticArrow", "Questie Automatic Arrow", also=("Questie", "TomTom"),
             on=lambda s: _at(s.own("QuestieAutomaticArrowDB"), "enabled", default=True),
             how="Type /qaa off in game on each character that uses the guide. /qaa on brings it back."))),
    ("auto-quests", "Accepting and turning in quests", "Both click through quests, so you can miss text or a choice.", (
        Part("Questie", on=_questie(("autocomplete",), ("autoAccept", "enabled")),
             how="In Questie's options, under Auto, turn off auto accept and auto complete."),
        Part(**_eqol("autoChooseQuest"), how="In EnhanceQoL, turn off Automatically accept and complete Quests."))),
    ("fast-loot", "Fast looting", "They grab the same loot at once.", (
        Part("Plumber", on=_plumber("FastLoot", "LootUI"), how="In Plumber, turn off Fast Loot and its loot window."),
        Part("BetterBlizzFrames", on=lambda s: _at(s("BetterBlizzFramesDB"), "fastLoot") is True,
             how="In BetterBlizzFrames, turn off Fast Loot."),
        Part(**_eqol("autoQuickLoot"), how="In EnhanceQoL, turn off Quick loot items."))),
    ("sell-junk", "Selling junk", "Both sell at vendors, and one may sell what you told the other to keep.", (
        Part("Scrap", on=lambda s: _at(s("Scrap2Account"), "tags", 5, "auto") is True,
             how="In Scrap, turn off Auto Sell."),
        Part(**_eqol("sellAllJunk", "EnhanceQoLVendor"),
             how="In EnhanceQoL, turn off Automatically sell all junk items."))),
    ("range", "Range to your target", "The distance shows twice.", (
        Part("RangeDisplay"), Part(**_eqol("rangeDisplayEnabled"), how="In EnhanceQoL, turn off Enable range display."))),
    ("chat", "Chat windows", "Each restyles the chat windows.", (
        Part("Prat-3.0", "Prat"), Part("Chattynator"), Part("Glass"),
        Part(**_eqol("chatPrototypeEnabled", "EnhanceQoLChatSocial"), how="In EnhanceQoL, turn off Enable EnhanceQoL chat."))),
)


class Saved:
    """One addon's saved settings, as one character uses them. Call it with a variable's name."""

    def __init__(self, folder, char, cache):
        self.folder, self.char, self.cache = folder, char, cache

    def __call__(self, var, folder=None):
        return self._get(self.char["account_dir"], folder or self.folder, var)

    def own(self, var):
        """For addons that save per character instead of per account."""
        return self._get(self.char["dir"], self.folder, var)

    def guid(self):
        """The character's id, which Questie keeps next to the name. None if it isn't known."""
        chars = _at(self("QuestieConfig", "Questie"), "char", default={})
        return next((_at(c, "guid") for name, c in chars.items() if _plain(name) in self.char["keys"]), None)

    def _get(self, base, folder, var):
        path = os.path.join(base, "SavedVariables", folder + ".lua")
        if (path, var) not in self.cache:
            self.cache[path, var] = _read(path, var)
        got = self.cache[path, var]
        if got is Unknown:
            raise Unknown
        return got

    def profile(self, var):
        """The profile the character uses, for addons that keep several."""
        db = self(var)
        keys, profs = _at(db, "profileKeys", default={}), _at(db, "profiles", default={})
        name = next((v for k, v in keys.items() if _plain(k) in self.char["keys"]), None)
        if name is None:  # saved under an id instead of the name: fine if everyone uses the same one
            used = set(keys.values())
            if len(used) > 1:
                raise Unknown
            name = used.pop() if used else "Default"
        return profs.get(name) or {}


def _plain(name):
    return re.sub(r"[\s\-]+", " ", str(name)).strip().lower()


def _read(path, var):
    """The variable's value; {} if it was never saved; Unknown if the file can't be read."""
    from ..vendor.trainer_core import LuaReader
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
    except FileNotFoundError:
        return {}
    except OSError:
        return Unknown
    m = re.search(rf"^{re.escape(var)}\s*=\s*", text, re.M)
    if not m:
        return {}
    r = LuaReader(text)
    r.i = m.end()
    try:
        v = r.value()
    except (ValueError, IndexError, RecursionError):
        return Unknown
    if isinstance(v, list):
        v = {i + 1: x for i, x in enumerate(v)}
    return v if isinstance(v, dict) else {}


def characters(wow_dir, account=""):
    """The characters with a saved addon list: name, account folder, and the addons turned off for them."""
    out = []
    for acc in [account] if account else paths.accounts(wow_dir):
        base = os.path.join(wow_dir, "WTF", "Account", acc)
        for realm in _dirs(base):
            for name in _dirs(os.path.join(base, realm)):
                try:
                    with open(os.path.join(base, realm, name, "AddOns.txt"), encoding="utf-8-sig", errors="replace") as f:
                        lines = [ln.rpartition(":") for ln in f]
                except OSError:
                    continue
                out.append({"name": name.replace("-", " "), "account_dir": base,
                            "dir": os.path.join(base, realm, name),
                            "keys": {_plain(name), _plain(f"{name} {realm}")},
                            "off": {a.strip().lower() for a, _, st in lines if st.strip().lower() == "disabled"}})
    return out


def _dirs(path):
    try:
        return sorted(e.name for e in os.scandir(path) if e.is_dir())
    except OSError:
        return []


def installed(wow_dir):
    """The addon folders the game can load, lower case. Old ones only count if "Load out of date AddOns" is on."""
    base = os.path.join(wow_dir, "Interface", "AddOns")
    try:
        with open(os.path.join(wow_dir, "WTF", "Config.wtf"), encoding="utf-8", errors="replace") as f:
            any_version = re.search(r'^SET checkAddonVersion "0"', f.read(), re.M | re.I) is not None
    except OSError:
        any_version = False
    wanted = {f.lower() for _, _, _, parts in JOBS for p in parts for f in (p.folder, *p.also)}
    return {d.lower() for d in _dirs(base) if d.lower() in wanted and _loads(os.path.join(base, d), any_version)}


def _loads(folder, any_version):
    try:
        tocs = [e.path for e in os.scandir(folder) if e.name.lower().endswith(".toc")]
        if any_version or not tocs:
            return bool(tocs)
        for path in tocs:
            with open(path, encoding="utf-8-sig", errors="replace") as f:
                if any(FOREVER.search(ln) for ln in f if re.match(r"\s*##\s*Interface", ln)):
                    return True
    except OSError:
        pass
    return False


def _doing(part, have, char, cache):
    if any(f.lower() not in have or f.lower() in char["off"] for f in (part.folder, *part.also)):
        return False
    try:
        return part.on is None or bool(part.on(Saved(part.folder, char, cache)))
    except (Unknown, AttributeError, TypeError):
        return False


def check(wow_dir, account=""):
    """What overlaps: [{id, title, what, keep, off: [(addon, how to turn it off)], chars: [names, or [] for all]}].
    None if there's no character to check yet."""
    chars = characters(wow_dir, account) if wow_dir else []
    if not chars:
        return None
    have, cache, out = installed(wow_dir), {}, []
    for jid, title, what, parts in JOBS:
        groups = {}
        for c in chars:
            on = tuple(p for p in parts if _doing(p, have, c, cache))
            if len(on) > 1:
                groups.setdefault(on, []).append(c["name"])
        for on, names in groups.items():
            out.append({"id": ":".join([jid, *(p.folder for p in on)]), "title": title, "what": what,
                        "keep": on[0].name, "off": [(p.name, p.how) for p in on[1:]],
                        "chars": [] if len(names) == len(chars) else names})
    return out


def stamp(wow_dir, account=""):
    """Changes when the game has saved addon settings again, or an addon was added or removed."""
    seen = [os.path.join(wow_dir, "Interface", "AddOns"), os.path.join(wow_dir, "WTF", "Config.wtf")]
    folders = {p.folder for _, _, _, parts in JOBS for p in parts}
    for acc in [account] if account else paths.accounts(wow_dir):
        base = os.path.join(wow_dir, "WTF", "Account", acc)
        seen += [os.path.join(base, "SavedVariables", f + ".lua") for f in sorted(folders)]
        for char in (os.path.join(base, r, n) for r in _dirs(base) for n in _dirs(os.path.join(base, r))):
            seen += [os.path.join(char, "AddOns.txt"), os.path.join(char, "SavedVariables", "QuestieAutomaticArrow.lua")]
    out = []
    for path in seen:
        try:
            out.append((path, os.path.getmtime(path)))
        except OSError:
            pass
    return out
