"""Installs Ollama and downloads a model, only when the player has allowed it (setting llm.allow_install).

Where things come from:
  - Ollama's Windows installer: the latest official release of github.com/ollama/ollama. Before it runs, its
    SHA-256 must match the release's sha256sum.txt (when the release has one) and it must carry a valid
    Authenticode signature from Ollama. Otherwise nothing is installed.
  - Models: pulled by Ollama itself, from Ollama's model library, through its local API.
The installer runs silently for the current Windows user (Ollama installs per user; no admin prompt)."""
import hashlib
import json
import os
import shutil
import subprocess
import time
import urllib.request

RELEASES = "https://api.github.com/repos/ollama/ollama/releases/latest"
ASSET = "OllamaSetup.exe"
UA = {"User-Agent": "IdiotSuiteCompanion", "Accept": "application/vnd.github+json"}


class SetupError(Exception):
    """Something went wrong; the message says what, in plain words."""


def find_ollama():
    """Path of ollama.exe if Ollama is installed, else None."""
    found = shutil.which("ollama")
    if found:
        return found
    local = os.environ.get("LOCALAPPDATA", "")
    for p in (os.path.join(local, "Programs", "Ollama", "ollama.exe"),
              os.path.join(os.environ.get("ProgramFiles", ""), "Ollama", "ollama.exe")):
        if p and os.path.isfile(p):
            return p
    return None


def is_running(url, timeout=3):
    try:
        with urllib.request.urlopen(url.rstrip("/") + "/api/tags", timeout=timeout) as r:
            return r.status == 200
    except Exception:
        return False


def has_model(url, model):
    try:
        with urllib.request.urlopen(url.rstrip("/") + "/api/tags", timeout=5) as r:
            names = [m.get("name", "") for m in json.loads(r.read().decode("utf-8")).get("models", [])]
    except Exception:
        return False
    want = model if ":" in model else model + ":latest"
    return want in names or model in names


def latest_installer(timeout=15):
    """(version, download url, size in bytes, sha256 or None) of the newest Ollama release."""
    with urllib.request.urlopen(urllib.request.Request(RELEASES, headers=UA), timeout=timeout) as r:
        rel = json.loads(r.read().decode("utf-8"))
    assets = {a.get("name"): a for a in rel.get("assets", [])}
    a = assets.get(ASSET)
    if not a:
        raise SetupError(f"The latest Ollama release ({rel.get('tag_name')}) has no {ASSET}.")
    sha = None
    sums = assets.get("sha256sum.txt")
    if sums:
        with urllib.request.urlopen(urllib.request.Request(sums["browser_download_url"], headers=UA),
                                    timeout=timeout) as r:
            for line in r.read().decode("utf-8", "replace").splitlines():
                parts = line.split()
                if len(parts) == 2 and parts[1].lstrip("*./") == ASSET:
                    sha = parts[0].lower()
    return rel.get("tag_name", ""), a["browser_download_url"], int(a.get("size") or 0), sha


def download(url, dest, progress=None, expect_sha=None, chunk=1 << 20):
    h = hashlib.sha256()
    tmp = dest + ".part"
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA["User-Agent"]}),
                                timeout=60) as r, open(tmp, "wb") as f:
        total = int(r.headers.get("Content-Length") or 0)
        done = 0
        while True:
            block = r.read(chunk)
            if not block:
                break
            f.write(block)
            h.update(block)
            done += len(block)
            if progress:
                progress(f"Downloading Ollama: {done >> 20} of {total >> 20} MB", done, total)
    if expect_sha and h.hexdigest().lower() != expect_sha:
        os.remove(tmp)
        raise SetupError("The Ollama download doesn't match the checksum on its release page, so it wasn't installed.")
    os.replace(tmp, dest)
    return dest


def check_signature(path, runner=subprocess.run):
    """True if Windows says the file is validly signed by Ollama."""
    script = ("$s = Get-AuthenticodeSignature -LiteralPath $env:ISC_FILE; "
              "Write-Output ($s.Status.ToString() + '|' + $s.SignerCertificate.Subject)")
    env = dict(os.environ, ISC_FILE=path)
    out = runner(["powershell", "-NoProfile", "-NonInteractive", "-Command", script], capture_output=True,
                 text=True, timeout=60, env=env, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    status, _, subject = (out.stdout or "").strip().partition("|")
    return status == "Valid" and "ollama" in subject.lower(), f"{status} {subject}".strip()


def run_installer(path, runner=subprocess.run):
    res = runner([path, "/VERYSILENT", "/NORESTART", "/SUPPRESSMSGBOXES"], timeout=900)
    if res.returncode != 0:
        raise SetupError(f"The Ollama installer stopped with code {res.returncode}.")


def start(url, wait=60):
    """Start Ollama if it isn't answering yet, and wait for it."""
    if is_running(url):
        return True
    exe = find_ollama()
    if exe:
        app = os.path.join(os.path.dirname(exe), "ollama app.exe")
        try:
            if os.path.isfile(app):
                subprocess.Popen([app], creationflags=getattr(subprocess, "DETACHED_PROCESS", 0))
            else:
                subprocess.Popen([exe, "serve"], creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        except OSError:
            pass
    end = time.time() + wait
    while time.time() < end:
        if is_running(url):
            return True
        time.sleep(1)
    return False


def install_ollama(work_dir, url, progress=None):
    """Download, verify and install Ollama, then start it."""
    if os.name != "nt":
        raise SetupError("Installing Ollama from the companion only works on Windows.")
    say = progress or (lambda *a: None)
    say("Looking up the latest Ollama release...", 0, 0)
    version, dl, size, sha = latest_installer()
    os.makedirs(work_dir, exist_ok=True)
    path = os.path.join(work_dir, ASSET)
    download(dl, path, progress, sha)
    say("Checking Ollama's signature...", 0, 0)
    ok, who = check_signature(path)
    if not ok:
        raise SetupError(f"The Ollama installer isn't validly signed by Ollama ({who}), so it wasn't installed.")
    say(f"Installing Ollama {version}...", 0, 0)
    run_installer(path)
    try:
        os.remove(path)
    except OSError:
        pass
    say("Starting Ollama...", 0, 0)
    if not start(url):
        raise SetupError("Ollama was installed but didn't start. Start it from the Start menu, then try again.")
    return version


def pull_model(url, model, progress=None, timeout=60):
    """Download a model through the local Ollama, reporting progress."""
    req = urllib.request.Request(url.rstrip("/") + "/api/pull", data=json.dumps({"model": model, "stream": True}).encode(),
                                 headers={"Content-Type": "application/json"})
    last = ""
    with urllib.request.urlopen(req, timeout=timeout) as r:
        for raw in r:
            try:
                msg = json.loads(raw.decode("utf-8"))
            except ValueError:
                continue
            if msg.get("error"):
                raise SetupError(f"Ollama couldn't download {model}: {msg['error']}")
            last = msg.get("status", last)
            total, done = int(msg.get("total") or 0), int(msg.get("completed") or 0)
            if progress:
                text = f"{model}: {last}" + (f" {done >> 20} of {total >> 20} MB" if total else "")
                progress(text, done, total)
    if last != "success":
        raise SetupError(f"Downloading {model} didn't finish ({last or 'no answer'}).")
    return True


def ensure(url, model, work_dir, progress=None):
    """Install Ollama if it's missing, start it, and download the model if it's missing. Returns what was done."""
    from .llm import is_local_url
    if not is_local_url(url):
        raise SetupError("The Ollama address in Settings isn't on this PC, so the companion won't install anything for it.")
    done = []
    if not find_ollama() and not is_running(url):
        done.append("Installed Ollama " + install_ollama(work_dir, url, progress))
    elif not start(url):
        raise SetupError("Ollama is installed but isn't answering. Start it from the Start menu, then try again.")
    if not has_model(url, model):
        pull_model(url, model, progress)
        done.append(f"Downloaded {model}")
    return done


def stop(runner=subprocess.run):
    """Stop Ollama on this PC (its tray app and its server). Returns True if anything was stopped."""
    if os.name != "nt":
        return False
    stopped = False
    for image in ("ollama app.exe", "ollama.exe"):
        try:
            res = runner(["taskkill", "/F", "/IM", image], capture_output=True, text=True, timeout=20,
                         creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            stopped = stopped or res.returncode == 0
        except (OSError, subprocess.SubprocessError):
            pass
    return stopped


def start_with_companion(llm_cfg, starter=None):
    """When the companion starts: start Ollama if the LLM is on, this is allowed, Ollama is installed on this
    PC and it isn't running yet. Returns "started", "running", "failed" or None (nothing to do)."""
    from .llm import is_local_url
    url = llm_cfg.get("url", "http://127.0.0.1:11434")
    if not (llm_cfg.get("enabled") and llm_cfg.get("start_ollama", True) and is_local_url(url)):
        return None
    if is_running(url):
        return "running"
    if not find_ollama():
        return None
    return "started" if (starter or start)(url) else "failed"
