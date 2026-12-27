"""Addons tab: the Idiot Suite addons that come with the companion, what you have, and installing or updating them."""
from PySide6.QtWidgets import (QCheckBox, QHBoxLayout, QHeaderView, QLabel, QMessageBox, QPushButton, QTableWidget,
                               QTableWidgetItem, QVBoxLayout, QWidget)

from ..core import addons, wowproc

ACTION_WORDS = {"install": "Not installed", "update": "Update available", "up to date": "Up to date",
                "newer installed": "Yours is newer", "not bundled": "Not included"}


class AddonsTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        lay = QVBoxLayout(self)
        note = QLabel("The Idiot Suite addons come with the companion. Updating keeps what the companion has learned "
                      "(Chat Filter model, Mob Stats data, gear weights) and your settings. If WoW is open while you "
                      "install, close it and start it again.")
        note.setWordWrap(True)
        lay.addWidget(note)
        self.table = QTableWidget(0, 4)
        self.table.setHorizontalHeaderLabels(["Addon", "Installed", "Comes with the companion", "Status"])
        self.table.verticalHeader().setVisible(False)
        self.table.setEditTriggers(QTableWidget.NoEditTriggers)
        self.table.setSelectionMode(QTableWidget.NoSelection)
        self.table.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeToContents)
        self.table.horizontalHeader().setStretchLastSection(True)
        lay.addWidget(self.table)
        row = QHBoxLayout()
        self.button = QPushButton("Install / update all")
        self.button.clicked.connect(self.install_all)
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

    def _auto(self, on):
        self.eng.settings.data.setdefault("addons", {})["auto_update"] = bool(on)
        self.eng.settings.save()

    def install_all(self):
        wow = self.eng.settings.wow_dir
        if not wow:
            self.msg.setText("Set your WoW Forever folder in Settings first.")
            return
        lines = []
        res = addons.install_all(wow, say=lambda t: (lines.append(t), self.eng.activity.add(t, "app")))
        if not res:
            lines.append("Everything is up to date.")
        elif wowproc.forever_running(wow):
            lines.append("WoW is running: close it and start it again to load them.")
        self.msg.setText("\n".join(lines))
        if any(err for _, _, err in res):
            QMessageBox.warning(self, "Addons", "\n".join(lines))
        self.refresh(force=True)

    def refresh(self, force=False):
        if not force and not self.isVisible():
            return
        sts = addons.status(self.eng.settings.wow_dir)
        self.table.setRowCount(len(sts))
        for i, st in enumerate(sts):
            for j, text in enumerate((st["title"], st["installed"] or "-", st["bundled"] or "-",
                                      ACTION_WORDS.get(st["action"], st["action"]))):
                self.table.setItem(i, j, QTableWidgetItem(str(text)))
        todo = sum(1 for st in sts if st["action"] in ("install", "update"))
        self.button.setEnabled(bool(self.eng.settings.wow_dir) and todo > 0)
        self.button.setText(f"Install / update ({todo})" if todo else "All up to date")
