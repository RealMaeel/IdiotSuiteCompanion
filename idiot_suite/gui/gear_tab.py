"""Gear tab: the sim engine, accuracy, what each character should get next, questions about gear, and the simmed
weights with a Pawn copy button."""
import threading
import time

from PySide6.QtCore import Qt, QObject, Signal
from PySide6.QtWidgets import (QApplication, QCheckBox, QComboBox, QDoubleSpinBox, QFileDialog, QFormLayout, QGridLayout,
                               QGroupBox, QHBoxLayout, QLabel, QLineEdit, QListWidget, QMessageBox, QPlainTextEdit,
                               QPushButton, QScrollArea, QVBoxLayout, QWidget)

from .. import APP_NAME
from ..core import wowsims
from ..modules import gear as G
from ..modules import gear_picks as P
from .common import ago

SURVIVAL_LABELS = {
    "Stamina": "Stamina", "Armor": "Armor", "DefenseRating": "Defense", "DodgeRating": "Dodge (per 1%)",
    "ParryRating": "Parry (per 1%)", "BlockRating": "Block (per 1%)", "BlockValue": "Block value",
    "Hp5": "Health per 5 sec", "FireResist": "Fire resistance", "NatureResist": "Nature resistance",
    "FrostResist": "Frost resistance", "ShadowResist": "Shadow resistance", "ArcaneResist": "Arcane resistance",
}


def last_simmed(r, exact=False):
    """When a character was last simmed ("12 min ago", or the date after a day); "" if it never was.

    exact=True adds the date and time to the "ago" form.
    """
    if not r.get("spec_name"):  # healers, tanks and characters without gear have a saved date too
        return ""
    try:
        ts = time.mktime(time.strptime(r.get("generated") or "", "%Y-%m-%d %H:%M"))
    except (TypeError, ValueError, OverflowError):
        return ""
    text = ago(ts)
    stamp = time.strftime("%b %d %H:%M", time.localtime(ts))
    return f"{text} ({stamp})" if exact and text != stamp else text


def row_text(name, r):
    """A character's line in the list."""
    text = f"{name}: {r.get('spec_name') or 'not simmed'}"
    if r.get("level"):
        text += f", level {r['level']}"
    when = last_simmed(r)
    return f"{text} - last simmed {when}" if when else text


def next_text(r):
    """What to get next, for one character."""
    advice = r.get("advice") or {}
    if not advice:
        return "Upgrades show here after you log out and the companion checks this character."
    lines = ["Recommended gear you aren't wearing yet (not simmed: the sim measures damage only):"] \
        if advice.get("simmed") is False else []
    return "\n".join(lines + P.advice_lines(advice))


class _Done(QObject):
    finished = Signal(str, bool)
    answered = Signal(str)


class GearTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        self.mod = self.eng.module("gear")
        self.cfg = self.eng.settings.module("gear")
        self.done = _Done()
        self.done.finished.connect(self._download_finished)
        self.done.answered.connect(self._answered)
        # scrolls, so the window can stay smaller than everything in here
        outer = QVBoxLayout(self)
        outer.setContentsMargins(0, 0, 0, 0)
        scroll, page = QScrollArea(), QWidget()
        scroll.setWidgetResizable(True)
        scroll.setWidget(page)
        outer.addWidget(scroll)
        lay = QVBoxLayout(page)

        g = QGroupBox("Sim engine (WoWSims Forever)")
        v = QVBoxLayout(g)
        self.engine = QLabel("")
        self.engine.setWordWrap(True)
        v.addWidget(self.engine)
        row = QHBoxLayout()
        self.dl = QPushButton("Download or update sim engine...")
        self.dl.clicked.connect(self._download)
        row.addWidget(self.dl)
        z = QPushButton("Use a zip I downloaded...")
        z.clicked.connect(self._from_zip)
        row.addWidget(z)
        row.addStretch(1)
        v.addLayout(row)
        form = QFormLayout()
        self.acc = QComboBox()
        for key, text in (("fast", "Fast (1,000 fights per run)"), ("normal", "Normal (3,000)"),
                          ("precise", "Precise (10,000)")):
            self.acc.addItem(text, key)
        idx = self.acc.findData(self.cfg.get("accuracy", "normal"))
        self.acc.setCurrentIndex(idx if isinstance(idx, int) and idx >= 0 else 1)
        self.acc.currentIndexChanged.connect(self._accuracy)
        form.addRow("Accuracy:", self.acc)
        v.addLayout(form)
        self.auto = QCheckBox("Download new sim engine and gear list versions automatically (checks GitHub about once a week)")
        self.auto.setChecked(bool(self.cfg.get("auto_update")))
        self.auto.toggled.connect(self._auto)
        v.addWidget(self.auto)
        credit = QLabel(f"{wowsims.CREDIT} Downloads come only from github.com/wowsims/forever, and only "
                        "after you agree.")
        credit.setWordWrap(True)
        v.addWidget(credit)
        lay.addWidget(g)

        g = QGroupBox("Your characters")
        v = QVBoxLayout(g)
        self.chars = QListWidget()
        self.chars.setMaximumHeight(130)
        self.chars.currentRowChanged.connect(self._show_char)
        v.addWidget(self.chars)
        v.addWidget(QLabel("What to get next:"))
        self.next = QPlainTextEdit()
        self.next.setReadOnly(True)
        self.next.setMinimumHeight(200)
        v.addWidget(self.next)
        row = QHBoxLayout()
        self.question = QLineEdit()
        self.question.returnPressed.connect(self._ask)
        row.addWidget(self.question, 1)
        self.ask_btn = QPushButton("Ask")
        self.ask_btn.clicked.connect(self._ask)
        row.addWidget(self.ask_btn)
        v.addLayout(row)
        self.reply = QPlainTextEdit()
        self.reply.setReadOnly(True)
        self.reply.setMinimumHeight(150)
        self.reply.setVisible(False)  # until something is asked
        v.addWidget(self.reply)
        v.addWidget(QLabel("Stat weights:"))
        self.detail = QPlainTextEdit()
        self.detail.setReadOnly(True)
        self.detail.setMaximumHeight(150)
        v.addWidget(self.detail)
        row = QHBoxLayout()
        self.copy = QPushButton("Copy Pawn scale tag")
        self.copy.clicked.connect(self._copy)
        row.addWidget(self.copy)
        row.addStretch(1)
        v.addLayout(row)
        tip = QLabel("Idiot Check - Gear puts these weights in Pawn for you (scale \"Idiot Check: <spec>\"), merged "
                     "with Pawn's own starter scale. The tag holds the simmed weights only and is "
                     "for adding them to Pawn by hand instead (Pawn > Scale > Import). Healer and tank specs "
                     "aren't simmed yet.")
        tip.setWordWrap(True)
        v.addWidget(tip)
        lay.addWidget(g)

        g = QGroupBox("Survival weights (optional overrides)")
        v = QVBoxLayout(g)
        note = QLabel("In game, Idiot Check starts from Pawn's own starter scale for each character's class and "
                      "spec, and replaces only the stats the sim measures. So Stamina, Armor, Expertise, Spell "
                      "Penetration and the rest keep Pawn's values. Set a number here only to override one for all "
                      "your characters; 0 = keep Pawn's value.")
        note.setWordWrap(True)
        v.addWidget(note)
        grid = QGridLayout()
        self.surv = {}
        for i, key in enumerate(G.SURVIVAL_KEYS):
            box = QDoubleSpinBox()
            box.setDecimals(3)
            box.setRange(0, 100)
            box.setSingleStep(0.05)
            box.setValue(float(G.survival_weights(self.cfg).get(key, 0) or 0))
            box.valueChanged.connect(lambda val, k=key: self._set_survival(k, val))
            self.surv[key] = box
            grid.addWidget(QLabel(SURVIVAL_LABELS[key] + ":"), i // 2, (i % 2) * 2)
            grid.addWidget(box, i // 2, (i % 2) * 2 + 1)
        v.addLayout(grid)
        row = QHBoxLayout()
        b = QPushButton("Clear (use Pawn's values)")
        b.clicked.connect(lambda: self._fill_survival({}))
        row.addWidget(b)
        row.addStretch(1)
        v.addLayout(row)
        lay.addWidget(g)
        self.names = []
        self.asked = ""  # who the reply is about

    # -- engine ---------------------------------------------------------
    def _agree(self):
        """Ask before anything is downloaded. True if the player agreed."""
        if QMessageBox.question(
                self, APP_NAME,
                "Download the WoWSims Forever sim engine (about 10 MB) from github.com/wowsims/forever, and "
                "each spec's standard setup, recommended gear and item list when they're first needed?\n\nIt's free and open source (MIT). "
                "Nothing else is downloaded.") != QMessageBox.StandardButton.Yes:
            return False
        self.cfg["downloads_ok"] = True
        self.eng.settings.save()
        return True

    def _download(self):
        if not self._agree():
            return
        self.dl.setEnabled(False)
        self.engine.setText("Downloading...")
        say = lambda t: self.eng.activity.add(t, "gear")

        def work():
            try:
                wowsims.download_latest(self.eng.data_dir, say)
                self.done.finished.emit("", True)
            except Exception as ex:
                self.done.finished.emit(str(ex), False)

        threading.Thread(target=work, daemon=True).start()

    def _download_finished(self, err, ok):
        self.dl.setEnabled(True)
        if not ok:
            QMessageBox.warning(self, APP_NAME, f"Download failed: {err}")
        self.win.changed()

    def _auto(self, on):
        if on and not self.cfg.get("downloads_ok") and not self._agree():
            self.auto.blockSignals(True)
            self.auto.setChecked(False)
            self.auto.blockSignals(False)
            on = False
        self.cfg["auto_update"] = bool(on)
        self.eng.settings.save()
        self.win.changed()

    def _ask(self):
        row, text = int(self.chars.currentRow()), self.question.text().strip()
        if not text or not 0 <= row < len(self.names) or not self.ask_btn.isEnabled():
            return
        name, ctx = self.names[row], self.eng.ctx
        self.ask_btn.setEnabled(False)
        self.asked = name
        self.reply.setVisible(True)
        self.reply.setPlainText(f"Checking for {name}...")

        def work():
            try:
                out = self.mod.ask(ctx, name, text)
            except Exception as ex:
                out = f"Couldn't check that: {ex}"
            self.done.answered.emit(out)

        threading.Thread(target=work, daemon=True).start()

    def _answered(self, text):
        self.ask_btn.setEnabled(True)
        self.reply.setPlainText(text)

    def _from_zip(self):
        path, _ = QFileDialog.getOpenFileName(self, "WoWSims sim engine zip", "",
                                              "Zip files (*.zip)")
        if not path:
            return
        try:
            wowsims.install_from_zip(path, self.eng.data_dir)
        except Exception as ex:
            QMessageBox.warning(self, APP_NAME, f"Couldn't use that zip: {ex}")
            return
        if not self.cfg.get("downloads_ok"):
            ok = QMessageBox.question(
                self, APP_NAME,
                "The sim also needs each spec's standard setup (rotation, buffs, target) from "
                "github.com/wowsims/forever. Download those when first needed?") == QMessageBox.StandardButton.Yes
            self.cfg["downloads_ok"] = bool(ok)
        self.eng.settings.save()
        self.eng.activity.add("Installed the sim engine from a zip.", "gear")
        self.win.changed()

    def _set_survival(self, key, value):
        surv = dict(G.survival_weights(self.cfg))
        if value > 0:
            surv[key] = round(float(value), 3)
        else:
            surv.pop(key, None)
        self.cfg["survival"] = surv
        self.cfg["survival_custom"] = True
        self.eng.settings.save()
        self.win.changed()

    def _fill_survival(self, values):
        for key, box in self.surv.items():
            box.blockSignals(True)
            box.setValue(float(values.get(key, 0)))
            box.blockSignals(False)
        self.cfg["survival"] = {k: v for k, v in values.items() if v > 0}
        self.cfg["survival_custom"] = True
        self.eng.settings.save()
        self.win.changed()

    def _accuracy(self, i):
        self.cfg["accuracy"] = str(self.acc.itemData(i) or "normal")
        self.eng.settings.save()
        self.win.changed()

    # -- characters -----------------------------------------------------
    def _results(self):
        return self.mod.results(self.eng.ctx)

    def _show_char(self, row):
        res = self._results()
        row = int(row)
        if row < 0 or row >= len(self.names):
            self.detail.setPlainText("")
            self._show_next("")
            self.reply.setVisible(False)
            self.copy.setEnabled(False)
            return
        r = res.get(self.names[row], {})
        self.reply.setVisible(self.names[row] == self.asked)  # an answer stays with the character it's about
        self._show_next(next_text(r))
        lines = []
        surv = G.survival_weights(self.cfg)
        final = G.final_scale(r, surv)
        if final:
            lines.append(f"{r['spec_name']}, level {r['level']} ({r.get('base_dps', '?')} DPS as geared)")
            when = last_simmed(r, exact=True)
            if when:
                lines.append(f"Last simmed: {when}")
            lines.append("Simmed weights (best main stat = 1.00; * = your override). In game these replace the "
                         "same stats in Pawn's starter scale for this spec, lined up on the main stat; every "
                         "other stat keeps Pawn's value:")
            for k, v in sorted(final.items(), key=lambda kv: -kv[1]):
                lines.append(f"  {k}: {v:g}{' *' if k in surv else ''}")
        if r.get("note"):
            lines.append(r["note"])
        self.detail.setPlainText("\n".join(lines))
        self.copy.setEnabled(bool(r.get("pawn")))

    def _show_next(self, text):
        if self.next.toPlainText() != text:  # refreshes run often: don't jump back to the top while reading
            self.next.setPlainText(text)

    def _copy(self):
        row = int(self.chars.currentRow())
        if 0 <= row < len(self.names):
            tag = self._results().get(self.names[row], {}).get("pawn", "")
            if tag:
                QApplication.clipboard().setText(tag)
                self.win.app_ctl.tray_message("Pawn scale tag copied.")

    def refresh(self):
        cli = self.mod.cli(self.eng.ctx)
        if cli:
            ver = self.eng.ctx.states["gear"].get("cli_version") or ""
            self.engine.setText(f"Installed{(' (' + ver + ')') if ver else ''}. "
                                + ("Spec setups download when needed." if self.cfg.get("downloads_ok")
                                   else "Spec setup downloads are off; turn them on with Download sim engine."))
        else:
            self.engine.setText("Not installed. Gear needs the free WoWSims Forever sim engine.")
        self.question.setPlaceholderText("Ask: \"I can't raid, what next?\"" if self.eng.ctx.llm_on else
                                         "Ask: \"is Reef Axe good\" or \"boots from Deadmines\"")
        res = self._results()
        names = sorted(res)
        if names != self.names:
            cur = int(self.chars.currentRow())
            picked = self.names[cur] if 0 <= cur < len(self.names) else None
            self.names = names
            self.chars.blockSignals(True)
            self.chars.clear()
            for n in names:
                self.chars.addItem(row_text(n, res[n]))
            self.chars.blockSignals(False)
            self.chars.setCurrentRow(names.index(picked) if picked in names else (0 if names else -1))
        else:
            for i, n in enumerate(names):  # same characters: update the times in place, keeping the selection
                self.chars.item(i).setText(row_text(n, res[n]))
        self._show_char(self.chars.currentRow())
        if not names:
            self.detail.setPlainText("No characters yet. Install Idiot Check - Gear, log in on a character, "
                                     "and log out: the companion sims it after WoW closes.")
