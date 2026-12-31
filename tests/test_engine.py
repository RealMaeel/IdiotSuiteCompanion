import json
import os
import sqlite3

import pytest

from conftest import CHAT_LINES, COMBAT_LINES, write_lines
from idiot_suite.cli import main as cli_main
from idiot_suite.core import atomic, llm, logs, migrate, paths, wowproc
from idiot_suite.core.lock import AlreadyRunning, InstanceLock
from idiot_suite.core.module import RunResult
from idiot_suite.core.runner import ATTENTION, IDLE, WAITING
from idiot_suite.engine import Engine


def make_engine(data_dir, wow, llm_url=None):
    eng = Engine(str(data_dir))
    eng.settings.data["wow_dir"] = str(wow)
    if llm_url:
        eng.settings.data["llm"].update(enabled=True, url=llm_url, model="phi4-mini")
    eng.settings.save()
    eng.runner.sleep = lambda s: None
    return eng


# ---------------------------------------------------------------- core helpers
def test_atomic_write_and_read(tmp_path):
    p = tmp_path / "x" / "s.json"
    atomic.write_json(str(p), {"a": 1})
    assert atomic.read_json(str(p)) == {"a": 1}
    assert not [f for f in os.listdir(p.parent) if f.startswith(".tmp-")]
    (tmp_path / "bad.json").write_text("{broken")
    assert atomic.read_json(str(tmp_path / "bad.json")) == {}


def test_settings_defaults_and_merge(data_dir):
    atomic.write_json(str(data_dir / "settings.json"), {"modules": {"chatfilter": {"batch": 10}},
                                                        "run_mode": "nonsense"})
    eng = Engine(str(data_dir))
    cf = eng.settings.module("chatfilter")
    assert cf["batch"] == 10 and cf["max_log_mb"] == 10 and cf["channels"] == "general,trade"
    assert eng.settings.get("run_mode") == "after_logout"
    assert eng.settings.llm["enabled"] is False  # LLM off by default


def test_paths(fake_wow):
    root = fake_wow.parent
    assert paths.normalize_wow_dir(str(root)) == str(fake_wow)
    assert paths.is_wow_dir(str(fake_wow))
    assert paths.accounts(str(fake_wow)) == ["TESTACCT"]
    assert set(paths.installed_addons(str(fake_wow))) == {"IdiotChat", "IdiotCombat"}


def test_single_instance_lock(data_dir):
    a = InstanceLock(str(data_dir)).acquire()
    with pytest.raises(AlreadyRunning):
        InstanceLock(str(data_dir)).acquire()
    a.release()
    InstanceLock(str(data_dir)).acquire().release()


def test_wowproc_dir_match():
    assert wowproc._same_dir(r"C:\Games\WoW\_forever_\Wow.exe".replace("\\", os.sep),
                             r"C:\Games\WoW\_forever_".replace("\\", os.sep))
    assert not wowproc._same_dir(r"C:\Games\WoW\_retail_\Wow.exe".replace("\\", os.sep),
                                 r"C:\Games\WoW\_forever_".replace("\\", os.sep))
    assert wowproc._same_dir(os.sep.join(["x", "_forever_", "Wow.exe"]), "")


# ---------------------------------------------------------------- Ollama checks
def test_ollama_exposure_checks():
    win = "  TCP    127.0.0.1:11434        0.0.0.0:0              LISTENING\n"
    assert llm.listening_addresses(win) == ["127.0.0.1"]
    assert llm.exposure_warnings(win, host_values=[]) == []
    bad = "  TCP    0.0.0.0:11434          0.0.0.0:0              LISTENING\n"
    assert llm.exposure_warnings(bad, host_values=[])
    linux = "tcp6       0      0 :::11434                :::*                    LISTEN\n"
    assert llm.exposure_warnings(linux, host_values=[])
    assert llm.exposure_warnings(win, host_values=[("user setting", "0.0.0.0:11434")])
    assert llm.exposure_warnings(win, host_values=[("user setting", "http://192.168.1.5:11434")])
    assert not llm.exposure_warnings(win, host_values=[("user setting", "127.0.0.1:11434")])
    assert not llm.exposure_warnings(win, host_values=[("user setting", "localhost")])


def test_ollama_check_lists_models(ollama):
    srv, _ = ollama
    r = llm.check(f"http://127.0.0.1:{srv.server_port}")
    assert r["ok"] and "phi4-mini:latest" in r["models"]
    r = llm.check("http://10.0.0.5:11434")
    assert not r["ok"] and r["warnings"]


# ---------------------------------------------------------------- log helpers
def test_log_cleanup_rules(tmp_path):
    p = tmp_path / "WoWChatLog.txt"
    p.write_bytes(b"x\n" * 1000)
    size = p.stat().st_size
    assert not logs.cleanup(str(p), size, 1, "", say=lambda t: None)          # under the limit
    assert not logs.cleanup(str(p), size - 2, 0.0001, "", say=lambda t: None) # unread lines
    assert not logs.cleanup(str(p), size, 0, "", say=lambda t: None)          # 0 = never
    wowproc.set_override(lambda d: True)
    msgs = []
    assert not logs.cleanup(str(p), size, 0.0001, "", say=msgs.append)        # WoW running
    assert msgs and "after you close WoW" in msgs[0]
    wowproc.set_override(lambda d: False)
    assert logs.cleanup(str(p), size, 0.0001, "", say=lambda t: None)
    assert not p.exists()


def test_read_new_keeps_partial_line(tmp_path):
    p = tmp_path / "l.txt"
    p.write_bytes(b"one\ntwo\npart")
    lines, off = logs.read_new(str(p), 0)
    assert lines == ["one", "two"] and off == 8
    with open(p, "ab") as f:
        f.write(b"ial\n")
    lines, off = logs.read_new(str(p), off)
    assert lines == ["partial"]


# ---------------------------------------------------------------- Chat Filter
def test_chatfilter_needs_llm(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", CHAT_LINES)
    cf = eng.module("chatfilter")
    assert "LLM" in cf.inactive_reason(eng.ctx)
    assert eng.runner.run_modules() .get("chatfilter") is None
    assert not (fake_wow / "Interface" / "AddOns" / "IdiotChat" / "Filter" / "LearnedModel.lua").exists()


def test_chatfilter_end_to_end(data_dir, fake_wow, ollama):
    srv, handler = ollama
    eng = make_engine(data_dir, fake_wow, f"http://127.0.0.1:{srv.server_port}")
    log = fake_wow / "Logs" / "WoWChatLog.txt"
    write_lines(log, CHAT_LINES)
    cf = eng.module("chatfilter")
    assert cf.needs_run(eng.ctx)
    res = eng.runner.run_modules()
    assert res["chatfilter"].ok, res["chatfilter"].summary
    model = (fake_wow / "Interface" / "AddOns" / "IdiotChat" / "Filter" / "LearnedModel.lua").read_text()
    assert "IdiotFilter_LearnedModel" in model and '"w:moo"' in model
    assert (fake_wow / "Interface" / "AddOns" / "IdiotChat" / "Filter" / "IdiotFilter_Report.md").exists()
    con = sqlite3.connect(cf.db_path(eng.ctx))
    labels = dict(con.execute("SELECT sender, label FROM lines"))
    assert labels == {"Bob": "useful", "Cow": "meme", "Troll": "troll", "Ann": "useful"}  # guild skipped
    assert len(handler.calls) == 2 and handler.calls[0]["keep_alive"] == "1m"  # one per channel
    # nothing new -> not due, no LLM call
    assert not cf.needs_run(eng.ctx)
    assert eng.runner.run_modules() == {}
    # while playing: due only after N new watched lines
    eng.settings.module("chatfilter")["every_lines"] = 3
    write_lines(log, CHAT_LINES[:2])
    assert not cf.needs_run(eng.ctx, playing=True)
    write_lines(log, CHAT_LINES[4:])
    assert cf.needs_run(eng.ctx, playing=True)


def test_chatfilter_llm_failure_retries_lines(data_dir, fake_wow, ollama):
    srv, handler = ollama
    handler.fail = True
    eng = make_engine(data_dir, fake_wow, f"http://127.0.0.1:{srv.server_port}")
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", CHAT_LINES)
    res = eng.runner.run_modules()
    assert not res["chatfilter"].ok
    assert eng.runner.state == ATTENTION
    assert eng.ctx.states["chatfilter"].get("offset") == 0      # lines kept for next run
    handler.fail = False
    res = eng.runner.run_modules()
    assert res["chatfilter"].ok


def test_chatfilter_failure_says_why_and_keeps_the_model(data_dir, fake_wow, ollama):
    srv, handler = ollama
    model = fake_wow / "Interface" / "AddOns" / "IdiotChat" / "Filter" / "LearnedModel.lua"
    model.parent.mkdir(parents=True, exist_ok=True)
    model.write_text("IdiotFilter_LearnedModel = { old = true }")
    handler.fail = 404                                             # model not pulled
    eng = make_engine(data_dir, fake_wow, f"http://127.0.0.1:{srv.server_port}")
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", CHAT_LINES)
    res = eng.runner.run_modules()["chatfilter"]
    assert not res.ok and "ollama pull" in res.summary, res.summary
    assert model.read_text() == "IdiotFilter_LearnedModel = { old = true }"  # nothing learned: not wiped


def test_chatfilter_splits_slow_batches(data_dir, fake_wow, ollama, monkeypatch):
    from idiot_suite.modules import chatfilter
    srv, handler = ollama
    monkeypatch.setattr(chatfilter, "LLM_TIMEOUT", 0.5)
    handler.slow_over = 5                                   # bigger batches time out
    eng = make_engine(data_dir, fake_wow, f"http://127.0.0.1:{srv.server_port}")
    eng.settings.module("chatfilter")["batch"] = 25
    lines = [f"12/19 20:02:{i:02d}.000  [2. Trade - City] [Seller{i}]: WTS item number {i} cheap" for i in range(12)]
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", lines)
    res = eng.runner.run_modules()["chatfilter"]
    assert res.ok, res.summary
    assert handler.warm and handler.warm[0]["model"] == "phi4-mini"      # the model was loaded first
    sizes = [len(c["messages"][1]["content"].split("TARGETS:\n", 1)[1].splitlines()) for c in handler.calls]
    assert sizes[-3:] == [5, 5, 2], sizes          # halved after each timeout, then all 12 labeled 5 at a time
    from idiot_suite.core.state import ModuleState
    assert ModuleState(str(data_dir), "chatfilter").get("auto_batch") == 5  # remembered for next time


def test_llm_error_reasons(monkeypatch):
    import urllib.error
    from idiot_suite.core import ollama_setup
    from idiot_suite.modules import chatfilter
    from idiot_suite.modules.chatfilter import llm_error_reason
    refused = urllib.error.URLError(ConnectionRefusedError(10061, "refused"))
    monkeypatch.setattr(ollama_setup, "find_ollama", lambda: r"C:\Ollama\ollama.exe")
    assert "isn't running" in llm_error_reason(refused, "m")
    monkeypatch.setattr(ollama_setup, "find_ollama", lambda: None)
    monkeypatch.setattr(chatfilter.os, "name", "nt")
    assert "isn't installed" in llm_error_reason(refused, "m")
    assert "took too long" in llm_error_reason(TimeoutError("timed out"), "m")
    assert "ollama pull phi4-mini" in llm_error_reason(
        urllib.error.HTTPError("u", 404, "Not Found", {}, None), "phi4-mini")


def test_chatfilter_refuses_non_local_ollama(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow, "http://192.168.1.50:11434")
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", CHAT_LINES)
    res = eng.runner.run_modules()
    assert not res["chatfilter"].ok and "not local" in res["chatfilter"].summary


# ---------------------------------------------------------------- Mob Stats
def test_mobstats_end_to_end(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    log = fake_wow / "Logs" / "WoWCombatLog.txt"
    write_lines(log, COMBAT_LINES)
    ms = eng.module("mobstats")
    assert ms.inactive_reason(eng.ctx) == ""          # works with the LLM off
    res = eng.runner.run_modules()
    assert res["mobstats"].ok
    lua = (fake_wow / "Interface" / "AddOns" / "IdiotCombat" / "MobStats" / "MobStatsLearned.lua").read_text()
    assert "[1234]" in lua and "Training Mob" in lua
    assert '[5782] = { name = "Fear", n = 1, d = 1, sc = 32 }' in lua, lua
    assert '[8599] = { name = "Enrage", n = 1, b = 1, sc = 1 }' in lua
    assert '"Thing"' not in lua and '"Attack"' not in lua
    assert "fire = { n = 1, h = 1 }" in lua                     # the totem's hit counted as mine
    data = atomic.read_json(ms.data_path(eng.ctx))
    s = data["mobs"]["1234"]["s"]
    assert s["physical"]["h"] == 1 and s["physical"]["d"] == 1
    assert s["frost"]["n"] == 2 and s["frost"]["r"] == 1
    assert not ms.needs_run(eng.ctx)
    # playing: new lines, but interval not reached
    write_lines(log, COMBAT_LINES[:1])
    assert ms.needs_run(eng.ctx) and not ms.needs_run(eng.ctx, playing=True)


def test_mobstats_log_cleanup_resets_offset(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    eng.settings.module("mobstats")["max_log_mb"] = 0.0001
    log = fake_wow / "Logs" / "WoWCombatLog.txt"
    write_lines(log, COMBAT_LINES * 20)
    eng.runner.run_modules()
    assert not log.exists()
    ms = eng.module("mobstats")
    data = atomic.read_json(ms.data_path(eng.ctx))
    assert data["files"] == {}
    assert "1234" in data["mobs"]


def test_mobstats_reads_forever_session_files(data_dir, fake_wow):
    """WoW Forever starts a new WoWCombatLog-<date>_<time>.txt each session."""
    eng = make_engine(data_dir, fake_wow)
    logs_dir = fake_wow / "Logs"
    a = logs_dir / "WoWCombatLog-121926_194911.txt"
    b = logs_dir / "WoWCombatLog-121926_202228.txt"
    write_lines(a, COMBAT_LINES[:2])
    os.utime(a, (1000, 1000))
    write_lines(b, COMBAT_LINES[2:4])
    ms = eng.module("mobstats")
    assert [os.path.basename(p) for p in ms.log_files(eng.ctx)] == [a.name, b.name]
    res = eng.runner.run_modules()
    assert res["mobstats"].ok and "4 new log lines" in res["mobstats"].summary
    data = atomic.read_json(ms.data_path(eng.ctx))
    assert set(data["files"]) == {a.name, b.name}
    assert not ms.needs_run(eng.ctx)
    write_lines(b, COMBAT_LINES[:1])
    assert ms.needs_run(eng.ctx)
    # combined size over the limit: fully read files go, oldest first, until under it
    eng.runner.run_modules()
    eng.settings.module("mobstats")["max_log_mb"] = (a.stat().st_size + b.stat().st_size - 1) / 1048576
    write_lines(b, COMBAT_LINES[:1])          # b has an unread line now; a is fully read
    eng.runner.run_modules()                  # reads b fully, then deletes the oldest (a)
    assert not a.exists() and b.exists()
    assert set(atomic.read_json(ms.data_path(eng.ctx))["files"]) == {b.name}


def test_mobstats_keeps_old_single_file_offset(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    ms = eng.module("mobstats")
    log = fake_wow / "Logs" / "WoWCombatLog.txt"
    write_lines(log, COMBAT_LINES)
    atomic.write_json(ms.data_path(eng.ctx), {"offset": log.stat().st_size, "mobs": {}, "danger": {}})
    assert not ms.needs_run(eng.ctx)          # old position carried over: nothing new


def test_cleanup_many_waits_for_wow(tmp_path):
    p = tmp_path / "WoWCombatLog-1.txt"
    p.write_bytes(b"x\n" * 100)
    wowproc.set_override(lambda d: True)
    msgs = []
    assert logs.cleanup_many([(str(p), p.stat().st_size)], 0.00001, "", say=msgs.append) == []
    assert p.exists() and "after you close WoW" in msgs[0]


# ---------------------------------------------------------------- runner modes
def test_after_logout_waits_then_runs(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    write_lines(fake_wow / "Logs" / "WoWCombatLog.txt", COMBAT_LINES)
    slept = []
    eng.runner.sleep = slept.append
    running = {"v": True}
    wowproc.set_override(lambda d: running["v"])
    assert eng.runner.step() == {}
    assert eng.runner.state == WAITING
    assert eng.runner.step() == {}
    running["v"] = False
    res = eng.runner.step()
    assert "mobstats" in res and slept == [3]       # settle delay after WoW closed
    assert eng.runner.step() == {}                  # already caught up
    assert eng.runner.state == IDLE


def test_after_logout_runs_at_start_when_closed(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    write_lines(fake_wow / "Logs" / "WoWCombatLog.txt", COMBAT_LINES)
    assert "mobstats" in eng.runner.step()


def test_manual_mode_and_run_now(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    eng.settings.data["run_mode"] = "manual"
    write_lines(fake_wow / "Logs" / "WoWCombatLog.txt", COMBAT_LINES)
    assert eng.runner.step() == {}
    eng.runner.force_next = True
    assert "mobstats" in eng.runner.step()


def test_what_waits_for_wow_to_close_is_not_held_up_by_a_long_run(data_dir, fake_wow):
    import threading
    from idiot_suite.core import wowproc
    eng = make_engine(data_dir, fake_wow)
    eng.settings.data["poll_seconds"] = 2
    running, busy, finish, done = {"v": True}, threading.Event(), threading.Event(), threading.Event()
    wowproc.set_override(lambda d: running["v"])

    class Slow:                                    # like labeling a lot of chat
        id, name, always_watch, run_while_wow_open, llm_part = "mobstats", "Slow", False, True, ""
        inactive_reason = staticmethod(lambda ctx: "")
        needs_run = staticmethod(lambda ctx, playing=False: not busy.is_set())
        state = staticmethod(lambda ctx: ctx.states["mobstats"])

        @staticmethod
        def run(ctx):
            busy.set()
            finish.wait(20)
            return RunResult(True, "ok")

    eng.runner.modules = [Slow]
    eng.runner.when_closed = done.set
    eng.runner.start()
    try:
        assert busy.wait(10) and not done.is_set()
        running["v"] = False
        assert done.wait(10) and not finish.is_set() and eng.runner.when_closed is None
    finally:
        finish.set()
        eng.runner.stop()


def test_disabled_module_is_skipped(data_dir, fake_wow):
    eng = make_engine(data_dir, fake_wow)
    eng.settings.module("mobstats")["enabled"] = False
    eng.settings.module("play")["enabled"] = False  # reads the same log
    write_lines(fake_wow / "Logs" / "WoWCombatLog.txt", COMBAT_LINES)
    assert eng.runner.run_modules(force=True) == {}


# ---------------------------------------------------------------- migration
def test_import_old_companion(tmp_path, data_dir, fake_wow):
    old = tmp_path / "companion"
    (old / "idiot_filter_data").mkdir(parents=True)
    con = sqlite3.connect(old / "idiot_filter_data" / "labels.sqlite")
    con.execute("CREATE TABLE lines (id INTEGER PRIMARY KEY, stamp TEXT, ch TEXT, sender TEXT, msg TEXT, "
                "feats TEXT, label TEXT, topic TEXT, UNIQUE(stamp, sender, msg))")
    con.execute("INSERT INTO lines (stamp, ch, sender, msg, feats, label) VALUES ('a','trade','B','m','[]','useful')")
    con.commit()
    con.close()
    (old / "idiot_filter_data" / "state.json").write_text('{"offset": 1234}')
    (old / "mobstats_data.json").write_text(json.dumps({"offset": 55, "mobs": {"1": {"name": "X", "s": {}}}}))
    (old / "idiot_filter_trainer.py").write_text("# old")
    assert migrate.looks_like_old_companion(str(old))
    assert len(migrate.old_data_summary(str(old))) == 2
    eng = make_engine(data_dir, fake_wow)
    done = migrate.import_old(str(old), eng.ctx.states, say=lambda t: None)
    assert len(done) == 2
    assert eng.ctx.states["chatfilter"].get("offset") == 1234
    assert atomic.read_json(eng.module("mobstats").data_path(eng.ctx))["offset"] == 55  # old format, converted on read
    # never overwrites
    assert migrate.import_old(str(old), eng.ctx.states, say=lambda t: None) == []


# ---------------------------------------------------------------- CLI
def test_cli_set_status_run(data_dir, fake_wow, capsys):
    dd = str(data_dir)
    assert cli_main(["--data-dir", dd, "set", "wow_dir", str(fake_wow.parent)]) == 0
    assert Engine(dd).settings.wow_dir == str(fake_wow)
    assert cli_main(["--data-dir", dd, "set", "modules.mobstats.max_log_mb", "75"]) == 0
    assert Engine(dd).settings.module("mobstats")["max_log_mb"] == 75
    write_lines(fake_wow / "Logs" / "WoWCombatLog.txt", COMBAT_LINES)
    assert cli_main(["--data-dir", dd, "run"]) == 0
    assert cli_main(["--data-dir", dd, "status"]) == 0
    out = capsys.readouterr().out
    assert "Mob Stats: active" in out and "Needs the local LLM" in out


def test_each_part_chooses_when_it_uses_the_llm(data_dir, fake_wow, monkeypatch):
    eng = make_engine(data_dir, fake_wow)
    for name in ("IdiotChat", "IdiotLeveling"):
        (fake_wow / "Interface" / "AddOns" / name).mkdir(exist_ok=True)
    s, ran = eng.settings, []
    s.llm["enabled"] = True
    for m in eng.modules:
        monkeypatch.setattr(m, "needs_run", lambda ctx, playing=False: True)
        monkeypatch.setattr(m, "run", lambda ctx, mid=m.id: ran.append(mid) or RunResult(True, ""))
        monkeypatch.setattr(m, "inactive_reason", lambda ctx, m=m: "off" if m.llm_part and not ctx.llm_for(m.llm_part) else "")
    monkeypatch.setattr(eng.runner, "wow_running", lambda: True)

    def step(mode, **parts):
        s.data["run_mode"], s.llm["parts"] = mode, parts
        ran.clear()
        eng.runner.step()
        return set(ran)
    # nothing chosen: as it was before there was a choice
    assert "chatfilter" not in step("after_logout") and "guide" in step("after_logout")
    assert {"chatfilter", "guide", "mobstats"} <= step("while_playing")
    # everything but the quests, and the other way round
    got = step("while_playing", guide="logout")
    assert "guide" not in got and "chatfilter" in got
    got = step("after_logout", chat="play", guide="off")
    assert "chatfilter" in got and "guide" not in got and "mobstats" not in got
    got = step("while_playing", chat="logout", guide="play")
    assert "chatfilter" not in got and {"guide", "mobstats"} <= got
    assert step("manual", chat="play", guide="play") == set()
    # WoW closed: everything but what is off
    monkeypatch.setattr(eng.runner, "wow_running", lambda: False)
    got = step("while_playing", chat="logout", guide="off")
    assert "chatfilter" in got and "guide" not in got
    # nonsense in the file falls back
    for bad in ({"chat": "sometimes"}, "x", None, {"gear": "play"}):
        s.llm["parts"] = bad
        assert (s.llm_when("chat"), s.llm_when("guide"), s.llm_when("gear")) == ("play", "play", "ask")
