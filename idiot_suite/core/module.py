"""The contract every module follows, and the context it runs in."""
from dataclasses import dataclass, field


@dataclass
class Context:
    settings: object              # core.settings.Settings
    activity: object              # core.activity.Activity
    data_dir: str
    states: dict = field(default_factory=dict)   # module id -> ModuleState
    sharing: object = None        # core.sharing.Sharing

    @property
    def wow_dir(self):
        return self.settings.wow_dir

    @property
    def llm_on(self):
        return bool(self.settings.llm.get("enabled"))

    def llm_for(self, part):
        """Does this part (settings.LLM_PARTS) use the LLM on this PC?"""
        return self.llm_on and self.settings.llm_when(part) != "off"

    def say(self, mid):
        return lambda text, level="info": self.activity.add(text, mid, level)


@dataclass
class RunResult:
    ok: bool
    summary: str
    skipped: bool = False


class Module:
    id = ""
    name = ""
    addon = ""          # addon folder this module serves
    needs_llm = False   # True: does nothing useful without the LLM
    llm_part = ""       # its entry in settings.LLM_PARTS: the player chooses when it uses the LLM
    # True: safe to run while WoW is open, because its input only changes on logout or /reload
    # (SavedVariables) and its output is only read at login. Runs as soon as that input changes.
    run_while_wow_open = False
    always_watch = False  # True: look for new input at every check, also while nothing else is going on
    listed = True         # False: not one of the modules shown on Home and in setup

    def cfg(self, ctx):
        return ctx.settings.module(self.id)

    def state(self, ctx):
        return ctx.states[self.id]

    def enabled(self, ctx):
        return bool(self.cfg(ctx).get("enabled", True))

    def addon_installed(self, ctx):
        import os
        from . import paths
        return bool(ctx.wow_dir) and os.path.isdir(paths.addon_dir(ctx.wow_dir, self.addon))

    def inactive_reason(self, ctx):
        """Why the module won't run right now, or '' if it can."""
        if not self.enabled(ctx):
            return "Turned off."
        if not ctx.wow_dir:
            return "WoW folder not set."
        if not self.addon_installed(ctx):
            from . import paths, regroup
            if self.addon in regroup.pending(ctx.wow_dir):
                return "Waiting for your addons to be updated (Addons tab)."
            return f"{paths.SUITE_ADDONS.get(self.addon, self.addon)} isn't installed."
        if self.needs_llm and not ctx.llm_on:
            return "Needs the local LLM, which is turned off."
        if self.needs_llm and self.llm_part and not ctx.llm_for(self.llm_part):
            return "Turned off under Local LLM (Settings tab)."
        return ""

    def needs_run(self, ctx, playing=False):
        """True when there is new input since the last successful run."""
        raise NotImplementedError

    def run(self, ctx):
        """Do the work. Must not need the LLM unless needs_llm is True."""
        raise NotImplementedError

    def status(self, ctx):
        """Short dict for the Home card: {'line': str, 'details': [str]}."""
        st = self.state(ctx)
        return {"line": st.get("last_summary") or "Not run yet.", "details": []}
