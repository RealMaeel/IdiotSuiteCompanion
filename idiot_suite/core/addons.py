"""The Idiot Suite addons ship inside the companion. This installs them into a WoW Forever AddOns folder and
updates them, without touching the files the companion itself writes there (learned models, mob data, weights).

An update builds the new folder next to the old one, carries over the companion's files and anything else that
isn't part of the addon, and then swaps the two folders, so a failed copy never leaves a half-installed addon."""
import os
import re
import shutil
import sys
import threading

from . import paths, regroup, wowproc

# Held while an addon folder is swapped, and by the modules while they write their file into one, so an update
# in the middle of a run never drops what was just learned.
LOCK = threading.RLock()

# files the companion writes into an addon folder: kept as they are on every update
GENERATED = {
    "IdiotChat": tuple(os.path.join(*p) for p in (("Filter", "LearnedModel.lua"), ("Filter", "IdiotFilter_Report.md"),
                                                  ("Filter", "Synced.lua"), ("Notes", "Synced.lua"))),
    "IdiotCombat": (os.path.join("MobStats", "MobStatsLearned.lua"), "SyncedRange.lua", "SyncedMobStats.lua"),
    "IdiotGear": ("GearWeights.lua", "Synced.lua"),
    "IdiotLeveling": ("GuidePicks.lua", "GuideFixes.lua", "GuideTalents.lua", "Synced.lua", "SyncedPace.lua"),
    "IdiotProfessions": ("Synced.lua", "SyncedCrafts.lua"),
}


def bundle_dir():
    """Where the bundled addons are: inside the .exe's folder, or addons/ beside the source."""
    if getattr(sys, "frozen", False):
        return os.path.join(getattr(sys, "_MEIPASS", os.path.dirname(sys.executable)), "addons")
    return os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))), "addons")


def toc_version(folder, name):
    try:
        with open(os.path.join(folder, name + ".toc"), encoding="utf-8-sig", errors="replace") as f:
            for line in f:
                m = re.match(r"\s*##\s*Version\s*:\s*(\S+)", line)
                if m:
                    return m.group(1)
    except OSError:
        pass
    return None


def _ver(v):
    return tuple(int(x) for x in re.findall(r"\d+", v or "")[:4])


def status(wow_dir, bundle=None):
    """One entry per suite addon: name, title, bundled version, installed version, and what to do."""
    bundle = bundle or bundle_dir()
    out = []
    before = regroup.pending(wow_dir)
    for name, title in paths.SUITE_ADDONS.items():
        have = toc_version(os.path.join(bundle, name), name)
        inst_dir = paths.addon_dir(wow_dir, name) if wow_dir else ""
        installed = toc_version(inst_dir, name) if inst_dir and os.path.isdir(inst_dir) else None
        if not have:
            action = "not bundled"
        elif name in before:  # still there as the older addons it was made from
            action, installed = "update", "as " + ", ".join(before[name])
        elif not installed:
            action = "install"
        elif _ver(installed) < _ver(have):
            action = "update"
        elif _ver(installed) > _ver(have):
            action = "newer installed"
        else:
            action = "up to date"
        out.append({"name": name, "title": title, "bundled": have, "installed": installed, "action": action})
    return out


def updates_waiting(wow_dir, bundle=None):
    """The installed addons a newer version is bundled for: ["Idiot Gear 2.1.0", ...]"""
    return [f"{st['title']} {st['bundled']}" for st in status(wow_dir, bundle) if st["action"] == "update"]


def _rmtree(path):
    if os.path.isdir(path):
        shutil.rmtree(path, ignore_errors=True)


def install(wow_dir, name, bundle=None):
    """Install or update one addon. Returns the version installed. Raises OSError if it can't."""
    with LOCK:
        return _install(wow_dir, name, bundle or bundle_dir())


def _install(wow_dir, name, bundle):
    src = os.path.join(bundle, name)
    if not os.path.isfile(os.path.join(src, name + ".toc")):
        raise FileNotFoundError(f"{name} isn't bundled with this companion")
    base = os.path.join(wow_dir, "Interface", "AddOns")
    os.makedirs(base, exist_ok=True)
    dest = os.path.join(base, name)
    new, old = dest + ".isc-new", dest + ".isc-old"
    _rmtree(new)
    _rmtree(old)
    shutil.copytree(src, new)
    if os.path.isdir(dest):
        keep = set(GENERATED.get(name, ()))
        for root, _dirs, files in os.walk(dest):
            rel_root = os.path.relpath(root, dest)
            for fn in files:
                rel = os.path.normpath(os.path.join(rel_root, fn))
                target = os.path.join(new, rel)
                if rel in keep or not os.path.exists(target):  # the companion's files, and anything not ours
                    os.makedirs(os.path.dirname(target), exist_ok=True)
                    shutil.copy2(os.path.join(root, fn), target)
        os.replace(dest, old)
    try:
        os.replace(new, dest)
    except OSError:
        if os.path.isdir(old) and not os.path.isdir(dest):
            os.replace(old, dest)  # put the old one back
        raise
    _rmtree(old)
    return toc_version(dest, name)


def _removed_dir(data_dir, name):
    return os.path.join(data_dir, "backup", "removed addons", name)


def remove(wow_dir, name, data_dir):
    """Take one addon out of the game. Its folder goes to the backup, so what the companion wrote there is back when
    it's installed again; the game keeps its saved data in WTF. Raises OSError if it can't."""
    if name not in paths.SUITE_ADDONS:
        raise ValueError(name)
    if wowproc.forever_running(wow_dir):
        raise OSError("close WoW first.")
    with LOCK:
        src, to = paths.addon_dir(wow_dir, name), _removed_dir(data_dir, name)
        if not os.path.isdir(src):
            return
        # aside first: a rename is all or nothing, a copy to another drive isn't
        aside = src + ".isc-old"
        _rmtree(aside)
        os.replace(src, aside)
        try:
            _rmtree(to)
            os.makedirs(os.path.dirname(to), exist_ok=True)
            shutil.copytree(aside, to)
        except OSError:
            os.replace(aside, src)
            raise
        _rmtree(aside)


def _bring_back(wow_dir, name, data_dir):
    """After installing an addon that was removed before: what the companion had written for it."""
    was = _removed_dir(data_dir, name)
    for rel in GENERATED.get(name, ()):
        if os.path.isfile(os.path.join(was, rel)):
            shutil.copy2(os.path.join(was, rel), os.path.join(paths.addon_dir(wow_dir, name), rel))


def choose(wow_dir, wanted, bundle=None, say=None, data_dir=None):
    """Make the installed suite addons exactly these: installs and updates them, and removes the others.
    Returns a list of (name, version or None, error or None)."""
    say = say or (lambda t: None)
    data_dir = data_dir or paths.data_dir()
    results = install_all(wow_dir, bundle=bundle, say=say, data_dir=data_dir, wanted=wanted)
    if regroup.pending(wow_dir):  # the older addons couldn't be moved: nothing to remove yet
        return results
    for name, title in paths.SUITE_ADDONS.items():
        if name in wanted or not os.path.isdir(paths.addon_dir(wow_dir, name)):
            continue
        try:
            remove(wow_dir, name, data_dir)
            results.append((name, None, None))
            say(f"Removed {title}. Its settings are kept for when you want it back.")
        except OSError as e:
            results.append((name, None, str(e)))
            say(f"Couldn't remove {title}: {e}")
    return results


def install_all(wow_dir, only_installed=False, bundle=None, say=None, data_dir=None, wanted=None):
    """Install every addon that needs it. only_installed: just update ones already there. wanted: only these.
    Addons from before they were regrouped are moved into the new ones first; data_dir is where their backup goes.
    Returns a list of (name, version or None, error or None)."""
    results = []
    if regroup.pending(wow_dir):
        try:
            with LOCK:
                results = regroup.move(wow_dir, bundle or bundle_dir(), data_dir or paths.data_dir(), say or (lambda t: None))
        except OSError as e:
            if say:
                say(f"Couldn't move your addons into the new ones: {e} Nothing was lost; it's tried again next time.")
            return [("addons", None, str(e))]
    for st in status(wow_dir, bundle):
        if st["action"] not in ("install", "update"):
            continue
        if only_installed and st["action"] == "install" or wanted is not None and st["name"] not in wanted:
            continue
        try:
            v = install(wow_dir, st["name"], bundle)
            if st["action"] == "install" and data_dir:
                with LOCK:
                    _bring_back(wow_dir, st["name"], data_dir)
            results.append((st["name"], v, None))
            if say:
                say(f"{'Updated' if st['installed'] else 'Installed'} {st['title']} {v}.")
        except OSError as e:
            results.append((st["name"], None, str(e)))
            if say:
                say(f"Couldn't install {st['title']}: {e}")
    return results
