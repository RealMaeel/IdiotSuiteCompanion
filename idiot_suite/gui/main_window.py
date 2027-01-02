"""The main window: Home, Chat Filter, Mob Stats, Settings, Activity, About."""
import os
import time

from PySide6.QtCore import Qt, QTimer
from PySide6.QtWidgets import (QButtonGroup, QCheckBox, QComboBox, QDoubleSpinBox, QFileDialog, QFormLayout, QFrame,
                               QGroupBox, QHBoxLayout, QLabel, QLineEdit, QMainWindow, QMessageBox, QPlainTextEdit,
                               QPushButton, QRadioButton, QScrollArea, QSpinBox, QTabWidget, QVBoxLayout, QWidget)

from .. import APP_NAME, REPO, VERSION
from ..core import autostart, llm, migrate, paths, specs
from ..core.settings import LLM_PART_NAMES, LLM_PARTS, LLM_WHEN
from ..modules import sessions as S
from ..modules.play import show_name
from .model_list import ModelList
from .common import STATE_WORDS, ago, open_path, state_icon


SHARE_NOTE = (
    "Makes the Idiot Suite the same on all your computers, through a "
    "folder that Google Drive, OneDrive or similar keeps in sync. Pick the same folder in the companion on each PC. "
    "What you change in game leaves this PC when you log out or /reload, and shows on the other one at its next "
    "login or /reload. For your other addons, press Same addons on all PCs on the Addons tab, under All addons.")
SHARE_ASK = (
    "The companion will save copies of this data in a folder named \"Idiot Suite Sharing\" inside the "
    "one you pick, and your sync app will upload them:\n\n"
    "- Chat filter: your Confirm and Rescue choices with the text of those messages, rules, whitelisted players, "
    "topics and settings\n"
    "- What the local LLM and your clicks taught it about chat: words, phrases and settled messages, but not the chat log or who said it\n"
    "- Player notes, categories and imported lists, with the players' names\n"
    "- Leveling and profession guides, bag tips and addon switches: your characters with their names, gear, bags and bank, quests "
    "and what the guides learned\n"
    "- Mob Stats counts\n"
    "- Play tips: counts per character, your comments and hidden tips\n\n"
    "Everyone who can open that folder can read this, so don't pick one you share with others.\n\n"
    "Staying on this PC: your WoW folder and account, the LLM and its model, when the companion runs, and simmed "
    "stat weights.\n\nThe newest change wins, and learned counts are added up. The first PC you turn this on for sets the "
    "starting point, so begin with the one whose filter you like best. Go ahead?")


def _wrap(text=""):
    lab = QLabel(text)
    lab.setWordWrap(True)
    lab.setTextInteractionFlags(Qt.TextSelectableByMouse)
    return lab


class HomeTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        lay = QVBoxLayout(self)
        top = QHBoxLayout()
        self.state = QLabel("")
        f = self.state.font()
        f.setPointSize(f.pointSize() + 2)
        f.setBold(True)
        self.state.setFont(f)
        top.addWidget(self.state, 1)
        run = QPushButton("Run now")
        run.setToolTip("Run every active module now, even if WoW is open")
        run.clicked.connect(win.run_now)
        top.addWidget(run)
        lay.addLayout(top)
        body = QWidget()
        inner = QVBoxLayout(body)
        inner.setContentsMargins(0, 0, 0, 0)
        inner.addWidget(self._session_card())
        self.cards = {}
        for m in (m for m in self.eng.modules if m.listed):
            box = QGroupBox(m.name)
            v = QVBoxLayout(box)
            labels = {k: _wrap() for k in ("status", "last", "summary", "details")}
            for k in ("status", "last", "summary", "details"):
                v.addWidget(labels[k])
            self.cards[m.id] = labels
            inner.addWidget(box)
        self.notice = _wrap()
        inner.addWidget(self.notice)
        inner.addStretch(1)
        scroll = QScrollArea()
        scroll.setWidgetResizable(True)
        scroll.setFrameShape(QFrame.NoFrame)
        scroll.setWidget(body)
        lay.addWidget(scroll, 1)

    def _session_card(self):
        """What you did last time, and the one thing to work on next."""
        self.session, self._session_key = None, None
        self.card = QGroupBox("")
        v = QVBoxLayout(self.card)
        self.card_deaths, self.card_best, self.card_next, self.card_why = (_wrap() for _ in range(4))
        f = self.card_next.font()
        f.setBold(True)
        self.card_next.setFont(f)
        for lab in (self.card_deaths, self.card_best, self.card_next, self.card_why):
            lab.setTextFormat(Qt.PlainText)
            v.addWidget(lab)
        row = QHBoxLayout()
        self.card_go = QPushButton("")
        self.card_go.clicked.connect(lambda: self._session_go())
        row.addWidget(self.card_go)
        row.addStretch(1)
        done = QPushButton("Dismiss")
        done.setFlat(True)
        done.setToolTip("Hides this until you've played again")
        done.clicked.connect(lambda: self._session_done())
        row.addWidget(done)
        v.addLayout(row)
        self.card.setVisible(False)
        return self.card

    def _session_go(self):
        s = self.session
        if s:
            self.win.tabs.setCurrentWidget(self.win.play)
            self.win.play.show_next(s["guid"], s["next"])

    def _session_done(self):
        if self.session:
            self.eng.module("play").dismiss_session(self.eng.ctx, self.session)
            self.refresh()

    def _refresh_session(self):
        mod, ctx = self.eng.module("play"), self.eng.ctx
        st = mod.state(ctx)
        off = bool(mod.inactive_reason(ctx))
        key = repr([off, ctx.wow_dir, ctx.settings.get("account"), ctx.sharing.version("play"), *(st.get(k) for k in ("last_run", "session_done", "hidden", "notes"))])
        if key == self._session_key:
            return  # this runs every few seconds, and nothing it depends on has changed
        self._session_key = key
        self.session = s = None if off else mod.last_session(ctx)
        self.card.setVisible(bool(s))
        if s:
            todo = s["next"]
            self.card.setTitle(f"Last session: {show_name(s['name'])}, {S.when_line(s)}")
            self.card_deaths.setText(S.deaths_line(s))
            self.card_best.setText(S.best_line(s))
            self.card_next.setText(f"Work on next: {todo['title']}" if todo["title"] else "Work on next")
            self.card_why.setText(todo["text"])
            self.card_go.setText({"death": "See death recap", "mob": "See what killed you", "tip": "Open this tip"}.get(
                todo["kind"], "See death recap" if len(s["deaths"]) == 1 else "See deaths" if s["deaths"] else "Open Play tab"))

    def refresh(self):
        self.state.setText(self.win.state_text)
        self._refresh_session()
        for m in (m for m in self.eng.modules if m.listed):
            c = self.cards[m.id]
            reason = m.inactive_reason(self.eng.ctx)
            st = m.state(self.eng.ctx)
            info = m.status(self.eng.ctx)
            c["status"].setText(("Off: " + reason) if reason else "Active")
            ok = st.get("last_ok", True)
            c["last"].setText(f"Last run: {ago(st.get('last_run'))}" + ("" if ok else " (had a problem)"))
            c["summary"].setText(info["line"])
            c["details"].setText("\n".join(info["details"]))
            c["details"].setVisible(bool(info["details"]))
        if not self.eng.settings.wow_dir:
            self.notice.setText("Set your WoW Forever folder in Settings to get started.")
        else:
            self.notice.setText("")


class ChatFilterTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        self.cfg = self.eng.settings.module("chatfilter")
        lay = QVBoxLayout(self)
        self.llm_note = _wrap()
        lay.addWidget(self.llm_note)
        form = QFormLayout()
        self.enabled = QCheckBox("Train the chat filter from my chat log")
        self.enabled.setChecked(bool(self.cfg.get("enabled", True)))
        self.enabled.toggled.connect(lambda v: self._set("enabled", v))
        form.addRow(self.enabled)
        self.review = QCheckBox("Let the LLM decide on hidden and dimmed messages")
        self.review.setToolTip("It reads the conversation around each one and follows your own Confirm and Rescue "
                               "choices. Only the ones it isn't sure about stay under Needs you in game.")
        self.review.setChecked(bool(self.cfg.get("review", True)))
        self.review.toggled.connect(lambda v: self._set("review", v))
        form.addRow(self.review)
        self.channels = QLineEdit(self.cfg.get("channels", "general,trade"))
        self.channels.setToolTip("Comma list of channel names, e.g. general,trade")
        self.channels.editingFinished.connect(lambda: self._set("channels", self.channels.text().strip()))
        form.addRow("Channels to learn from:", self.channels)
        self.every = QSpinBox()
        self.every.setRange(10, 100000)
        self.every.setValue(int(self.cfg.get("every_lines", 200)))
        self.every.valueChanged.connect(lambda v: self._set("every_lines", v))
        form.addRow("While playing, train after this many new lines:", self.every)
        self.batch = QSpinBox()
        self.batch.setRange(1, 200)
        self.batch.setValue(int(self.cfg.get("batch", 10)))
        self.batch.valueChanged.connect(lambda v: self._set("batch", v))
        form.addRow("Messages per LLM call:", self.batch)
        self.chatter = QComboBox()
        self.chatter.addItems(["skip", "junk", "fine"])
        self.chatter.setCurrentText(self.cfg.get("chatter", "skip"))
        self.chatter.currentTextChanged.connect(lambda v: self._set("chatter", v))
        form.addRow("Harmless small talk counts as:", self.chatter)
        self.maxmb = QDoubleSpinBox()
        self.maxmb.setRange(0, 100000)
        self.maxmb.setSuffix(" MB")
        self.maxmb.setValue(float(self.cfg.get("max_log_mb", 10)))
        self.maxmb.valueChanged.connect(lambda v: self._set("max_log_mb", v))
        form.addRow("Delete WoWChatLog.txt at (0 = never):", self.maxmb)
        lay.addLayout(form)
        row = QHBoxLayout()
        rep = QPushButton("Open the latest report")
        rep.clicked.connect(self._report)
        row.addWidget(rep)
        row.addStretch(1)
        lay.addLayout(row)
        lay.addWidget(_wrap("The log is only deleted once every line is learned from and WoW is closed."))
        lay.addStretch(1)

    def _set(self, key, value):
        self.cfg[key] = value
        self.eng.settings.save()
        self.win.changed()

    def _report(self):
        path = self.eng.module("chatfilter").report_path(self.eng.ctx) if self.eng.settings.wow_dir else ""
        if not open_path(path):
            QMessageBox.information(self, APP_NAME, "No report yet. It's written after the first training run.")

    def refresh(self):
        if self.eng.ctx.llm_for("chat"):
            self.llm_note.setText(f"Labeling and deciding with {self.eng.settings.llm.get('model')} through your local Ollama.")
        elif self.eng.module("chatfilter").from_others(self.eng.ctx):
            self.llm_note.setText("The local LLM is off on this PC (Settings tab), so nothing is labeled here. Idiot "
                                  "Filter uses what your other computers learned.")
        else:
            self.llm_note.setText("The local LLM is off (Settings tab), so this module doesn't run. Idiot Chat "
                                  "still filters, and remembers what you Confirm or Rescue. With the LLM on, it also "
                                  "reads the conversation and decides on dimmed messages for you.")


class MobStatsTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        self.cfg = self.eng.settings.module("mobstats")
        lay = QVBoxLayout(self)
        self.info = _wrap()
        lay.addWidget(self.info)
        form = QFormLayout()
        self.enabled = QCheckBox("Learn mob resists and avoidance from my combat log")
        self.enabled.setChecked(bool(self.cfg.get("enabled", True)))
        self.enabled.toggled.connect(lambda v: self._set("enabled", v))
        form.addRow(self.enabled)
        self.interval = QSpinBox()
        self.interval.setRange(1, 240)
        self.interval.setSuffix(" min")
        self.interval.setValue(int(self.cfg.get("interval_minutes", 5)))
        self.interval.valueChanged.connect(lambda v: self._set("interval_minutes", v))
        form.addRow("While playing, update at most every:", self.interval)
        self.maxmb = QDoubleSpinBox()
        self.maxmb.setRange(0, 100000)
        self.maxmb.setSuffix(" MB")
        self.maxmb.setValue(float(self.cfg.get("max_log_mb", 50)))
        self.maxmb.valueChanged.connect(lambda v: self._set("max_log_mb", v))
        form.addRow("Delete WoWCombatLog.txt at (0 = never):", self.maxmb)
        lay.addLayout(form)
        lay.addWidget(_wrap("No LLM involved: this module just counts what the combat log shows."))
        lay.addStretch(1)

    def _set(self, key, value):
        self.cfg[key] = value
        self.eng.settings.save()
        self.win.changed()

    def refresh(self):
        st = self.eng.ctx.states["mobstats"]
        self.info.setText(f"Mobs known: {st.get('mobs', 0)}. Last update: {ago(st.get('last_run'))}.")


class SettingsTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self._job = None  # the background Ollama setup, while it runs
        self.win, self.eng = win, win.eng
        s = self.eng.settings
        outer = QVBoxLayout(self)
        scroll = QScrollArea()
        scroll.setWidgetResizable(True)
        body = QWidget()
        lay = QVBoxLayout(body)
        scroll.setWidget(body)
        outer.addWidget(scroll)

        g = QGroupBox("WoW Forever")
        f = QFormLayout(g)
        row = QHBoxLayout()
        self.wow = QLineEdit(s.wow_dir)
        self.wow.editingFinished.connect(self._wow_changed)
        b = QPushButton("Browse...")
        b.clicked.connect(self._browse)
        row.addWidget(self.wow)
        row.addWidget(b)
        f.addRow("Folder:", row)
        self.wow_note = _wrap()
        f.addRow(self.wow_note)
        self.account = QComboBox()
        self.account.currentTextChanged.connect(self._account_changed)
        f.addRow("Account:", self.account)
        lay.addWidget(g)

        g = QGroupBox("When to run")
        v = QVBoxLayout(g)
        self.modes = QButtonGroup(self)
        for mode, text in (("after_logout", "After I log out (recommended, little load while playing)"),
                           ("while_playing", "While I play (results show after /reload)"),
                           ("manual", "Only when I click Run now (the local LLM too)")):
            rb = QRadioButton(text)
            rb.setProperty("mode", mode)
            rb.setChecked(s.get("run_mode") == mode)
            self.modes.addButton(rb)
            v.addWidget(rb)
        self.modes.buttonClicked.connect(self._mode_changed)
        row = QHBoxLayout()
        self.settle = QSpinBox()
        self.settle.setRange(0, 60)
        self.settle.setSuffix(" s")
        self.settle.setValue(int(s.get("settle_seconds", 3)))
        self.settle.valueChanged.connect(lambda val: self._set("settle_seconds", val))
        row.addWidget(QLabel("Wait after WoW closes:"))
        row.addWidget(self.settle)
        row.addStretch(1)
        v.addLayout(row)
        lay.addWidget(g)

        g = QGroupBox("Local LLM (optional)")
        v = QVBoxLayout(g)
        self.llm_on = QCheckBox("Use a local LLM through Ollama (runs on this PC only)")
        self.llm_on.setChecked(bool(s.llm.get("enabled")))
        self.llm_on.toggled.connect(self._llm_toggled)
        v.addWidget(self.llm_on)
        self.advice = None
        row = QHBoxLayout()
        self.advise_btn = QPushButton("What suits this PC?")
        self.advise_btn.setToolTip("Looks at your graphics card, memory and WoW's graphics settings. Nothing is changed or sent.")
        self.advise_btn.clicked.connect(lambda: self.show_advice())
        row.addWidget(self.advise_btn)
        self.advice_btn = QPushButton("Use the recommended settings")
        self.advice_btn.clicked.connect(lambda: self.use_advice())
        self.advice_btn.setVisible(False)
        row.addWidget(self.advice_btn)
        row.addStretch(1)
        v.addLayout(row)
        self.advice_note = _wrap()
        self.advice_note.setVisible(False)
        v.addWidget(self.advice_note)
        self.models = ModelList(lambda name: self.model.setCurrentText(name))
        self.models.setVisible(False)
        v.addWidget(self.models)
        f2 = QFormLayout()
        parts = QFormLayout()
        self.parts = {}
        for part, text in LLM_PART_NAMES.items():
            box = QComboBox()
            for when in sorted(LLM_PARTS[part], key=list(LLM_WHEN).index):
                box.addItem(LLM_WHEN[when], when)
            box.activated.connect(lambda _i, p=part: self._set_part(p))
            self.parts[part] = box
            parts.addRow(text + ":", box)
        v.addLayout(parts)
        v.addWidget(_wrap("As I play: works with WoW open, and the game gets the results at your next /reload. The model needs graphics "
                          "memory beside the game each time, so if the game stutters, choose After I log out."))
        self._show_parts()
        self.url = QLineEdit(s.llm.get("url", "http://127.0.0.1:11434"))
        self.url.editingFinished.connect(lambda: self._set_llm("url", self.url.text().strip()))
        f2.addRow("Ollama address:", self.url)
        row = QHBoxLayout()
        self.model = QComboBox()
        self.model.setEditable(True)
        self.model.addItem(s.llm.get("model", "phi4-mini"))
        self.model.currentTextChanged.connect(lambda t: self._set_llm("model", t.strip()) if t.strip() else None)
        self.model.currentTextChanged.connect(self.models.mark)
        chk = QPushButton("Check Ollama")
        chk.clicked.connect(self.check_llm)
        row.addWidget(self.model, 1)
        row.addWidget(chk)
        f2.addRow("Model:", row)
        self.keep = QLineEdit(s.llm.get("keep_alive", "1m"))
        self.keep.setToolTip("How long Ollama keeps the model loaded after a call, e.g. 0, 1m, 5m")
        self.keep.editingFinished.connect(lambda: self._set_llm("keep_alive", self.keep.text().strip() or "1m"))
        f2.addRow("Unload model after:", self.keep)
        v.addLayout(f2)
        self.allow_install = QCheckBox("Let the companion download and install Ollama and AI models "
                                       "(it asks before each download)")
        self.allow_install.setChecked(bool(s.llm.get("allow_install")))
        self.allow_install.toggled.connect(self._allow_install)
        v.addWidget(self.allow_install)
        self.start_ollama = QCheckBox("Start Ollama when the companion starts (if it's installed and not running)")
        self.start_ollama.setChecked(bool(s.llm.get("start_ollama", True)))
        self.start_ollama.toggled.connect(lambda on: self._set_llm("start_ollama", bool(on)))
        v.addWidget(self.start_ollama)
        row = QHBoxLayout()
        self.setup_btn = QPushButton("Install Ollama / download the model")
        self.setup_btn.setToolTip("Ollama comes from its official release on GitHub and must be signed by Ollama; "
                                  "the model comes through Ollama itself.")
        self.setup_btn.clicked.connect(lambda: self.setup_ollama())
        self.setup_btn.setEnabled(bool(s.llm.get("allow_install")))
        row.addWidget(self.setup_btn)
        row.addStretch(1)
        v.addLayout(row)
        self.llm_note = _wrap("Every feature works with this off.")
        v.addWidget(self.llm_note)
        lay.addWidget(g)

        g = QGroupBox("Share between your computers (optional)")
        v = QVBoxLayout(g)
        v.addWidget(_wrap(SHARE_NOTE))
        row = QHBoxLayout()
        self.share_btn = QPushButton("Pick a folder...")
        self.share_btn.clicked.connect(lambda: self.pick_shared())
        row.addWidget(self.share_btn)
        self.share_now = QPushButton("Sync now")
        self.share_now.clicked.connect(lambda: self.sync_now())
        row.addWidget(self.share_now)
        self.share_off = QPushButton("Turn off")
        self.share_off.clicked.connect(lambda: self.stop_sharing())
        row.addWidget(self.share_off)
        row.addStretch(1)
        v.addLayout(row)
        self.share_note = _wrap()
        v.addWidget(self.share_note)
        lay.addWidget(g)

        g = QGroupBox("App")
        v = QVBoxLayout(g)
        self.autostart = QCheckBox("Start with Windows (in the tray)")
        self.autostart.setChecked(autostart.is_enabled())
        self.autostart.setEnabled(os.name == "nt")
        self.autostart.toggled.connect(self._autostart)
        v.addWidget(self.autostart)
        self.updates = QCheckBox("Check GitHub for a newer version when the companion starts (only tells you)")
        self.updates.setChecked(bool(s.get("check_updates", True)))
        self.updates.toggled.connect(lambda val: self._set("check_updates", val))
        self.close_quits = QCheckBox("Closing the window quits the companion and stops Ollama "
                                     "(instead of keeping it in the tray)")
        self.close_quits.setChecked(bool(s.get("close_quits", False)))
        self.close_quits.toggled.connect(lambda val: self._set("close_quits", bool(val)))
        v.addWidget(self.updates)
        v.addWidget(self.close_quits)
        row = QHBoxLayout()
        b = QPushButton("Open data folder")
        b.clicked.connect(lambda: open_path(self.eng.data_dir))
        row.addWidget(b)
        b = QPushButton("Import from old scripts...")
        b.clicked.connect(self._import_old)
        row.addWidget(b)
        b = QPushButton("Run setup again")
        b.clicked.connect(win.run_setup)
        row.addWidget(b)
        row.addStretch(1)
        v.addLayout(row)
        lay.addWidget(g)
        lay.addStretch(1)
        self._fill_accounts()
        self._wow_note()
        self._share_state()

    # -- sharing
    def _share_state(self):
        sharing = self.eng.ctx.sharing
        on = sharing.on()
        self.share_btn.setText("Change folder..." if on else "Pick a folder...")
        self.share_now.setVisible(on)
        self.share_off.setVisible(on)
        text = self.eng.module("sharing").note(self.eng.ctx)
        self.share_note.setText(f"Folder: {sharing.picked}\n{text}" if on else text)

    def pick_shared(self):
        from ..core import sharing
        from ..modules.shared import folder_problem
        s = self.eng.settings
        if not self.eng.ctx.sharing.on() and QMessageBox.question(
                self, "Share between your computers?", SHARE_ASK) != QMessageBox.Yes:
            return False
        d = QFileDialog.getExistingDirectory(self, "Pick a folder that Google Drive, OneDrive or similar syncs",
                                             self.eng.ctx.sharing.picked or sharing.suggest_folder())
        if not d:
            return False
        problem = folder_problem(d, s.wow_dir, self.eng.data_dir)
        if problem:
            QMessageBox.information(self, APP_NAME, problem)
            return False
        self._set("sharing", {"folder": os.path.normpath(d)})
        self.eng.activity.add("Sharing with your other computers is on.", "app")
        self._share_state()
        self.sync_now()
        return True

    def sync_now(self):
        self.eng.runner.sync_now()
        if not self.eng.module("sharing").inactive_reason(self.eng.ctx):
            self.share_note.setText("Syncing...")

    def stop_sharing(self):
        from ..core.sharing import shared_dir
        folder = shared_dir(self.eng.ctx.sharing.picked)
        self._set("sharing", {"folder": ""})
        self.eng.activity.add("Sharing with your other computers is off.", "app")
        self._share_state()
        QMessageBox.information(self, APP_NAME, "Sharing is off. This PC keeps everything it has so far.\n\nThe files "
                                f"already in {folder} stay there until you delete them.")

    # -- helpers
    def _set(self, key, value):
        self.eng.settings.data[key] = value
        self.eng.settings.save()
        self.win.changed()

    def _set_llm(self, key, value):
        self.eng.settings.llm[key] = value
        self.eng.settings.save()
        self.win.changed()

    def _browse(self):
        d = QFileDialog.getExistingDirectory(self, "Pick your WoW Forever folder", self.wow.text() or "")
        if d:
            self.wow.setText(d)
            self._wow_changed()

    def _wow_changed(self):
        d = paths.normalize_wow_dir(self.wow.text())
        self.wow.setText(d)
        self._set("wow_dir", d)
        self._fill_accounts()
        self._wow_note()

    def _wow_note(self):
        d = self.eng.settings.wow_dir
        if not d:
            self.wow_note.setText("Not set.")
        elif not paths.is_wow_dir(d):
            self.wow_note.setText("That folder doesn't hold Interface\\AddOns or WTF.")
        else:
            names = [paths.SUITE_ADDONS[a] for a in paths.installed_addons(d)]
            self.wow_note.setText("Idiot Suite addons found: " + (", ".join(names) or "none"))

    def _fill_accounts(self):
        self.account.blockSignals(True)
        self.account.clear()
        accts = paths.accounts(self.eng.settings.wow_dir)
        self.account.addItems(accts)
        cur = self.eng.settings.get("account")
        if cur in accts:
            self.account.setCurrentText(cur)
        self.account.blockSignals(False)
        if accts and cur not in accts:
            self._account_changed(self.account.currentText())

    def _account_changed(self, text):
        text = str(text or "")
        if text:
            self._set("account", text)

    def _mode_changed(self, btn):
        mode = str(btn.property("mode") or "")
        if mode:
            self._set("run_mode", mode)
            self._show_parts()     # what was never chosen for chat goes by the run mode

    def _show_parts(self):
        for part, box in self.parts.items():
            box.setCurrentIndex(max(0, box.findData(self.eng.settings.llm_when(part))))
            box.setEnabled(bool(self.eng.settings.llm.get("enabled")))

    def _set_part(self, part):
        self._set_llm("parts", {**(self.eng.settings.llm.get("parts") or {}), part: str(self.parts[part].currentData())})

    def _allow_install(self, on):
        self._set_llm("allow_install", bool(on))
        self.setup_btn.setEnabled(bool(on) and not self._job)

    def setup_ollama(self, ask=True):
        """Install Ollama and/or download the model in the background (only if allowed)."""
        from ..core import ollama_setup
        s = self.eng.settings
        if not s.llm.get("allow_install"):
            self.llm_note.setText("Installing is turned off. Tick \"Let the companion download and install...\" "
                                  "first, or install Ollama yourself from ollama.com.")
            return False
        if self._job:
            return False
        url = self.url.text().strip() or s.llm.get("url", "http://127.0.0.1:11434")
        model = str(self.model.currentText()).strip() or "phi4-mini"
        if ask:
            need = []
            if not ollama_setup.find_ollama() and not ollama_setup.is_running(url):
                need.append("Ollama for Windows (about 1 GB, from Ollama's official release on GitHub; it "
                            "installs for your Windows user and starts with Windows, like a normal Ollama install)")
            if not ollama_setup.has_model(url, model):
                need.append(f"the model {model} (a few GB, through Ollama)")
            if not need:
                self.check_llm()
                return False
            if QMessageBox.question(self, "Install the local AI?", "The companion will download:\n\n- "
                                    + "\n- ".join(need) + "\n\nGo ahead?") != QMessageBox.Yes:
                return False
        job = {"text": "Starting...", "done": False, "error": None, "result": []}
        self._job = job
        self.setup_btn.setEnabled(False)
        work = os.path.join(self.eng.data_dir, "downloads")

        def go():
            try:
                job["result"] = ollama_setup.ensure(url, model, work,
                                                    progress=lambda t, d=0, n=0: job.update(text=t))
            except Exception as e:  # shown to the player, never crashes the app
                job["error"] = str(e)
            finally:
                job["done"] = True

        import threading
        threading.Thread(target=go, daemon=True).start()
        self._job_timer = QTimer(self)
        self._job_timer.timeout.connect(self._job_tick)
        self._job_timer.start(500)
        self.eng.activity.add("Setting up the local AI (Ollama).", "app")
        return True

    def _job_tick(self):
        job = self._job
        if not job:
            return
        self.llm_note.setText(job["text"])
        if not job["done"]:
            return
        self._job_timer.stop()
        self._job = None
        self.setup_btn.setEnabled(bool(self.eng.settings.llm.get("allow_install")))
        if job["error"]:
            self.eng.activity.add("Local AI setup failed: " + job["error"], "error")
            self.llm_note.setText("Setup failed: " + job["error"])
            return
        for line in job["result"]:
            self.eng.activity.add(line + ".", "app")
        self.check_llm()
        self.win.changed()

    # -- what suits this PC
    def show_advice(self):
        self.advice = specs.advice_for(self.eng.settings.wow_dir)
        self.advice_note.setText(specs.text(self.advice))
        self.advice_note.setVisible(True)
        self.models.show_for(self.advice, str(self.model.currentText()))
        self.models.setVisible(True)
        self.advice_btn.setVisible(not specs.in_use(self.eng.settings, self.advice))

    def use_advice(self):
        """Take over the recommendation. It never downloads anything and never turns the LLM on: those stay the player's click."""
        a = self.advice
        specs.use(self.eng.settings, a)
        self.eng.settings.save()
        self.model.blockSignals(True)
        self.model.setCurrentText(self.eng.settings.llm["model"])
        self.model.blockSignals(False)
        self.models.mark(self.eng.settings.llm["model"])
        self.llm_on.blockSignals(True)
        self.llm_on.setChecked(bool(self.eng.settings.llm["enabled"]))
        self.llm_on.blockSignals(False)
        self._show_parts()
        self.advice_btn.setVisible(False)
        self.win.changed()

    def _llm_toggled(self, on):
        self._set_llm("enabled", bool(on))
        self._show_parts()
        if on:
            self.check_llm()

    def check_llm(self):
        self.llm_note.setText("Checking Ollama...")
        self.llm_note.repaint()
        r = llm.check(self.url.text().strip())
        msgs = []
        if r["ok"]:
            cur = self.model.currentText()
            self.model.blockSignals(True)
            self.model.clear()
            self.model.addItems(r["models"] or [cur])
            self.model.setCurrentText(llm.pick_installed(r["models"], cur))
            self.model.blockSignals(False)
            self._set_llm("model", self.model.currentText())
            msgs.append(f"Ollama is running. Installed models: {', '.join(r['models']) or 'none'}.")
            if not r["models"]:
                msgs.append("No model yet: press \"Install Ollama / download the model\", or run: ollama pull " + cur)
        else:
            msgs.append(r["error"] + (" Press \"Install Ollama / download the model\" below."
                                      if self.eng.settings.llm.get("allow_install") else
                                      " Install Ollama from ollama.com (or let the companion do it below), "
                                      "then download a model."))
        msgs += ["Warning: " + w for w in r["warnings"]]
        self.llm_note.setText("\n".join(msgs))

    def _autostart(self, on):
        try:
            autostart.set_enabled(on)
            self._set("start_with_windows", bool(on))
        except OSError as ex:
            QMessageBox.warning(self, APP_NAME, f"Couldn't change the startup setting: {ex}")

    def _import_old(self):
        start = self.eng.settings.get("old_companion_dir") or migrate.find_old_companion()
        d = QFileDialog.getExistingDirectory(self, "Folder with the old companion scripts", start or "")
        if not d:
            return
        if not migrate.looks_like_old_companion(d):
            QMessageBox.information(self, APP_NAME, "No old companion data in that folder.")
            return
        done = migrate.import_old(d, self.eng.ctx.states, say=lambda t: self.eng.activity.add(t, "app"))
        self._set("old_companion_dir", d)
        QMessageBox.information(self, APP_NAME, ("Imported: " + ", ".join(done)) if done else
                                "Nothing new to import (the app already has its own data).")

    def refresh(self):
        self._share_state()


class ActivityTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.eng = win.eng
        lay = QVBoxLayout(self)
        self.text = QPlainTextEdit()
        self.text.setReadOnly(True)
        lay.addWidget(self.text)
        self.dirty = True

    def mark(self):
        self.dirty = True

    def refresh(self):
        if not self.dirty:
            return
        self.dirty = False
        names = {m.id: m.name for m in self.eng.modules}
        names["app"] = "App"
        lines = []
        for e in reversed(self.eng.activity.recent(300)):
            if e.get("level") == "debug":
                continue
            stamp = time.strftime("%b %d %H:%M:%S", time.localtime(e["t"]))
            flag = "  (!)" if e.get("level") == "error" else ""
            lines.append(f"{stamp}  {names.get(e['module'], e['module'])}: {e['text']}{flag}")
        self.text.setPlainText("\n".join(lines) or "Nothing yet.")


class AboutTab(QWidget):
    def __init__(self, win):
        super().__init__()
        lay = QVBoxLayout(self)
        lab = QLabel(
            f"<h2>{APP_NAME}</h2><p>Version {VERSION}</p>"
            "<p>A free, local helper for the Idiot Suite addons for WoW Forever. Everything stays on this PC, "
            "unless you pick a synced folder to share with your other computers: no account, no telemetry, "
            "no cloud AI. It reads the files WoW writes and writes data files the addons load; it never touches the game itself.</p>"
            f"<p>Source code: <a href='https://github.com/{REPO}'>github.com/{REPO}</a></p>"
            "<p>Optional local LLM: <a href='https://ollama.com'>Ollama</a>.</p>"
            "<p>Built with Qt for Python (PySide6, LGPL).</p>")
        lab.setWordWrap(True)
        lab.setOpenExternalLinks(True)
        lab.setTextFormat(Qt.RichText)
        lay.addWidget(lab)
        self.win = win
        row = QHBoxLayout()
        self.check_btn = QPushButton("Check for updates")
        self.check_btn.clicked.connect(lambda: win.app_ctl.check_updates_now())
        row.addWidget(self.check_btn)
        self.update_btn = QPushButton("Update now")
        self.update_btn.clicked.connect(lambda: win.app_ctl.update_now())
        self.update_btn.setVisible(False)
        row.addWidget(self.update_btn)
        row.addStretch(1)
        lay.addLayout(row)
        self.update_note = QLabel("")
        self.update_note.setWordWrap(True)
        self.update_note.setOpenExternalLinks(True)
        self.update_note.setTextFormat(Qt.RichText)
        lay.addWidget(self.update_note)
        lay.addStretch(1)

    def show_update(self, text, newer=False):
        self.update_note.setText(text)
        self.update_btn.setVisible(bool(newer))

    def refresh(self):
        pass


class MainWindow(QMainWindow):
    def __init__(self, eng, bridge, app_ctl):
        super().__init__()
        self.eng, self.bridge, self.app_ctl = eng, bridge, app_ctl
        self._pending = False  # set first: building the tabs can already ask for a refresh
        self.state_text = STATE_WORDS["idle"]
        self.setWindowTitle(APP_NAME)
        self.setWindowIcon(state_icon("idle"))
        self.tabs = QTabWidget()
        self.home = HomeTab(self)
        self.chat = ChatFilterTab(self)
        self.mob = MobStatsTab(self)
        from .gear_tab import GearTab
        self.gear = GearTab(self)
        from .leveling_tab import LevelingTab
        self.leveling = LevelingTab(self)
        from .play_tab import PlayTab
        self.play = PlayTab(self)
        from .addons_tab import AddonsTab
        self.addons_tab = AddonsTab(self)
        self.settings_tab = SettingsTab(self)
        self.activity_tab = ActivityTab(self)
        self.about = AboutTab(self)
        for w, name in ((self.home, "Home"), (self.chat, "Chat Filter"), (self.mob, "Mob Stats"), (self.gear, "Gear"),
                        (self.leveling, "Leveling"),
                        (self.play, "Play"),
                        (self.addons_tab, "Addons"), (self.settings_tab, "Settings"), (self.activity_tab, "Activity"), (self.about, "About")):
            self.tabs.addTab(w, name)
        self.setCentralWidget(self.tabs)
        self.resize(720, 560)
        bridge.state_changed.connect(self.on_state)
        bridge.activity.connect(lambda e: (self.activity_tab.mark(), self.refresh_soon()))
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.refresh)
        self.timer.start(5000)
        self._pending = False
        self.refresh()
        self.hint_shown = False

    def refresh_soon(self):
        if not self._pending:
            self._pending = True
            QTimer.singleShot(300, self.refresh)

    def refresh(self):
        self._pending = False
        if not self.isVisible():
            return
        for t in (self.home, self.chat, self.mob, self.gear, self.leveling, self.play, self.addons_tab, self.settings_tab,
                  self.activity_tab, self.about):
            t.refresh()

    def on_state(self, state, text):
        self.state_text = text or STATE_WORDS.get(state, state)
        self.setWindowIcon(state_icon(state))
        self.refresh_soon()

    def changed(self):
        """A setting changed: let the scheduler look again right away."""
        self.eng.runner.poke()
        self.refresh_soon()

    def run_now(self):
        self.app_ctl.run_now()

    def run_setup(self):
        self.app_ctl.run_setup(self)

    def showEvent(self, e):
        super().showEvent(e)
        self.activity_tab.mark()
        self.refresh()

    def closeEvent(self, e):
        # Closing the window keeps the app in the tray (Quit is in the tray menu), unless the player chose
        # "Closing the window quits the companion and stops Ollama" in Settings.
        e.ignore()
        if self.eng.settings.get("close_quits", False):
            self.app_ctl.quit()
            return
        self.hide()
        if not self.hint_shown:
            self.hint_shown = True
            self.app_ctl.tray_message("Still running in the tray. Right-click the icon to quit.")
