"""All the addons in the player's WoW: Forever folder: reading what's there, taking one out, and putting it back.

Many addons are several folders (BigWigs has a dozen), so folders that belong together count as one addon. Nothing is
ever deleted: an addon that's removed or replaced goes to the companion's backup folder, and its saved settings stay in
WTF. Addon folders only change while WoW is closed."""
import os
import re
import shutil
import time

from . import addons, atomic, paths, regroup, wowproc

FOREVER = re.compile(r"\b160\d\d\b")
NAME = re.compile(r"(?!\.)[^\\/:*?\"<>|\x00-\x1f]{1,100}(?<![. ])\Z")
MANIFEST = "addon.json"
OURS = {n.lower() for n in (*paths.SUITE_ADDONS, *regroup.TITLES)}


class LibraryError(Exception):
    """Something the player should read."""


def addons_dir(wow_dir):
    return os.path.join(wow_dir, "Interface", "AddOns")


def _clean(text):
    """A title without the game's color and picture codes."""
    text = re.sub(r"\|T.*?\|t|\|A.*?\|a|\|c[0-9a-fA-F]{8}|\|cn[^:]*:|\|r", "", text or "")
    return re.sub(r"\s+", " ", text).strip()


def read_toc(folder):
    """{title, version, author, needs, forever} from the .toc file the Forever client would use, or None if it has none."""
    name = os.path.basename(folder)
    mine = re.compile(re.escape(name) + r"([-_][A-Za-z]+)?\.toc\Z", re.I)
    found = []
    try:
        for fn in sorted(e.name for e in os.scandir(folder) if e.is_file() and mine.match(e.name)):
            with open(os.path.join(folder, fn), encoding="utf-8-sig", errors="replace") as f:
                tags = {}
                for line in f:
                    m = re.match(r"\s*##\s*([\w-]+)\s*:\s*(.*?)\s*$", line)
                    if m:
                        tags.setdefault(m.group(1).lower(), m.group(2))
            found.append((not FOREVER.search(tags.get("interface", "")), len(fn), tags))
    except OSError:
        return None
    if not found:
        return None
    other_game, _, tags = min(found, key=lambda x: x[:2])
    title = _clean(tags.get("title"))
    version = tags.get("version", "")
    if not version:  # some only say it in their title
        m = re.search(r"\s*\bv?(\d+(?:\.\d+)+\S*)\s*$", title)
        version = m.group(1) if m else ""
    title = title.replace(version, "").rstrip(" v-") if version and version in title else title
    needs = ",".join(v for k, v in tags.items() if k == "requireddeps" or re.match(r"dep[a-z]*\Z", k))
    return {"title": title or name, "version": version, "author": _clean(tags.get("author")),
            "needs": [n.strip() for n in needs.split(",") if n.strip()], "forever": not other_game,
            "site": tags.get("x-curse-project-id") or tags.get("x-wago-id") or ""}


def _bare(name):
    return re.sub(r"[^a-z0-9]", "", name.lower())


def _part_of(name, toc, other, other_toc):
    """Is this folder a part of that addon? Its name starts the same, and nothing says it's published by itself."""
    if name == other or not _bare(other) or not _bare(name).startswith(_bare(other)):
        return False
    if name.startswith(other + "_") and other in toc["needs"] and toc["site"] in ("", other_toc["site"]) \
            and toc["author"] in ("", other_toc["author"]):
        return True  # a module with a version number of its own, but no page of its own
    if toc["version"]:
        return toc["version"] == other_toc["version"] and (toc["author"] == other_toc["author"] or other in toc["needs"])
    return other in toc["needs"] or name.startswith(other + "_")


def group(tocs):
    """{folder: toc} -> {main folder: [all its folders, the main one first]}"""
    out = {}
    for name in sorted(tocs, key=lambda n: (len(_bare(n)), n)):
        main = next((m for m in out if _part_of(name, tocs[name], m, tocs[m])), None)
        out.setdefault(main or name, []).append(name)
    return out


def installed(wow_dir):
    """Every addon but our own: {id (its main folder): {name, version, author, folders, needs}}."""
    tocs = {}
    try:
        folders = [e for e in os.scandir(addons_dir(wow_dir)) if e.is_dir()] if wow_dir else []
    except OSError:
        folders = []
    for e in folders:
        if ".isc-" in e.name or e.name.lower() in OURS or e.name.lower().startswith("blizzard_"):
            continue
        toc = read_toc(e.path)
        if toc:
            tocs[e.name] = toc
    out = {}
    for main, names in group(tocs).items():
        needs = {n for f in names for n in tocs[f]["needs"]} - set(names)
        out[main] = {"name": tocs[main]["title"], "version": tocs[main]["version"], "author": tocs[main]["author"],
                     "folders": names, "needs": sorted(needs)}
    return out


def needed_by(lib, aid):
    """Names of the other addons that can't load without this one."""
    mine = {f.lower() for f in lib[aid]["folders"]}
    return sorted(a["name"] for i, a in lib.items() if i != aid and any(n.lower() in mine for n in a["needs"]))


def stamp(wow_dir):
    """Changes when an addon is added, removed or updated."""
    out = []
    try:
        for e in os.scandir(addons_dir(wow_dir)):
            if e.is_dir() and ".isc-" not in e.name:
                out.append([e.name, e.stat().st_mtime_ns])
    except OSError:
        pass
    return sorted(out)


# ------------------------------------------------------------ changing folders
def _drop(path):
    shutil.rmtree(path, ignore_errors=True)


def _is_link(path):
    return os.path.islink(path) or getattr(os.path, "isjunction", lambda p: False)(path)


def swap(wow_dir, out=(), new=None, backup=None):
    """Take folders out and put new ones in, all of them or none. new: {folder name: where the files are now}.
    What was there goes to the backup folder first. Raises LibraryError, with everything as it was, if it can't."""
    base, new = addons_dir(wow_dir), new or {}
    for name in [*out, *new]:
        if not NAME.match(name) or name.lower() in OURS or name.lower().startswith("blizzard_"):
            raise LibraryError(f"\"{name}\" isn't a folder the companion may change.")
    with addons.LOCK:
        if wowproc.forever_running(wow_dir):
            raise LibraryError("Close WoW first.")
        there = [n for n in dict.fromkeys([*out, *new]) if os.path.lexists(os.path.join(base, n))]
        for n in there:
            if _is_link(os.path.join(base, n)):
                raise LibraryError(f"{n} is a link to another folder, so the companion leaves it alone.")
        aside, placed = [], []
        try:
            for n in there if backup else ():
                shutil.copytree(os.path.join(base, n), os.path.join(backup, n))
            for n, src in new.items():
                _drop(os.path.join(base, n + ".isc-new"))
                shutil.copytree(src, os.path.join(base, n + ".isc-new"))
            for n in there:
                _drop(os.path.join(base, n + ".isc-old"))
                os.replace(os.path.join(base, n), os.path.join(base, n + ".isc-old"))
                aside.append(n)
            for n in new:
                os.replace(os.path.join(base, n + ".isc-new"), os.path.join(base, n))
                placed.append(n)
        except (OSError, shutil.Error) as e:
            for n in placed:
                _drop(os.path.join(base, n))
            for n in aside:
                if not os.path.isdir(os.path.join(base, n)):
                    os.replace(os.path.join(base, n + ".isc-old"), os.path.join(base, n))
            for n in new:
                _drop(os.path.join(base, n + ".isc-new"))
            raise LibraryError(f"Windows wouldn't let the companion change that folder, so nothing changed: {e}")
        for n in aside:
            _drop(os.path.join(base, n + ".isc-old"))


# ------------------------------------------------------------ backups: the last copy of each addon
def _backup_root(data_dir):
    return os.path.join(data_dir, "backup", "library")


def keep_and_swap(wow_dir, data_dir, aid, why, out=(), new=None):
    """swap(), keeping what was there as this addon's backup. why: "removed" or "updated"."""
    lib = installed(wow_dir)
    old = lib.get(aid)
    root = _backup_root(data_dir)
    if not NAME.match(aid):
        raise LibraryError(f"\"{aid}\" isn't an addon folder.")
    tmp = os.path.join(root, aid + ".new")
    _drop(tmp)
    os.makedirs(tmp, exist_ok=True)
    try:
        swap(wow_dir, out, new, os.path.join(tmp, "folders"))
        got = os.path.join(tmp, "folders")
        names = sorted(os.listdir(got)) if os.path.isdir(got) else []
        if names:
            atomic.write_json(os.path.join(tmp, MANIFEST), {
                "id": aid, "name": old["name"] if old else aid, "version": old["version"] if old else "", "why": why,
                "when": time.time(), "folders": names, "added": sorted(set(new or {}) - set(names))})
            _drop(os.path.join(root, aid))
            os.replace(tmp, os.path.join(root, aid))
    except OSError as e:
        raise LibraryError(str(e))
    finally:
        _drop(tmp)


def remove(wow_dir, data_dir, aid):
    """Take an addon out. Its folders go to the backup; its settings stay."""
    lib = installed(wow_dir)
    if aid not in lib:
        raise LibraryError("That addon isn't there any more.")
    keep_and_swap(wow_dir, data_dir, aid, "removed", out=lib[aid]["folders"])
    return lib[aid]


def backups(data_dir):
    """What can be put back, newest first: [{id, name, version, why, when, folders, added}]"""
    out = []
    root = _backup_root(data_dir)
    try:
        names = [e.name for e in os.scandir(root) if e.is_dir() and not e.name.endswith(".new")]
    except OSError:
        return out
    for n in names:
        m = atomic.read_json(os.path.join(root, n, MANIFEST))
        if m.get("id") == n and m.get("folders"):
            out.append(m)
    return sorted(out, key=lambda m: -m["when"])


def put_back(wow_dir, data_dir, aid):
    """Bring back an addon's last copy. What it replaces becomes the backup."""
    m = next((b for b in backups(data_dir) if b["id"] == aid), None)
    if not m:
        raise LibraryError("There's no backup of that addon.")
    src = os.path.join(_backup_root(data_dir), aid, "folders")
    now = installed(wow_dir).get(aid)
    out = [f for f in m.get("added", []) if now and f in now["folders"]]
    keep_and_swap(wow_dir, data_dir, aid, "updated", out=out, new={f: os.path.join(src, f) for f in m["folders"]})
    if not now and os.path.isdir(os.path.join(_backup_root(data_dir), aid)):
        _drop(os.path.join(_backup_root(data_dir), aid))  # it's in the game again
    return m


def compare(mine, theirs):
    """Another computer's addons against these: {id: "missing here" | "missing there" | "newer there" | "older there" |
    "different" | "same"}. theirs: {id: {"name", "version"}}"""
    out = {}
    for aid in {*mine, *theirs}:
        if aid not in mine:
            out[aid] = "missing here"
        elif aid not in theirs:
            out[aid] = "missing there"
        else:
            a, b = mine[aid]["version"], str(theirs[aid].get("version") or "")
            if version_key(a) == version_key(b):
                out[aid] = "same"
            elif not a or not b or not version_key(a)[0] or not version_key(b)[0]:
                out[aid] = "different"
            else:
                out[aid] = "newer there" if version_key(b) > version_key(a) else "older there"
    return out


def version_key(v):
    """Sorts versions: v2.9.0-RC6 < 2.9.0 < 2.9.0b < 2.9.1. A release's tag works too ("bundle/v12.23.0+v1.1.19")."""
    v = str(v or "").rsplit("/", 1)[-1].split("+", 1)[0].strip().lower()
    m = re.search(r"\d+(?:\.\d+)*", v)
    if not m:
        return ((), 1, (), v)
    nums = [int(x) for x in m.group().split(".")]
    while len(nums) > 1 and nums[-1] == 0:
        nums.pop()
    rest = re.sub(r"[^a-z0-9]+", "", v[m.end():])
    rest = "" if rest == "release" else rest
    early = re.match(r"(alpha|beta|rc|pre)", rest)
    return (tuple(nums), 0 if early else 1, (early.group(1),) if early else (),
            tuple(int(x) for x in re.findall(r"\d+", rest)) if early else rest)


def recover(wow_dir):
    """Put back folders that a swap left aside because the PC or the companion stopped halfway."""
    base = addons_dir(wow_dir)
    with addons.LOCK:
        if wowproc.forever_running(wow_dir):
            return
        try:
            left = [e.name[:-len(".isc-old")] for e in os.scandir(base) if e.is_dir() and e.name.endswith(".isc-old")]
        except OSError:
            return
        for n in left:
            if n.lower() in OURS:
                continue  # core/addons.py and core/regroup.py look after their own
            if os.path.isdir(os.path.join(base, n)):
                _drop(os.path.join(base, n + ".isc-old"))
            else:
                try:
                    os.replace(os.path.join(base, n + ".isc-old"), os.path.join(base, n))
                except OSError:
                    pass
