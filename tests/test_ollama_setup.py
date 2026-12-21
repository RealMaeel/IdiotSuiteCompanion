import hashlib
import http.server
import threading
import types

import pytest

from idiot_suite.core import ollama_setup as O


def test_model_check_and_pull(ollama):
    srv, handler = ollama
    url = f"http://127.0.0.1:{srv.server_port}"
    assert O.is_running(url)
    assert O.has_model(url, "phi4-mini") and O.has_model(url, "ministral-3:3b")
    assert not O.has_model(url, "llama3")
    seen = []
    assert O.pull_model(url, "llama3", progress=lambda t, d, n: seen.append(t))
    assert any("1 of 2 MB" in t for t in seen) and handler.calls[-1] == {"model": "llama3", "stream": True}


def test_ensure_only_pulls_whats_missing(ollama, monkeypatch, tmp_path):
    srv, handler = ollama
    url = f"http://127.0.0.1:{srv.server_port}"
    monkeypatch.setattr(O, "find_ollama", lambda: r"C:\\fake\\ollama.exe")
    monkeypatch.setattr(O, "install_ollama", lambda *a, **k: pytest.fail("must not reinstall"))
    assert O.ensure(url, "phi4-mini", str(tmp_path)) == []
    assert O.ensure(url, "llama3", str(tmp_path)) == ["Downloaded llama3"]


def test_ensure_refuses_remote_address(tmp_path):
    with pytest.raises(O.SetupError):
        O.ensure("http://192.168.1.5:11434", "phi4-mini", str(tmp_path))


def test_signature_check():
    good = lambda *a, **k: types.SimpleNamespace(stdout="Valid|CN=Ollama Inc., O=Ollama Inc., C=US\r\n")
    bad = lambda *a, **k: types.SimpleNamespace(stdout="NotSigned|\r\n")
    other = lambda *a, **k: types.SimpleNamespace(stdout="Valid|CN=Someone Else\r\n")
    assert O.check_signature("x.exe", runner=good)[0]
    assert not O.check_signature("x.exe", runner=bad)[0]
    assert not O.check_signature("x.exe", runner=other)[0]


def test_installer_exit_code():
    O.run_installer("x.exe", runner=lambda *a, **k: types.SimpleNamespace(returncode=0))
    with pytest.raises(O.SetupError):
        O.run_installer("x.exe", runner=lambda *a, **k: types.SimpleNamespace(returncode=5))


def test_download_checks_sha(tmp_path):
    body = b"pretend installer" * 1000

    class H(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            self.send_response(200)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        url = f"http://127.0.0.1:{srv.server_port}/OllamaSetup.exe"
        dest = str(tmp_path / "OllamaSetup.exe")
        O.download(url, dest, expect_sha=hashlib.sha256(body).hexdigest())
        assert open(dest, "rb").read() == body
        with pytest.raises(O.SetupError):
            O.download(url, str(tmp_path / "b.exe"), expect_sha="0" * 64)
        assert not (tmp_path / "b.exe").exists() and not (tmp_path / "b.exe.part").exists()
    finally:
        srv.shutdown()


def test_stop_ollama(monkeypatch):
    calls = []
    monkeypatch.setattr(O.os, "name", "nt")
    ok = O.stop(runner=lambda args, **k: (calls.append(args), types.SimpleNamespace(returncode=0))[1])
    assert ok and [c[-1] for c in calls] == ["ollama app.exe", "ollama.exe"]
