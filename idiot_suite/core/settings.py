"""App settings: one JSON file in the app's data folder, merged over defaults."""
import copy
import os

from . import atomic, paths

RUN_MODES = ("after_logout", "while_playing", "manual")

# When each part of the companion uses the local LLM: "play" (also while WoW is open), "logout" (only once it's closed), "ask" (only
# for a question you typed) or "off". Stored in llm.parts; the first one is what a part does that isn't stored there.
LLM_PARTS = {"chat": ("logout", "play", "off"), "guide": ("play", "logout", "off"), "gear": ("ask", "off")}
LLM_PART_NAMES = {"chat": "Checking chat", "guide": "Leveling guide and your quest notes", "gear": "Gear questions"}
LLM_WHEN = {"play": "As I play", "logout": "After I log out", "ask": "When I ask", "off": "Off"}

DEFAULTS = {
    "first_run_done": False,
    "wow_dir": "",
    "account": "",
    "run_mode": "after_logout",       # after_logout | while_playing | manual
    "settle_seconds": 3,              # wait after WoW closes before reading its files
    "poll_seconds": 10,               # how often to check whether WoW is running
    "start_with_windows": False,
    "check_updates": True,
    "close_quits": False,  # closing the window quits the companion and stops Ollama (instead of the tray)
    # auto_update: update the bundled Idiot Suite addons you have when the companion starts
    # checkup_kept: overlaps between your addons that you want to keep (see core/checkup.py)
    # github: {addon: what the companion installed from GitHub}; github_auto: update those once a day (downloads)
    # compare: show this PC's addons to your other computers, and share the settings you pick (needs sharing)
    # same: also get the addons and versions the others have, and share the settings of all of them (needs compare)
    "addons": {"auto_update": True, "checkup_kept": [], "github": {}, "github_auto": False, "compare": False, "same": False},
    "sharing": {"folder": ""},        # a synced folder to share with your other computers ("" = off)
    "old_companion_dir": "",          # where the old scripts lived (for the one-time import)
    "llm": {
        "enabled": False,
        "url": "http://127.0.0.1:11434",
        "model": "phi4-mini",
        "keep_alive": "1m",
        "parts": {},                  # {"chat": "play", ...}, see LLM_PARTS
        "allow_install": False,
        "start_ollama": True,         # start Ollama (if installed) when the companion starts       # may the companion download/install Ollama and models? (asks each time too)
    },
    "modules": {
        "chatfilter": {
            "enabled": True,
            "channels": "general,trade",
            "batch": 10,              # small models mix lines up in bigger batches
            "chatter": "skip",
            "review": True,           # the LLM settles what the addon hid or dimmed; only unsure ones are left
            "max_features": 25000,
            "max_log_mb": 10,
            "every_lines": 200,       # while playing: train after this many new lines
        },
        "mobstats": {
            "enabled": True,
            "max_log_mb": 50,
            "interval_minutes": 5,    # while playing: update at most this often
        },
        "play": {
            "enabled": True,
            "interval_minutes": 5,    # while playing: update at most this often
        },
        "gear": {
            "enabled": True,
            "accuracy": "normal",     # fast | normal | precise (1,000 / 3,000 / 10,000 fights per run)
            "downloads_ok": False,    # the player agreed to download the sim engine and spec setups
            "auto_update": False,     # keep the sim engine and gear lists current (asks GitHub about once a week)
            "cli_path": "",
            "survival": {},           # your own Stamina/Armor/... weights, added to the simmed ones
            "survival_custom": False, # False: use Pawn's starter values until you change them
        },
    },
}


def _merge(base, over):
    out = copy.deepcopy(base)
    for k, v in (over or {}).items():
        if isinstance(v, dict) and isinstance(out.get(k), dict):
            out[k] = _merge(out[k], v)
        else:
            out[k] = v
    return out


class Settings:
    def __init__(self, folder=None):
        self.folder = folder or paths.data_dir()
        self.path = os.path.join(self.folder, "settings.json")
        self.data = _merge(DEFAULTS, atomic.read_json(self.path))
        cf = self.data["modules"]["chatfilter"]
        if not self.data.get("batch_10_done"):  # 25 was the default before 0.4.0; small models mislabel that many
            if cf.get("batch") == 25:
                cf["batch"] = 10
            self.data["batch_10_done"] = True
        if self.data.get("run_mode") not in RUN_MODES:
            self.data["run_mode"] = "after_logout"

    def save(self):
        atomic.write_json(self.path, self.data)

    # convenience
    def get(self, key, default=None):
        return self.data.get(key, default)

    def module(self, mid):
        return self.data["modules"].setdefault(mid, {})

    @property
    def llm(self):
        return self.data["llm"]

    def llm_when(self, part):
        """When this part uses the LLM: one of LLM_PARTS[part]."""
        parts = self.llm.get("parts")
        when = parts.get(part) if isinstance(parts, dict) else None
        if when in LLM_PARTS[part]:
            return when
        # before there was a choice per part, chat went by the run mode
        return "play" if part == "chat" and self.get("run_mode") == "while_playing" else LLM_PARTS[part][0]

    @property
    def wow_dir(self):
        return self.data.get("wow_dir") or ""
