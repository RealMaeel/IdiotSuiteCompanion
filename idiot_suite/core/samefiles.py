"""The same addons, in the same versions, on all of the player's computers.

Off until the player turns it on, on each computer. A computer that has an addon another one lacks, or a newer version of it,
packs it into the shared folder; the other one puts it in while WoW is closed, and then the packed copy is deleted again.
Only the player's own computers can get at it: it's a copy between two PCs of one player, through their own private folder.

Nothing is removed without asking. An addon the player takes out on one computer isn't put back there, and the others ask
whether it should go there too. What an update replaces goes to the backup folder, so "Put back" works as always.

In the module's state: had = the addons at the last look, gone = {addon: {"name", "at"}} taken out here, want = {addon: when the
player said to keep it}, packs = {addon: what lies ready}, coming = [[file, size, addon's name, computer]] still on their way,
bad = {addon: {"sha256", "text"}} what couldn't be put in, cant = {addon: why it couldn't be packed}, retry = when to look again."""
import hashlib
import os
import re
import shutil
import tempfile
import time
import zipfile

from . import github_addons, library, wowproc
from .library import LibraryError
from .sharing import shared_dir

FOLDER = "Addons"
QUIET = 20          # seconds an addon's folder must have been left alone before it's packed
WIPED = 3           # more addons than this gone at once: the game was reinstalled, not the player tidying up


def _dir(ctx, computer):
    return os.path.join(shared_dir(ctx.sharing.picked), FOLDER, computer)


def _others(ctx):
    """The computers that keep their addons the same too: [(id, name, data)], checked."""
    out = []
    for d in ctx.sharing.docs("addons"):
        data = d["data"]
        if data.get("same") is not True or not isinstance(data.get("list"), dict):
            continue
        clean = {"list": {i: a for i, a in data["list"].items() if library.NAME.match(i) and i.lower() not in library.OURS and isinstance(a, dict)}}
        for part in ("gone", "want", "files"):
            rows = data.get(part)
            clean[part] = {i: r for i, r in rows.items() if isinstance(r, dict)} if isinstance(rows, dict) else {}
        out.append((d["computer"], d["name"], clean))
    return out


def _at(rows, aid):
    t = (rows or {}).get(aid, {}).get("at")
    return t if isinstance(t, (int, float)) and not isinstance(t, bool) else 0


def offer(st, on):
    """What goes along with this computer's list of addons."""
    if not on:
        return {}
    return {"same": True, "gone": st.get("gone") or {}, "want": st.get("want") or {}, "files": st.get("packs") or {}}


def due(st):
    """Is it time to look at what had to wait?"""
    return bool(st.get("retry")) and time.time() >= st.get("retry")


def arrived(st):
    """Has a file this computer waits for come in?"""
    for path, size, *_ in st.get("coming") or []:
        try:
            if os.path.getsize(path) == size:
                return True
        except OSError:
            pass
    return False


def older_here(ctx, lib):
    """Addons another computer has a newer version of. Their settings wait: they may be of a kind this version can't read."""
    return {aid for _, _, d in _others(ctx) for aid, how in library.compare(lib, d["list"]).items() if how == "newer there"}


def asked(ctx, st, lib):
    """Addons taken out on another computer that are still here: {addon: {"name", "computer"}}. The player decides."""
    out = {}
    for _, name, d in _others(ctx):
        for aid in d["gone"]:
            if aid in lib and aid not in d["list"] and _at(d["gone"], aid) > _at(st.get("want"), aid):
                out.setdefault(aid, {"name": lib[aid]["name"], "computer": name})
    return out


def keep(st, aid):
    """The player wants this addon after all, on all computers."""
    st.set("want", {**(st.get("want") or {}), aid: {"at": time.time()}})
    st.set("signature", None)
    st.save()


def stop(ctx, st):
    for key in ("had", "gone", "want", "packs", "coming", "bad", "cant", "retry"):
        st.set(key, None)
    if ctx.sharing.reachable():
        shutil.rmtree(_dir(ctx, ctx.sharing.me["id"]), ignore_errors=True)
    st.save()


# ------------------------------------------------------------ one round
def sync(ctx, st, on, say):
    if not on or not ctx.sharing.reachable() or not os.path.isdir(library.addons_dir(ctx.wow_dir)):
        return
    st.set("retry", 0)
    if not github_addons.BUSY.acquire(blocking=False):
        st.set("retry", time.time() + QUIET)  # the window is installing something
        return
    try:
        others = _others(ctx)
        _notice(st, library.installed(ctx.wow_dir), others)
        _take_in(ctx, st, others, say)
        lib = library.installed(ctx.wow_dir)
        st.set("had", {i: a["name"] for i, a in lib.items()})
        _lay_out(ctx, st, lib, others, say)
    finally:
        github_addons.BUSY.release()


def _notice(st, lib, others):
    """What did the player take out or put in since the last look?"""
    had, gone, want = st.get("had"), dict(st.get("gone") or {}), dict(st.get("want") or {})
    if had is not None:
        out = [aid for aid in had if aid not in lib]
        if lib and len(out) <= WIPED:
            for aid in out:
                gone[aid] = {"name": had[aid], "at": time.time()}
        for aid in lib:
            if aid not in had and any(aid in d["gone"] for _, _, d in others):
                want[aid] = {"at": time.time()}  # put in again here: then the others get it back too
    st.set("gone", {aid: g for aid, g in gone.items() if aid not in lib})
    st.set("want", want)


def _take_in(ctx, st, others, say):
    lib, coming, bad = library.installed(ctx.wow_dir), [], dict(st.get("bad") or {})
    best = {}
    for cid, name, d in others:
        for aid, how in library.compare(lib, d["list"]).items():
            if how == "missing here":
                left = _at(st.get("gone"), aid)
                if left and not any(_at(x["want"], aid) > left for _, _, x in others):
                    continue
            elif how != "newer there":
                continue
            v = library.version_key(d["list"][aid].get("version"))
            if aid not in best or v > best[aid][0]:
                best[aid] = (v, cid, name, d["files"].get(aid), str(d["list"][aid].get("name") or aid))
    for aid, (_, cid, pc, f, title) in sorted(best.items()):
        if not f:
            coming.append(["", 0, title, pc])
            continue
        file, sha, size = str(f.get("file")), str(f.get("sha256")), f.get("size")
        if not library.NAME.match(file) or not file.endswith(".zip") or type(size) is not int:
            continue
        if bad.get(aid, {}).get("sha256") == sha:
            continue
        path = os.path.join(_dir(ctx, cid), file)
        try:
            here = os.path.getsize(path) == size
        except OSError:
            here = False
        if not here or wowproc.forever_running(ctx.wow_dir):
            coming.append([path, size, title, pc])
            continue
        try:
            version = _put_in(ctx, aid, path, sha)
        except LibraryError as e:
            if wowproc.forever_running(ctx.wow_dir):
                coming.append([path, size, title, pc])
                continue
            bad[aid] = {"sha256": sha, "text": str(e)}
            say(f"Couldn't take over {title} from {pc}: {e}")
            continue
        bad.pop(aid, None)
        say(f"{title} {version} taken over from {pc}.".replace("  ", " "))
    st.set("coming", coming)
    st.set("bad", {aid: b for aid, b in bad.items() if aid in best})


def _put_in(ctx, aid, path, sha):
    work = os.path.join(ctx.data_dir, "downloads")
    os.makedirs(work, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix="same-", dir=work)
    try:
        copy, files = os.path.join(tmp, "a.zip"), os.path.join(tmp, "a")
        os.makedirs(files)
        try:
            shutil.copyfile(path, copy)
        except OSError as e:
            raise LibraryError(f"the shared copy can't be read: {e}")
        if _sha(copy) != sha:
            raise LibraryError("the shared copy is damaged.")
        tocs = github_addons.unpack(copy, files, any_game=True)
        lib = library.installed(ctx.wow_dir)
        if aid not in tocs:
            raise LibraryError("the shared copy holds something else.")
        clash = sorted({a["name"] for i, a in lib.items() if i != aid for f in a["folders"] if f in tocs})
        if clash:
            raise LibraryError(f"it would replace a part of {', '.join(clash)}.")
        old = [f for f in lib.get(aid, {}).get("folders", []) if f not in tocs]
        library.keep_and_swap(ctx.wow_dir, ctx.data_dir, aid, "updated", out=old, new={f: os.path.join(files, f) for f in tocs})
        if github_addons.records(ctx.settings).pop(aid, None):  # no longer the copy that came from GitHub
            ctx.settings.save()
        return tocs[aid]["version"]
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def _lay_out(ctx, st, lib, others, say):
    """Pack what another computer lacks, and clear away what they all have by now."""
    need = set()
    for _, _, d in others:
        for aid, how in library.compare(lib, d["list"]).items():
            if how == "older there" or (how == "missing there" and _at(d["gone"], aid) <= _at(st.get("want"), aid)):
                need.add(aid)
    folder, packs, was = _dir(ctx, ctx.sharing.me["id"]), {}, st.get("packs") or {}
    problems = {}
    for aid in sorted(need):
        p = was.get(aid)
        if p and p["version"] == lib[aid]["version"] and os.path.isfile(os.path.join(folder, p["file"])):
            packs[aid] = p
            continue
        try:
            packs[aid] = _pack(ctx, lib[aid], aid, folder)
        except LibraryError as e:
            problems[aid] = str(e)
            if (st.get("cant") or {}).get(aid) != str(e):
                say(f"Your other computers can't get {lib[aid]['name']} from here: {e}")
        except OSError:
            st.set("retry", time.time() + QUIET)
    st.set("packs", packs)
    st.set("cant", problems)
    keep_files = {p["file"] for p in packs.values()}
    try:
        for e in list(os.scandir(folder)):
            if e.is_file() and e.name not in keep_files:
                os.remove(e.path)
        if not keep_files:
            os.rmdir(folder)
    except OSError:
        pass


def _pack(ctx, addon, aid, folder):
    base = library.addons_dir(ctx.wow_dir)
    work = os.path.join(ctx.data_dir, "downloads")
    os.makedirs(work, exist_ok=True)
    os.makedirs(folder, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix="pack-", suffix=".zip", dir=work)
    os.close(fd)
    try:
        total = n = 0
        with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED, compresslevel=6, strict_timestamps=False) as z:
            for name in addon["folders"]:
                root = os.path.join(base, name)
                if library._is_link(root):
                    raise LibraryError(f"{name} is a link to another folder.")
                for at, _, files in os.walk(root):
                    if time.time() - os.path.getmtime(at) < QUIET:
                        raise OSError("still being installed")
                    for fn in files:
                        path = os.path.join(at, fn)
                        if github_addons.PROGRAMS.search(fn):
                            raise LibraryError(f"it has a program in it ({fn}).")
                        total, n = total + os.path.getsize(path), n + 1
                        if total > github_addons.MAX_UNPACKED or n > github_addons.MAX_FILES:
                            raise LibraryError("it's too big.")
                        z.write(path, os.path.relpath(path, base).replace(os.sep, "/"))
        sha, size = _sha(tmp), os.path.getsize(tmp)
        file = f"{re.sub(r'[^A-Za-z0-9_-]+', '-', aid)[:60]}-{sha[:12]}.zip"
        half = os.path.join(folder, ".tmp-" + file)
        shutil.copyfile(tmp, half)
        os.replace(half, os.path.join(folder, file))
        return {"file": file, "sha256": sha, "size": size, "version": addon["version"]}
    finally:
        os.remove(tmp)


def _sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while block := f.read(1 << 20):
            h.update(block)
    return h.hexdigest()
