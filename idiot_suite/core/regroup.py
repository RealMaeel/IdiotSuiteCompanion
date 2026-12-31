"""Moves the seven earlier addons into the five they were regrouped into, with their saved data.

The new addons keep the saved variables' names, so moving saved data only means putting the old files' text together
in a file with the new addon's name. Everything is copied to a backup first. The old files stay in WTF, where the game
no longer looks at them, and the old addon folders end up in the backup.

It only works while WoW is closed: the game writes saved data when it closes, and loads addons when it starts."""
import glob
import os
import shutil
import time

from . import paths, wowproc

# new addon -> (old addon, its part's folder in the new one, files the companion wrote there)
PARTS = {
    "IdiotChat": (("IdiotFilter", "Filter", ("LearnedModel.lua", "IdiotFilter_Report.md", "Synced.lua")),
                  ("IdiotFilter_Notes", "Notes", ("Synced.lua",))),
    "IdiotCombat": (("IdiotCheck_Range", "Range", ()),
                    ("IdiotCheck_MobStats", "MobStats", ("MobStatsLearned.lua",))),
    "IdiotGear": (("IdiotCheck_Gear", "", ("GearWeights.lua",)),),
    "IdiotLeveling": (("IdiotPrep", "", ()),),
    "IdiotProfessions": (("IdiotStash", "", ()),),
}
TITLES = {"IdiotFilter": "Idiot Filter", "IdiotFilter_Notes": "Idiot Filter Notes",
          "IdiotCheck_Range": "Idiot Check - Range", "IdiotCheck_MobStats": "Idiot Check - Mob Stats",
          "IdiotCheck_Gear": "Idiot Check - Gear", "IdiotPrep": "Idiot Prep", "IdiotStash": "Idiot Stash"}
# its quest icons are part of Idiot Leveling now
ALSO = {"IdiotLeveling": ("IdiotCheck_MobStats",)}

# A part the player didn't have starts turned off: old addon -> (its saved variable, what to call it, the settings).
OFF = {
    "IdiotFilter": ("IdiotFilterDB", "the chat filter", {"parts": ("filter",)}),
    "IdiotFilter_Notes": ("IdiotFilterNotesDB", "player notes", {"parts": ("notes",)}),
    "IdiotCheck_Range": ("IdiotCheckRangeDB", "range bars and buff reminders",
                         {"range": ("enabled",), "reminders": ("enabled",)}),
    "IdiotCheck_MobStats": ("IdiotCheckMobStatsDB", "Mob Stats", {"settings": ("enabled", "autoCombatLog", "recordBags")}),
}
QUEST_ICONS_OFF = ("IdiotPrepDB", "quest icons", {"marks": ("questIcons",)})

MARK = b"-- Put together by the Idiot Suite Companion; the game writes this file anew.\n"
ASIDE = ".isc-old"  # the game doesn't load a folder with this name


def _source(base, old):
    """Where an old addon is: in place, or set aside by a move that was cut off."""
    for path in (os.path.join(base, old), os.path.join(base, old + ASIDE)):
        if os.path.isdir(path):
            return path
    return ""


def pending(wow_dir):
    """{new addon: [titles of the old ones that are still installed]}, empty when there's nothing to move."""
    if not wow_dir:
        return {}
    base = os.path.join(wow_dir, "Interface", "AddOns")
    out = {}
    for new, parts in PARTS.items():
        have = [TITLES[old] for old in [p[0] for p in parts] + list(ALSO.get(new, ())) if _source(base, old)]
        if have:
            out[new] = have
    return out


def _read(path):
    try:
        with open(path, "rb") as f:
            return f.read()
    except FileNotFoundError:
        return b""


def _write(path, data, when=None):
    tmp = path + ".isc-tmp"
    with open(tmp, "wb") as f:
        f.write(data)
    if when:
        os.utime(tmp, (when, when))
    os.replace(tmp, path)


def _off_lua(var, settings, saved):
    """Lua that turns a part off, on top of its saved data if there is any."""
    if not saved:
        return "\n%s = {\n%s}\n" % (var, "".join(
            '["%s"] = {\n%s},\n' % (group, "".join('["%s"] = false,\n' % k for k in keys)) for group, keys in settings.items()))
    out = ""
    for group, keys in settings.items():
        out += f'\nif type({var}) == "table" then\n{var}["{group}"] = {var}["{group}"] or {{}}\n'
        out += "".join(f'{var}["{group}"]["{k}"] = false\n' for k in keys) + "end\n"
    return out


def _parts_off(new, have):
    """What to turn off in a new addon, because the player had only some of what's in it."""
    olds = [p[0] for p in PARTS[new]]
    if not any(o in have for o in olds) and not any(o in have for o in ALSO.get(new, ())):
        return []
    off = [OFF[o] for o in olds if o in OFF and o not in have]
    if new == "IdiotLeveling" and "IdiotCheck_MobStats" not in have:
        off.append(QUEST_ICONS_OFF)
    return off


def _saved_data(wow_dir, have):
    for folder in glob.glob(os.path.join(glob.escape(wow_dir), "WTF", "Account", "*", "SavedVariables")):
        for new, parts in PARTS.items():
            path = os.path.join(folder, new + ".lua")
            now = _read(path)
            if now and not now.startswith(MARK):
                continue  # the game has written it since: that's the newer one
            files = [os.path.join(folder, p[0] + ".lua") for p in parts]
            texts = [_read(p) for p in files]
            off = b"".join(_off_lua(var, settings, any(b"\n" + var.encode() + b" = " in b"\n" + t for t in texts)).encode()
                           for var, _, settings in _parts_off(new, have))
            if not (any(texts) or off):
                continue
            # as old as the newest of them: sharing between computers goes by when something was saved
            when = max((os.path.getmtime(p) for p, t in zip(files, texts) if t), default=None)
            _write(path, MARK + b"\n".join(texts) + off, when)


def _addon_lists(wow_dir):
    """A new addon stays off for characters that had all of its old parts turned off."""
    for path in glob.glob(os.path.join(glob.escape(wow_dir), "WTF", "Account", "*", "*", "*", "AddOns.txt")):
        data = _read(path)
        state = {}
        for line in data.decode("utf-8-sig", "replace").splitlines():
            name, _, st = line.rpartition(":")
            state[name.strip()] = st.strip().lower()
        add = [new for new, parts in PARTS.items()
               if new not in state and all(state.get(p[0]) == "disabled" for p in parts)]
        if add:
            nl = b"\r\n" if b"\r\n" in data else b"\n"
            gap = b"" if not data or data.endswith(b"\n") else nl
            _write(path, data + gap + b"".join(n.encode() + b": disabled" + nl for n in add))


def _back_up(wow_dir, folder):
    """Copies of everything the move changes or reads, before it starts."""
    olds = [p[0] for parts in PARTS.values() for p in parts]
    wtf = os.path.join(wow_dir, "WTF")
    acc = os.path.join(glob.escape(wtf), "Account", "*")
    found = [p for name in olds + list(PARTS) for p in glob.glob(os.path.join(acc, "SavedVariables", name + ".lua"))]
    found += glob.glob(os.path.join(acc, "*", "*", "AddOns.txt"))
    for path in found:
        to = os.path.join(folder, "WTF", os.path.relpath(path, wtf))
        os.makedirs(os.path.dirname(to), exist_ok=True)
        shutil.copy2(path, to)


def _bring_learned(source, dest, placeholder, files):
    """Copy what the companion wrote for the old addon, unless the new one already has something of its own."""
    for fn in files:
        text, there = _read(os.path.join(source, fn)), os.path.join(dest, fn)
        if text and _read(there) in (b"", _read(os.path.join(placeholder, fn))):
            _write(there, text)


def move(wow_dir, bundle, data_dir, say):
    """Do it. Returns [(new addon, version, None), ...]. Raises OSError, with the old addons back in place, if it can't."""
    from . import addons
    if wowproc.forever_running(wow_dir):
        raise OSError("close WoW first.")
    base = os.path.join(wow_dir, "Interface", "AddOns")
    todo = pending(wow_dir)
    have = {p[0]: _source(base, p[0]) for parts in PARTS.values() for p in parts if _source(base, p[0])}
    for new in todo:
        if not os.path.isfile(os.path.join(bundle, new, new + ".toc")):
            raise FileNotFoundError(f"{new} isn't bundled with this companion.")
    backup = os.path.join(data_dir, "backup", "addons " + time.strftime("%Y-%m-%d %H%M%S"))
    os.makedirs(backup, exist_ok=True)
    _back_up(wow_dir, backup)
    _saved_data(wow_dir, have)
    _addon_lists(wow_dir)

    # old and new must never be there together: they'd both filter chat, answer the same commands and so on
    aside, added, done = [], [], []
    try:
        for old, path in have.items():
            if not path.endswith(ASIDE):
                shutil.rmtree(path + ASIDE, ignore_errors=True)
                os.replace(path, path + ASIDE)
                aside.append(path)
        for new in todo:
            if not os.path.isdir(os.path.join(base, new)):
                added.append(new)
            version = addons._install(wow_dir, new, bundle)
            for old, part, files in PARTS[new]:
                if old in have:
                    _bring_learned(os.path.join(base, old + ASIDE), os.path.join(base, new, part),
                                   os.path.join(bundle, new, part), files)
            done.append((new, version, None))
    except OSError:
        for new in added:
            shutil.rmtree(os.path.join(base, new), ignore_errors=True)
        for path in aside:
            if not os.path.isdir(path):
                os.replace(path + ASIDE, path)
        raise
    for old in have:
        try:
            shutil.move(os.path.join(base, old + ASIDE), os.path.join(backup, "AddOns", old))
        except OSError as e:
            say(f"Couldn't move the old {TITLES[old]} folder to the backup: {e} It's tried again next time.")

    for new, titles in todo.items():
        say(f"{paths.SUITE_ADDONS[new]} is in, made from {' and '.join(titles)}. Your settings came along.")
        off = [name for _, name, _ in _parts_off(new, have)]
        if off:
            say(f"It also has {' and '.join(off)}, which you didn't have before, so that starts turned off. "
                "In the game: Options > AddOns > Idiot Suite.")
    say(f"A backup of the old addons and their saved data is in {backup}.")
    return done
