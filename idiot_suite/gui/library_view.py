"""The "All addons" part of the Addons tab: every addon on this PC, how the player's other computers differ, the same
settings on all of them, removing (with a way back), and updates for addons published on GitHub."""
import os
import threading
import time

from PySide6.QtCore import Qt, QTimer
from PySide6.QtWidgets import (QAbstractItemView, QCheckBox, QFrame, QHBoxLayout, QHeaderView, QInputDialog, QLabel,
                               QMessageBox, QPushButton, QTableWidget, QTableWidgetItem, QVBoxLayout, QWidget)

from ..core import github_addons as GA
from ..core import library as L
from ..core import samefiles

ELSEWHERE = "Update elsewhere"
ELSEWHERE_TIP = ("The companion doesn't know a GitHub page for this addon, so update it where you got it, for example "
                 "with CurseForge's app. If its author does publish it on GitHub, use Add from GitHub.")
COMPARE_ASK = (
    "The companion will save this in your shared folder, for your other computers:\n\n"
    "- The names and versions of the addons on this PC\n"
    "- The saved settings of the addons you pick, on any of your computers, with \"Same settings on all PCs\". An "
    "addon's settings can hold what it recorded, such as character names, gold or other players' names. Addons that "
    "save your chat are left out\n\n"
    "Turn this on in the companion on your other PC too. Settings are only changed while WoW is closed, and the old "
    "ones are backed up first. Go ahead?")
SAME_ASK = (
    "{name} will use the same settings on all your computers that compare addons. What you change on one shows on the "
    "others once WoW has closed on both and your sync app has caught up. Where its windows are, their size and their scale "
    "stay as they are on each PC.\n\nIf the settings differ now, you'll be asked "
    "which ones to keep. Go ahead?")
SAME_ALL_ASK = (
    "Every addon will have the same version and the same settings on all your computers that have this on. The companion "
    "copies them through your shared folder:\n\n"
    "- An addon or a newer version that only one PC has goes to the others\n"
    "- The settings of all addons, which can hold what an addon recorded, such as character names, gold or other players' "
    "names. Addons that save your chat keep their settings to themselves\n"
    "- Which addons are turned on for each character\n\n"
    "Where your windows are, their size and their scale stay as they are on each PC.\n\n"
    "It all happens while WoW is closed, and what gets replaced is backed up first. If you remove an addon on one PC, the others "
    "ask before they do the same.\n\n"
    "Turn this on on your other PC too. If settings differ then, you pick once which PC's to keep. Go ahead?")
AUTO_ASK = ("Once a day, with WoW closed, the companion will ask GitHub for new versions of the addons marked "
            "\"GitHub\", and download and install them. The version you had is kept, so you can go back.\n\nGo ahead?")


def _wrap(text=""):
    lab = QLabel(text)
    lab.setWordWrap(True)
    lab.setTextFormat(Qt.PlainText)
    lab.setTextInteractionFlags(Qt.TextSelectableByMouse)
    return lab


def _count(n, one, many=None):
    return f"{n} {one if n == 1 else many or one + 's'}"


def _day(t):
    return time.strftime("%b %d %H:%M", time.localtime(float(t)))


def pc_word(how, version):
    return {"same": "Same", "missing there": "Missing", "newer there": f"Newer: {version}", "older there": f"Older: {version}",
            "different": f"Other version: {version or '?'}", "missing here": f"Has {version}".rstrip()}[how]


def difference_line(name, words):
    """One computer's differences in a sentence. words: the values of library.compare()."""
    n = {k: list(words).count(k) for k in ("missing there", "missing here", "older there", "newer there", "different")}
    parts = [text for text in (
        n["missing there"] and f"{n['missing there']} missing there", n["missing here"] and f"{n['missing here']} missing here",
        n["older there"] and f"{n['older there']} older there", n["newer there"] and f"{n['newer there']} older here",
        n["different"] and f"{n['different']} in another version") if text]
    return f"{name}: {', '.join(parts)}." if parts else f"{name}: the same addons."


class LibraryView(QWidget):
    def __init__(self, tab):
        super().__init__()
        self.tab, self.win, self.eng = tab, tab.win, tab.eng
        self.mod = self.eng.module("othercomputers")
        self.lib, self.found, self.bad, self.rows, self.pcs = {}, {}, {}, [], []
        self.selected, self._drawn, self._job = "", None, None
        lay = QVBoxLayout(self)
        lay.setContentsMargins(0, 0, 0, 0)
        self.info = _wrap()
        lay.addWidget(self.info)
        self.clash_box = QVBoxLayout()
        lay.addLayout(self.clash_box)
        self.clash_cards = []
        self.table = QTableWidget(0, 4)
        self.table.verticalHeader().setVisible(False)
        self.table.setEditTriggers(QTableWidget.NoEditTriggers)
        self.table.setSelectionBehavior(QAbstractItemView.SelectRows)
        self.table.setSelectionMode(QAbstractItemView.SingleSelection)
        self.table.itemSelectionChanged.connect(lambda: self._picked())
        lay.addWidget(self.table, 1)
        row = QHBoxLayout()
        self.get_btn = self._button(row, "Update", lambda: self.update_one())
        self.same_btn = self._button(row, "Same settings on all PCs", lambda: self.toggle_same())
        self.remove_btn = self._button(row, "Remove...", lambda: self.remove())
        row.addStretch(1)
        lay.addLayout(row)
        self.msg = _wrap()
        lay.addWidget(self.msg)
        row = QHBoxLayout()
        self.check_btn = self._button(row, "Check for updates", lambda: self.check())
        self.all_btn = self._button(row, "Update all", lambda: self.update_all())
        self.add_btn = self._button(row, "Add from GitHub...", lambda: self.add())
        self.back_btn = self._button(row, "Put back...", lambda: self.put_back())
        self.compare_btn = self._button(row, "Compare my computers...", lambda: self.compare())
        self.same_all_btn = self._button(row, "Same addons on all PCs...", lambda: self.toggle_all())
        row.addStretch(1)
        lay.addLayout(row)
        self.auto = QCheckBox("Update addons from GitHub once a day, while WoW is closed")
        self.auto.setChecked(bool(self.cfg.get("github_auto")))
        self.auto.toggled.connect(lambda on: self._auto(on))
        lay.addWidget(self.auto)
        self.timer = QTimer(self)
        self.timer.timeout.connect(lambda: self._tick())

    @property
    def cfg(self):
        return self.eng.settings.data.setdefault("addons", {})

    @property
    def wow(self):
        return self.eng.settings.wow_dir

    @staticmethod
    def _button(row, text, fn):
        b = QPushButton(text)
        b.clicked.connect(lambda _=False: fn())
        row.addWidget(b)
        return b

    def _ask(self, title, text):
        return QMessageBox.question(self, title, text) == QMessageBox.Yes

    # ------------------------------------------------------------ drawing
    def comparing(self):
        return not self.mod.inactive_reason(self.eng.ctx)

    def refresh(self, force=False):
        ctx, st = self.eng.ctx, self.mod.state(self.eng.ctx)
        on = self.comparing()
        key = repr([self.wow, L.stamp(self.wow) if self.wow else 0, on, ctx.sharing.version("addons"),
                    ctx.sharing.version("settings"), [st.get(k) for k in ("clashes", "waiting", "problems", "picks", "gone", "want", "coming", "bad", "cant", "moved")],
                    self.mod.same_on(ctx), ctx.sharing.reachable(),
                    self.cfg.get("github"), sorted((a, r["tag"]) for a, r in self.found.items()), sorted(self.bad)])
        if key == self._drawn and not force:
            return
        self._drawn = key
        self.lib = L.installed(self.wow)
        self.pcs = self.mod.computers(ctx)[:3] if on else []
        self.rows = self._rows()
        self._fill()
        self._clashes(st.get("clashes") or {} if on else {}, samefiles.asked(ctx, st, self.lib) if self.mod.same_on(ctx) else {},
                      st.get("moved") if on else {})
        self._buttons()

    def _updates(self, aid, sources):
        """(what the Updates column says, its tooltip, whether an update is waiting)"""
        if aid not in sources:
            return ELSEWHERE, ELSEWHERE_TIP, False
        if aid in self.bad:
            return "Couldn't check", self.bad[aid], False
        rel = self.found.get(aid)
        if not rel:
            return "GitHub", f"github.com/{sources[aid]}", False
        if GA.newer(rel, self.lib[aid]["version"], GA.records(self.eng.settings).get(aid)):
            return f"{rel['tag'].rsplit('/', 1)[-1]} is out", f"github.com/{sources[aid]}", True
        return "Up to date", f"github.com/{sources[aid]}", False

    def _same(self, aid, st, picks):
        if aid in (st.get("clashes") or {}):
            return "Pick which to keep", ""
        if not picks.get(aid, {}).get("on"):
            return "-", ""
        if aid in (st.get("problems") or {}):
            return "Can't share", st.get("problems")[aid]
        return ("Waiting for WoW to close", "") if aid in (st.get("waiting") or []) else ("Same on all PCs", "")

    def _rows(self):
        st, picks = self.mod.state(self.eng.ctx), self.mod.picks(self.eng.ctx) if self.pcs or self.comparing() else {}
        sources = GA.sources(self.eng.settings, self.lib)
        words = [L.compare(self.lib, theirs) for _, _, theirs in self.pcs]
        out = []
        for aid in {*self.lib, *(i for _, _, t in self.pcs for i in t)}:
            a = self.lib.get(aid)
            name = a["name"] if a else next(t[aid]["name"] for _, _, t in self.pcs if aid in t)
            up, tip, waiting = self._updates(aid, sources) if a else ("-", "", False)
            same, why = self._same(aid, st, picks)
            pcs = [pc_word(w[aid], t.get(aid, {}).get("version", "")) if aid in w else "-" for w, (_, _, t) in zip(words, self.pcs)]
            differs = any(w.get(aid, "same") != "same" for w in words)
            out.append({"id": aid, "name": name, "cells": [name, (a["version"] or "?") if a else "Not on this PC", *pcs, up, same],
                        "tips": [", ".join(a["folders"]) if a else "", "", *[""] * len(pcs), tip, why],
                        "waiting": waiting, "differs": differs})
        self.lines = [difference_line(n, w.values()) for (n, _, _), w in zip(self.pcs, words)]
        return sorted(out, key=lambda r: (not r["waiting"], not r["differs"], r["name"].lower()))

    def _fill(self):
        heads = ["Addon", "This PC", *(n for n, _, _ in self.pcs), "Updates", "Settings"]
        t = self.table
        t.blockSignals(True)
        t.setColumnCount(len(heads))
        t.setHorizontalHeaderLabels(heads)
        t.setRowCount(len(self.rows))
        for i, r in enumerate(self.rows):
            for j, (text, tip) in enumerate(zip(r["cells"], r["tips"])):
                item = QTableWidgetItem(str(text))
                item.setToolTip(tip)
                t.setItem(i, j, item)
        t.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeToContents)
        t.horizontalHeader().setStretchLastSection(True)
        at = next((i for i, r in enumerate(self.rows) if r["id"] == self.selected), -1)
        t.clearSelection()
        if at >= 0:
            t.selectRow(at)
        else:
            self.selected = ""
        t.blockSignals(False)
        lines = [f"{_count(len(self.lib), 'addon')} on this PC, not counting the Idiot Suite."]
        if self.comparing():
            lines += self.lines or ["Nothing from another computer yet. Turn on Compare my computers there too."]
        if self.mod.same_on(self.eng.ctx):
            lines += self._same_lines()
        self.info.setText("\n".join(lines) if self.wow else "Set your WoW Forever folder in Settings first.")

    def _same_lines(self):
        """How far keeping everything the same is."""
        ctx, st = self.eng.ctx, self.mod.state(self.eng.ctx)
        if not ctx.sharing.reachable():
            return ["The shared folder isn't there right now, so nothing is copied. Is your sync app running?"]
        coming = {}
        for _, _, name, pc in st.get("coming") or []:
            coming.setdefault(pc, []).append(name)
        lines = [f"On the way from {pc}: {', '.join(names)}. " + ("They go in once WoW is closed." if len(names) > 1 else
                                                                 "It goes in once WoW is closed.") for pc, names in sorted(coming.items())]
        name = lambda aid: self.lib[aid]["name"] if aid in self.lib else aid
        lines += [f"Couldn't take over {name(aid)}: {b['text']}" for aid, b in sorted((st.get("bad") or {}).items())]
        lines += [f"Can't be copied to your other computers: {name(aid)}, because {why}" for aid, why in sorted((st.get("cant") or {}).items())]
        own = [name(aid) for aid, p in sorted((st.get("problems") or {}).items()) if "chat" in p]
        if own:
            lines.append(f"Settings that stay on each PC, because they hold your chat: {', '.join(own)}.")
        return lines or ["Your addons are kept the same on all PCs that have this on."]

    def _card(self, text, buttons):
        card = QFrame()
        card.setFrameShape(QFrame.StyledPanel)
        v = QVBoxLayout(card)
        v.addWidget(_wrap(text))
        row = QHBoxLayout()
        for label, fn in buttons:
            self._button(row, label, fn)
        row.addStretch(1)
        v.addLayout(row)
        self.clash_box.addWidget(card)
        self.clash_cards.append(card)

    def _clashes(self, clashes, removed=None, moved=None):
        for card in self.clash_cards:
            self.clash_box.removeWidget(card)
            card.hide()
            card.deleteLater()
        self.clash_cards = []
        if moved:
            names = ", ".join(m["name"] for _, m in sorted(moved.items()))
            self._card("An earlier version of the companion also copied where your windows are, which doesn't fit when your screens "
                       "differ. Put them back where they were on this PC before? All other settings stay as they are now.\n" + names,
                       [("Put the windows back", lambda: self.windows_back(True)), ("Leave them as they are", lambda: self.windows_back(False))])
        for aid, r in sorted((removed or {}).items()):
            self._card(f"{r['name']} was removed on {r['computer']}. Remove it here too?",
                       [("Remove here too", lambda a=aid: self.remove(a)), ("Keep it on all PCs", lambda a=aid: self.keep(a))])
        if len(clashes) > 1:
            pcs = {i: o["name"] for c in clashes.values() for i, o in c["with"].items()}
            names = ", ".join(c["name"] for _, c in sorted(clashes.items()))
            self._card(f"{len(clashes)} addons have different settings on your computers. Which PC's should all of them use?\n{names}",
                       [("This PC's", lambda: self.settle_all(None)),
                        *((f"{n}'s", lambda i=i: self.settle_all(i)) for i, n in sorted(pcs.items(), key=lambda x: x[1]))])
        # one by one as well, unless that would fill the page
        for aid, c in sorted(clashes.items()) if len(clashes) <= 2 else ():
            self._card(f"{c['name']}: its settings changed on more than one computer. Which should all of them use?",
                       [(f"This PC's ({_day(c['at'])})", lambda a=aid: self.settle(a, None)),
                        *((f"{o['name']}'s ({_day(o['at'])})", lambda a=aid, i=cid: self.settle(a, i)) for cid, o in c["with"].items())])

    def _picked(self):
        items = self.table.selectedItems()
        i = items[0].row() if items else -1
        self.selected = self.rows[i]["id"] if 0 <= i < len(self.rows) else ""
        self._buttons()

    def _source(self, aid):
        """The GitHub project an addon can come from, also when it's only on another computer."""
        return GA.sources(self.eng.settings, {**self.lib, aid: {}}).get(aid, "") if aid else ""

    def _buttons(self):
        aid, busy = self.selected, bool(self._job)
        here, on = aid in self.lib, self.comparing()
        self.get_btn.setText("Update" if here or not aid else "Install")
        self.get_btn.setEnabled(bool(self._source(aid)) and not busy)
        same = on and bool(self.mod.picks(self.eng.ctx).get(aid, {}).get("on"))
        self.same_btn.setText("Stop sharing settings" if same else "Same settings on all PCs")
        self.same_btn.setVisible(on)
        self.same_btn.setEnabled(here or same)
        self.remove_btn.setEnabled(here and not busy)
        ready = sum(r["waiting"] for r in self.rows)
        self.all_btn.setText(f"Update all ({ready})")
        self.all_btn.setVisible(bool(ready))
        for b in (self.check_btn, self.all_btn, self.add_btn, self.back_btn):
            b.setEnabled(bool(self.wow) and not busy)
        self.compare_btn.setText("Stop comparing" if on else "Compare my computers...")
        self.same_all_btn.setText("Stop keeping them the same" if self.mod.same_on(self.eng.ctx) else "Same addons on all PCs...")

    # ------------------------------------------------------------ work in the background
    def _start(self, fn, done):
        """Run fn(say) on a thread, then done(result) here. One at a time."""
        if self._job:
            return False
        job = self._job = {"text": "Working...", "result": None, "error": "", "done": False, "then": done}

        def go():
            try:
                with GA.BUSY:
                    job["result"] = fn(lambda t: job.update(text=t))
            except Exception as e:  # shown to the player, never crashes the app
                job["error"] = str(e)
            finally:
                job["done"] = True
        threading.Thread(target=go, daemon=True).start()
        self._buttons()
        self.timer.start(200)
        return True

    def _tick(self):
        job = self._job
        if not job:
            return
        self.msg.setText(job["text"])
        if not job["done"]:
            return
        self.timer.stop()
        self._job = None
        if job["error"]:
            self._say(job["error"])
        else:
            job["then"](job["result"])
        self.refresh(force=True)

    def _say(self, text):
        self.msg.setText(text)
        self.eng.activity.add(text, "app")

    def check(self):
        def done(res):
            self.found, self.bad = res
            total = len(self.found) + len(self.bad)
            n = sum(GA.newer(r, self.lib[a]["version"], GA.records(self.eng.settings).get(a))
                    for a, r in self.found.items() if a in self.lib)
            if not total:
                self.msg.setText("None of your addons are known to be on GitHub.")
            elif not self.found:
                self.msg.setText(next(iter(self.bad.values())))
            else:
                self.msg.setText((f"{_count(n, 'update')} from GitHub." if n else "Everything from GitHub is up to date.")
                                 + (f" {len(self.bad)} couldn't be checked." if self.bad else ""))
        return self._start(lambda say: GA.look(self.eng.settings, self.wow, say), done)

    def _updated(self, res):
        lines = [f"Updated {n} to {v}." if v else f"Couldn't update {n}: {why}" for n, v, why in res]
        self._say("\n".join(lines) or "Nothing newer to install.")

    def update_all(self):
        found = dict(self.found)
        return self._start(lambda say: GA.update(self.eng.settings, self.wow, self.eng.data_dir, found, say), self._updated)

    def update_one(self):
        aid, repo = self.selected, self._source(self.selected)
        if not repo:
            return False
        if aid not in self.lib:
            return self._fetch(repo, aid)

        def go(say):
            say("Asking GitHub")
            found = {aid: GA.latest(repo)}
            return GA.update(self.eng.settings, self.wow, self.eng.data_dir, found, say)
        return self._start(go, self._updated)

    def add(self):
        text, ok = QInputDialog.getText(self, "Add from GitHub", "The addon's page on GitHub, such as "
                                        "github.com/author/addon.\nOnly add addons from authors you trust.")
        if not ok or not str(text).strip():
            return False
        repo = GA.repo_from(str(text))
        if not repo:
            self.msg.setText("That isn't the address of a GitHub project. It looks like github.com/author/addon.")
            return False
        return self._fetch(repo)

    def _fetch(self, repo, aid=None):
        """Download an addon, show what it is, and install it after a yes."""
        def go(say):
            say("Asking GitHub")
            rel = GA.latest(repo)
            say(f"Downloading {rel['file']}")
            return GA.Fetched(rel, self.wow, os.path.join(self.eng.data_dir, "downloads"), aid)
        return self._start(go, self._install)

    def _install(self, got):
        with got:
            have = self.lib.get(got.id)
            by = got.author or "an author it doesn't name"
            text = f"{got.name} {got.version}, by {by}, from github.com/{got.rel['repo']}."
            if have:
                text += f"\n\nIt replaces the {have['name']} {have['version']} you have. That one is kept, so you can go back."
            if got.also:
                text += f"\n\nIt brings {', '.join(got.also)} with it."
            if not self._ask("Install this addon?", text + "\n\nInstall it?"):
                self.msg.setText("Not installed.")
                return
            try:
                rec = got.install(self.eng.data_dir, GA.records(self.eng.settings).get(got.id))
            except L.LibraryError as e:
                self._say(f"Couldn't install {got.name}: {e}")
                return
            GA.records(self.eng.settings)[got.id] = rec
            self.eng.settings.save()
            self.selected = got.id
            self._say(f"Installed {got.name} {got.version}.")

    # ------------------------------------------------------------ removing and putting back
    def remove(self, aid=None):
        aid = aid or self.selected
        a = self.lib.get(aid)
        if not a:
            return False
        needed = L.needed_by(self.lib, aid)
        text = (f"Remove {a['name']} from this PC? A copy is kept, so Put back brings it back, and its settings stay.")
        if needed:
            text += f"\n\nThese need it and will stop working: {', '.join(needed)}."
        if not self._ask("Remove this addon?", text):
            return False
        try:
            L.remove(self.wow, self.eng.data_dir, aid)
        except L.LibraryError as e:
            self._say(f"Couldn't remove {a['name']}: {e}")
            return False
        self._say(f"Removed {a['name']}. If CurseForge's app put it there, remove it there too, or it may come back.")
        self.refresh(force=True)
        return True

    def put_back(self):
        found = L.backups(self.eng.data_dir)
        if not found:
            self.msg.setText("Nothing to put back: you haven't removed or updated an addon here.")
            return False
        names = [f"{b['name']} {b['version']} ({'removed' if b['why'] == 'removed' else 'replaced'} {_day(b['when'])})" for b in found]
        pick, ok = QInputDialog.getItem(self, "Put back an addon", "The last copy of each addon you removed or updated here:",
                                        names, 0, False)
        if not ok or pick not in names:
            return False
        return self._put_back(found[names.index(pick)])

    def _put_back(self, b):
        try:
            L.put_back(self.wow, self.eng.data_dir, b["id"])
        except L.LibraryError as e:
            self._say(f"Couldn't put back {b['name']}: {e}")
            return False
        if b["why"] != "removed":
            GA.went_back(self.eng.settings, b["id"])
        self._say(f"{b['name']} {b['version']} is back.")
        self.refresh(force=True)
        return True

    # ------------------------------------------------------------ other computers
    def compare(self):
        ctx = self.eng.ctx
        if self.comparing():
            self.mod.turn(ctx, False)
            self.msg.setText("This PC no longer shows its addons to your other computers.")
        elif not ctx.sharing.on():
            self.msg.setText("First pick a shared folder in Settings, under Share between your computers.")
            return False
        elif self._ask("Compare your computers?", COMPARE_ASK):
            self.mod.turn(ctx, True)
            self.msg.setText("On. Your other computers show up here once they compare too.")
            self.eng.runner.sync_now()
        self.refresh(force=True)
        return True

    def toggle_all(self):
        ctx = self.eng.ctx
        if self.mod.same_on(ctx):
            self.mod.turn(ctx, True)
            self.msg.setText("Off. This PC keeps the addons and settings it has now.")
        elif not ctx.sharing.on():
            self.msg.setText("First pick a shared folder in Settings, under Share between your computers.")
            return False
        elif self._ask("Same addons on all PCs?", SAME_ALL_ASK):
            self.mod.turn(ctx, True, same=True)
            self.msg.setText("On. Turn it on in the companion on your other PC too, and keep both open until they're done.")
        else:
            return False
        self.eng.runner.sync_now()
        self.refresh(force=True)
        return True

    def keep(self, aid):
        samefiles.keep(self.mod.state(self.eng.ctx), aid)
        self.msg.setText(f"{self.lib[aid]['name']} goes back to your other computers.")
        self.eng.runner.sync_now()
        self.refresh(force=True)
        return True

    def toggle_same(self):
        ctx, aid = self.eng.ctx, self.selected
        now = self.mod.picks(ctx).get(aid)
        on = not (now and now["on"])
        addon = self.lib.get(aid) or now
        if not addon or (on and not self._ask("Same settings on all PCs?", SAME_ASK.format(name=addon["name"]))):
            return False
        self.mod.pick(ctx, aid, on, addon)
        self.msg.setText(f"{addon['name']}: " + ("its settings will be the same on all your PCs." if on
                                                 else "each PC keeps its own settings from now on."))
        self.eng.runner.sync_now()
        self.refresh(force=True)
        return True

    def windows_back(self, yes):
        try:
            self.mod.put_back(self.eng.ctx, yes)
        except L.LibraryError as e:
            self.msg.setText(str(e))
            return False
        self.msg.setText("Done. Your windows are back where they were on this PC." if yes else "Your windows stay where they are.")
        self.eng.runner.sync_now()
        self.refresh(force=True)
        return True

    def settle_all(self, computer):
        return self.settle(None, computer)

    def settle(self, aid, computer):
        try:
            if aid:
                self.mod.settle(self.eng.ctx, aid, computer)
            else:
                self.mod.settle_all(self.eng.ctx, computer)
        except L.LibraryError as e:
            self.msg.setText(str(e))
            return False
        self.msg.setText("Done. The settings you didn't pick are in the companion's backup folder on the PC they came from.")
        self.eng.runner.sync_now()
        self.refresh(force=True)
        return True

    def _auto(self, on):
        if on and not self.cfg.get("github_auto") and not self._ask("Update from GitHub by itself?", AUTO_ASK):
            self.auto.setChecked(False)
            return
        self.cfg["github_auto"] = bool(on)
        self.eng.settings.save()
