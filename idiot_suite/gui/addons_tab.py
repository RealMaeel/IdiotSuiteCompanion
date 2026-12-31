"""Addons tab: the Idiot Suite addons that come with the companion, what you have, and installing or updating them.
Ticking says which ones you want. Next to that, all the player's addons (library_view.py), and the checkup: which of them
do the same job, and which to turn off."""
from PySide6.QtCore import Qt, QTimer
from PySide6.QtWidgets import (QCheckBox, QFrame, QHBoxLayout, QHeaderView, QLabel, QMessageBox, QPushButton, QScrollArea,
                               QTableWidget, QTableWidgetItem, QVBoxLayout, QWidget)

from ..core import addons, checkup, wowproc
from ..core.checkup_fix import told
from .library_view import LibraryView

ACTION_WORDS = {"install": "Not installed", "update": "Update available", "up to date": "Up to date",
                "newer installed": "Yours is newer", "not bundled": "Not included"}
CHECKUP = ("Looks for addons that do the same job at the same time, from the settings they saved at your last logout or "
           "/reload. It knows the common addons, not every one. Nothing changes until you press Fix for me and "
           "agree to the list.")
CLEAN = "No overlaps found among the addons it knows."
NOTHING_YET = "Nothing to check yet. Log in to WoW: Forever once with a character, then log out."


def _wrap(text):
    lab = QLabel(text)
    lab.setWordWrap(True)
    lab.setTextFormat(Qt.PlainText)
    lab.setTextInteractionFlags(Qt.TextSelectableByMouse)
    return lab


def overlap_text(f):
    """One overlap in words: what's doubled, what to keep, and how to turn the others off."""
    lines = [f["what"], f"Keep {f['keep']}." + (f" (On {', '.join(f['chars'])}.)" if f["chars"] else "")]
    return "\n".join(lines + [f"\u2022 {how}" for _, how in f["off"]])


def fix_text(f, running):
    """What the player agrees to: everything that will be turned off, in which addon and for whom, and what stays."""
    out = []
    for addon in dict.fromkeys(ch["addon"] for ch in f["fix"]["changes"]):
        mine = [ch for ch in f["fix"]["changes"] if ch["addon"] == addon]
        names = ", ".join(dict.fromkeys(n for ch in mine for n in ch["chars"]))
        if mine[0]["what"] is None:
            out.append(f"{addon}: the whole addon, with everything it does\n    For: {names}")
        else:
            for ch in mine:     # each setting can be for other characters
                out.append(f"{addon}: \"{ch['what']}\"\n    For: {', '.join(ch['chars'])}")
    parts = ["This will be turned OFF:\n" + "\n".join(f"\u2022 {x}" for x in out), f"This stays ON:\n\u2022 {f['keep']}"]
    if f["fix"]["left"]:
        parts.append("Still up to you:\n" + "\n".join(f"\u2022 {how}" for _, how in f["fix"]["left"]))
    if f["fix"]["notes"]:
        parts.append("Heads up:\n" + "\n".join(f"\u2022 {n}" for n in f["fix"]["notes"]))
    parts.append(("WoW is running, so this happens when you close it (logging out isn't enough). " if running else "") +
                 "Nothing else changes, and you can undo it on this page.")
    return "\n\n".join(parts)


class AddonsTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        self.choice, self._drawing = {}, False  # addon -> wanted, for the ticks changed but not applied yet
        self.found, self._seen, self.show_kept = None, None, False  # the overlaps, and what they were worked out from
        outer = QVBoxLayout(self)
        row = QHBoxLayout()
        self.tabs, self.pages, self.view = {}, {}, "suite"
        for view, text in (("suite", "Idiot Suite"), ("all", "All addons"), ("checkup", "Checkup")):
            b = QPushButton(text)
            b.setCheckable(True)
            b.clicked.connect(lambda _=False, v=view: self.show_view(v))
            self.tabs[view], self.pages[view] = b, QWidget()
            row.addWidget(b)
        row.addStretch(1)
        outer.addLayout(row)
        self.library = LibraryView(self)
        lay = QVBoxLayout(self.pages["suite"])
        note = QLabel("Tick the addons you want, then press the button. Your settings and what the companion has learned are "
                      "kept, also for an addon you remove. To turn off just a part of an addon, use Options > AddOns > "
                      "Idiot Suite in the game.")
        note.setWordWrap(True)
        lay.addWidget(note)
        self.table = QTableWidget(0, 4)
        self.table.setHorizontalHeaderLabels(["Addon", "Installed", "Comes with the companion", "Status"])
        self.table.verticalHeader().setVisible(False)
        self.table.setEditTriggers(QTableWidget.NoEditTriggers)
        self.table.setSelectionMode(QTableWidget.NoSelection)
        self.table.itemChanged.connect(self._ticked)
        self.table.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeToContents)
        self.table.horizontalHeader().setStretchLastSection(True)
        lay.addWidget(self.table)
        row = QHBoxLayout()
        self.button = QPushButton("All up to date")
        self.button.clicked.connect(self.apply)
        row.addWidget(self.button)
        row.addStretch(1)
        lay.addLayout(row)
        self.auto = QCheckBox("Update the addons I have when the companion starts (if WoW is running, once it closes)")
        self.auto.setChecked(bool(self.eng.settings.data.get("addons", {}).get("auto_update", True)))
        self.auto.toggled.connect(self._auto)
        lay.addWidget(self.auto)
        self.msg = QLabel("")
        self.msg.setWordWrap(True)
        lay.addWidget(self.msg)
        lay.addStretch(1)
        lay = QVBoxLayout(self.pages["all"])
        lay.addWidget(self.library)
        lay = QVBoxLayout(self.pages["checkup"])
        lay.addWidget(_wrap(CHECKUP))
        self.scroll = QScrollArea()
        self.scroll.setWidgetResizable(True)
        self.scroll.setFrameShape(QFrame.NoFrame)
        lay.addWidget(self.scroll, 1)
        self.kept_btn = QPushButton("")
        self.kept_btn.setFlat(True)
        self.kept_btn.clicked.connect(self._toggle_kept)
        lay.addWidget(self.kept_btn, 0, Qt.AlignLeft)
        for page in self.pages.values():
            page.layout().setContentsMargins(0, 0, 0, 0)
            outer.addWidget(page, 1)
        self.show_view("suite")

    def show_view(self, view):
        self.view = view
        for v, page in self.pages.items():
            page.setVisible(v == view)
            self.tabs[v].setChecked(v == view)
        self.refresh()

    def _auto(self, on):
        self.eng.settings.data.setdefault("addons", {})["auto_update"] = bool(on)
        self.eng.settings.save()

    def wanted(self, st):
        """Whether an addon should be there: as ticked, else as it is now."""
        return self.choice.get(st["name"], bool(st["installed"]))

    def _ticked(self, item):
        if self._drawing or item.column() != 0:
            return
        sts = addons.status(self.eng.settings.wow_dir)
        if item.row() < len(sts):
            self.choice[sts[item.row()]["name"]] = item.checkState() == Qt.Checked
            # not from inside the item's own signal: the refresh replaces the item
            QTimer.singleShot(0, lambda: self.refresh(force=True))

    def apply(self):
        wow = self.eng.settings.wow_dir
        if not wow:
            self.msg.setText("Set your WoW Forever folder in Settings first.")
            return
        lines = []
        res = addons.choose(wow, [st["name"] for st in addons.status(wow) if self.wanted(st)],
                            say=lambda t: (lines.append(t), self.eng.activity.add(t, "app")), data_dir=self.eng.data_dir)
        self.choice = {}
        if not res:
            lines.append("Everything is up to date.")
        elif wowproc.forever_running(wow):
            lines.append("WoW is running: close it and start it again to load them.")
        self.msg.setText("\n".join(lines))
        if any(err for _, _, err in res):
            QMessageBox.warning(self, "Addons", "\n".join(lines))
        self.refresh(force=True)

    # ------------------------------------------------------------ the checkup
    def _kept(self):
        return self.eng.settings.data.setdefault("addons", {}).setdefault("checkup_kept", [])

    def _keep(self, oid, on):
        kept = self._kept()
        if on and oid not in kept:
            kept.append(oid)
        elif not on and oid in kept:
            kept.remove(oid)
        self.eng.settings.save()
        self._draw_checkup()

    def _toggle_kept(self):
        self.show_kept = not self.show_kept
        self._draw_checkup()

    def _card(self, f, kept):
        box = QFrame()
        box.setFrameShape(QFrame.StyledPanel)
        v = QVBoxLayout(box)
        head = QHBoxLayout()
        title = QLabel(f"{f['title']}: {', '.join([f['keep']] + [n for n, _ in f['off']])}")
        title.setTextFormat(Qt.PlainText)
        title.setStyleSheet("font-weight: bold;")
        title.setWordWrap(True)
        head.addWidget(title, 1)
        if f["fix"]["changes"] and not kept:
            fix = QPushButton("Fix what it can..." if f["fix"]["left"] else "Fix for me...")
            fix.setToolTip("Shows what will be turned off first")
            job = f["id"].split(":")[0]     # its list could be wrong once the other one is done
            if any(x.get("overlap", "").split(":")[0] == job for x in self.eng.fixes.waiting()):
                fix.setEnabled(False)
                fix.setToolTip("Another fix for this is waiting for WoW to close. Look again after that.")
            fix.clicked.connect(lambda _=False: self._fix(f))
            head.addWidget(fix)
        b = QPushButton("Show again" if kept else "I want both" if len(f["off"]) == 1 else "I want them all")
        b.setToolTip("" if kept else "Hides this until another addon joins in")
        b.clicked.connect(lambda _=False, i=f["id"]: self._keep(i, not kept))
        head.addWidget(b)
        v.addLayout(head)
        v.addWidget(_wrap(overlap_text(f)))
        return box

    def _agreed(self, f, running):
        box = QMessageBox(self)
        box.setWindowTitle("Fix for me")
        box.setTextFormat(Qt.PlainText)
        box.setText(f["title"])
        box.setInformativeText(fix_text(f, running))
        yes = box.addButton("Turn off when WoW closes" if running else "Turn off", QMessageBox.AcceptRole)
        box.setDefaultButton(box.addButton(QMessageBox.Cancel))
        box.exec()
        return box.clickedButton() is yes

    def _fix(self, f):
        if self._agreed(f, wowproc.forever_running(self.eng.settings.wow_dir)):
            self.eng.fixes.add(f["title"], f["fix"]["changes"], f["id"])
            self._run_fixes()

    def _undo(self, fid):
        self.eng.fixes.undo(fid)
        self._run_fixes()

    def _cancel(self, fid):
        self.eng.fixes.cancel(fid)
        self.refresh(force=True)

    def _run_fixes(self):
        """Now if WoW is closed; otherwise the runner does it when WoW closes."""
        bad = [f"{f['title']}: nothing was changed. {f['error']}" for f, what in self.eng.run_fixes() if what == "failed"]
        self.refresh(force=True)
        if bad:
            QMessageBox.warning(self, "Fix for me", "\n".join(bad) + "\n\nThe steps to do it yourself are still on the page.")

    def _fix_card(self, f):
        """A fix that waits for WoW to close, or one that's done and can be undone."""
        box = QFrame()
        box.setFrameShape(QFrame.StyledPanel)
        v = QVBoxLayout(box)
        head = QHBoxLayout()
        head.addWidget(_wrap(f["title"] + {"waiting": ": waiting for WoW to close. Will be turned off:",
                                           "done": ": fixed. Turned off:",
                                           "undoing": ": waiting for WoW to close. Will be turned back on:"}[f["state"]]), 1)
        b = QPushButton("Undo" if f["state"] == "done" else "Cancel")
        b.setToolTip("Turns these back on" if f["state"] == "done" else "")
        b.clicked.connect(lambda _=False, i=f["id"], do=self._undo if f["state"] == "done" else self._cancel: do(i))
        head.addWidget(b)
        v.addLayout(head)
        v.addWidget(_wrap("\n".join(f"\u2022 {x}" for x in told(f["changes"]))))
        return box

    def _draw_checkup(self):
        ids = self._kept()
        fixes = list(self.eng.fixes.all)
        coming = {f.get("overlap") for f in fixes if f["state"] == "waiting"}
        found = [f for f in self.found or [] if f["id"] not in coming]
        kept = [f for f in found if f["id"] in ids]
        body = QWidget()
        v = QVBoxLayout(body)
        v.setContentsMargins(0, 0, 0, 0)
        if self.found is None:
            v.addWidget(_wrap(NOTHING_YET))
        elif len(kept) == len(found) and not coming:
            v.addWidget(_wrap(CLEAN if not kept else "Nothing new. You chose to keep what was found."))
        for f in fixes:
            if f["state"] != "done":
                v.addWidget(self._fix_card(f))
        for f in found:
            if f not in kept:
                v.addWidget(self._card(f, False))
        for f in kept if self.show_kept else ():
            v.addWidget(self._card(f, True))
        for f in fixes:
            if f["state"] == "done":
                v.addWidget(self._fix_card(f))
        v.addStretch(1)
        self.scroll.setWidget(body)
        self.kept_btn.setText(f"{len(kept)} you chose to keep - {'hide' if self.show_kept else 'show'}")
        self.kept_btn.setVisible(bool(kept))

    def _check(self):
        wow, account = self.eng.settings.wow_dir, self.eng.settings.get("account")
        seen = (wow, account, checkup.stamp(wow, account) if wow else None,
                [(f["id"], f["state"]) for f in self.eng.fixes.all])
        if seen != self._seen:  # only when the game saved something new
            self._seen = seen
            self.found = checkup.check(wow, account)
            self._draw_checkup()

    def refresh(self, force=False):
        if not force and not self.isVisible():
            return
        self._check()
        open_ = len([f for f in self.found or [] if f["id"] not in self._kept()])
        self.tabs["checkup"].setText(f"Checkup ({open_})" if open_ else "Checkup")
        if self.view == "all" or force:
            self.library.refresh(force)
        sts = addons.status(self.eng.settings.wow_dir)
        self._drawing = True
        self.table.setRowCount(len(sts))
        count = {"Install": 0, "Update": 0, "Remove": 0}
        for i, st in enumerate(sts):
            want, word = self.wanted(st), ACTION_WORDS.get(st["action"], st["action"])
            if st["installed"] and not want:
                count["Remove"] += 1
                word = "Will be removed"
            elif want and st["action"] in ("install", "update"):
                count[st["action"].capitalize()] += 1
                word = "Will be installed" if st["action"] == "install" else word
            for j, text in enumerate((st["title"], st["installed"] or "-", st["bundled"] or "-", word)):
                item = QTableWidgetItem(str(text))
                if j == 0:
                    item.setFlags(Qt.ItemIsEnabled | Qt.ItemIsUserCheckable)
                    item.setCheckState(Qt.Checked if want else Qt.Unchecked)
                self.table.setItem(i, j, item)
        self._drawing = False
        self.table.setFixedHeight(self.table.horizontalHeader().height() + self.table.verticalHeader().length() + 4)
        todo = [f"{word} {n}" for word, n in count.items() if n]
        self.button.setEnabled(bool(self.eng.settings.wow_dir and todo))
        self.button.setText(", ".join(todo).capitalize() or "All up to date")
