"""Play tab: tips from your own combat log, with macros to copy."""
import json

from PySide6.QtCore import Qt, QTimer
from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QFrame, QHBoxLayout, QLabel, QPlainTextEdit,
                               QPushButton, QScrollArea, QVBoxLayout, QWidget)

from ..modules.play import show_name
from .common import ago

HONEST = "Combat logs don't show key presses, your current target, or why a cast was stopped."


def _wrap(text=""):
    lab = QLabel(text)
    lab.setWordWrap(True)
    lab.setTextFormat(Qt.PlainText)
    lab.setTextInteractionFlags(Qt.TextSelectableByMouse)
    return lab


class PlayTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        self.mod = self.eng.module("play")
        self.cfg = self.eng.settings.module("play")
        self.guid, self.chars, self.shown, self.old = "", [], [], []
        self.show_old, self._drawn = False, None
        lay = QVBoxLayout(self)

        self.enabled = QCheckBox("Find tips in my combat log")
        self.enabled.setChecked(bool(self.cfg.get("enabled", True)))
        self.enabled.toggled.connect(lambda v: self._set("enabled", bool(v)))
        lay.addWidget(self.enabled)
        row = QHBoxLayout()
        row.addWidget(QLabel("Character:"))
        self.who = QComboBox()
        self.who.currentIndexChanged.connect(self._pick)
        row.addWidget(self.who, 1)
        check = QPushButton("Check logs now")
        check.setToolTip("Runs every active module now, like Run now on the Home tab")
        check.clicked.connect(win.run_now)
        row.addWidget(check)
        lay.addLayout(row)
        self.info = _wrap()
        lay.addWidget(self.info)

        self.scroll = QScrollArea()
        self.scroll.setWidgetResizable(True)
        lay.addWidget(self.scroll, 1)
        self.empty = _wrap()

        row = QHBoxLayout()
        self.dismissed = QPushButton("")
        self.dismissed.setFlat(True)
        self.dismissed.clicked.connect(lambda: self._toggle_dismissed())
        row.addWidget(self.dismissed)
        self.restore = QPushButton("Restore all")
        self.restore.clicked.connect(lambda: self._restore_all())
        row.addWidget(self.restore)
        row.addStretch(1)
        lay.addLayout(row)

    def _set(self, key, value):
        self.cfg[key] = value
        self.eng.settings.save()
        self.win.changed()

    # -- characters and tips
    def _pick(self, i):
        i = int(i)
        if 0 <= i < len(self.chars):
            self.guid = self.chars[i][0]
            self.refresh()

    def _dismiss(self, tip_id):
        self.mod.hide(self.eng.ctx, self.guid, tip_id)
        self.refresh()

    def _toggle_dismissed(self):
        self.show_old = not self.show_old
        self.refresh()

    def _restore_all(self):
        self.mod.unhide_all(self.eng.ctx, self.guid)
        self.show_old = False
        self.refresh()

    def _card(self, tip, old):
        box = QFrame()
        box.setFrameShape(QFrame.StyledPanel)
        v = QVBoxLayout(box)
        top = QHBoxLayout()
        title = _wrap(tip["title"])
        f = title.font()
        f.setBold(True)
        title.setFont(f)
        top.addWidget(title, 1)
        if not old:
            b = QPushButton("Dismiss")
            b.setFlat(True)
            b.clicked.connect(lambda _=False, i=tip["id"]: self._dismiss(i))
            top.addWidget(b)
        v.addLayout(top)
        v.addWidget(_wrap(tip["seen"]))
        v.addWidget(_wrap(tip["try"]))
        if tip["macro"]:
            text = QPlainTextEdit(tip["macro"])
            text.setReadOnly(True)
            text.setFixedHeight(28 + 18 * (tip["macro"].count("\n") + 1))
            v.addWidget(text)
            row = QHBoxLayout()
            b = QPushButton("Copy macro")
            b.clicked.connect(lambda _=False, m=tip["macro"], btn=b: self._copy(m, btn))
            row.addWidget(b)
            row.addWidget(_wrap("In WoW, type /macro, click New, and paste."), 1)
            v.addLayout(row)
        box.setEnabled(not old)
        return box

    def _copy(self, macro, btn):
        QApplication.clipboard().setText(macro)
        btn.setText("Copied")
        QTimer.singleShot(2000, btn, lambda: btn.setText("Copy macro"))

    def _empty_text(self):
        if not self.cfg.get("enabled", True):
            return "Play tips are off\nTick the box above to look for tips in your combat log."
        if not self.chars:
            return ("No combat log read yet\nIdiot Check - Mob Stats turns the log on for you, or type /combatlog "
                    "in game. Tips show up after the companion's next run.")
        if self.old:
            return "All tips dismissed\nUse the button below to see them again."
        return "No tips right now\nNothing in your recent log stands out."

    def _draw(self):
        body = QWidget()
        v = QVBoxLayout(body)
        self.empty = _wrap(self._empty_text())
        self.empty.setVisible(not self.shown)
        v.addWidget(self.empty)
        for t in self.shown:
            v.addWidget(self._card(t, False))
        if self.show_old:
            for t in self.old:
                v.addWidget(self._card(t, True))
        v.addStretch(1)
        self.scroll.setWidget(body)

    def refresh(self):
        ctx = self.eng.ctx
        on = bool(self.cfg.get("enabled", True))
        chars = self.mod.characters(ctx)
        if chars != self.chars:
            self.chars = chars
            guids = [g for g, _ in chars]
            if self.guid not in guids:
                self.guid = guids[0] if guids else ""
            self.who.blockSignals(True)
            self.who.clear()
            for _, name in chars:
                self.who.addItem(show_name(name))
            if guids:
                self.who.setCurrentIndex(guids.index(self.guid))
            self.who.blockSignals(False)
        self.shown = self.mod.tips(ctx, self.guid) if on else []
        self.old = self.mod.tips(ctx, self.guid, hidden=True) if on else []
        t = self.mod.totals(ctx, self.guid)
        if t["days"]:
            n = len(t["days"])
            text = (f"From your last {n} days played. " if n > 1 else "From one day played. ")
            text += f"Last checked: {ago(ctx.states['play'].get('last_run'))}. {HONEST}"
            if not self.mod.is_mage(t):
                text += " Some macro tips are only for mages so far."
            self.info.setText(text)
        self.info.setVisible(bool(t["days"]) and on)
        n = len(self.old)
        self.dismissed.setText(f"{n} dismissed tip{'' if n == 1 else 's'} - {'hide' if self.show_old else 'show'}")
        self.dismissed.setVisible(n > 0)
        self.restore.setVisible(n > 0 and self.show_old)
        want = json.dumps([self.shown, self.old if self.show_old else len(self.old), on, len(chars)])
        if want != self._drawn:  # keep the scroll position when nothing changed
            self._drawn = want
            self._draw()
