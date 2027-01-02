"""Builds the engine (settings, state, activity, modules, runner). Used by both the window and the CLI."""
from .core import paths
from .core.activity import Activity
from .core.checkup_fix import Fixes, told
from .core.module import Context
from .core.runner import Runner
from .core.settings import Settings
from .core.sharing import Sharing
from .core.state import ModuleState
from .modules import guide_talents
from .modules.registry import all_modules


class Engine:
    def __init__(self, data_dir=None, echo=False, on_state=None):
        self.data_dir = data_dir or paths.data_dir()
        self.settings = Settings(self.data_dir)
        self.activity = Activity(self.data_dir, echo=echo)
        self.modules = all_modules()
        states = {m.id: ModuleState(self.data_dir, m.id) for m in self.modules}
        self.ctx = Context(self.settings, self.activity, self.data_dir, states, Sharing(self.data_dir, self.settings))
        self.runner = Runner(self.ctx, self.modules, on_state=on_state)
        self.fixes = Fixes(self.data_dir)
        self.runner.fixes = self.run_fixes
        self.runner.always = self.put_talents
        self.say = lambda text: None    # the app shows it as a tray message

    def put_talents(self):
        """The talent orders the player took from a guide: into the addon as soon as it can read them, such as after its update."""
        try:
            if guide_talents.saved(self.settings) and guide_talents.sync(self.settings) == "written":
                self.activity.add("Your talent order is in Idiot Leveling. If WoW is open, type /reload to use it.", "guide")
        except OSError as ex:
            self.activity.add(f"Couldn't write your talent order into Idiot Leveling yet: {ex}", "guide", "debug")

    def run_fixes(self):
        """Carry out the addon checkup's fixes the player agreed to, once WoW is closed."""
        words = {"done": "fixed, turned off", "undone": "undone, turned back on", "failed": "nothing was changed for"}
        self._settings_first()
        res = self.fixes.run(self.settings.wow_dir)
        for f, what in res:
            why = f" {f['error']}" if what == "failed" else ""
            self.activity.add(f"{f['title']}: {words[what]} {'; '.join(told(f['changes']))}.{why}", "app")
        if res:
            self.say("\n".join(f"{f['title']}: {words[what]} {', '.join(dict.fromkeys(c['addon'] for c in f['changes']))}."
                               for f, what in res))
        return res

    def _settings_first(self):
        """Settings that wait to come in from another computer go before a fix. The other way around, the fixed file would
        be a change on both computers, and the player would have to pick one."""
        m = self.module("othercomputers")
        if not self.fixes.waiting() or self.runner.paused or self.settings.get("run_mode") == "manual" \
                or self.runner.wow_running() or m.inactive_reason(self.ctx):
            return
        try:
            if m.needs_run(self.ctx):
                m.run(self.ctx)
        except Exception as ex:
            self.activity.add(f"Couldn't check for new settings: {ex}", m.id, "error")

    def module(self, mid):
        for m in self.modules:
            if m.id == mid:
                return m
        raise KeyError(mid)
