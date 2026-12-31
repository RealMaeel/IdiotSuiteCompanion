"""Optional local LLM (Ollama). Nothing here is required: every feature works with the LLM off.

check() reports whether Ollama answers, which models are installed, and whether Ollama could be
reached from other machines (it should listen on 127.0.0.1 only). All checks stay on this PC.
"""
import ipaddress
import json
import os
import re
import subprocess
import urllib.error
import urllib.parse
import urllib.request

PORT = 11434


def list_models(url, timeout=5):
    """Installed model names, or raise OSError/URLError if Ollama doesn't answer."""
    with urllib.request.urlopen(url.rstrip("/") + "/api/tags", timeout=timeout) as r:
        data = json.loads(r.read().decode("utf-8"))
    return sorted(m.get("name", "") for m in data.get("models", []) if m.get("name"))


def pick_installed(models, wanted):
    """The installed model that is the wanted one; the wanted name itself if it isn't installed. A name without a size (phi4-mini)
    takes any installed size, but ministral-3:8b never turns into ministral-3:3b."""
    for m in models:
        if m.removesuffix(":latest") == wanted.removesuffix(":latest"):
            return m
    return next((m for m in models if ":" not in wanted and m.split(":")[0] == wanted), wanted)


def _is_loopback_host(host):
    host = (host or "").strip().strip("[]").lower()
    if host in ("", "localhost"):
        return True
    try:
        return ipaddress.ip_address(host).is_loopback
    except ValueError:
        return False


def host_setting_values():
    """Every OLLAMA_HOST value we can see: this process, and on Windows the user and system
    environment in the registry (Ollama's tray app reads those, and this process may not)."""
    vals = []
    if os.environ.get("OLLAMA_HOST"):
        vals.append(("this session", os.environ["OLLAMA_HOST"]))
    if os.name == "nt":
        try:
            import winreg
            spots = [(winreg.HKEY_CURRENT_USER, r"Environment", "user setting"),
                     (winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment",
                      "system setting")]
            for hive, key, label in spots:
                try:
                    with winreg.OpenKey(hive, key) as k:
                        v, _ = winreg.QueryValueEx(k, "OLLAMA_HOST")
                        if v:
                            vals.append((label, str(v)))
                except OSError:
                    pass
        except ImportError:
            pass
    return vals


def parse_host_value(v):
    """'0.0.0.0', '0.0.0.0:11434', 'http://192.168.1.5:11434', ':11434' -> host part."""
    v = v.strip()
    if "://" in v:
        return urllib.parse.urlparse(v).hostname or ""
    if v.startswith("["):
        return v[1:v.find("]")] if "]" in v else v
    if v.count(":") == 1:
        return v.split(":", 1)[0]
    return v


def listening_addresses(netstat_text=None):
    """Local addresses listening on port 11434, read from `netstat -an`."""
    if netstat_text is None:
        try:
            cmd = ["netstat", "-an", "-p", "TCP"] if os.name == "nt" else ["netstat", "-ltn"]
            netstat_text = subprocess.run(cmd, capture_output=True, text=True, timeout=15,
                                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)).stdout
        except Exception:
            return None
    out = []
    for line in netstat_text.splitlines():
        if "LISTEN" not in line.upper():
            continue
        for tok in line.split():
            m = re.match(r"^(\[?[0-9a-fA-F:.*]+\]?):(\d+)$", tok)
            if m and int(m.group(2)) == PORT:
                out.append(m.group(1).strip("[]"))
                break
    return out


def exposure_warnings(netstat_text=None, host_values=None):
    """Plain-language warnings if Ollama could be reached from other machines."""
    warns = []
    for label, v in (host_setting_values() if host_values is None else host_values):
        h = parse_host_value(v)
        if not _is_loopback_host(h):
            warns.append(f"OLLAMA_HOST ({label}) is set to {v}, so Ollama accepts connections from other "
                         f"machines. Remove it or set it to 127.0.0.1 to keep chat logs on this PC.")
    addrs = listening_addresses(netstat_text)
    for a in addrs or []:
        if a in ("0.0.0.0", "::", "*") or not _is_loopback_host(a):
            warns.append(f"Ollama is listening on {a}:{PORT}, which other machines can reach. "
                         f"Set it to 127.0.0.1 only.")
            break
    return warns


def check(url):
    """Status for the Settings tab: {'ok', 'models', 'error', 'warnings'}."""
    res = {"ok": False, "models": [], "error": "", "warnings": []}
    host = urllib.parse.urlparse(url).hostname or ""
    if not _is_loopback_host(host):
        res["warnings"].append(f"The Ollama address {url} is not on this PC. The companion only talks to a "
                               f"local Ollama, so chat logs never leave your computer.")
        res["error"] = "Address is not local."
        return res
    try:
        res["models"] = list_models(url)
        res["ok"] = True
    except (urllib.error.URLError, OSError, ValueError) as ex:
        res["error"] = f"Ollama isn't answering at {url} ({getattr(ex, 'reason', ex)})."
    res["warnings"] += exposure_warnings()
    return res


def is_local_url(url):
    return _is_loopback_host(urllib.parse.urlparse(url).hostname or "")
