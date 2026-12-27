"""Small shared GUI helpers: state icons and colors, time formatting, opening files."""
import os
import time

from PySide6.QtCore import QObject, Qt, QUrl, Signal
from PySide6.QtGui import QColor, QDesktopServices, QFont, QIcon, QPainter, QPixmap

STATE_COLORS = {
    "idle": "#7f8c8d",
    "waiting": "#2f80c0",
    "working": "#27ae60",
    "attention": "#d35400",
}

STATE_WORDS = {
    "idle": "Idle",
    "waiting": "Waiting for WoW to close",
    "working": "Working",
    "attention": "Needs attention",
}


def state_icon(state):
    pm = QPixmap(64, 64)
    pm.fill(Qt.transparent)
    p = QPainter(pm)
    p.setRenderHint(QPainter.Antialiasing)
    p.setBrush(QColor(STATE_COLORS.get(state, STATE_COLORS["idle"])))
    p.setPen(Qt.NoPen)
    p.drawEllipse(4, 4, 56, 56)
    p.setPen(QColor("white"))
    f = QFont()
    f.setBold(True)
    f.setPixelSize(36)
    p.setFont(f)
    p.drawText(pm.rect(), Qt.AlignCenter, "I")
    p.end()
    return QIcon(pm)


def ago(ts):
    if not ts:
        return "never"
    d = time.time() - float(ts)
    if d < 60:
        return "just now"
    if d < 3600:
        return f"{int(d // 60)} min ago"
    if d < 86400:
        return f"{int(d // 3600)} h ago"
    return time.strftime("%b %d %H:%M", time.localtime(float(ts)))


def open_path(path):
    if path and os.path.exists(path):
        QDesktopServices.openUrl(QUrl.fromLocalFile(path))
        return True
    return False


class Bridge(QObject):
    """Carries engine events (from the runner's thread) to the window's thread."""
    state_changed = Signal(str, str)
    activity = Signal(object)
    show_window = Signal()
    update_found = Signal(str, str)
    update_status = Signal(str, bool)   # text for the About tab, and whether "Update now" applies
    update_ready = Signal(str)          # a checked installer to run
    tray = Signal(str)                  # a tray message from another thread
