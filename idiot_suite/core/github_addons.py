"""Installs and updates addons whose authors publish them as releases on GitHub.

Only from GitHub's own release files, the ones the author uploaded there. Not from CurseForge: its terms rule out
other addon managers. Asks GitHub only when the player presses a button, or once a day if they turned that on.
Nothing from a release is ever run: its zip may only hold addon folders, and it has to say it works on Forever."""
import hashlib
import json
import os
import re
import shutil
import tempfile
import threading
import time
import urllib.error
import urllib.request
import zipfile

from . import library, wowproc
from .library import LibraryError, version_key

UA = "IdiotSuiteCompanion"
REPO = re.compile(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,38})/[A-Za-z0-9_.-]{1,100}\Z")
BUSY = threading.Lock()  # one round of asking and installing at a time
DAY = 86400
MAX_ZIP, MAX_UNPACKED, MAX_FILES = 300 << 20, 1 << 30, 30000
PROGRAMS = re.compile(r"\.(exe|dll|com|scr|msi|bat|cmd|ps1|psm1|vbs|vbe|js|jse|wsf|hta|lnk|reg|jar|cpl|sys|pif)\Z", re.I)
OTHER_GAMES = re.compile(r"(?<![a-z])(retail|mainline|classic|vanilla|era|bcc|tbc|wrath|wotlkc?|cata|mists|mop|titan)(?![a-z])", re.I)

# addon folder -> its author's project. Each one's own build puts the finished addon in its GitHub releases.
KNOWN = {
    "BetterBlizzFrames": "Bodify/BetterBlizzFrames",
    "BigWigs": "BigWigsMods/BigWigs",
    "BigWigs_Forever": "BigWigsMods/BigWigs_Forever",
    "Decursive": "2072/Decursive",
    "ForeverLootSparkles": "svengabr/ForeverLootSparkles",
    "ForeverLootSparkles_Coloring": "N3zr0k/ForeverLootSparkles_Coloring",
    "LittleWigs": "BigWigsMods/LittleWigs",
    "MoveAny": "d4kir92/MoveAny",
    "OpenMap": "openmap-world/openmap",
    "Pawn": "VgerMods/Pawn",
    "Prat-3.0": "Legacy-of-Sylvanaar/prat-3-0",
    "PrettyTooltip": "FallenShard/PrettyTooltip",
    "Questie": "Questie/Questie",
}


def repo_from(text):
    """"owner/name" from a pasted GitHub address, or ''."""
    text = (text or "").strip()
    m = re.match(r"(?:https?://)?(?:www\.)?github\.com/([^/\s?#]+/[^/\s?#]+)", text, re.I)
    repo = re.sub(r"\.git\Z", "", m.group(1) if m else text)
    return repo if REPO.match(repo) and not repo.endswith(("/.", "/..")) else ""


def _open(url, timeout):
    if not url.startswith(("https://api.github.com/", "https://github.com/")):
        raise LibraryError("That file isn't on GitHub.")
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=timeout)


def _json(url, limit=4 << 20):
    try:
        with _open(url, 15) as r:
            return json.loads(r.read(limit).decode("utf-8"))
    except urllib.error.HTTPError as e:
        if e.code == 404:
            raise LibraryError("That project has no releases on GitHub.")
        if e.code in (403, 429):
            raise LibraryError("GitHub is limiting how often this PC may ask. Try again in an hour.")
        raise LibraryError(f"GitHub answered with an error ({e.code}).")
    except (OSError, ValueError) as e:
        raise LibraryError(f"Couldn't reach GitHub: {e}")


def _pick(zips, info):
    """The release file for Forever. info: the release.json that most addons' build tool adds."""
    listed = [r for r in (info or {}).get("releases") or [] if isinstance(r, dict) and not r.get("nolib")
              and isinstance(r.get("metadata"), list)] if isinstance(info, dict) else []
    mine = [r.get("filename") for r in listed
            if any(isinstance(m, dict) and (m.get("flavor") == "forever" or library.FOREVER.search(str(m.get("interface"))))
                   for m in r["metadata"])]
    if mine:
        return next((z for z in zips if z["name"] in mine), None)
    zips = [z for z in zips if "nolib" not in z["name"].lower()]
    named = [z for z in zips if re.search(r"forever|camelot", z["name"], re.I)]
    rest = named or [z for z in zips if not OTHER_GAMES.search(z["name"])]
    return rest[0] if len(rest) == 1 else None


def latest(repo):
    """The newest full release: {repo, tag, published, file, url, size, sha256}. Raises LibraryError."""
    if not REPO.match(repo or ""):
        raise LibraryError("That isn't a GitHub project.")
    rel = _json(f"https://api.github.com/repos/{repo}/releases/latest")
    files = [a for a in rel.get("assets") or [] if isinstance(a, dict) and a.get("name") and a.get("browser_download_url")]
    info = next((a for a in files if a["name"] == "release.json"), None)
    zip_ = _pick([a for a in files if a["name"].lower().endswith(".zip")],
                 _json(info["browser_download_url"]) if info else None)
    if not zip_:
        raise LibraryError("Its newest release has no file the companion can tell is for Forever.")
    digest = str(zip_.get("digest") or "")
    return {"repo": repo, "tag": str(rel.get("tag_name") or ""), "published": str(rel.get("published_at") or ""),
            "file": zip_["name"], "url": zip_["browser_download_url"], "size": int(zip_.get("size") or 0),
            "sha256": digest[7:].lower() if digest.startswith("sha256:") else ""}


def newer(rel, version, record=None):
    """Is this release newer than what's installed? record: what the companion installed here itself, if it did."""
    record = record or {}
    if rel["tag"] == record.get("skip"):
        return False  # the player went back from this one
    if record.get("tag") and record.get("version") == version:  # still the copy the companion put there
        return rel["tag"] != record["tag"] and rel["published"] >= record.get("published", "")
    have, got = version_key(version), version_key(rel["tag"])
    return bool(have[0] and got[0]) and got > have


def _download(rel, dest):
    h, done = hashlib.sha256(), 0
    try:
        with _open(rel["url"], 60) as r, open(dest, "wb") as f:
            while True:
                block = r.read(1 << 20)
                if not block:
                    break
                done += len(block)
                if done > MAX_ZIP:
                    raise LibraryError("That download is far bigger than an addon should be, so it was stopped.")
                f.write(block)
                h.update(block)
    except OSError as e:
        raise LibraryError(f"The download failed: {e}")
    if (rel["sha256"] and h.hexdigest() != rel["sha256"]) or (rel["size"] and done != rel["size"]):
        raise LibraryError("The download doesn't match what GitHub lists, so it wasn't installed.")


def unpack(path, dest, any_game=False):
    """Unpack an addon zip. Returns {folder: toc}. Raises LibraryError for anything that isn't just addon folders.
    any_game: also one that doesn't say it's for Forever (the player already uses it on another computer)."""
    try:
        with zipfile.ZipFile(path) as z:
            infos = [i for i in z.infolist() if not i.is_dir()]
            if len(infos) > MAX_FILES or sum(i.file_size for i in infos) > MAX_UNPACKED:
                raise LibraryError("That zip is far bigger than an addon should be.")
            for i in infos:
                parts = i.filename.split("/")
                if len(parts) < 2:
                    continue  # a loose readme next to the folders
                if not all(library.NAME.match(p) or (p.startswith(".") and p.strip(". ")
                           and library.NAME.match("x" + p)) for p in parts):
                    raise LibraryError("That zip has file names an addon can't have, so it wasn't installed.")
                if (i.external_attr >> 16) & 0o170000 == 0o120000:
                    raise LibraryError("That zip has links in it, so it wasn't installed.")
                if PROGRAMS.search(parts[-1]):
                    raise LibraryError(f"That zip has a program in it ({parts[-1]}). Addons don't need one, so it "
                                       "wasn't installed.")
                target = os.path.join(dest, *parts)
                os.makedirs(os.path.dirname(target), exist_ok=True)
                with z.open(i) as src, open(target, "wb") as out:
                    shutil.copyfileobj(src, out)
    except (zipfile.BadZipFile, NotImplementedError, RuntimeError, EOFError, OSError, ValueError) as e:
        raise LibraryError(f"That zip can't be unpacked: {e}")
    tocs = {n: library.read_toc(os.path.join(dest, n)) for n in sorted(os.listdir(dest))}
    if not tocs or not all(tocs.values()):
        raise LibraryError("That zip isn't a packed addon.")
    if not any_game and not any(t["forever"] for t in tocs.values()):
        raise LibraryError("That release doesn't say it works on WoW: Forever.")
    for n in tocs:
        if n.lower() in library.OURS or n.lower().startswith("blizzard_"):
            raise LibraryError(f"That zip would replace {n}, which isn't its own.")
    return tocs


class Fetched:
    """A downloaded release, unpacked and checked, ready to install. Use it in a with block."""

    def __init__(self, rel, wow_dir, work_dir, aid=None):
        self.rel, self.wow_dir = rel, wow_dir
        os.makedirs(work_dir, exist_ok=True)
        self.dir = tempfile.mkdtemp(prefix="addon-", dir=work_dir)
        try:
            zip_path, self.files = os.path.join(self.dir, "a.zip"), os.path.join(self.dir, "a")
            os.makedirs(self.files)
            _download(rel, zip_path)
            tocs = unpack(zip_path, self.files)
            groups = library.group(tocs)
            if aid and aid not in tocs:
                raise LibraryError(f"That release doesn't hold {aid}.")
            name = _repo_name(rel["repo"])
            self.id = aid or next((g for g in groups if library._bare(g) == name), max(groups, key=lambda g: len(groups[g])))
            self.name, self.version, self.author = (tocs[self.id][k] for k in ("title", "version", "author"))
            # a release can bring other addons it needs: those only go in if that isn't a step back
            lib = library.installed(wow_dir)
            self.folders, self.also = [], []
            for main, names in groups.items():
                have = lib.get(main)
                if main != self.id:
                    if have and version_key(have["version"]) >= version_key(tocs[main]["version"]):
                        continue
                    self.also.append(tocs[main]["title"])
                self.folders += names
            owner = {f: a["name"] for i, a in lib.items() if i not in groups for f in a["folders"]}
            clash = sorted({owner[f] for f in self.folders if f in owner})
            if clash:
                raise LibraryError(f"That release would replace a part of {', '.join(clash)}, so it wasn't installed.")
        except BaseException:
            self.close()
            raise

    def __enter__(self):
        return self

    def __exit__(self, *a):
        self.close()

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def install(self, data_dir, record=None):
        """Put it in. Returns what to remember about it."""
        # folders its last version had and this one doesn't
        gone = [f for f in (record or {}).get("folders", []) if f not in self.folders
                and f in library.installed(self.wow_dir).get(self.id, {}).get("folders", [])]
        library.keep_and_swap(self.wow_dir, data_dir, self.id, "updated", out=gone,
                              new={f: os.path.join(self.files, f) for f in self.folders})
        return {"repo": self.rel["repo"], "tag": self.rel["tag"], "published": self.rel["published"],
                "version": self.version, "folders": self.folders, "when": time.time()}


def _repo_name(repo):
    return library._bare(repo.split("/")[1])


def sources(settings, lib):
    """{addon: project} for the addons that can come from GitHub: the player's own links, then the known ones."""
    own = settings.data.get("addons", {}).get("github", {})
    out = {aid: r for aid, r in KNOWN.items() if aid in lib}
    out.update({aid: r["repo"] for aid, r in own.items() if aid in lib and REPO.match(str(r.get("repo")))})
    return out


def records(settings):
    return settings.data.setdefault("addons", {}).setdefault("github", {})


def look(settings, wow_dir, say=lambda t: None):
    """Ask GitHub about every addon that comes from there. Returns ({addon: release}, {addon: problem})."""
    lib = library.installed(wow_dir)
    todo, found, bad = sources(settings, lib), {}, {}
    for n, (aid, repo) in enumerate(sorted(todo.items())):
        say(f"Asking GitHub: {n + 1} of {len(todo)}")
        try:
            found[aid] = latest(repo)
        except LibraryError as e:
            bad[aid] = str(e)
            if "limiting" in str(e) or "reach" in str(e):
                break  # the others would only say the same
    return found, bad


def update(settings, wow_dir, data_dir, found, say=lambda t: None):
    """Install the newer ones of these releases. Returns [(name, version or None, problem or None)]."""
    done = []
    for aid, rel in sorted(found.items()):
        lib = library.installed(wow_dir)
        rec = records(settings).get(aid)
        if aid not in lib or not newer(rel, lib[aid]["version"], rec):
            continue
        say(f"Downloading {lib[aid]['name']} {rel['tag']}")
        try:
            with Fetched(rel, wow_dir, os.path.join(data_dir, "downloads"), aid) as got:
                records(settings)[aid] = got.install(data_dir, rec)
                settings.save()
                done.append((lib[aid]["name"], got.version or rel["tag"], None))
        except (LibraryError, OSError) as e:
            done.append((lib[aid]["name"], None, str(e)))
    return done


def daily(settings, wow_dir, data_dir, say, now=time.time):
    """Once a day, if the player turned it on and WoW is closed: look for updates and install them.
    Returns what update() did, or None if there was nothing to do yet."""
    cfg = settings.data.setdefault("addons", {})
    if not (cfg.get("github_auto") and wow_dir) or now() < cfg.get("github_next", 0) or wowproc.forever_running(wow_dir):
        return None
    if not BUSY.acquire(blocking=False):
        return None
    try:
        found, bad = look(settings, wow_dir)
        done = update(settings, wow_dir, data_dir, found)
        cfg["github_next"] = now() + (DAY if found or not bad else 3600)
        settings.save()
        for name, version, problem in done:
            say(f"Updated {name} to {version}, from GitHub." if version else f"Couldn't update {name}: {problem}")
        return done
    finally:
        BUSY.release()


def went_back(settings, aid):
    """The player put an earlier version back: don't offer the release they left again."""
    rec = records(settings).get(aid)
    if rec and rec.get("tag"):
        rec["skip"] = rec["tag"]
        settings.save()
