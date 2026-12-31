"""Where things live: the app's own data folder, and the player's WoW Forever install."""
import glob
import os

from .. import APP_ID

FOREVER_DIR = "_forever_"

# Addons the app knows about, by folder name -> display name.
SUITE_ADDONS = {
    "IdiotFilter": "Idiot Filter",
    "IdiotFilter_Notes": "Idiot Filter Notes",
    "IdiotCheck_MobStats": "Idiot Check - Mob Stats",
    "IdiotCheck_Range": "Idiot Check - Range",
    "IdiotCheck_Gear": "Idiot Check - Gear",
    "IdiotPrep": "Idiot Prep",
    "IdiotStash": "Idiot Stash",
}


def data_dir():
    """The app's own folder for settings, state and learned data (never inside the WoW folder)."""
    override = os.environ.get("IDIOT_SUITE_DATA")
    if override:
        base = override
    elif os.name == "nt":
        base = os.path.join(os.environ.get("LOCALAPPDATA") or os.path.expanduser("~"), APP_ID)
    else:
        base = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), APP_ID)
    os.makedirs(base, exist_ok=True)
    return base


def is_wow_dir(path):
    """True if path looks like a WoW game folder (holds Interface\\AddOns or WTF)."""
    if not path:
        return False
    return os.path.isdir(os.path.join(path, "Interface", "AddOns")) or os.path.isdir(os.path.join(path, "WTF"))


def normalize_wow_dir(path):
    """Accept the WoW root or the _forever_ folder; return the _forever_ folder when it exists."""
    if not path:
        return ""
    path = os.path.normpath(os.path.expanduser(path.strip().strip('"')))
    sub = os.path.join(path, FOREVER_DIR)
    if os.path.isdir(sub):
        return sub
    return path


def find_wow_candidates():
    """Usual WoW Forever locations that exist on this PC."""
    roots = []
    for env in ("ProgramFiles(x86)", "ProgramFiles", "ProgramW6432"):
        v = os.environ.get(env)
        if v:
            roots.append(os.path.join(v, "World of Warcraft"))
    for drive in "CDEFG":
        roots += [f"{drive}:\\World of Warcraft", f"{drive}:\\Games\\World of Warcraft",
                  f"{drive}:\\Program Files (x86)\\World of Warcraft", f"{drive}:\\Program Files\\World of Warcraft"]
    seen, out = set(), []
    for r in roots:
        cand = os.path.normpath(os.path.join(r, FOREVER_DIR))
        key = cand.lower()
        if key not in seen and is_wow_dir(cand):
            seen.add(key)
            out.append(cand)
    return out


def accounts(wow_dir):
    """Account folder names under WTF\\Account (skips SavedVariables)."""
    base = os.path.join(wow_dir or "", "WTF", "Account")
    if not os.path.isdir(base):
        return []
    return sorted(d for d in os.listdir(base)
                  if os.path.isdir(os.path.join(base, d)) and d.lower() != "savedvariables")


def installed_addons(wow_dir):
    """Folder names of Idiot Suite addons installed in this WoW folder."""
    base = os.path.join(wow_dir or "", "Interface", "AddOns")
    return [name for name in SUITE_ADDONS if os.path.isdir(os.path.join(base, name))]


def addon_dir(wow_dir, name):
    return os.path.join(wow_dir, "Interface", "AddOns", name)


def logs_dir(wow_dir):
    return os.path.join(wow_dir, "Logs")


def saved_variables(wow_dir, account, addon_file):
    """Path of one addon's SavedVariables file, or every match when no account is set."""
    if account:
        return [os.path.join(wow_dir, "WTF", "Account", account, "SavedVariables", addon_file)]
    return glob.glob(os.path.join(wow_dir, "WTF", "Account", "*", "SavedVariables", addon_file))
