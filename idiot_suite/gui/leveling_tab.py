"""Leveling tab: use the talent order of a guide the player likes, in place of the one that comes with Idiot Leveling."""
from PySide6.QtCore import Qt, QUrl
from PySide6.QtGui import QDesktopServices
from PySide6.QtWidgets import (QApplication, QComboBox, QFileDialog, QHBoxLayout, QLabel, QLineEdit, QListWidget, QListWidgetItem, QPlainTextEdit, QPushButton,
                               QVBoxLayout, QWidget)

from ..modules import guide_talents as T

INTRO = ("Follow a guide you like. Copy its page in your browser and paste it here, and its talent order is filled in. The game marks those talents on your "
         "talent window and shows where they're from. It stays on this PC.")
HINT = "One talent per line, in order. For example:\nLevels 10-14: Name of a talent\nName of a talent 3/5\nName of a talent x2"


def _wrap(text=""):
    lab = QLabel(text)
    lab.setWordWrap(True)
    lab.setTextFormat(Qt.PlainText)
    lab.setTextInteractionFlags(Qt.TextSelectableByMouse)
    return lab


class Paste(QPlainTextEdit):
    """A text box that looks at a pasted web page as a page, not just at its words."""
    def __init__(self, page):
        super().__init__()
        self.page = page

    def insertFromMimeData(self, mime):
        if not (mime.hasHtml() and self.page(mime.html())):
            super().insertFromMimeData(mime)


class LevelingTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win, self.eng = win, win.eng
        self.steps, self.key, self.told = [], "", ""
        self.stuck = ""  # why the game can't use the saved orders yet
        lay = QVBoxLayout(self)
        lay.addWidget(_wrap(INTRO))
        row = QHBoxLayout()
        row.addWidget(QLabel("For:"))
        self.cls, self.spec = QComboBox(), QComboBox()
        for c, known in T.classes().items():
            self.cls.addItem(known["name"], c)
        row.addWidget(self.cls, 1)
        row.addWidget(self.spec, 1)
        lay.addLayout(row)
        row = QHBoxLayout()
        row.addWidget(QLabel("Link:"))
        self.url = QLineEdit()
        self.url.setPlaceholderText("https://... the guide's page")
        row.addWidget(self.url, 1)
        self.open = QPushButton("Open guide")
        self.open.clicked.connect(lambda: self._open())
        row.addWidget(self.open)
        self.paste = QPushButton("Paste copied page")
        self.paste.clicked.connect(lambda: self._paste())
        row.addWidget(self.paste)
        self.file = QPushButton("Saved page...")
        self.file.setToolTip("Or pick a page you saved in your browser with Ctrl+S")
        self.file.clicked.connect(lambda: self._file())
        row.addWidget(self.file)
        lay.addLayout(row)
        self.next = _wrap()
        lay.addWidget(self.next)
        row = QHBoxLayout()
        self.trees = []
        for _ in range(3):
            box = QVBoxLayout()
            head, tree = QLabel(""), QListWidget()
            tree.setToolTip("Each click adds one point at the end of the order")
            tree.itemClicked.connect(lambda item: self._add(item.data(Qt.UserRole)))
            box.addWidget(head)
            box.addWidget(tree)
            row.addLayout(box, 1)
            self.trees.append((head, tree))
        lay.addLayout(row, 1)
        row = QHBoxLayout()
        self.text = Paste(self.from_page)
        self.text.setPlaceholderText(HINT)
        row.addWidget(self.text, 1)
        self.found = QPlainTextEdit()
        self.found.setReadOnly(True)
        self.found.setPlaceholderText("What the game will show appears here, to compare with the guide.")
        row.addWidget(self.found, 1)
        lay.addLayout(row, 1)
        row = QHBoxLayout()
        self.use = QPushButton("Use this order")
        self.use.clicked.connect(lambda: self._use())
        row.addWidget(self.use)
        self.back = QPushButton("Back to the built-in order")
        self.back.clicked.connect(lambda: self._back())
        row.addWidget(self.back)
        self.undo = QPushButton("Take back last point")
        self.undo.clicked.connect(lambda: self.text.setPlainText(T.take_back(self.text.toPlainText())))
        row.addWidget(self.undo)
        row.addStretch(1)
        lay.addLayout(row)
        self.msg = _wrap()
        lay.addWidget(self.msg)
        last = str(self.eng.settings.data.get("guide_talents_last") or "")
        cls, _, spec = last.partition("/")
        self.cls.setCurrentIndex(max(0, self.cls.findData(cls or "PALADIN")))
        self._specs(spec)
        self.cls.currentIndexChanged.connect(lambda _: self._specs())
        self.spec.currentIndexChanged.connect(lambda _: self._show())
        self.text.textChanged.connect(self._read)
        self.url.textChanged.connect(lambda _: self._buttons())

    def _specs(self, pick=""):
        self.spec.blockSignals(True)
        self.spec.clear()
        for key, name in T.classes().get(self.cls.currentData(), {"specs": []})["specs"]:
            self.spec.addItem(name, key)
        self.spec.setCurrentIndex(max(0, self.spec.findData(pick)))
        self.spec.blockSignals(False)
        self._show()

    def _show(self):
        """The saved order of this spec, or an empty page."""
        for (head, tree), (name, talents) in zip(self.trees, T.classes().get(self.cls.currentData(), {"trees": []})["trees"]):
            head.setText(name)
            if [tree.item(i).data(Qt.UserRole) for i in range(tree.count())] != [n for n, _ in talents]:
                tree.clear()
                for n, _ in talents:
                    item = QListWidgetItem(n)
                    item.setData(Qt.UserRole, n)
                    tree.addItem(item)
        self.key = f"{self.cls.currentData()}/{self.spec.currentData()}"
        own = T.saved(self.eng.settings).get(self.key) or {}
        self.told = ""
        self.url.setText(own.get("url") or "")
        self.text.setPlainText(own.get("text") or "")
        self._read()

    def _read(self):
        cls = self.cls.currentData()
        self.steps, remarks = T.read(cls, self.text.toPlainText()) if cls in T.classes() else ([], [])
        self.found.setPlainText("\n".join(T.preview(self.steps) + ([""] if self.steps and remarks else []) + remarks))
        self.told = ""
        sums = {}
        for t, n, k in self.steps:
            sums[t, n] = sums.get((t, n), 0) + k
        for t, ((_, tree), (_, talents)) in enumerate(zip(self.trees, T.classes().get(cls, {"trees": []})["trees"]), 1):
            for i, (n, most) in enumerate(talents):
                tree.item(i).setText(f"{sums.get((t, n), 0)}/{most}  {n}")
        self._buttons()

    def _add(self, name):
        """A click on a talent: one more point, unless it's full or all points are spent."""
        text = T.add_point(self.text.toPlainText(), name)
        if sum(s[2] for s in T.read(self.cls.currentData(), text)[0]) > sum(s[2] for s in self.steps):
            self.text.setPlainText(text)

    def _changed(self):
        own = T.saved(self.eng.settings).get(self.key) or {}
        return self.text.toPlainText() != (own.get("text") or "") or self.url.text().strip() != (own.get("url") or "")

    def _buttons(self):
        typed = self.url.text().strip()
        own = T.saved(self.eng.settings).get(self.key)
        self.open.setEnabled(bool(T.link(typed)))
        self.use.setEnabled(bool(self.steps) and (not typed or bool(T.link(typed))) and self._changed())
        self.back.setEnabled(bool(own))
        self.next.setVisible(not self.steps)
        self.next.setText(("The link alone doesn't load the talents, because guide sites block programs. " if T.link(typed) else "") +
                          "Open the guide in your browser" + (" (Open guide)" if T.link(typed) else "") + ", press Ctrl+A and Ctrl+C there, "
                          "then Paste copied page here. If that finds no order, click the talents below in the guide's order, "
                          "one click per point.")
        self.undo.setEnabled(bool(self.text.toPlainText().strip()))
        say = self.told
        if not say and typed and not T.link(typed):
            say = "That link isn't a web address."
        elif not say and own and not self._changed():
            say = self.stuck or "In use. The game shows this order after a login or /reload."
        self.msg.setText(say)

    def _open(self):
        if url := T.link(self.url.text()):
            QDesktopServices.openUrl(QUrl(url))

    def _paste(self):
        mime = QApplication.clipboard().mimeData()
        if not (mime.hasHtml() and self.from_page(mime.html())):
            self._none("what you copied. In the guide, press Ctrl+A and then Ctrl+C, so that the whole page is copied")

    def _file(self):
        path = QFileDialog.getOpenFileName(self, "Pick the page you saved", "", "Web pages (*.html *.htm *.mhtml *.mht)")[0]
        if path:
            try:
                found = self.from_page(T.open_page(path))
            except OSError as ex:
                self.told = f"That file couldn't be read ({ex})."
                return self._buttons()
            if not found:
                self._none("that page")

    def _none(self, where):
        self.told = f"No talent order found in {where}. You can also click the talents in the guide's order."
        self._buttons()

    def from_page(self, html):
        """Fills everything in from a guide page, for the class and spec it is about. False if it holds no order."""
        found = T.from_page(html)
        if not found:
            return False
        cls, spec, url, steps = found
        same = cls == self.cls.currentData()
        self.cls.blockSignals(True)
        self.cls.setCurrentIndex(self.cls.findData(cls))
        self.cls.blockSignals(False)
        self._specs(spec or (self.spec.currentData() if same else ""))
        self.url.setText(url or self.url.text())
        self.text.setPlainText(T.as_text(steps))
        self.told = (f"Found {sum(s[2] for s in steps)} points for {self.cls.currentText()}, {self.spec.currentText()}. "
                     "Compare it with the guide, then press Use this order.") if self._changed() else ""
        self._buttons()
        return True

    def _save(self, own):
        orders = T.saved(self.eng.settings)
        orders.pop(self.key, None)
        if own:
            orders[self.key] = own
        self.eng.settings.data["guide_talents_last"] = self.key
        self.eng.settings.save()
        return self._sync()

    def _sync(self):
        try:
            done = T.sync(self.eng.settings)
        except OSError as ex:
            done = f"Saved, but it couldn't be written into the addon yet ({ex})."
        self.stuck = "" if done in ("written", "same") else done
        return done

    def _use(self):
        if not self.steps:
            return
        url = T.link(self.url.text())
        done = self._save({"url": url, "text": self.text.toPlainText()[:T.LONGEST], "talents": self.steps})
        self.url.setText(url)
        self.told = ("Saved. In the game, type /reload or log in, then open your talents (N)." if done in ("written", "same")
                     else done)
        self._buttons()

    def _back(self):
        done = self._save(None)
        self._show()
        self.told = "The built-in order is back at your next login or /reload." if done in ("written", "same") else done
        self._buttons()

    def refresh(self):
        """Whether the game can use the saved orders by now. What's being typed stays."""
        was = self.stuck
        if T.saved(self.eng.settings):
            self._sync()
        if self.stuck != was:
            self.told = ""
        self._buttons()
