"""Updates from the companion's own GitHub releases.

check(): each time the companion starts (if turned on) and whenever you press "Check for updates", asks GitHub
for the newest release. Nothing is downloaded unless you press "Update now"; then the release's installer is
downloaded, checked against the SHA-256 in that release's SHA256SUMS.txt (no checksum, no install), and run.
It updates the installed app in place and starts it again. A portable copy just gets the release page."""
import hashlib
import json
import os
import re
import subprocess
import sys
import urllib.request

from .. import REPO, VERSION

UA = {"Accept": "application/vnd.github+json", "User-Agent": "IdiotSuiteCompanion"}


class UpdateError(Exception):
    pass


def _ver(v):
    return tuple(int(x) for x in re.findall(r"\d+", v or "0")[:3])


def latest(timeout=8):
    """The newest release: {version, url, setup_url, setup_name, sums_url}."""
    req = urllib.request.Request(f"https://api.github.com/repos/{REPO}/releases/latest", headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = json.loads(r.read().decode("utf-8"))
    out = {"version": data.get("tag_name", ""), "url": data.get("html_url", ""),
           "setup_url": "", "setup_name": "", "sums_url": ""}
    for a in data.get("assets", []):
        name = a.get("name", "")
        if name.startswith("IdiotSuiteCompanion-Setup-") and name.endswith(".exe"):
            out["setup_url"], out["setup_name"] = a.get("browser_download_url", ""), name
        elif name == "SHA256SUMS.txt":
            out["sums_url"] = a.get("browser_download_url", "")
    return out


def check(timeout=8):
    """The newest release (see latest()) if it's newer than this copy, else None."""
    rel = latest(timeout)
    return rel if _ver(rel["version"]) > _ver(VERSION) else None


def is_installed():
    """True for the copy Setup installed (it can update itself); False for a portable copy or source."""
    if not getattr(sys, "frozen", False):
        return False
    return os.path.isfile(os.path.join(os.path.dirname(sys.executable), "unins000.exe"))


def _get(url, timeout=60):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA["User-Agent"]}),
                                  timeout=timeout)


def download_installer(rel, work_dir, progress=None):
    """Download the release's installer and check its SHA-256. Returns the file's path."""
    if not rel.get("setup_url"):
        raise UpdateError("This release has no installer to download.")
    if not rel.get("sums_url"):
        raise UpdateError("This release has no checksums, so it can't be checked; it wasn't downloaded.")
    with _get(rel["sums_url"], 30) as r:
        sums = r.read().decode("utf-8", "replace")
    want = None
    for line in sums.splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[1].lstrip("*") == rel["setup_name"]:
            want = parts[0].lower()
    if not want:
        raise UpdateError("The release's checksums don't list its installer, so it wasn't downloaded.")
    os.makedirs(work_dir, exist_ok=True)
    dest = os.path.join(work_dir, rel["setup_name"])
    h = hashlib.sha256()
    with _get(rel["setup_url"]) as r, open(dest + ".part", "wb") as f:
        total, done = int(r.headers.get("Content-Length") or 0), 0
        while True:
            block = r.read(1 << 20)
            if not block:
                break
            f.write(block)
            h.update(block)
            done += len(block)
            if progress:
                progress(f"Downloading the update: {done >> 20} of {total >> 20} MB")
    if h.hexdigest().lower() != want:
        os.remove(dest + ".part")
        raise UpdateError("The download doesn't match the release's checksum, so it wasn't installed.")
    os.replace(dest + ".part", dest)
    return dest


def start_installer(path, popen=subprocess.Popen, pid=None, log=None):
    """Run the installer once this app has quit: a hidden PowerShell step waits for this process to end
    (the installer won't run while the companion is open, and with no questions it would just cancel),
    then starts it with a progress window and no questions. The installer updates the app, writes its log
    next to itself, and starts the companion again. The caller quits right after this.
    Raises UpdateError if the hidden step didn't stay running: then quitting would leave nothing to install."""
    log = log or os.path.splitext(path)[0] + ".log"
    script = ("Wait-Process -Id ([int]$env:ISC_PID) -Timeout 120 -ErrorAction SilentlyContinue; "
              "Start-Sleep -Seconds 1; "
              "Start-Process -FilePath $env:ISC_SETUP -ArgumentList @('/SILENT', '/SP-', '/SUPPRESSMSGBOXES', "
              "'/NORESTART', '/CLOSEAPPLICATIONS', ('/LOG=\"' + $env:ISC_LOG + '\"'))")
    env = dict(os.environ, ISC_PID=str(pid or os.getpid()), ISC_SETUP=path, ISC_LOG=log)
    # CREATE_NO_WINDOW, not DETACHED_PROCESS: PowerShell needs a console, even a hidden one
    step = popen(["powershell", "-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", script],
                 env=env, close_fds=True,
                 creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)
                 | getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0))
    try:
        code = step.wait(timeout=2)
    except subprocess.TimeoutExpired:
        return log  # it's waiting for this app to close, as it should
    raise UpdateError(f"the step that runs the installer stopped (code {code}). "
                      f"Quit the companion and run {path} yourself.")
