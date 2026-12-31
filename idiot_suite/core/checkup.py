"""Addon checkup: finds addons that do the same job at the same time, and says which one to turn off. It only reads;
checkup_fix.py makes the changes the player agreed to.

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
    also: folders of its own parts that must be on too. how: where to turn just this off. fix: the settings that do so
    (without them, and without a "how" of its own, the whole addon is turned off)."""

    def __init__(self, folder, name=None, on=None, how=ALL, also=(), fix=()):
        self.folder, self.name, self.on, self.also, self.fix = folder, name or folder, on, also, fix
        self.whole = how is ALL
        self.how = how.format(name=self.name)


class Switch:
    """One on/off setting. where: "account", "profile" (an addon that keeps several) or "own" (per character).
    default: what it is while the addon hasn't saved it."""

    def __init__(self, label, var, *keys, where="account", default=False):
        self.label, self.var, self.keys, self.where, self.default = label, var, keys, where, default


class Unknown(Exception):
    """The settings can't be read, or it isn't clear which ones the character uses."""


def _at(d, *keys, default=None):
    """d[a][b]..., or default where the addon hasn't saved it (addons leave out what's still at its default)."""
    for k in keys:
        if isinstance(d, list) and isinstance(k, int):  # the game writes 1, 2, 3... without their numbers
            d = d[k - 1] if 0 < k <= len(d) else None
            if d is not None:
                continue
        d = d.get(k) if isinstance(d, dict) else None
        if d is None:
            return default
    return d


def _eqol(key, label, also=""):
    return dict(folder="EnhanceQoL", name="EnhanceQoL", also=(also,) if also else (), fix=(_eqol_switch(label, key),),
                on=lambda s: _at(s.profile("EnhanceQoLDB"), key) is True)


def _eqol_switch(label, *keys, default=False):
    return Switch(label, "EnhanceQoLDB", *keys, where="profile", default=default)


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


def _full_bags(s):
    """Idiot Gear's selling tips and their window for full bags. It saves both as soon as it has them."""
    tips = _at(s("IdiotCheckGearDB"), "bagAdvice", default={})
    return _at(tips, "on") is True and _at(tips, "full") is True


# (id, title, what the player notices, addons). The first addon in the list that does the job is the one to keep: the
# one made for it comes before one that does it on the side.
JOBS = (
    ("map-coords", "Coordinates on the world map", "The same numbers show more than once on your map.", (
        Part("OpenMap", on=lambda s: _openmap(s, "coords"), how="In OpenMap's map options, turn off Coordinates."),
        Part("TomTom", on=_tomtom, how="In TomTom's options, under World Map, turn off player and cursor coordinates.",
             fix=(Switch("Your coordinates on the world map", "TomTomDB", "mapcoords", "playerenable",
                         where="profile", default=True),
                  Switch("Cursor coordinates on the world map", "TomTomDB", "mapcoords", "cursorenable", where="profile",
                         default=True))),
        Part("Questie", on=lambda s: _at(s.profile("QuestieConfig"), "mapCoordinatesEnabled", default=True),
             how="In Questie's options, under General, turn off Show Map Coordinates.",
             fix=(Switch("Show Map Coordinates", "QuestieConfig", "mapCoordinatesEnabled", where="profile", default=True),)))),
    ("world-map", "World map", "Each changes the map window, so they can fight over its size and zoom.", (
        Part("OpenMap", on=_openmap), Part("Mapster"), Part("Magnify"))),
    ("bags", "Bags", "Each replaces your bags, so two bag windows can open.", (
        Part("Baganator"), Part("Bagnon"), Part("BetterBags"), Part("AdiBags"), Part("ArkInventory"),
        Part(**_eqol("enableBagsModule", "Enable Bags", "EnhanceQoLBags"), how="In EnhanceQoL, turn off Enable Bags."))),
    ("ah-tooltips", "Auction prices in item tooltips", "Items show two auction prices, which may not match.", (
        Part("Auctionator", on=lambda s: _at(s("AUCTIONATOR_CONFIG"), "auction_tooltips", default=True),
             how="In Auctionator's options, turn off auction prices in tooltips."),
        Part("EnhanceQoL", also=("EnhanceQoLVendor",), on=lambda s: (
            _at(s.profile("EnhanceQoLDB"), "vendorAuctionSales") is True
            and _at(s.profile("EnhanceQoLDB"), "vendorAuctionPriceTooltip", default=True)),
            how="In EnhanceQoL, under Auction Sales, turn off AH prices in item tooltips.",
            fix=(_eqol_switch("AH prices in item tooltips", "vendorAuctionPriceTooltip", default=True),)))),
    ("tooltips", "Tooltip style", "Each restyles tooltips, so the look can flicker or mix.", (
        Part("PrettyTooltip", on=lambda s: _at(s("PrettyTooltipDB"), "layout", default="pretty") != "blizzard"),
        Part("TipTac"), Part("TinyTooltip"),
        Part("BetterBlizzFrames", on=lambda s: _at(s("BetterBlizzFramesDB"), "colorTooltips") is True,
             how="In BetterBlizzFrames, turn off Tooltip Tweaks.",
             fix=(Switch("Tooltip Tweaks", "BetterBlizzFramesDB", "colorTooltips"),)))),
    ("unit-frames", "Player and target frames",
     "One replaces the game's frames, so what the other does to them is wasted or shows twice.", (
         Part("ShadowedUnitFrames"), Part("PitBull4"),
         Part("EnhanceQoL", also=("EnhanceQoLUnitFrames",), on=_eqol_frames,
              how="In EnhanceQoL, turn off its player and target frames.",
              fix=(_eqol_switch("Player frame", "ufFrames", "player", "enabled"),
                   _eqol_switch("Target frame", "ufFrames", "target", "enabled"))),
         Part("BetterBlizzFrames"))),
    ("boss-mods", "Boss warnings", "Every warning and sound comes twice.", (
        Part("BigWigs"), Part("DBM-Core", "Deadly Boss Mods"))),
    ("meters", "Damage meter", "Two meters count the same fights.", (
        Part("Details"), Part("Skada"), Part("Recount"),
        Part(**_eqol("damageMeterEnabled", "Enable Damage Meter", "EnhanceQoLDamageMeter"),
             how="In EnhanceQoL, turn off Enable Damage Meter."))),
    ("flight", "Flight timer", "Two timers show on every flight.", (
        Part("InFlight"),
        Part("EnhanceQoL", also=("EnhanceQoLFlightTimer",),
             on=lambda s: _at(s.profile("EnhanceQoLDB"), "flightTimer", "enabled") is True,
             how="In EnhanceQoL, turn off Flight Timer.",
             fix=(_eqol_switch("Flight Timer", "flightTimer", "enabled"),)))),
    ("move-windows", "Moving the game's windows", "Each puts windows where it wants, so they can jump back.", (
        Part("MoveAny", on=_moveany, how="In MoveAny, turn off Move Windows."), Part("BlizzMove"),
        Part("EnhanceQoL", also=("EnhanceQoLMover",), on=lambda s: _at(s("EnhanceQoLMoverDB"), "enabled") is True,
             how="In EnhanceQoL, turn off Enable moving.",
             fix=(Switch("Enable moving", "EnhanceQoLMoverDB", "enabled"),)))),
    ("bars", "Action bars", "Two addons place the same buttons.", (Part("Bartender4"), Part("Dominos"))),
    ("nameplates", "Nameplates", "Each restyles the same nameplates.", (
        Part("Plater"), Part("Platynator"), Part("Kui_Nameplates", "Kui Nameplates"),
        Part("TidyPlates_ThreatPlates", "Threat Plates"))),
    ("quest-plates", "Quest icons on nameplates", "Quest mobs get two icons.", (
        Part("Questie", on=lambda s: _at(s.profile("QuestieConfig"), "nameplateEnabled", default=True),
             how="In Questie's options, under Nameplates, turn off the nameplate icons."),
        Part("Plumber", on=_plumber("NameplateQuest"), how="In Plumber, turn off Nameplate: Quest Indicator.",
             fix=(Switch("Nameplate: Quest Indicator", "PlumberDB", "NameplateQuest"),)),
        Part(**_eqol("nameplateQuestMarkers", "Show quest icons"), how="In EnhanceQoL, turn off Show quest icons."))),
    # not Questie: Idiot Leveling already hides its icon while its own shows
    ("quest-plates-own", "Quest icons on nameplates", "Quest mobs get two icons.", (
        Part("IdiotLeveling", "Idiot Leveling", on=lambda s: _at(s("IdiotPrepDB"), "marks", "questIcons", default=True)),
        Part("Plumber", on=_plumber("NameplateQuest"), how="In Plumber, turn off Nameplate: Quest Indicator.",
             fix=(Switch("Nameplate: Quest Indicator", "PlumberDB", "NameplateQuest"),)),
        Part(**_eqol("nameplateQuestMarkers", "Show quest icons"), how="In EnhanceQoL, turn off Show quest icons."))),
    ("quest-arrow", "TomTom's arrow", "Both set it, so it keeps leaving your guide's next stop for another quest.", (
        Part("IdiotLeveling", "Idiot Leveling", also=("TomTom",), on=_guide_arrow),
        Part("QuestieAutomaticArrow", "Questie Automatic Arrow", also=("Questie", "TomTom"),
             on=lambda s: _at(s.own("QuestieAutomaticArrowDB"), "enabled", default=True),
             how="Type /qaa off in game on each character that uses the guide. /qaa on brings it back.",
             fix=(Switch("The automatic arrow", "QuestieAutomaticArrowDB", "enabled", where="own", default=True),)))),
    ("auto-quests", "Accepting and turning in quests", "Both click through quests, so you can miss text or a choice.", (
        Part("Questie", on=_questie(("autocomplete",), ("autoAccept", "enabled")),
             how="In Questie's options, under Auto, turn off auto accept and auto complete."),
        Part(**_eqol("autoChooseQuest", "Automatically accept and complete Quests"),
             how="In EnhanceQoL, turn off Automatically accept and complete Quests."))),
    ("fast-loot", "Fast looting", "They grab the same loot at once.", (
        Part("Plumber", on=_plumber("FastLoot", "LootUI"), how="In Plumber, turn off Fast Loot and its loot window."),
        Part("BetterBlizzFrames", on=lambda s: _at(s("BetterBlizzFramesDB"), "fastLoot") is True,
             how="In BetterBlizzFrames, turn off Fast Loot.",
             fix=(Switch("Fast Loot", "BetterBlizzFramesDB", "fastLoot"),)),
        Part(**_eqol("autoQuickLoot", "Quick loot items"), how="In EnhanceQoL, turn off Quick loot items."))),
    ("sell-junk", "Selling junk", "Both sell at vendors, and one may sell what you told the other to keep.", (
        Part("Scrap", on=lambda s: _at(s("Scrap2Account"), "tags", 5, default={}) != {}
             and _at(s("Scrap2Account"), "tags", 5, "auto", default=True) is True,
             how="Type /scrap, right-click the Merchant tag and turn off Auto Sell."),
        Part(**_eqol("sellAllJunk", "Automatically sell all junk items", "EnhanceQoLVendor"),
             how="In EnhanceQoL, turn off Automatically sell all junk items."))),
    ("bags-full", "The window for full bags", "Idiot Gear offers the least valuable thing that isn't needed for a quest or an "
     "alt, but its window stays away while Scrap's is on.", (
         Part("IdiotGear", "Idiot Gear", on=_full_bags),
         Part("Scrap", on=lambda s: _at(s("Scrap2Account"), "tags", 5, "autoClean") is True,
              how="Type /scrap, right-click the Merchant tag and turn off Cleanup Prompts.", fix=(Switch("Cleanup Prompts (Merchant tag)", "Scrap2Account", "tags", 5, "autoClean"),)))),
    ("range", "Range to your target", "The distance shows twice.", (
        Part("RangeDisplay"), Part(**_eqol("rangeDisplayEnabled", "Enable range display"),
                             how="In EnhanceQoL, turn off Enable range display."))),
    ("chat", "Chat windows", "Each restyles the chat windows.", (
        Part("Prat-3.0", "Prat"), Part("Chattynator"), Part("Glass"),
        Part(**_eqol("chatPrototypeEnabled", "Enable EnhanceQoL chat", "EnhanceQoLChatSocial"),
             how="In EnhanceQoL, turn off Enable EnhanceQoL chat."))),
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

    def path(self, where="account"):
        return os.path.join(self.char["dir" if where == "own" else "account_dir"], "SavedVariables", self.folder + ".lua")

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
        return _at(self(var), "profiles", self.profile_name(var), default={})

    def profile_name(self, var):
        keys = _at(self(var), "profileKeys", default={})
        name = next((v for k, v in keys.items() if _plain(k) in self.char["keys"]), None)
        if name is None:  # saved under an id instead of the name: fine if everyone uses the same one
            used = set(keys.values())
            if len(used) > 1:
                raise Unknown
            name = used.pop() if used else "Default"
        return name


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
    """What overlaps: [{id, title, what, keep, off: [(addon, how to turn it off)], chars: [names, or [] for all],
    fix: what the companion can do about it, see _plan}].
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
                groups.setdefault(on, []).append(c)
        for on, whose in groups.items():
            names = [c["name"] for c in whose]
            out.append({"id": ":".join([jid, *(p.folder for p in on)]), "title": title, "what": what,
                        "keep": on[0].name, "off": [(p.name, p.how) for p in on[1:]],
                        "chars": [] if len(names) == len(chars) else names,
                        "fix": _plan(parts, on, whose, chars, have, cache, wow_dir)})
    return out


def _plan(parts, on, whose, chars, have, cache, wow_dir):
    """What turning off all but the first addon comes down to:
    {changes: [{addon, what (None: the whole addon), chars: [who it's for], and where it is, for checkup_fix.py}],
     left: [(addon, how)] the ones only the player can turn off, notes: [what else the player should know]}"""
    changes, left, notes = [], [], []
    for part in on[1:]:
        mine = []
        if part.whole:
            for c in whose:
                mine.append({"addon": part.name, "what": None, "chars": [c["name"]], "folder": part.folder,
                             "path": os.path.join(c["dir"], "AddOns.txt")})
            others = needed_by(wow_dir, part.folder)
            if others:
                notes.append(f"{', '.join(others)} can't run without {part.name}, so that stops too.")
        for sw in part.fix:
            seen = {}
            for c in whose:
                ch = _change(part, sw, c, cache)
                if ch and (ch["path"], *ch["keys"]) not in seen:
                    seen[ch["path"], *ch["keys"]] = ch
                    ch["chars"] = [o["name"] for o in chars if (_change(part, sw, o, cache) or {}).get("path") == ch["path"]
                                   and _change(part, sw, o, cache)["keys"] == ch["keys"]]
            mine += seen.values()
        if any(not os.path.isfile(ch["path"]) for ch in mine):
            mine = []
        if {c["name"] for c in whose} - {n for ch in mine for n in ch["chars"]}:
            left.append((part.name, part.how))      # for at least one character it's still up to the player
        changes += mine
    # a setting can be shared with a character on which nothing else does the job
    for c in chars:
        off = {ch["addon"] for ch in changes if c["name"] in ch["chars"]}
        now = {p.name for p in parts if _doing(p, have, c, cache)}
        if off & now and not now - off:
            notes.append(f"{c['name']} shares the {' and '.join(sorted(off & now))} setting but doesn't use {on[0].name} for "
                         "this, so there it will be gone completely.")
    return {"changes": changes, "left": left, "notes": notes}


def _change(part, sw, char, cache):
    """Turning one setting off for a character. None if it's off already, or can't be told."""
    s = Saved(part.folder, char, cache)
    try:
        if sw.where == "profile":
            keys = ["profiles", s.profile_name(sw.var), *sw.keys]
        else:
            keys = list(sw.keys)
        db = s.own(sw.var) if sw.where == "own" else s(sw.var)
    except (Unknown, AttributeError, TypeError):
        return None
    if not db or _at(db, *keys, default=sw.default) is not True:
        return None
    return {"addon": part.name, "what": sw.label, "path": s.path(sw.where), "var": sw.var, "keys": keys,
            "create": sw.where == "profile"}


def needed_by(wow_dir, folder):
    """Titles of the installed addons that can't load without this one."""
    base, out = os.path.join(wow_dir, "Interface", "AddOns"), set()
    for d in _dirs(base):
        try:
            tocs = [e.path for e in os.scandir(os.path.join(base, d)) if e.name.lower().endswith(".toc")]
            for path in tocs:
                with open(path, encoding="utf-8-sig", errors="replace") as f:
                    for ln in f:
                        m = re.match(r"\s*##\s*(?:RequiredDeps|Dep\w*)\s*:(.*)", ln, re.I)
                        if m and folder.lower() in [x.strip().lower() for x in m.group(1).split(",")]:
                            out.add(d)
        except OSError:
            pass
    return sorted(out)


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
