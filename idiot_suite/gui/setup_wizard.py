"""First-run setup: WoW folder, account, installed addons, import from the old scripts, optional LLM."""
from PySide6.QtCore import Qt
from PySide6.QtWidgets import (QCheckBox, QComboBox, QFileDialog, QHBoxLayout, QLabel, QLineEdit, QListWidget,
                               QPushButton, QVBoxLayout, QWizard, QWizardPage)

from ..core import llm, migrate, paths


class WowPage(QWizardPage):
    def __init__(self, eng):
        super().__init__()
        self.eng = eng
        self.setTitle("Where is WoW Forever?")
        self.setSubTitle("Pick the _forever_ folder inside your World of Warcraft folder.")
        lay = QVBoxLayout(self)
        self.list = QListWidget()
        self.list.itemClicked.connect(lambda it: self.edit.setText(it.text()))
        lay.addWidget(QLabel("Found on this PC:"))
        lay.addWidget(self.list)
        row = QHBoxLayout()
        self.edit = QLineEdit(eng.settings.wow_dir)
        self.edit.textChanged.connect(self._changed)
        browse = QPushButton("Browse...")
        browse.clicked.connect(self._browse)
        row.addWidget(self.edit)
        row.addWidget(browse)
        lay.addLayout(row)
        self.note = QLabel("")
        self.note.setWordWrap(True)
        lay.addWidget(self.note)

    def initializePage(self):
        self.list.clear()
        found = paths.find_wow_candidates()
        for c in found:
            self.list.addItem(c)
        if not found:
            self.list.addItem("(none found: use Browse)")
            self.list.setEnabled(False)
        if not self.edit.text() and found:
            self.edit.setText(found[0])
        self._changed()

    def _browse(self):
        d = QFileDialog.getExistingDirectory(self, "Pick your WoW Forever folder", self.edit.text() or "")
        if d:
            self.edit.setText(d)

    def wow_dir(self):
        return paths.normalize_wow_dir(self.edit.text())

    def _changed(self):
        d = self.wow_dir()
        if paths.is_wow_dir(d):
            if not d.rstrip("\\/").lower().endswith("_forever_"):
                self.note.setText("This looks like a WoW folder, but not _forever_. Double-check it's WoW Forever.")
            else:
                self.note.setText("Looks good.")
        elif d:
            self.note.setText("That folder doesn't hold Interface\\AddOns or WTF.")
        else:
            self.note.setText("")
        self.completeChanged.emit()

    def isComplete(self):
        return paths.is_wow_dir(self.wow_dir())


class AccountPage(QWizardPage):
    def __init__(self, eng, wow_page):
        super().__init__()
        self.eng, self.wow_page = eng, wow_page
        self.setTitle("Which account?")
        self.setSubTitle("The account folder under WTF\\Account. Most players have one.")
        lay = QVBoxLayout(self)
        self.combo = QComboBox()
        lay.addWidget(self.combo)
        self.note = QLabel("")
        self.note.setWordWrap(True)
        lay.addWidget(self.note)
        lay.addStretch(1)

    def initializePage(self):
        self.combo.clear()
        accts = paths.accounts(self.wow_page.wow_dir())
        self.combo.addItems(accts)
        if self.eng.settings.get("account") in accts:
            self.combo.setCurrentText(self.eng.settings.get("account"))
        self.note.setText("" if accts else "No account folders yet. Log in to WoW once, then it appears. "
                                           "You can set it later in Settings.")

    def account(self):
        return self.combo.currentText()


class AddonsPage(QWizardPage):
    def __init__(self, eng, wow_page):
        super().__init__()
        self.eng, self.wow_page = eng, wow_page
        self.setTitle("Your Idiot Suite addons")
        self.setSubTitle("The addons come with the companion. Modules for the addons you'll have are turned on.")
        lay = QVBoxLayout(self)
        self.found = QLabel("")
        self.found.setWordWrap(True)
        lay.addWidget(self.found)
        self.install = QCheckBox("Install or update the Idiot Suite addons in this WoW folder (recommended)")
        self.install.setChecked(True)
        self.install.toggled.connect(lambda _on: self._update_boxes())
        lay.addWidget(self.install)
        self.boxes = {}
        for m in (m for m in eng.modules if m.listed):
            cb = QCheckBox(f"{m.name} (for {paths.SUITE_ADDONS.get(m.addon, m.addon)})")
            self.boxes[m.id] = cb
            lay.addWidget(cb)
        lay.addStretch(1)

    def initializePage(self):
        from ..core import addons
        self.inst = paths.installed_addons(self.wow_page.wow_dir())
        names = [paths.SUITE_ADDONS[a] for a in self.inst]
        bundled = [f"{st['title']} {st['bundled']}" for st in addons.status(self.wow_page.wow_dir()) if st["bundled"]]
        self.found.setText("Already installed: " + (", ".join(names) if names else "none of them yet")
                           + ("\nComes with the companion: " + ", ".join(bundled) if bundled else ""))
        self.install.setEnabled(bool(bundled))
        self.install.setChecked(bool(bundled))
        self._update_boxes()

    def _update_boxes(self):
        everything = bool(self.install.isChecked())
        for m in (m for m in self.eng.modules if m.listed):
            has = everything or m.addon in getattr(self, "inst", [])
            self.boxes[m.id].setChecked(has)
            self.boxes[m.id].setEnabled(has)


class ImportPage(QWizardPage):
    def __init__(self, eng):
        super().__init__()
        self.eng = eng
        self.setTitle("Bring over what the old scripts learned")
        self.setSubTitle("If you ran idiot_filter_trainer.py or mobstats_learner.py, import their data.")
        lay = QVBoxLayout(self)
        row = QHBoxLayout()
        self.edit = QLineEdit()
        self.edit.textChanged.connect(self._changed)
        browse = QPushButton("Browse...")
        browse.clicked.connect(self._browse)
        row.addWidget(self.edit)
        row.addWidget(browse)
        lay.addLayout(row)
        self.cb = QCheckBox("Import this data")
        lay.addWidget(self.cb)
        self.note = QLabel("")
        self.note.setWordWrap(True)
        lay.addWidget(self.note)
        lay.addStretch(1)

    def initializePage(self):
        if not self.edit.text():
            self.edit.setText(self.eng.settings.get("old_companion_dir") or migrate.find_old_companion())
        self._changed()

    def _browse(self):
        d = QFileDialog.getExistingDirectory(self, "Folder with the old companion scripts", self.edit.text() or "")
        if d:
            self.edit.setText(d)

    def _changed(self):
        f = self.edit.text().strip()
        ok = migrate.looks_like_old_companion(f)
        summary = migrate.old_data_summary(f) if ok else []
        self.cb.setEnabled(bool(summary))
        self.cb.setChecked(bool(summary))
        if summary:
            self.note.setText("Found: " + ", ".join(summary) + ". The old files are copied, not moved.")
        elif f:
            self.note.setText("No old companion data in that folder.")
        else:
            self.note.setText("Nothing found. Skip this if you never used the old scripts.")

    def folder(self):
        return self.edit.text().strip() if self.cb.isChecked() else ""


class LlmPage(QWizardPage):
    def __init__(self, eng):
        super().__init__()
        self.eng = eng
        self.setTitle("Local LLM (optional)")
        self.setSubTitle("Everything works without it. With it, Chat Filter also labels your chat log to learn faster.")
        lay = QVBoxLayout(self)
        self.cb = QCheckBox("Use a local LLM through Ollama (runs on this PC only)")
        self.cb.setChecked(bool(eng.settings.llm.get("enabled")))
        lay.addWidget(self.cb)
        row = QHBoxLayout()
        self.model = QComboBox()
        self.model.setEditable(True)
        self.model.addItem(eng.settings.llm.get("model", "phi4-mini"))
        test = QPushButton("Check Ollama")
        test.clicked.connect(self._check)
        row.addWidget(QLabel("Model:"))
        row.addWidget(self.model, 1)
        row.addWidget(test)
        lay.addLayout(row)
        self.install = QCheckBox("If Ollama or the model is missing, download and install them for me")
        self.install.setChecked(bool(eng.settings.llm.get("allow_install")))
        self.install.setToolTip("Ollama (about 1 GB) comes from its official release on GitHub and must be signed by "
                                "Ollama; the model (a few GB) is downloaded by Ollama. Leave this off to install them "
                                "yourself.")
        lay.addWidget(self.install)
        self.note = QLabel("phi4-mini (Microsoft) is the default; ministral-3:3b (Mistral) also works. "
                           "Ollama runs on this PC only.")
        self.note.setWordWrap(True)
        lay.addWidget(self.note)
        lay.addStretch(1)

    def _check(self):
        self.note.setText("Checking...")
        self.note.repaint()
        r = llm.check(self.eng.settings.llm.get("url", "http://127.0.0.1:11434"))
        msgs = []
        if r["ok"]:
            cur = self.model.currentText()
            self.model.clear()
            self.model.addItems(r["models"] or [cur])
            match = [m for m in r["models"] if m.split(":")[0] == cur.split(":")[0]]
            self.model.setCurrentText(match[0] if match else cur)
            msgs.append(f"Ollama is running with {len(r['models'])} model(s).")
        else:
            msgs.append(r["error"] + " Install Ollama from ollama.com, then run: ollama pull phi4-mini")
        msgs += r["warnings"]
        self.note.setText("\n".join(msgs))


class SetupWizard(QWizard):
    def __init__(self, eng, parent=None):
        super().__init__(parent)
        self.eng = eng
        self.setWindowTitle("Idiot Suite Companion setup")
        self.setWizardStyle(QWizard.ModernStyle)
        self.p_wow = WowPage(eng)
        self.p_acct = AccountPage(eng, self.p_wow)
        self.p_addons = AddonsPage(eng, self.p_wow)
        self.p_import = ImportPage(eng)
        self.p_llm = LlmPage(eng)
        for p in (self.p_wow, self.p_acct, self.p_addons, self.p_import, self.p_llm):
            self.addPage(p)
        self.resize(620, 460)

    def accept(self):
        s = self.eng.settings
        s.data["wow_dir"] = self.p_wow.wow_dir()
        if self.p_addons.install.isChecked():
            from ..core import addons
            addons.install_all(s.data["wow_dir"], say=lambda t: self.eng.activity.add(t, "app"),
                               data_dir=self.eng.data_dir)
        s.data["account"] = self.p_acct.account()
        for m in (m for m in self.eng.modules if m.listed):
            s.module(m.id)["enabled"] = bool(self.p_addons.boxes[m.id].isChecked())
        folder = self.p_import.folder()
        if folder:
            s.data["old_companion_dir"] = folder
            migrate.import_old(folder, self.eng.ctx.states, say=lambda t: self.eng.activity.add(t, "app"))
        s.llm["enabled"] = bool(self.p_llm.cb.isChecked())
        s.llm["allow_install"] = bool(self.p_llm.install.isChecked())
        s.llm["model"] = str(self.p_llm.model.currentText()).strip() or "phi4-mini"
        s.data["first_run_done"] = True
        s.save()
        self.eng.activity.add("Setup finished.", "app")
        super().accept()
