"""Sharing module: keeps the player's choices the same on all of their computers (see core/sharing.py).

It reads the saved data of Idiot Chat's filter and player notes (and the Play tab's comments and hidden tips),
passes changes on through the shared folder, and writes what other computers changed to that addon's Synced.lua files.
The learned counts of Chat Filter, Mob Stats and Play Tips are shared by those modules themselves.
"""
import os
import re
import shutil
import time

from ..core import addons, atomic, choices, paths
from ..core.module import Module, RunResult
from ..core.sharing import shared_dir

ADDON = "IdiotChat"
# what it shares: (the part's folder in the addon, its saved data, the variable in its Synced.lua, how to read it)
DOCS = {"filter": ("Filter", "IdiotFilterDB", "IdiotFilter_Synced", choices.filter_items),
        "notes": ("Notes", "IdiotFilterNotesDB", "IdiotFilterNotes_Synced", choices.notes_items)}
WAS = {"IdiotFilter": "filter", "IdiotFilter_Notes": "notes"}  # "handed" was kept by addon before


def folder_problem(picked, wow_dir, data_dir):
    """Why this folder can't be the shared one, or ''."""
    if not picked or not os.path.isdir(picked):
        return "That folder doesn't exist."
    where = os.path.normcase(os.path.abspath(shared_dir(picked))) + os.sep
    for other, what in ((wow_dir, "your WoW folder"), (data_dir, "the companion's own data folder")):
        if other and where.startswith(os.path.normcase(os.path.abspath(other)) + os.sep):
            return f"That's inside {what}. Pick one that Google Drive, OneDrive or similar syncs."
    return ""


def read_saved(path, var):
    """One addon's saved data, or None if it can't be read."""
    from ..vendor.trainer_core import LuaReader
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            text = f.read()
        m = re.search(rf"^{var}\s*=\s*", text, re.M)
        if not m:
            return None
        r = LuaReader(text)
        r.i = m.end()
        db = r.value()
    except (OSError, ValueError, IndexError):
        return None
    return db if isinstance(db, dict) else None


def never_saved(path, var):
    """True if the game never saved this: no file, or one from before the addon had this part."""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return not re.search(rf"^{var}\s*=", f.read(), re.M)
    except FileNotFoundError:
        return True
    except OSError:
        return False


class Shared(Module):
    id = "sharing"
    name = "Sharing"
    listed = False
    always_watch = True
    run_while_wow_open = True  # saved data is written at logout or /reload, and Synced.lua is only read then

    def inactive_reason(self, ctx):
        if not ctx.sharing.on():
            return "Turned off."
        if not ctx.wow_dir:
            return "WoW folder not set."
        return ""

    def saved_path(self, ctx):
        found = paths.saved_variables(ctx.wow_dir, ctx.settings.get("account"), ADDON + ".lua")
        found = [p for p in found if os.path.isfile(p)]
        return max(found, key=os.path.getmtime) if found else ""

    def _signature(self, ctx):
        """Changes when the game saved, an addon was installed, or a comment or hidden tip changed."""
        sig = [shared_dir(ctx.sharing.picked), ctx.sharing.version("choices")]
        p = self.saved_path(ctx)
        sig += [p, os.stat(p).st_mtime_ns if p else 0, os.path.isdir(paths.addon_dir(ctx.wow_dir, ADDON))]
        play = ctx.states["play"]
        return sig + [play.get("hidden") or {}, play.get("notes") or {}]

    def needs_run(self, ctx, playing=False):
        ctx.sharing.push()
        new = ctx.sharing.pull()
        return new or not choices.same(self.state(ctx).get("signature"), self._signature(ctx))

    def _backup(self, ctx):
        """A copy of the addon's saved data from before anything was merged into it."""
        p = self.saved_path(ctx)
        if p:
            folder = os.path.join(ctx.sharing.dir, "backup " + time.strftime("%Y-%m-%d %H%M%S"))
            os.makedirs(folder, exist_ok=True)
            shutil.copy2(p, folder)

    def _handed(self, ctx):
        return {WAS.get(k, k): h for k, h in (self.state(ctx).get("handed") or {}).items()}

    def run(self, ctx):
        say, sharing, st = ctx.say(self.id), ctx.sharing, self.state(ctx)
        table = choices.path_of(sharing)
        if not os.path.isfile(table):
            self._backup(ctx)
        sharing.pull()
        signature = self._signature(ctx)
        c = choices.load(sharing)
        c.merge(sharing.others("choices"))
        waiting, first = 0, []
        p = self.saved_path(ctx)
        at = os.path.getmtime(p) if p else 0
        for doc, (part, var, out, items) in DOCS.items():
            db = read_saved(p, var) if p else None
            # a part the move into the new addons turned off has nothing but that in its file until you play
            unplayed = db is not None and set(db) == {"parts"}
            if db is None or unplayed:  # not played here yet, or being written right now
                never = unplayed or never_saved(p, var)
                if never and os.path.isdir(paths.addon_dir(ctx.wow_dir, ADDON)) and c.live(doc):
                    first = [paths.SUITE_ADDONS[ADDON]]
                if never:
                    st.set("handed", {d: h for d, h in self._handed(ctx).items() if d != doc})
                continue
            for h in self._handed(ctx).get(doc) or []:
                if db.get("synced") == h["stamp"]:
                    c.applied(doc, h["changes"])
            if doc == "filter":
                flags = choices.Flags(sharing)
                flags.update(db)
                sharing.put("flags", flags.all())
            c.scan(doc, items(db), at, db.get("born"))
            with addons.LOCK:
                waiting += self._hand_over(ctx, doc, part, out, c.pending(doc), db.get("born"))
        st.set("first", first)
        self._play(ctx, c)
        c.forget()
        atomic.write_json(table, c.save())
        sharing.put("choices", c.table)
        signature[-2:] = self._signature(ctx)[-2:]
        st.set("signature", signature)
        names = [n for n, _ in sharing.computers()]
        text = ("Up to date with " + ", ".join(names) + "." if names else "Nothing from another computer yet.")
        if waiting:
            text += f" {waiting} change{'' if waiting == 1 else 's'} will load at your next login or /reload."
        if first:
            text += " " + self._first(first)
        if text != st.get("last_summary"):
            say(text)
        return RunResult(True, text)

    def note(self, ctx):
        """The status line in Settings."""
        sharing, st = ctx.sharing, self.state(ctx)
        if not sharing.on():
            return "Off. Everything stays on this PC."
        if not ctx.wow_dir:
            return "Set your WoW Forever folder above to start sharing."
        if not sharing.reachable():
            return ("The shared folder isn't there right now (is Google Drive or your other sync app running?). "
                    "Sharing goes on when it's back; nothing is lost.")
        if st.get("last_ok") is False:
            return "Sharing had a problem (see the Activity tab). It tries again by itself."
        if sharing.unsent() and st.get("last_run"):
            return "Can't write to the shared folder right now. It tries again by itself."
        lines = []
        for name, when in sharing.computers():
            lines.append(f"{name}: newest data from {time.strftime('%b %d %H:%M', time.localtime(when))}.")
        if not lines:
            lines = ["On. Nothing from another computer yet: pick the same folder in the companion on your other PC."]
        waiting = sum(len(h[-1]["changes"]) for h in (st.get("handed") or {}).values() if h)
        if waiting:
            lines.append(f"{waiting} change{'' if waiting == 1 else 's'} from there will load at your next login or /reload.")
        if st.get("first"):
            lines.append(self._first(st.get("first")))
        lines += [f"{n} has a newer companion. Update this one to use its data." for n in sharing.newer_ones()]
        return "\n".join(lines)

    @staticmethod
    def _first(names):
        return (f"{' and '.join(names)}: play once on this PC and log out, then log in again. The addon has to save "
                "its data here before it can take over what you have elsewhere.")

    def _hand_over(self, ctx, doc, part, name, changes, born):
        folder = os.path.join(paths.addon_dir(ctx.wow_dir, ADDON), part)
        if not os.path.isdir(folder):
            changes = []
        st = self.state(ctx)
        sent = self._handed(ctx)
        body = [list(x) for x in changes]
        path = os.path.join(folder, "Synced.lua")
        before = sent.get(doc) or []
        if not choices.same(before[-1]["changes"] if before else [], body) or (body and not os.path.isfile(path)):
            stamp = f"{time.time():.3f}"
            if os.path.isdir(folder):
                atomic.write_text(path, choices.changes_lua(name, changes, stamp, born))
            # a few back: the game may be running with an earlier one
            sent[doc] = before[-9:] + [{"stamp": stamp, "changes": body}]
            st.set("handed", sent)
        return len(changes)

    @staticmethod
    def _play(ctx, c):
        """The Play tab's comments and hidden tips live in the app, so they change right away."""
        play = ctx.states["play"]
        c.scan("play", choices.play_items(play.data), time.time())
        changes = c.pending("play")
        if not changes:
            return
        hidden = {g: set(tips) for g, tips in (play.get("hidden") or {}).items()}
        notes = {g: dict(tips) for g, tips in (play.get("notes") or {}).items()}
        for path, _, now in changes:
            kind, guid, tip = path.split("|", 2)
            if kind == "hidden":
                (hidden.setdefault(guid, set()).add if now else hidden.setdefault(guid, set()).discard)(tip)
            elif now is None:
                notes.get(guid, {}).pop(tip, None)
            else:
                notes.setdefault(guid, {})[tip] = now
        play.set("hidden", {g: sorted(tips) for g, tips in hidden.items() if tips})
        play.set("notes", {g: tips for g, tips in notes.items() if tips})
        play.save()
        c.scan("play", choices.play_items(play.data), time.time())
        c.pending("play")
