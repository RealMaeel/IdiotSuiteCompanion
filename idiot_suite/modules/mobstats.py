"""Mob Stats module: Idiot Combat's Mob Stats learner, moved into the app.

Reads new lines of the combat log, counts hits, resists, immunities and avoidance per mob and school,
and writes IdiotCombat\\MobStats\\MobStatsLearned.lua. No LLM involved. The danger list (danger.py) is counted from
the same lines.

WoW Forever writes a new combat log file each session (WoWCombatLog-121926_202228.txt), so every
WoWCombatLog*.txt in the Logs folder is read, each with its own saved position.
"""
import glob
import os
import time

from ..core import addons, atomic, logs, paths
from ..core.module import Module, RunResult
from ..core.sharing import add_counts
from ..vendor import mobstats_core as M
from . import danger

LOG_GLOB = "WoWCombatLog*.txt"
OLD_NAME = "WoWCombatLog.txt"


SCHOOLS = {name for _, name in M.SCHOOLS}


def shared_mobs(data):
    """Another computer's counts, checked: only what write_lua can put in the addon's file."""
    def count(v):
        return isinstance(v, int) and not isinstance(v, bool) and 0 <= v < 10 ** 9

    def table(v):
        return v if isinstance(v, dict) else {}

    out = {}
    for nid, m in table(data.get("mobs")).items():
        if not (isinstance(m, dict) and str(nid).isdecimal() and isinstance(m.get("name"), str)):
            continue
        s = {k: {f: n for f, n in t.items() if f in "nhrpidabm" and len(f) == 1 and count(n)}
             for k, t in table(m.get("s")).items() if k in SCHOOLS and isinstance(t, dict)}
        ab = {k: {"name": str(a.get("name") or ""), **{f: a[f] for f in ("n", "d", "b", "sc") if count(a.get(f))}}
              for k, a in table(m.get("ab")).items() if str(k).isdecimal() and isinstance(a, dict)}
        out[nid] = {"name": m["name"], "s": s, **({"ab": ab} if ab else {})}
    return out


class MobStats(Module):
    id = "mobstats"
    name = "Mob Stats"
    addon = "IdiotCombat"

    def log_files(self, ctx):
        """Combat log files, oldest first."""
        found = glob.glob(os.path.join(paths.logs_dir(ctx.wow_dir), LOG_GLOB))
        return sorted(found, key=lambda p: (os.path.getmtime(p), p))

    def data_path(self, ctx):
        return self.state(ctx).file("mobstats_data.json")

    @staticmethod
    def _offsets(data):
        files = data.setdefault("files", {})
        if "offset" in data:  # data from the old single-file learner
            files.setdefault(OLD_NAME, data.pop("offset") or 0)
        return files

    def needs_run(self, ctx, playing=False):
        if not playing and ctx.sharing.due(self.state(ctx), "mobs"):
            return True
        st = self.state(ctx)
        data = atomic.read_json(self.data_path(ctx))
        if not playing and data and "danger" not in data and self.log_files(ctx):
            return True  # the danger list is new here: count the logs that are still around
        offsets = self._offsets(data)
        new = any(logs.has_new(p, offsets.get(os.path.basename(p), 0)) for p in self.log_files(ctx))
        if not new:
            return False
        if playing:
            mins = max(1, float(self.cfg(ctx).get("interval_minutes", 5)))
            return time.time() - float(st.get("last_run", 0) or 0) >= mins * 60
        return True

    def run(self, ctx):
        say = ctx.say(self.id)
        cfg = self.cfg(ctx)
        wow = ctx.wow_dir
        data = atomic.read_json(self.data_path(ctx))
        offsets = self._offsets(data)
        files = self.log_files(ctx)
        n = 0
        if not files:
            say("No combat log yet. Mob Stats turns combat logging on in game (or type /combatlog).")
        learner = M.Learner(data)
        catch_up = "danger" not in data  # first run with the danger list: count the logs still here from their start
        dangers = danger.Counter(data.setdefault("danger", {}))
        for p in files:
            name = os.path.basename(p)
            if catch_up and 0 < offsets.get(name, 0) <= os.path.getsize(p):
                for raw in logs.read_before(p, offsets[name]):
                    dangers.raw(raw)
            lines, offsets[name] = logs.read_new(p, offsets.get(name, 0))
            for raw in lines:
                learner.line(raw)
                dangers.raw(raw)
            n += len(lines)
        if files:
            say(f"Read {n} new combat log lines from {len(files)} file(s).")
        deleted = logs.cleanup_many([(p, offsets.get(os.path.basename(p), 0)) for p in files],
                                    float(cfg.get("max_log_mb", 50)), wow, say)
        present = {os.path.basename(p) for p in files} - {os.path.basename(p) for p in deleted}
        for name in list(offsets):
            if name not in present:
                del offsets[name]  # file is gone: forget its position
        mobs = data.get("mobs", {})
        atomic.write_json(self.data_path(ctx), data)
        # only our own counts go out; the others' are added for the addon and never saved with ours
        fights = danger.known(data["danger"])
        ctx.sharing.put("mobs", {"mobs": mobs, "danger": fights} if mobs or fights else None)
        ctx.sharing.mark(self.state(ctx), "mobs")
        for other in ctx.sharing.others("mobs"):
            mobs = add_counts(mobs, shared_mobs(other))
        with addons.LOCK:
            M.write_lua(os.path.join(paths.addon_dir(wow, self.addon), "MobStats", "MobStatsLearned.lua"), mobs,
                        danger.to_lua(self.dangers(ctx, data), M.lua_str))
        self.state(ctx).set("mobs", len(mobs))
        say(f"Wrote MobStatsLearned.lua with {len(mobs)} mobs. /reload in game to use it.")
        return RunResult(True, f"{n} new log lines read; {len(mobs)} mobs known.")

    def dangers(self, ctx, data=None):
        """{character GUID: fights per kind of mob}, your other computers included; see danger.dangerous()."""
        data = atomic.read_json(self.data_path(ctx)) if data is None else data
        return danger.known(data.get("danger", {}), [o.get("danger") for o in ctx.sharing.others("mobs")])

    def status(self, ctx):
        st = self.state(ctx)
        d = []
        if st.get("mobs") is not None:
            d.append(f"{st.get('mobs')} mobs known")
        return {"line": st.get("last_summary") or "Not run yet.", "details": d}
