"""Play tab: tips from your own combat log, with macros to copy, recaps of your deaths, and the mobs that hurt you most."""
import json

from PySide6.QtCore import Qt, QTimer
from PySide6.QtGui import QColor
from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QFrame, QHBoxLayout, QHeaderView, QLabel, QLineEdit,
                               QPlainTextEdit, QPushButton, QScrollArea, QTableWidget, QTableWidgetItem, QVBoxLayout,
                               QWidget)

from ..modules import danger as X
from ..modules import deaths as D
from ..modules import play as P
from .common import STATE_COLORS, ago

HONEST = "Combat logs don't show key presses, your current target, or why a cast was stopped."
GUESS = ("Each recap covers up to 10 seconds before the death. \"Looked ready\" is worked out from your last use and the "
         "normal cooldown. Only spells you've cast in a log can show up. What was in your bags comes from "
         "Idiot Combat and shows after you log out or type /reload.")
DEATHS_SHOWN = 10
DANGER = ("Mobs that killed you or usually cost you a lot of health, from your last 20 fights with each. Healing isn't "
          "taken off. In game, Idiot Combat shows KILLED YOU or HITS HARD when you target one, except mobs 8 "
          "or more levels below you. New findings reach the game when you log in "
          "or type /reload.")
RED = "#c0392b"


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
        self.view, self.deaths, self.opened = "tips", [], None  # opened: times of the open recaps; None: the newest
        self.dangers = []
        self.cards = {}  # what's on screen: tip id or time of death -> its box
        self.counting, self.has_fights = True, False  # Mob Stats on; this character has fights
        self.editing, self.rest = "", {}  # tip id with an open comment box; comments whose tip isn't showing
        lay = QVBoxLayout(self)

        self.enabled = QCheckBox("Find tips and death recaps in my combat log")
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
        row = QHBoxLayout()
        self.tabs = {}
        for view in ("tips", "deaths", "danger"):
            b = QPushButton("")
            b.setCheckable(True)
            b.clicked.connect(lambda _=False, v=view: self._show_view(v))
            self.tabs[view] = b
            row.addWidget(b)
        row.addStretch(1)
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
            self.editing, self._drawn, self.opened = "", None, None
            self.refresh()

    def _show_view(self, view):
        self.view, self.editing, self._drawn = view, "", None
        self.refresh()

    def show_next(self, guid, todo):
        """Show what the card on the Home tab is about: a recap or a tip."""
        self.refresh()  # the character may be new here
        guids = [g for g, _ in self.chars]
        if guid in guids:
            self.who.setCurrentIndex(guids.index(guid))
        self.view = "deaths" if todo["at"] and todo["kind"] != "tip" else "tips"
        self.opened = {todo["at"]} if self.view == "deaths" else None
        self.editing, self._drawn = "", None
        self.refresh()
        at = self.cards.get(todo["at"] if self.view == "deaths" else todo["id"])
        if at is not None:
            QTimer.singleShot(0, at, lambda: self.scroll.ensureWidgetVisible(at, 0, 0))

    def _open(self, at):
        """Open or close one recap."""
        self.opened = self._opened() ^ {at}
        self._drawn = None
        self.refresh()

    def _opened(self):
        return {d["at"] for d in self.deaths[:1]} if self.opened is None else self.opened

    def _dismiss(self, tip_id):
        self.mod.hide(self.eng.ctx, self.guid, tip_id)
        self._drawn = None
        self.refresh()

    def _toggle_dismissed(self):
        self.show_old = not self.show_old
        self._drawn = None
        self.refresh()

    def _restore_all(self):
        self.mod.unhide_all(self.eng.ctx, self.guid)
        self._drawn = None
        self.show_old = False
        self.refresh()

    # -- comments
    def _edit(self, tip_id):
        self.editing, self._drawn = tip_id, None
        self.refresh()

    def _save_note(self, tip_id, title, text, action, spell):
        text = text.strip()
        if text or action != "note":
            self.mod.set_note(self.eng.ctx, self.guid, tip_id, title, text, action, spell)
        else:
            self.mod.remove_note(self.eng.ctx, self.guid, tip_id)
        self._edit("")

    def _remove_note(self, tip_id):
        self.mod.remove_note(self.eng.ctx, self.guid, tip_id)
        self._edit("")

    @staticmethod
    def _rule(note):
        return {"skip": f"Stops to cast {note.get('spell')} don't count.",
                "hide": "You do this on purpose, so the tip is hidden."}.get(note.get("action"), "")

    def _note_strip(self, tip_id, note):
        row = QHBoxLayout()
        said = f"Your comment: {note['text']}" if note.get("text") else ""
        row.addWidget(_wrap("\n".join(x for x in (said, self._rule(note)) if x)), 1)
        for name, go in (("Edit", self._edit), ("Remove", self._remove_note)):
            b = QPushButton(name)
            b.setFlat(True)
            b.clicked.connect(lambda _=False, g=go: g(tip_id))
            row.addWidget(b)
        return row

    def _editor(self, tip_id, title, note):
        """The comment box. It looks for a spell name as you type; the choice below is what counts."""
        note = note or {}
        t = self.mod.totals(self.eng.ctx, self.guid)
        spells = P.switch_spells(t, tip_id)
        to = t["switched"].get(tip_id.partition(":")[2], {})
        picks = [s for s in spells if to.get(s)][:5]
        if note.get("spell") and note["spell"] not in picks:
            picks.insert(0, note["spell"])
        box = QWidget()
        v = QVBoxLayout(box)
        v.setContentsMargins(0, 0, 0, 0)
        text = QLineEdit(note.get("text", ""))
        text.setPlaceholderText("Why? For example: I stop it when AM procs" if spells else "Why does this tip not fit?")
        v.addWidget(text)
        row = QHBoxLayout()
        row.addWidget(QLabel("What should change:"))
        what = QComboBox()
        for s in picks:
            what.addItem(f"Stops to cast {s} don't count", f"skip:{s}")
        what.addItem("Nothing, just keep my comment", "note:")
        what.addItem("I do this on purpose, stop showing it", "hide:")
        row.addWidget(what, 1)
        v.addLayout(row)
        info = _wrap()
        v.addWidget(info)
        touched = [bool(note)]  # your own choice beats what the text says

        def choice():
            action, _, spell = str(what.currentData() or "note:").partition(":")
            return action, spell

        def show():
            info.setText(P.preview(t, tip_id, *choice()))

        def read():
            if not touched[0]:
                s = P.named_spell(text.text(), spells)
                if s and what.findData(f"skip:{s}") < 0:
                    what.insertItem(0, f"Stops to cast {s} don't count", f"skip:{s}")
                what.setCurrentIndex(what.findData(f"skip:{s}" if s else "note:"))
            show()

        def picked(_i):
            touched[0] = True
            show()

        what.setCurrentIndex(what.findData(f"{note.get('action', 'note')}:{note.get('spell', '')}"))
        text.textChanged.connect(lambda _t: read())
        what.activated.connect(picked)
        show()
        row = QHBoxLayout()
        save = QPushButton("Save")
        save.clicked.connect(lambda: self._save_note(tip_id, title, text.text(), *choice()))
        text.returnPressed.connect(save.click)
        row.addWidget(save)
        cancel = QPushButton("Cancel")
        cancel.clicked.connect(lambda: self._edit(""))
        row.addWidget(cancel)
        row.addStretch(1)
        v.addLayout(row)
        self.ed_text, self.ed_what, self.ed_info, self.ed_save = text, what, info, save
        QTimer.singleShot(0, text, lambda: text.setFocus())
        return box

    def _rest_card(self, tip_id, note):
        """A comment whose tip isn't showing now, so it can still be changed."""
        box = QFrame()
        box.setFrameShape(QFrame.StyledPanel)
        v = QVBoxLayout(box)
        v.addWidget(_wrap(note.get("title") or tip_id))
        if self.editing == tip_id:
            v.addWidget(self._editor(tip_id, note.get("title", ""), note))
        else:
            v.addLayout(self._note_strip(tip_id, note))
        return box

    def _card(self, tip, old):
        box = self.cards[tip["id"]] = QFrame()
        box.setFrameShape(QFrame.StyledPanel)
        v = QVBoxLayout(box)
        top = QHBoxLayout()
        title = _wrap(tip["title"])
        f = title.font()
        f.setBold(True)
        title.setFont(f)
        top.addWidget(title, 1)
        if not old:
            if not tip["note"] and self.editing != tip["id"]:
                b = QPushButton("Comment")
                b.setFlat(True)
                b.clicked.connect(lambda _=False, i=tip["id"]: self._edit(i))
                top.addWidget(b)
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
            v.addWidget(_wrap("Press and hold only repeats plain spells, not macros, so press this one for each cast."))
        if self.editing == tip["id"] and not old:
            v.addWidget(self._editor(tip["id"], tip["title"], tip["note"]))
        elif tip["note"]:
            v.addLayout(self._note_strip(tip["id"], tip["note"]))
        box.setEnabled(not old)
        return box

    def _death_card(self, d):
        box = self.cards[d["at"]] = QFrame()
        box.setFrameShape(QFrame.StyledPanel)
        v = QVBoxLayout(box)
        is_open = d["at"] in self._opened()
        head = QHBoxLayout()
        title = _wrap(D.title(d))
        f = title.font()
        f.setBold(True)
        title.setFont(f)
        head.addWidget(title, 1)
        b = QPushButton("Hide" if is_open else "Show")
        b.setFlat(True)
        b.clicked.connect(lambda _=False, at=d["at"]: self._open(at))
        head.addWidget(b)
        v.addLayout(head)
        if is_open:
            v.addWidget(_wrap(D.body(d)))
        return box

    def _danger_table(self):
        t = QTableWidget(len(self.dangers), 6)
        t.setHorizontalHeaderLabels(["Mob", "Fights", "Killed you", "Average damage taken", "Worst fight", "Most damage from"])
        t.verticalHeader().setVisible(False)
        t.setEditTriggers(QTableWidget.NoEditTriggers)
        t.setSelectionMode(QTableWidget.NoSelection)
        t.setFocusPolicy(Qt.NoFocus)
        for i, d in enumerate(self.dangers):
            for j, text in enumerate((d["name"], d["fights"], X.times(d["deaths"]) if d["deaths"] else "-", f"{d['avg']}%",
                                      f"{d['worst']}%", d["by"])):
                cell = QTableWidgetItem(str(text))
                if j in ((0, 2) if d["deaths"] else (0, 3)):
                    cell.setForeground(QColor(RED if d["deaths"] else STATE_COLORS["attention"]))
                if 0 < j < 5:
                    cell.setTextAlignment(Qt.AlignCenter)
                t.setItem(i, j, cell)
        t.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeToContents)
        t.horizontalHeader().setStretchLastSection(True)
        return t

    def _copy(self, macro, btn):
        QApplication.clipboard().setText(macro)
        btn.setText("Copied")
        QTimer.singleShot(2000, btn, lambda: btn.setText("Copy macro"))

    def _empty_text(self):
        if self.view == "danger":
            if not self.counting:
                return "The danger list needs Mob Stats\nTurn it on in the Mob Stats tab to count what mobs do to you."
            if not self.has_fights:
                return ("No fights counted for this character yet\nIdiot Combat turns the log on for you, or type "
                        "/combatlog in game. The list fills up after the companion's next run.")
            return "No dangerous mobs right now\nNothing killed you or cost you a lot of health in your recent fights."
        if not self.cfg.get("enabled", True):
            return "Play tips and death recaps are off\nTick the box above to look for tips and death recaps in your combat log."
        if not self.chars:
            return ("No combat log read yet\nIdiot Combat turns the log on for you, or type /combatlog "
                    "in game. Tips and recaps show up after the companion's next run.")
        if self.view == "deaths":
            return "No recent deaths\nNothing to recap from the last days you played."
        if self.old:
            return "All tips dismissed\nUse the button below to see them again."
        return "No tips right now\nNothing in your recent log stands out."

    def _draw(self):
        self.cards = {}
        body = QWidget()
        v = QVBoxLayout(body)
        self.empty = _wrap(self._empty_text())
        found = {"tips": self.shown, "deaths": self.deaths, "danger": self.dangers}[self.view]
        self.empty.setVisible(not found)
        v.addWidget(self.empty)
        if self.view != "tips":
            for d in self.deaths if self.view == "deaths" else ():
                v.addWidget(self._death_card(d))
            v.addStretch(1)
            self.scroll.setWidget(self._danger_table() if self.view == "danger" and found else body)
            return
        for t in self.shown:
            v.addWidget(self._card(t, False))
        if self.show_old:
            for t in self.old:
                v.addWidget(self._card(t, True))
        if self.rest:
            v.addWidget(_wrap("Your comments on tips that aren't showing now"))
            for i, note in self.rest.items():
                v.addWidget(self._rest_card(i, note))
        v.addStretch(1)
        self.scroll.setWidget(body)

    def refresh(self):
        ctx = self.eng.ctx
        on = bool(self.cfg.get("enabled", True))
        chars = self.mod.characters(ctx)
        fights = self.eng.module("mobstats").dangers(ctx)
        chars += sorted(((g, c["name"]) for g, c in fights.items() if g not in dict(chars)), key=lambda x: x[1])
        if chars != self.chars:
            self.chars = chars
            guids = [g for g, _ in chars]
            if self.guid not in guids:
                self.guid = guids[0] if guids else ""
            self.who.blockSignals(True)
            self.who.clear()
            for _, name in chars:
                self.who.addItem(P.show_name(name))
            if guids:
                self.who.setCurrentIndex(guids.index(self.guid))
            self.who.blockSignals(False)
        self.shown = self.mod.tips(ctx, self.guid) if on else []
        self.old = self.mod.tips(ctx, self.guid, hidden=True) if on else []
        self.deaths = [d for i, d in enumerate(self.mod.deaths(ctx, self.guid))
                       if i < DEATHS_SHOWN or d["at"] in (self.opened or ())] if on else []
        self.counting = bool(self.eng.settings.module("mobstats").get("enabled", True))
        self.has_fights = self.guid in fights
        self.enabled.setVisible(self.view != "danger")  # it's only about the tips and recaps
        self.dangers = X.dangerous(fights.get(self.guid))
        for view, name, n in (("tips", "Tips", len(self.shown)), ("deaths", "Deaths", len(self.deaths)),
                              ("danger", "Danger list", len(self.dangers))):
            self.tabs[view].setText(f"{name} ({n})" if n else name)
            self.tabs[view].setChecked(view == self.view)
        here = {x["id"] for x in self.shown + self.old}
        self.rest = {i: n for i, n in self.mod.notes(ctx, self.guid).items() if i not in here} if on else {}
        t = self.mod.totals(ctx, self.guid)
        if self.view == "danger":
            self.info.setText(DANGER)
        elif self.view == "deaths":
            self.info.setText("\n".join(x for x in (D.often_ready(self.deaths), GUESS) if x))
        elif t["days"]:
            n = len(t["days"])
            text = (f"From your last {n} days played. " if n > 1 else "From one day played. ")
            text += f"Last checked: {ago(ctx.states['play'].get('last_run'))}. {HONEST}"
            if not self.mod.is_mage(t):
                text += " Some macro tips are only for mages so far."
            procs = P.proc_line(t)
            self.info.setText(f"{text}\n{procs}" if procs else text)
        self.info.setVisible(bool(self.dangers) if self.view == "danger" else
                             bool(self.deaths if self.view == "deaths" else t["days"]) and on)
        n = len(self.old) if self.view == "tips" else 0
        self.dismissed.setText(f"{n} dismissed tip{'' if n == 1 else 's'} - {'hide' if self.show_old else 'show'}")
        self.dismissed.setVisible(n > 0)
        self.restore.setVisible(n > 0 and self.show_old)
        want = json.dumps([self.shown, self.old if self.show_old else len(self.old), on, len(chars),
                           self.rest, self.view, self.deaths, sorted(self._opened()),
                           self.dangers, self.counting, self.has_fights])
        if self._drawn is None or (want != self._drawn and not self.editing):  # keep the scroll and what you're typing
            self._drawn = want
            self._draw()
