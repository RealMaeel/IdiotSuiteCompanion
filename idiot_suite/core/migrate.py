"""One-time import from the old companion scripts, so nothing learned is lost.

Old layout (next to the scripts):
  idiot_filter_data\\labels.sqlite   all LLM labels
  idiot_filter_data\\state.json      {"offset": chat log read position}
  mobstats_data.json                 {"offset": ..., "mobs": {...}}
"""
import os
import shutil

from . import atomic


def looks_like_old_companion(folder):
    if not folder or not os.path.isdir(folder):
        return False
    return (os.path.isfile(os.path.join(folder, "idiot_filter_trainer.py"))
            or os.path.isfile(os.path.join(folder, "mobstats_learner.py"))
            or os.path.isdir(os.path.join(folder, "idiot_filter_data"))
            or os.path.isfile(os.path.join(folder, "mobstats_data.json")))


def find_old_companion():
    """Usual places RealMaeel's scripts lived: a 'companion' folder on the Desktop (also OneDrive's)."""
    home = os.path.expanduser("~")
    cands = [os.path.join(home, "Desktop", "companion"),
             os.path.join(home, "OneDrive", "Desktop", "companion"),
             os.path.join(home, "Documents", "companion")]
    od = os.environ.get("OneDrive")
    if od:
        cands.insert(0, os.path.join(od, "Desktop", "companion"))
    for c in cands:
        if looks_like_old_companion(c):
            return c
    return ""


def old_data_summary(folder):
    out = []
    db = os.path.join(folder, "idiot_filter_data", "labels.sqlite")
    if os.path.isfile(db):
        out.append(f"Chat Filter labels ({os.path.getsize(db) // 1024} KB)")
    if os.path.isfile(os.path.join(folder, "mobstats_data.json")):
        mobs = atomic.read_json(os.path.join(folder, "mobstats_data.json")).get("mobs", {})
        out.append(f"Mob Stats data ({len(mobs)} mobs)")
    return out


def import_old(folder, states, say=print):
    """Copy old data into the modules' folders. Never overwrites data the app already has.
    states: {"chatfilter": ModuleState, "mobstats": ModuleState}. Returns list of what was imported."""
    done = []
    old_db = os.path.join(folder, "idiot_filter_data", "labels.sqlite")
    cf = states.get("chatfilter")
    if cf and os.path.isfile(old_db):
        new_db = cf.file("labels.sqlite")
        if os.path.exists(new_db):
            say("Chat Filter already has its own labels; skipped the old ones.")
        else:
            shutil.copy2(old_db, new_db)
            off = atomic.read_json(os.path.join(folder, "idiot_filter_data", "state.json")).get("offset", 0)
            cf.set("offset", int(off or 0))
            cf.save()
            done.append("Chat Filter labels and chat log position")
    old_ms = os.path.join(folder, "mobstats_data.json")
    ms = states.get("mobstats")
    if ms and os.path.isfile(old_ms):
        new_ms = ms.file("mobstats_data.json")
        if os.path.exists(new_ms):
            say("Mob Stats already has its own data; skipped the old file.")
        else:
            shutil.copy2(old_ms, new_ms)
            done.append("Mob Stats data and combat log position")
    for d in done:
        say(f"Imported {d} from {folder}.")
    if done:
        say("Stop the old scripts if they still run, so lines aren't labeled twice.")
    return done
