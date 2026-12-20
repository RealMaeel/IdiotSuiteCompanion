"""Optional update check: at most once a day, asks GitHub for the newest release and only tells the
player. It never downloads or installs anything by itself."""
import json
import re
import time
import urllib.request

from .. import REPO, VERSION

DAY = 24 * 3600


def _ver(v):
    return tuple(int(x) for x in re.findall(r"\d+", v or "0")[:3])


def check(state, force=False, timeout=8):
    """Returns (newer_version or None, url). state: a dict-like that keeps 'last_check'."""
    if not force and time.time() - float(state.get("last_check", 0) or 0) < DAY:
        return state.get("newer"), state.get("newer_url", "")
    req = urllib.request.Request(f"https://api.github.com/repos/{REPO}/releases/latest",
                                 headers={"Accept": "application/vnd.github+json",
                                          "User-Agent": "IdiotSuiteCompanion"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = json.loads(r.read().decode("utf-8"))
    tag = data.get("tag_name", "")
    newer = tag if _ver(tag) > _ver(VERSION) else None
    state["last_check"] = time.time()
    state["newer"] = newer
    state["newer_url"] = data.get("html_url", "")
    return newer, state["newer_url"]
