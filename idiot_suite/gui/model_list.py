"""The tested AI models to pick from, with who makes them and whether they fit this PC. Used by setup and Settings."""
from PySide6.QtWidgets import QButtonGroup, QLabel, QRadioButton, QVBoxLayout, QWidget

from ..core import specs
from ..modules import guide_words


class ModelList(QWidget):
    """One row per tested model. on_pick(name) is called when the player picks one; nothing is downloaded by that."""

    def __init__(self, on_pick):
        super().__init__()
        self.on_pick = on_pick
        self.lay = QVBoxLayout(self)
        self.lay.setContentsMargins(0, 0, 0, 0)
        self.lay.addWidget(QLabel("Models that did well in the companion's tests. Pick the one you like:"))
        self.rows, self.group = {}, None

    def show_for(self, advice, current):
        for old in self.rows.values():
            self.lay.removeWidget(old)
            old.deleteLater()
        self.rows, self.group = {}, QButtonGroup(self)
        # the models that may read typed quest notes; where guide_words has no such list, none does and nothing is said
        notes = getattr(guide_words, "GOOD", ())
        for m in advice["models"]:
            text = specs.row_text(m, m["name"] == advice["model"])
            row = QRadioButton(text + (", also reads your typed quest notes" if m["name"] in notes else ""))
            row.setEnabled(m["fits"] != "no")
            row.clicked.connect(lambda _on=False, name=m["name"]: self.on_pick(name))
            self.group.addButton(row)
            self.rows[m["name"]] = row
            self.lay.addWidget(row)
        self.mark(current)

    def mark(self, current):
        """Tick the model in use; one that isn't on the list leaves every row unticked."""
        if self.group:
            self.group.setExclusive(False)
            for name, row in self.rows.items():
                row.setChecked(specs.same(name, current))
            self.group.setExclusive(True)
