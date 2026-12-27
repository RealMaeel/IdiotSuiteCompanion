import hashlib
import http.server
import json
import os
import subprocess
import sys
import threading
import time

import pytest

from idiot_suite import VERSION
from idiot_suite.core import updates as U


@pytest.fixture
def github(tmp_path):
    body = b"pretend setup" * 500
    name = "IdiotSuiteCompanion-Setup-9.9.9.exe"
    state = {"sums": f"{hashlib.sha256(body).hexdigest()}  {name}\n"}

    class H(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            base = f"http://127.0.0.1:{self.server.server_port}"
            if self.path.endswith("/releases/latest"):
                data = json.dumps({"tag_name": "v9.9.9", "html_url": base + "/rel", "assets": [
                    {"name": name, "browser_download_url": base + "/setup"},
                    {"name": "SHA256SUMS.txt", "browser_download_url": base + "/sums"}]}).encode()
            elif self.path == "/setup":
                data = body
            else:
                data = state["sums"].encode()
            self.send_response(200)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    real = U.urllib.request.Request

    def redirect(url, *a, **k):  # api.github.com -> the fake
        if "api.github.com" in url:
            url = f"http://127.0.0.1:{srv.server_port}/repos/x/releases/latest"
        return real(url, *a, **k)
    U.urllib.request.Request = redirect
    yield state, body
    U.urllib.request.Request = real
    srv.shutdown()


def test_check_finds_newer(github):
    rel = U.check()
    assert rel["version"] == "v9.9.9" and rel["url"].endswith("/rel")
    assert rel["setup_url"].endswith("/setup") and rel["sums_url"].endswith("/sums")


def test_no_offer_of_the_version_you_have(github, monkeypatch):
    assert U.check()
    monkeypatch.setattr(U, "VERSION", "9.9.9")  # updated and started again right after
    assert U.check() is None


def test_download_checks_the_sum(github, tmp_path):
    state, body = github
    rel = U.check()
    path = U.download_installer(rel, str(tmp_path))
    assert open(path, "rb").read() == body
    state["sums"] = "0" * 64 + "  IdiotSuiteCompanion-Setup-9.9.9.exe\n"
    with pytest.raises(U.UpdateError):
        U.download_installer(rel, str(tmp_path / "b"))
    state["sums"] = ""
    with pytest.raises(U.UpdateError):
        U.download_installer(rel, str(tmp_path / "c"))


def test_no_checksums_no_download(tmp_path):
    with pytest.raises(U.UpdateError):
        U.download_installer({"setup_url": "http://x/s.exe", "setup_name": "s.exe", "sums_url": ""}, str(tmp_path))


class Step:
    """Stands in for the hidden PowerShell step: still waiting, or already stopped with a code."""
    def __init__(self, code=None):
        self.code = code

    def wait(self, timeout):
        if self.code is None:
            raise subprocess.TimeoutExpired("powershell", timeout)
        return self.code


def test_installer_waits_for_the_app_to_close():
    seen = []

    def popen(args, **k):
        seen.append((args, k["env"]))
        return Step()
    log = U.start_installer("C:/x/setup.exe", popen=popen, pid=4242)
    args, env = seen[0]
    script = args[-1]
    assert args[0] == "powershell" and "Hidden" in args
    # waits for this app's process before the installer starts, then runs it silently with a log
    assert script.index("Wait-Process") < script.index("Start-Process")
    assert env["ISC_PID"] == "4242" and env["ISC_SETUP"] == "C:/x/setup.exe" and env["ISC_LOG"] == log
    assert "'/SILENT'" in script and "/LOG=" in script and log.endswith("setup.log")


def test_app_stays_open_if_the_step_stops():
    with pytest.raises(U.UpdateError):
        U.start_installer("C:/x/setup.exe", popen=lambda args, **k: Step(1), pid=4242)


@pytest.mark.skipif(os.name != "nt", reason="needs Windows")
def test_installer_really_starts(tmp_path):
    """The real hidden step, from a windowed (console-less) program that then quits, as the companion does."""
    folder = tmp_path / "with space"
    folder.mkdir()
    setup, marker = folder / "setup.cmd", folder / "ran.txt"
    setup.write_text('@echo %* > "%~dp0ran.txt"\r\n')
    pythonw = os.path.join(os.path.dirname(sys.executable), "pythonw.exe")
    code = "import sys; from idiot_suite.core import updates; updates.start_installer(sys.argv[1])"
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    app = subprocess.run([pythonw, "-c", code, str(setup)], cwd=root, timeout=60)
    assert app.returncode == 0
    end = time.time() + 40
    while time.time() < end and not (marker.exists() and marker.read_text().strip()):
        time.sleep(0.5)
    assert marker.exists(), "the installer never started"
    assert "/SILENT" in marker.read_text()


def test_not_installed_from_source():
    assert U.is_installed() is False and VERSION
