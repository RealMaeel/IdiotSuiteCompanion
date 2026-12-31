"""Sharing module: keeps the player's choices the same on all of their computers (see core/sharing.py).

It reads the saved data of our addons (and the Play tab's comments and hidden tips), passes changes on through the shared
folder, and writes what other computers changed to Synced.lua files in the addons' folders.
The learned counts of Chat Filter, Mob Stats and Play Tips are shared by those modules themselves.
"""
import os
import re
import shutil
import time

from ..core import addons, atomic, choices, paths, savedata
from ..core.module import Module, RunResult
from ..core.sharing import shared_dir


def _generic(doc):
    d = savedata.DOCS[doc]
    file = {"range": "SyncedRange.lua", "mobstats": "SyncedMobStats.lua"}.get(doc, "Synced.lua")
    return d["addon"], file, d["var"], d["out"], lambda db: savedata.items(doc, db)


# what it shares: (the addon, the file in its folder, its saved data, the variable in that file, how to read it)
DOCS = {"filter": ("IdiotChat", os.path.join("Filter", "Synced.lua"), "IdiotFilterDB", "IdiotFilter_Synced", choices.filter_items),
        "notes": ("IdiotChat", os.path.join("Notes", "Synced.lua"), "IdiotFilterNotesDB", "IdiotFilterNotes_Synced",
                  choices.notes_items),
        **{doc: _generic(doc) for doc in savedata.DOCS}}
ADDONS = tuple(dict.fromkeys(d[0] for d in DOCS.values()))
# what is added up instead: the part's name -> the addon, the file in its folder, whose saved data, and how to read, add and write it
COUNTS = {"crafts": ("IdiotProfessions", "SyncedCrafts.lua", "professions", savedata.crafts, savedata.add_crafts, savedata.crafts_lua),
          "pace": ("IdiotLeveling", "SyncedPace.lua", "leveling", savedata.pace, savedata.add_pace, savedata.pace_lua)}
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

    def saved_path(self, ctx, addon):
        found = paths.saved_variables(ctx.wow_dir, ctx.settings.get("account"), addon + ".lua")
        found = [p for p in found if os.path.isfile(p)]
        return max(found, key=os.path.getmtime) if found else ""

    def _signature(self, ctx):
        """Changes when the game saved, an addon was installed, or a comment or hidden tip changed."""
        sig = [shared_dir(ctx.sharing.picked), ctx.sharing.version("choices"), *map(ctx.sharing.version, COUNTS), len(DOCS)]
        for addon in ADDONS:
            p = self.saved_path(ctx, addon)
            sig += [p, os.stat(p).st_mtime_ns if p else 0, os.path.isdir(paths.addon_dir(ctx.wow_dir, addon))]
        play = ctx.states["play"]
        return sig + [play.get("hidden") or {}, play.get("notes") or {}]

    def needs_run(self, ctx, playing=False):
        ctx.sharing.push()
        new = ctx.sharing.pull()
        return new or not choices.same(self.state(ctx).get("signature"), self._signature(ctx))

    def _backup(self, ctx):
        """A copy of the addons' saved data from before anything was merged into it."""
        found = [p for p in (self.saved_path(ctx, a) for a in ADDONS) if p]
        if found:
            folder = os.path.join(ctx.sharing.dir, "backup " + time.strftime("%Y-%m-%d %H%M%S"))
            os.makedirs(folder, exist_ok=True)
            for p in found:
                shutil.copy2(p, folder)

    def _handed(self, ctx):
        return {WAS.get(k, k): h for k, h in (self.state(ctx).get("handed") or {}).items()}

    def run(self, ctx):
        say, sharing, st = ctx.say(self.id), ctx.sharing, self.state(ctx)
        table = choices.path_of(sharing)
        if not os.path.isfile(table) or st.get("docs", 0) < len(DOCS):  # also when it learns to share more
            self._backup(ctx)
        sharing.pull()
        signature = self._signature(ctx)
        c = choices.load(sharing)
        c.merge(sharing.others("choices"))
        waiting, first = 0, []
        for doc, (addon, file, var, out, items) in DOCS.items():
            p = self.saved_path(ctx, addon)
            at = os.path.getmtime(p) if p else 0
            db = read_saved(p, var) if p else None
            # a part the move into the new addons turned off has nothing but that in its file until you play
            unplayed = db is not None and set(db) == {"parts"}
            if db is None or unplayed:  # not played here yet, or being written right now
                never = unplayed or never_saved(p, var)
                if never and os.path.isdir(paths.addon_dir(ctx.wow_dir, addon)) and c.live(doc):
                    first.append(paths.SUITE_ADDONS[addon])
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
            for part, (_, _, whose, read, add, _) in COUNTS.items():
                if whose == doc:
                    own = choices.Own(sharing, part, read, add)
                    own.update(db)
                    sharing.put(part, own.all())
            found = items(db)
            c.scan(doc, found, at, db.get("born"), savedata.times(doc, db, found) if doc in savedata.DOCS else None)
            with addons.LOCK:
                waiting += self._hand_over(ctx, doc, addon, file, out, c.pending(doc), db.get("born"))
        with addons.LOCK:
            self._counts(ctx)
        first = list(dict.fromkeys(first))
        st.set("docs", len(DOCS))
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
        return (f"{' and '.join(names)}: play once on this PC and log out, then log in again. An addon has to save "
                "its data here before it can take over what you have elsewhere.")

    @staticmethod
    def _counts(ctx):
        """What the other computers counted, for the addons to count along."""
        for part, (addon, file, _, _, add, lua) in COUNTS.items():
            folder = paths.addon_dir(ctx.wow_dir, addon)
            if not os.path.isdir(folder):
                continue
            path = os.path.join(folder, file)
            others = add(*ctx.sharing.others(part))
            text = lua(others)
            try:
                with open(path, encoding="utf-8") as f:
                    now = f.read()
            except OSError:
                now = ""
            if now != text and (others or "= {" in now):
                atomic.write_text(path, text)

    def _hand_over(self, ctx, doc, addon, file, name, changes, born):
        folder = os.path.dirname(os.path.join(paths.addon_dir(ctx.wow_dir, addon), file))
        if not os.path.isdir(folder):
            changes = []
        st = self.state(ctx)
        sent = self._handed(ctx)
        body = [list(x) for x in changes]
        path = os.path.join(folder, os.path.basename(file))
        before = sent.get(doc) or []
        if not choices.same(before[-1]["changes"] if before else [], body) or (body and not os.path.isfile(path)):
            stamp = f"{time.time():.3f}"
            if os.path.isdir(folder):
                atomic.write_text(path, choices.changes_lua(name, changes, stamp, born, doc))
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
