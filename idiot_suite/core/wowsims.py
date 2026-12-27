"""WoWSims Forever: the open-source sim engine the Gear module uses (MIT, github.com/wowsims/forever).

The command-line sim (wowsimcli) and each spec's standard setup (ui/specs/<class>/<spec>/defaults.siml:
rotation, buffs, consumables, target) are downloaded only after the player agrees, and the setups are
pinned to the same release as the engine so the two always match.
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import urllib.error
import urllib.request
import zipfile

REPO = "wowsims/forever"
UA = {"User-Agent": "IdiotSuiteCompanion"}
CREDIT = "Sims by WoWSims Forever (github.com/wowsims/forever), MIT License."


def engine_dir(data_dir):
    d = os.path.join(data_dir, "wowsims")
    os.makedirs(d, exist_ok=True)
    return d


def cli_name():
    return "wowsimcli.exe" if os.name == "nt" else "wowsimcli"


def find_cli(data_dir, configured=""):
    for p in (configured, os.path.join(engine_dir(data_dir), cli_name())):
        if p and os.path.isfile(p):
            return p
    return ""


def _run(args, cwd=None, timeout=600):
    # DO_NOT_TRACK: when a sim fails, the engine otherwise sends its developers a crash report with the whole
    # setup (gear, talents, level, race). Nothing about the player leaves this PC.
    env = dict(os.environ, DO_NOT_TRACK="1")
    return subprocess.run(args, cwd=cwd, env=env, capture_output=True, text=True, timeout=timeout,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))


def cli_version(cli):
    try:
        out = _run([cli, "version"], timeout=30).stdout
    except (OSError, subprocess.SubprocessError):
        return ""
    m = re.search(r"v\d+\.\d+\.\d+", out)
    return m.group(0) if m else ""


def install_from_zip(zip_path, data_dir):
    """Take wowsimcli(.exe) out of a release zip the player downloaded. Returns the CLI path."""
    want = cli_name()
    with zipfile.ZipFile(zip_path) as z:
        names = [n for n in z.namelist() if os.path.basename(n).lower() == want]
        if not names:
            raise ValueError(f"{os.path.basename(zip_path)} has no {want} in it.")
        dest = os.path.join(engine_dir(data_dir), want)
        with z.open(names[0]) as src, open(dest + ".tmp", "wb") as out:
            shutil.copyfileobj(src, out)
    os.replace(dest + ".tmp", dest)
    if os.name != "nt":
        os.chmod(dest, 0o755)
    return dest


def _get(url, timeout=60):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def download_latest(data_dir, say=print, have=""):
    """Download the newest wowsimcli release for this OS. Returns (cli_path, tag). If `have` is already the
    newest version, downloads nothing."""
    rel = json.loads(_get(f"https://api.github.com/repos/{REPO}/releases/latest").decode("utf-8"))
    tag = rel.get("tag_name", "")
    if have and have == tag:
        return find_cli(data_dir), tag
    plat = "windows_amd64" if os.name == "nt" else "linux_amd64"
    asset = next((a for a in rel.get("assets", []) if a.get("name") == f"wowsimcli_{plat}.zip"), None)
    if not asset:
        raise ValueError(f"Release {tag} has no wowsimcli_{plat}.zip.")
    say(f"Downloading the WoWSims sim engine {tag} ({asset.get('size', 0) // 1048576} MB)...")
    blob = _get(asset["browser_download_url"], timeout=300)
    digest = str(asset.get("digest") or "")  # GitHub's own checksum of the file
    if not digest.startswith("sha256:"):
        raise ValueError(f"GitHub lists no checksum for the sim engine {tag}, so it wasn't installed.")
    if hashlib.sha256(blob).hexdigest() != digest[7:].lower():
        raise ValueError("The downloaded sim engine doesn't match its checksum, so it wasn't installed.")
    zpath = os.path.join(engine_dir(data_dir), asset["name"])
    with open(zpath, "wb") as f:
        f.write(blob)
    cli = install_from_zip(zpath, data_dir)
    os.remove(zpath)
    say(f"Installed the sim engine {tag}.")
    return cli, tag


# ---------------------------------------------------------------- spec setups
def specs_root(data_dir, tag):
    """Local mirror of the repo files we need, laid out like the repo so 'use' paths resolve."""
    return os.path.join(engine_dir(data_dir), "specs", tag or "master")


USE_RE = re.compile(r'^\s*use\s+"([^"]+)"', re.M)


def _repo_path(base_repo_path, used):
    """A 'use' path is relative to the file that names it, unless it starts at the repo root."""
    if used.startswith(("ui/", "sim/", "proto/")):
        return used
    return os.path.normpath(os.path.join(os.path.dirname(base_repo_path), used)).replace("\\", "/")


def ensure_spec(data_dir, tag, spec_dir, allow_download, say=print):
    """Path of defaults.siml for a spec (e.g. 'shaman/enhancement'), downloading it and every file it
    uses when allowed. Falls back to the master branch if the tag has no such files."""
    return ensure_file(data_dir, tag, f"ui/specs/{spec_dir}/defaults.siml", allow_download, say)


def ensure_file(data_dir, tag, rel, allow_download, say=print):
    """A file from the WoWSims Forever repo (and, for SIML, every file it uses), downloaded when allowed.
    Returns (local repo root, local path). Falls back to the master branch if the tag doesn't have it."""
    root = specs_root(data_dir, tag)
    spec_dir = rel
    local = os.path.join(root, *rel.split("/"))
    if os.path.isfile(local):
        return root, local
    if not allow_download:
        raise FileNotFoundError(f"No setup for {spec_dir} yet, and downloads are off (Gear tab).")
    refs = [tag, "master"] if tag and tag != "master" else ["master"]
    last = None
    for ref in refs:
        try:
            _fetch_tree(root, ref, rel, set())
            if ref != tag:
                say(f"The {tag} release has no setup for {spec_dir}; using the newest one instead.")
            return root, local
        except urllib.error.HTTPError as ex:
            last = ex
            if ex.code != 404:
                raise
    raise FileNotFoundError(f"WoWSims has no setup for {spec_dir} ({last}).")


def list_gear_sets(data_dir, tag, allow_download):
    """Repo paths of every gear set WoWSims recommends in this release (one GitHub request, then kept)."""
    cache = os.path.join(specs_root(data_dir, tag), "gear_sets.json")
    try:
        with open(cache, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        pass
    if not allow_download:
        raise FileNotFoundError("No gear lists yet, and downloads are off (Gear tab).")
    try:
        raw = _get(f"https://api.github.com/repos/{REPO}/git/trees/{tag or 'master'}?recursive=1")
    except urllib.error.HTTPError as ex:
        if ex.code != 404:
            raise
        raw = _get(f"https://api.github.com/repos/{REPO}/git/trees/master?recursive=1")
    paths = [t.get("path", "") for t in json.loads(raw.decode("utf-8")).get("tree", [])]
    paths = sorted(p for p in paths if re.match(r"ui/specs/.+/gear_sets/.+\.gear\.(json|siml)$", p))
    if not paths:
        raise ValueError("WoWSims' list of gear sets came back empty.")
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    with open(cache + ".tmp", "w", encoding="utf-8") as f:
        json.dump(paths, f)
    os.replace(cache + ".tmp", cache)
    return paths


def drop_old_specs(data_dir, tag):
    """Delete the setups and lists kept for engine versions that aren't installed any more."""
    folder = os.path.dirname(specs_root(data_dir, tag))
    for name in os.listdir(folder) if os.path.isdir(folder) else []:
        if name not in (tag, "master") and re.fullmatch(r"v\d+\.\d+\.\d+", name):
            shutil.rmtree(os.path.join(folder, name), ignore_errors=True)


def _fetch_tree(root, ref, rel, seen):
    if rel in seen:
        return
    seen.add(rel)
    data = _get(f"https://raw.githubusercontent.com/{REPO}/{ref}/{rel}")
    dest = os.path.join(root, *rel.split("/"))
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    with open(dest + ".tmp", "wb") as f:
        f.write(data)
    os.replace(dest + ".tmp", dest)
    for used in USE_RE.findall(data.decode("utf-8", errors="replace")):
        _fetch_tree(root, ref, _repo_path(rel, used), seen)


def parse_setup(cli, root, siml_path):
    """IndividualSimSettings JSON of a setup file, read by the CLI itself (it knows SIML)."""
    rel = os.path.relpath(siml_path, root)
    res = _run([cli, "siml", "parse", "-json", rel], cwd=root, timeout=120)
    if res.returncode != 0:
        raise ValueError(f"The sim engine couldn't read {rel}: {(res.stderr or res.stdout).strip()[:300]}")
    return json.loads(res.stdout)


def run_sim(cli, request, workdir, name="req"):
    """Run one RaidSimRequest. Returns the player's average DPS."""
    req = os.path.join(workdir, f"{name}.json")
    out = os.path.join(workdir, f"{name}.out.json")
    with open(req, "w", encoding="utf-8") as f:
        json.dump(request, f)
    res = _run([cli, "sim", "--infile", req, "--outfile", out], cwd=workdir)
    if res.returncode != 0 or not os.path.isfile(out):
        raise ValueError(f"Sim failed: {(res.stderr or res.stdout).strip()[:300]}")
    with open(out, encoding="utf-8") as f:
        data = json.load(f)
    if data.get("error"):
        msg = data["error"].get("message", str(data["error"])) if isinstance(data["error"], dict) else data["error"]
        raise ValueError(f"Sim error: {str(msg).splitlines()[0][:300]}")
    return float(data["raidMetrics"]["parties"][0]["players"][0]["dps"]["avg"])
