"""Starts the window and tray icon, and keeps a single copy running."""
import getpass
import sys
import os
import threading

from PySide6.QtCore import QTimer
from PySide6.QtNetwork import QLocalServer, QLocalSocket
from PySide6.QtWidgets import QApplication, QMenu, QMessageBox, QSystemTrayIcon

from .. import APP_ID, APP_NAME
from ..core import updates
from ..core.lock import AlreadyRunning, InstanceLock
from ..engine import Engine
from .common import STATE_WORDS, Bridge, state_icon


def _server_name():
    try:
        user = getpass.getuser()
    except Exception:
        user = "user"
    return f"{APP_ID}-{user}"


def _ping_running_copy():
    """If another copy is running, ask it to show its window. Returns True if one answered."""
    sock = QLocalSocket()
    sock.connectToServer(_server_name())
    if sock.waitForConnected(500):
        sock.write(b"show")
        sock.flush()
        sock.waitForBytesWritten(500)
        sock.disconnectFromServer()
        return True
    return False


def _installer_mutex():
    """A named mutex the Windows installer looks for, so it can ask you to close the app before updating it."""
    if os.name != "nt":
        return None
    try:
        import ctypes
        return ctypes.windll.kernel32.CreateMutexW(None, False, "IdiotSuiteCompanion")
    except Exception:
        return None


class AppController:
    def __init__(self, app, data_dir, start_hidden):
        self.app = app
        self.bridge = Bridge()
        self.eng = Engine(data_dir, on_state=lambda s, t: self.bridge.state_changed.emit(s, t))
        self.eng.activity.listeners.append(lambda e: self.bridge.activity.emit(e))
        self.lock = InstanceLock(self.eng.data_dir)
        self.lock.acquire()  # raises AlreadyRunning if a command-line copy holds it
        self.mutex = _installer_mutex()

        self.server = QLocalServer()
        QLocalServer.removeServer(_server_name())
        self.server.listen(_server_name())
        self.server.newConnection.connect(self._on_connection)

        from .main_window import MainWindow
        self.win = MainWindow(self.eng, self.bridge, self)

        self.tray = QSystemTrayIcon(state_icon("idle"))
        self.tray.setToolTip(APP_NAME)
        menu = QMenu()
        menu.addAction("Open", self.show_window)
        menu.addAction("Run now", self.run_now)
        self.pause_action = menu.addAction("Pause until restart", self.toggle_pause)
        menu.addSeparator()
        menu.addAction("Quit", self.quit)
        self.menu = menu
        self.tray.setContextMenu(menu)
        self.tray.activated.connect(self._tray_activated)
        self.tray.show()
        self.bridge.state_changed.connect(self._on_state)
        self.bridge.show_window.connect(self.show_window)
        self.bridge.update_found.connect(self._on_update)

        if not self.eng.settings.get("first_run_done"):
            self.show_window()
            QTimer.singleShot(200, lambda: self.run_setup(self.win))
        elif not start_hidden:
            self.show_window()
        self.eng.activity.add("Started.", "app")
        self.update_addons()
        self.eng.runner.start()
        if self.eng.settings.get("check_updates", True):
            threading.Thread(target=self._check_updates, daemon=True).start()

    # -- tray -------------------------------------------------------------
    def _tray_activated(self, reason):
        if reason in (QSystemTrayIcon.ActivationReason.Trigger, QSystemTrayIcon.ActivationReason.DoubleClick):
            self.show_window()

    def _on_state(self, state, text):
        self.tray.setIcon(state_icon(state))
        self.tray.setToolTip(f"{APP_NAME}: {text or STATE_WORDS.get(state, state)}")

    def tray_message(self, text):
        if QSystemTrayIcon.supportsMessages():
            self.tray.showMessage(APP_NAME, text, state_icon("idle"), 4000)

    def show_window(self):
        self.win.show()
        self.win.raise_()
        self.win.activateWindow()

    def _on_connection(self):
        conn = self.server.nextPendingConnection()
        if conn:
            conn.readyRead.connect(lambda: (conn.readAll(), self.show_window()))
            QTimer.singleShot(0, self.show_window)

    # -- actions ----------------------------------------------------------
    def run_now(self):
        self.eng.activity.add("Run now requested.", "app")
        self.eng.runner.run_now()

    def toggle_pause(self):
        r = self.eng.runner
        r.paused = not r.paused
        self.pause_action.setText("Resume" if r.paused else "Pause until restart")
        self.eng.activity.add("Paused." if r.paused else "Resumed.", "app")
        self.bridge.state_changed.emit("idle", "Paused" if r.paused else STATE_WORDS["idle"])
        r.poke()

    def update_addons(self):
        """Bring the addons you have up to the versions bundled with this companion (not while WoW runs)."""
        s = self.eng.settings
        if not (s.get("first_run_done") and s.wow_dir and s.data.get("addons", {}).get("auto_update", True)):
            return
        from ..core import addons, wowproc
        try:
            if wowproc.forever_running(s.wow_dir):
                return
            res = addons.install_all(s.wow_dir, only_installed=True, say=lambda t: self.eng.activity.add(t, "app"))
            if any(v for _, v, _ in res):
                self.tray_message("Updated your Idiot Suite addons.")
        except Exception as e:  # never stop the app from starting
            self.eng.activity.add(f"Couldn't check the addons: {e}", "app")

    def run_setup(self, parent):
        from .setup_wizard import SetupWizard
        wiz = SetupWizard(self.eng, parent)
        if wiz.exec():
            from .main_window import MainWindow
            old = self.win  # rebuild the tabs so they show the new settings
            old.hint_shown = True
            old.hide()
            self.win = MainWindow(self.eng, self.bridge, self)
            self.win.hint_shown = True
            old.deleteLater()
            self.show_window()
            self.eng.runner.poke()
            llm_cfg = self.eng.settings.llm
            if llm_cfg.get("enabled") and llm_cfg.get("allow_install"):
                # the player agreed in the wizard: install what's missing without asking again
                self.win.tabs.setCurrentWidget(self.win.settings_tab)
                self.win.settings_tab.setup_ollama(ask=False)

    def _check_updates(self):
        from ..core.state import ModuleState
        s = ModuleState(self.eng.data_dir, "app")
        try:
            newer, url = updates.check(s.data)
            s.save()
            if newer:
                self.bridge.update_found.emit(newer, url)
        except Exception:
            pass  # offline or GitHub unreachable: say nothing

    def _on_update(self, version, url):
        self.eng.activity.add(f"Version {version} is available: {url}", "app")
        self.tray_message(f"Version {version} is available. See the Activity tab for the link.")

    def quit(self):
        self.eng.activity.add("Quitting.", "app")
        self.eng.runner.stop()
        self.tray.hide()
        self.server.close()
        self.lock.release()
        self.app.quit()


def run_gui(data_dir=None, start_hidden=False):
    app = QApplication.instance() or QApplication(sys.argv)
    app.setApplicationName(APP_NAME)
    app.setQuitOnLastWindowClosed(False)
    if _ping_running_copy():
        return 0
    if not QSystemTrayIcon.isSystemTrayAvailable():
        start_hidden = False
    try:
        ctl = AppController(app, data_dir, start_hidden)
    except AlreadyRunning:
        QMessageBox.information(None, APP_NAME, "Idiot Suite Companion is already running from the command line. "
                                                "Stop it first (Ctrl+C in its window).")
        return 3
    app._controller = ctl  # keep a reference
    return app.exec()
