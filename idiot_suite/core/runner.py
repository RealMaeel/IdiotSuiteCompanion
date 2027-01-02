"""Decides when modules run.

after_logout (default): wait until WoW Forever is closed, wait a few seconds for Windows to finish
    writing its files, then run every module with new input. Also runs once at start if WoW is closed.
    Modules marked run_while_wow_open (Gear) also run while WoW is open, as soon as their input changes:
    that input is only written at logout or /reload, e.g. while you sit at character select.
while_playing: check every poll interval and run modules whose own threshold is met
    (Chat Filter: N new lines; Mob Stats: every few minutes). Results show after /reload.
    Sharing (always_watch) is also looked at while nothing else is going on, so what another computer
    wrote is ready before you log in.
manual: only when asked (Run now).

A module that uses the LLM goes by the player's choice for that part instead (settings.LLM_PARTS), except in manual mode.
"""
import threading
import time
import traceback

from . import wowproc
from .module import RunResult

IDLE, WAITING, WORKING, ATTENTION = "idle", "waiting", "working", "attention"


class Runner:
    def __init__(self, ctx, modules, on_state=None, sleep=time.sleep):
        self.ctx = ctx
        self.modules = modules
        self.on_state = on_state or (lambda state, text: None)
        self.sleep = sleep
        self.stop_event = threading.Event()
        self.wake_event = threading.Event()
        self.run_lock = threading.Lock()
        self.paused = False
        self.force_next = False
        self.sync_next = False
        self.when_closed = None  # something to do once, as soon as WoW is closed, in every run mode
        self.fixes = None        # carries out the addon fixes that wait for WoW to close, if there are any
        self.always = None       # a small job done at every check, whether WoW runs or not
        self.closed_lock = threading.Lock()
        self.state = IDLE
        self.thread = None
        self.watcher = None
        self._was_running = None

    # -- state ------------------------------------------------------------
    def _set(self, state, text):
        self.state = state
        self.on_state(state, text)

    def wow_running(self):
        return wowproc.forever_running(self.ctx.wow_dir)

    # -- running modules --------------------------------------------------
    def run_modules(self, force=False, playing=False, only=None):
        """Run every active module that has new input (or all active ones when force). Returns results."""
        results = {}
        with self.run_lock:
            problems = False
            for m in self.modules:
                if only is not None and m.id not in only:
                    continue
                reason = m.inactive_reason(self.ctx)
                if reason:
                    continue
                try:
                    due = force or m.needs_run(self.ctx, playing=playing)
                except Exception as ex:
                    self.ctx.activity.add(f"Couldn't check for new input: {ex}", m.id, "error")
                    due = False
                if not due:
                    continue
                self._set(WORKING, f"{m.name}: working")
                try:
                    res = m.run(self.ctx)
                except Exception as ex:
                    self.ctx.activity.add(f"Failed: {ex}", m.id, "error")
                    self.ctx.activity.add(traceback.format_exc(limit=3), m.id, "debug")
                    res = RunResult(False, f"Failed: {ex}")
                results[m.id] = res
                if not res.skipped:
                    m.state(self.ctx).mark_run(res.summary, res.ok)
                problems = problems or not res.ok
            if problems:
                self._set(ATTENTION, "A module needs attention; see Activity.")
            else:
                self._set(self._resting_state(), self._resting_text())
        return results

    def _resting_state(self):
        if self.paused:
            return IDLE
        mode = self.ctx.settings.get("run_mode")
        if mode == "after_logout" and self._was_running:
            return WAITING
        return IDLE

    def _resting_text(self):
        if self.paused:
            return "Paused"
        mode = self.ctx.settings.get("run_mode")
        if mode == "after_logout":
            return "Waiting for WoW to close" if self._was_running else "Idle: runs after you log out"
        if mode == "while_playing":
            return "Watching for new data"
        return "Manual: use Run now"

    # -- one scheduler step (tests call this directly) ---------------------
    def check_closed(self):
        """Do what was waiting for WoW to close. It has a thread of its own: labeling chat can take many minutes."""
        with self.closed_lock:
            if self.when_closed and not self.wow_running():
                todo, self.when_closed = self.when_closed, None
                todo()
            if self.always:
                self.always()
            if self.fixes:
                self.fixes()

    def _may_run(self, m):
        """While WoW is open: does this module run now?"""
        if m.llm_part and self.ctx.llm_for(m.llm_part):
            return self.ctx.settings.llm_when(m.llm_part) == "play"
        return m.run_while_wow_open or self.ctx.settings.get("run_mode") == "while_playing"

    def step(self):
        self.check_closed()
        if self.force_next:
            self.force_next = False
            return self.run_modules(force=True)
        if self.sync_next:
            self.sync_next = False
            res = self.run_modules(force=True, only={m.id for m in self.modules if m.always_watch})
            if not self.paused and self.ctx.settings.get("run_mode") != "manual" and not self.wow_running():
                res.update(self.run_modules())
            return res
        if self.paused:
            return {}
        mode = self.ctx.settings.get("run_mode")
        if mode == "manual":
            self._set(IDLE, self._resting_text())
            return {}
        running = self.wow_running()
        first = self._was_running is None
        was = self._was_running
        self._was_running = running
        if mode == "while_playing":
            return self.run_modules(playing=running, only={m.id for m in self.modules if self._may_run(m)} if running else None)
        # after_logout
        if running:
            if was is not True:
                self._set(WAITING, "Waiting for WoW to close")
            return self.run_modules(playing=True, only={m.id for m in self.modules if self._may_run(m)})
        if first or was:
            if was:
                self.ctx.activity.add("WoW closed: catching up.", "app")
                self.sleep(max(0, float(self.ctx.settings.get("settle_seconds", 3))))
            return self.run_modules()
        # nothing going on: only sharing keeps looking. When it brings something in, the others use it now.
        if self._due(m for m in self.modules if m.always_watch):
            return self.run_modules()
        return {}

    def _due(self, modules):
        try:
            return any(not m.inactive_reason(self.ctx) and m.needs_run(self.ctx) for m in modules)
        except Exception as ex:
            self.ctx.activity.add(f"Couldn't check for new input: {ex}", "app", "debug")
            return False

    # -- background loop ---------------------------------------------------
    def start(self):
        if self.thread and self.thread.is_alive():
            return
        self.stop_event.clear()
        self.thread = threading.Thread(target=self._loop, name="runner", daemon=True)
        self.thread.start()
        self.watcher = threading.Thread(target=self._watch, name="wow-closed", daemon=True)
        self.watcher.start()

    def _watch(self):
        while not self.stop_event.is_set():
            try:
                self.check_closed()
            except Exception as ex:
                self.ctx.activity.add(f"Scheduler error: {ex}", "app", "error")
            # something waits for WoW to close: look often, so that it's done before WoW is started again
            self.stop_event.wait(2 if self.when_closed else max(2, int(self.ctx.settings.get("poll_seconds", 10))))

    def _loop(self):
        while not self.stop_event.is_set():
            try:
                self.step()
            except Exception as ex:
                self.ctx.activity.add(f"Scheduler error: {ex}", "app", "error")
            poll = max(2, int(self.ctx.settings.get("poll_seconds", 10)))
            self.wake_event.wait(poll)
            self.wake_event.clear()

    def run_now(self):
        """Ask the loop to run every active module now, regardless of WoW."""
        self.force_next = True
        self.wake_event.set()

    def sync_now(self):
        """Ask the loop to look at the shared folder now, in every run mode."""
        self.sync_next = True
        self.wake_event.set()

    def poke(self):
        self.wake_event.set()

    def stop(self):
        self.stop_event.set()
        self.wake_event.set()
        if self.thread:
            self.thread.join(timeout=5)
        if self.watcher:
            self.watcher.join(timeout=5)
