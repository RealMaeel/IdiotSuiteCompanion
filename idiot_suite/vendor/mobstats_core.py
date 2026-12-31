#!/usr/bin/env python3
"""
Idiot Combat - Mob Stats companion.

Reads WoW's combat log file (Logs\\WoWCombatLog.txt, written while combat logging is on;
the addon turns it on at login, or type /combatlog) and counts, for every mob you fought:
how often your spells of each school hit, were fully resisted, partly resisted, or the mob
was immune, and how often your melee/ranged attacks were dodged, parried, blocked or missed.
It also records the spells each mob uses: how often it casts them, how often they land on a
player as a debuff, and which ones it buffs itself with. The addon sorts those into fear, stun,
sleep, charm and the rest in game, where it can read each spell's description.

It writes Interface\\AddOns\\IdiotCombat\\MobStats\\MobStatsLearned.lua, which the addon loads on
your next login or /reload. No AI, no internet: it just counts. Python 3.9+, no packages.

Examples
  python mobstats_learner.py --wow "C:\\Program Files (x86)\\World of Warcraft\\_forever_"
  python mobstats_learner.py --wow "..." --watch 300      (keep running, update every 5 minutes)
  python mobstats_learner.py --wow "..." --max-log-mb 100 (delete the log at 100 MB instead of 50; 0 = never)
"""
import argparse
import csv
import json
import os
import re
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
DATA_FILE = os.path.join(HERE, "mobstats_data.json")

SCHOOLS = [(1, "physical"), (2, "holy"), (4, "fire"), (8, "nature"), (16, "frost"), (32, "shadow"), (64, "arcane")]
MISS_FIELD = {"RESIST": "r", "IMMUNE": "i", "DODGE": "d", "PARRY": "a", "BLOCK": "b", "MISS": "m", "DEFLECT": "a"}
MINE = 0x1  # COMBATLOG_OBJECT_AFFILIATION_MINE: you and your pet
TYPE_PLAYER = 0x400  # COMBATLOG_OBJECT_TYPE_PLAYER
FRIENDLY = 0x10  # COMBATLOG_OBJECT_REACTION_FRIENDLY: your totems and guardians are "Creature" too
MOB_EVENTS = ("SPELL_CAST_START", "SPELL_CAST_SUCCESS", "SPELL_AURA_APPLIED", "SPELL_DAMAGE", "SPELL_MISSED",
              "SPELL_PERIODIC_DAMAGE", "SPELL_HEAL", "SPELL_SUMMON", "SPELL_INTERRUPT")
GUID_RE = re.compile(r"^(Creature|Vehicle)-\d+-\d+-\d+-\d+-(\d+)-")


def schools_of(mask):
    try:
        mask = int(mask, 16) if isinstance(mask, str) and mask.lower().startswith("0x") else int(mask)
    except (TypeError, ValueError):
        return []
    return [name for bit, name in SCHOOLS if mask & bit]


def npc_id(guid):
    m = GUID_RE.match(guid or "")
    return int(m.group(2)) if m else None


def flags(v):
    try:
        return int(v, 16) if v.lower().startswith("0x") else int(v)
    except (AttributeError, ValueError):
        return 0


def seconds(stamp):
    """'12/19/2026 20:01:02.123-6' or '12/19 20:01:02.123' -> seconds of day (for de-duplication only)."""
    m = re.search(r"(\d+):(\d+):(\d+(?:\.\d+)?)", stamp)
    if not m:
        return 0.0
    return int(m.group(1)) * 3600 + int(m.group(2)) * 60 + float(m.group(3))


def resisted_amount(f):
    """Partial resist amount from a *_DAMAGE line. The suffix ends with
    resisted, blocked, absorbed, critical, glancing, crushing, isOffHand (critical..isOffHand are 1/nil);
    some clients add a field after, so look for that pattern near the end."""
    for extra in (0, 1, 2):
        end = len(f) - extra
        tail = f[end - 4:end]
        if len(tail) == 4 and all(x in ("1", "nil") for x in tail):
            try:
                return int(f[end - 7])
            except (ValueError, IndexError):
                return 0
    return 0


class Learner:
    def __init__(self, data):
        self.mobs = data.setdefault("mobs", {})
        self.recent = {}
        self.cast = {}  # (mob GUID, spell) -> time of the last counted use, so one cast counts once

    def ability(self, nid, name, spell_id, spell, school, field, ts, guid):
        """A spell this mob used. field: 'd' = landed on a player as a debuff, 'b' = buffed itself."""
        try:
            sid = int(spell_id)
        except (TypeError, ValueError):
            return
        m = self.mobs.setdefault(str(nid), {"name": name, "s": {}})
        if name and name != "nil":
            m["name"] = name
        a = m.setdefault("ab", {}).setdefault(str(sid), {"name": spell, "n": 0})
        if spell and spell != "nil":
            a["name"] = spell
        if school and school != "nil":
            a["sc"] = flags(school)
        k = (guid, sid)
        last = self.cast.get(k)
        if last is None or abs(ts - last) > 2.5:  # cast start, success and its hit are one use
            a["n"] += 1
            self.cast[k] = ts
        if field:
            a[field] = a.get(field, 0) + 1

    def mob_line(self, ev, f, ts):
        """Spells a mob uses (the mob is the source)."""
        nid = npc_id(f[1])
        if not nid or len(f) < 12:
            return
        dst_player = bool(flags(f[7]) & TYPE_PLAYER)
        field = None
        if ev == "SPELL_AURA_APPLIED" and len(f) >= 13:
            if f[12] == "DEBUFF" and dst_player:
                field = "d"
            elif f[12] == "BUFF" and f[5] == f[1]:
                field = "b"
            elif f[12] == "DEBUFF":
                return  # a debuff on another mob or a pet: not about you
        elif ev in ("SPELL_DAMAGE", "SPELL_MISSED", "SPELL_PERIODIC_DAMAGE", "SPELL_INTERRUPT") and not dst_player:
            return
        self.ability(nid, f[2], f[9], f[10], f[11], field, ts, f[1])

    def add(self, nid, name, school, field):
        m = self.mobs.setdefault(str(nid), {"name": name, "s": {}})
        if name and name != "nil":
            m["name"] = name
        t = m["s"].setdefault(school, {"n": 0, "h": 0, "r": 0, "p": 0, "i": 0, "d": 0, "a": 0, "b": 0, "m": 0})
        t["n"] += 1
        if field:
            t[field] = t.get(field, 0) + 1

    def once(self, dst, spell, ts):
        k = (dst, spell)
        last = self.recent.get(k)
        self.recent[k] = ts
        return last is not None and abs(ts - last) < 0.3

    def line(self, raw):
        if "  " not in raw:
            return
        stamp, payload = raw.split("  ", 1)
        ev = payload.split(",", 1)[0]
        if ev not in ("SWING_DAMAGE", "SWING_MISSED", "SPELL_DAMAGE", "SPELL_MISSED", "RANGE_DAMAGE",
                      "RANGE_MISSED", "SPELL_AURA_APPLIED") and ev not in MOB_EVENTS:
            return
        try:
            f = next(csv.reader([payload.strip()]))
        except (csv.Error, StopIteration):
            return
        if len(f) < 10:
            return
        if ev in MOB_EVENTS and npc_id(f[1]) and not (flags(f[3]) & FRIENDLY):
            self.mob_line(ev, f, seconds(stamp))
            return
        if not (flags(f[3]) & MINE):
            return
        nid = npc_id(f[5])
        if not nid:
            return
        name = f[6]
        ts = seconds(stamp)
        if ev == "SWING_DAMAGE":
            self.add(nid, name, "physical", "h")
        elif ev == "SWING_MISSED":
            if f[9] != "EVADE":
                self.add(nid, name, "physical", MISS_FIELD.get(f[9]))
        elif len(f) >= 13:
            spell, school = f[9], f[11]
            if ev in ("SPELL_DAMAGE", "RANGE_DAMAGE"):
                if self.once(f[5], spell, ts):
                    return
                part = resisted_amount(f) > 0
                for s in schools_of(school):
                    self.add(nid, name, s, "p" if part else "h")
            elif ev in ("SPELL_MISSED", "RANGE_MISSED"):
                if f[12] == "EVADE" or self.once(f[5], spell, ts):
                    return
                for s in schools_of(school):
                    self.add(nid, name, s, MISS_FIELD.get(f[12]))
            elif ev == "SPELL_AURA_APPLIED" and f[12] == "DEBUFF":
                if self.once(f[5], spell, ts):
                    return
                for s in schools_of(school):
                    self.add(nid, name, s, "h")


# ---------------------------------------------------------------------------
# Log cleanup: delete a log once it's fully read, over the size limit, and WoW is closed
# ---------------------------------------------------------------------------
def wow_running():
    """True if a WoW client process is running (Windows). Elsewhere: unknown, so False."""
    if os.name != "nt":
        return False
    try:
        import subprocess
        out = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True, text=True, timeout=15).stdout
    except Exception:
        return True  # can't tell: play it safe and don't delete
    for line in out.splitlines():
        name = line.split(",", 1)[0].strip('"').lower()
        if name.startswith("wow") and name.endswith(".exe"):
            return True
    return False


def cleanup_log(path, offset, max_mb):
    """Delete the log if it's at least max_mb, every line has been read (offset == size), and WoW
    is closed. Returns True if deleted (the caller resets its read position to 0)."""
    if max_mb <= 0 or not os.path.isfile(path):
        return False
    size = os.path.getsize(path)
    if size < max_mb * 1024 * 1024:
        return False
    name = os.path.basename(path)
    if offset < size:
        return False  # still lines to read; next run
    if wow_running():
        print(f"  {name} is {size / 1048576:.0f} MB: it will be deleted after you close WoW.")
        return False
    try:
        os.remove(path)
    except OSError as ex:
        print(f"  couldn't delete {name} yet ({ex}); will try again next run.")
        return False
    print(f"  deleted {name} ({size / 1048576:.0f} MB, all of it already learned from).")
    return True


def lua_str(s):
    out = ['"']
    for c in str(s):
        o = ord(c)
        if c in '"\\':
            out.append("\\" + c)
        elif o < 32 or o == 127:
            out.append("\\%d" % o)
        else:
            out.append(c)
    out.append('"')
    return "".join(out)


def write_lua(path, mobs, danger=()):
    """danger: lines for the danger table, from the companion's modules/danger.py."""
    stamp = time.strftime("%Y-%m-%d %H:%M:%S")
    lines = ["-- Written by the Idiot Combat - Mob Stats companion. Do not edit by hand.",
             f"IdiotCheckMobStats_Learned = {{ generated = {lua_str(stamp)}, count = {len(mobs)}, mobs = {{"]
    for nid in sorted(mobs, key=lambda k: int(k)):
        m = mobs[nid]
        parts = []
        for school, t in sorted(m.get("s", {}).items()):
            fields = ", ".join(f"{k} = {v}" for k, v in t.items() if v)
            parts.append(f"{school} = {{ {fields} }}")
        abil = []
        for sid, a in sorted(m.get("ab", {}).items(), key=lambda kv: int(kv[0])):
            extra = "".join(f", {k} = {int(a[k])}" for k in ("d", "b", "sc") if a.get(k))
            abil.append(f"[{int(sid)}] = {{ name = {lua_str(a.get('name', ''))}, n = {int(a.get('n', 0))}{extra} }}")
        ab = f", ab = {{ {', '.join(abil)} }}" if abil else ""
        lines.append(f"  [{int(nid)}] = {{ name = {lua_str(m.get('name', ''))}, s = {{ {', '.join(parts)} }}{ab} }},")
    lines += ["},", "danger = {", *danger, "} }", ""] if danger else ["} }", ""]
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines))
    os.replace(tmp, path)


def run_once(args):
    log_path = os.path.join(args.wow, "Logs", "WoWCombatLog.txt")
    addon = os.path.join(args.wow, "Interface", "AddOns", "IdiotCombat", "MobStats")
    if not os.path.isdir(addon):
        sys.exit(f"Can't find the addon at {addon}. Point --wow at the folder that holds Interface and Logs.")
    try:
        data = json.load(open(DATA_FILE, encoding="utf-8"))
    except (OSError, ValueError):
        data = {}
    if not os.path.isfile(log_path):
        print(f"No combat log yet at {log_path}. It's written while combat logging is on (/combatlog).")
    else:
        size = os.path.getsize(log_path)
        offset = data.get("offset", 0)
        if size < offset:  # the log was deleted or started over
            offset = 0
        learner = Learner(data)
        n = 0
        with open(log_path, "rb") as fh:
            fh.seek(offset)
            chunk = fh.read()
        cut = chunk.rfind(b"\n")
        if cut >= 0:
            for raw in chunk[:cut + 1].decode("utf-8", errors="replace").splitlines():
                learner.line(raw)
                n += 1
            data["offset"] = offset + cut + 1
        print(f"Read {n} new combat log lines.")
    if cleanup_log(log_path, data.get("offset", 0), args.max_log_mb):
        data["offset"] = 0
    mobs = data.get("mobs", {})
    json.dump(data, open(DATA_FILE, "w", encoding="utf-8"))
    write_lua(os.path.join(addon, "MobStatsLearned.lua"), mobs)
    print(f"Wrote MobStatsLearned.lua with {len(mobs)} mobs. /reload in game to use it.")


def main():
    ap = argparse.ArgumentParser(description="Learn mob resists from your WoW combat log.")
    ap.add_argument("--wow", required=True, help="WoW game folder that holds Interface and Logs")
    ap.add_argument("--watch", type=int, default=0, metavar="SECONDS", help="keep running, every N seconds")
    ap.add_argument("--max-log-mb", type=float, default=50, metavar="MB",
                    help="delete WoWCombatLog.txt once it's this big, fully read, and WoW is closed (0 = never)")
    args = ap.parse_args()
    try:
        while True:
            run_once(args)
            if args.watch <= 0:
                break
            time.sleep(args.watch)
    except KeyboardInterrupt:
        print("\nStopped.")


if __name__ == "__main__":
    main()
