"""The LLM settles what Idiot Filter flagged, with the conversation around it and the player's own decisions."""
import json
import sqlite3
import time

import pytest

from conftest import write_lines
from idiot_suite.modules import chatfilter
from idiot_suite.vendor import trainer_core as T
from test_engine import make_engine

NOW = time.mktime((2026, 12, 19, 20, 10, 0, 0, 0, -1))


def lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(int(v))
    if isinstance(v, str):
        return T.lua_str(v)
    if isinstance(v, dict):
        return "{" + ",".join(f"[{lua(k)}]={lua(x)}" for k, x in v.items()) + "}"
    return "{" + ",".join(lua(x) for x in v) + "}"


def item(n, msg, action="dim", sender="Cow Bell", ch="general", dt=0, **kw):
    return {"n": n, "t": NOW + dt, "msg": msg, "action": action, "sender": sender, "ch": ch,
            "reasons": [["w:x", 1]], **kw}


def save_addon(wow, history, known=None):
    known = {T.text_key(m): {"cls": c, "t": 5, "msg": m} for m, c in (known or {}).items()}
    p = wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables" / "IdiotFilter.lua"
    p.write_text("IdiotFilterDB = " + lua({"history": history, "known": known}), encoding="utf-8")


def read_model(wow):
    text = (wow / "Interface" / "AddOns" / "IdiotFilter" / "LearnedModel.lua").read_text(encoding="utf-8")
    r = T.LuaReader(text)
    r.i = text.index("{", text.index("IdiotFilter_LearnedModel"))
    return r.value()


@pytest.fixture
def llm(monkeypatch):
    """A stand-in LLM. rules: word -> decision for reviews; labels follow the word too."""
    class Fake:
        prompts, rules, skip = [], {}, set()

        def __call__(self, system, user, *a):
            self.prompts.append((system, user))
            if system == T.REVIEW_PROMPT:
                line = next(x for x in user.splitlines() if x.startswith(">>>"))
                return {"does": "x", "decision": next((v for w, v in self.rules.items() if w in line), "unsure")}
            out = []
            for i, line in enumerate(user.split("TARGETS:\n")[1].splitlines()):
                if any(w in line for w in self.skip) and len(self.prompts) == 1:
                    continue
                out.append({"i": i + 1, "label": "meme" if "moo" in line else "useful", "topic": "none"})
            return {"labels": out}

        def reviews(self):
            return [u for s, u in self.prompts if s == T.REVIEW_PROMPT]
    f = Fake()
    f.prompts, f.rules, f.skip = [], {}, set()
    monkeypatch.setattr(T, "ask", f)
    monkeypatch.setattr(chatfilter, "warm_up", lambda *a: None)
    return f


def run(data_dir, wow):
    eng = make_engine(data_dir, wow, "http://127.0.0.1:1")
    return eng, eng.runner.run_modules(force=True)["chatfilter"]


def test_text_key_matches_the_addon():  # same cases as addon-tests/idiotfilter/v14_tests.lua
    for msg, want in [("Moooooo!!", "moo"), ("WTS Portals 5g, don't wait", "wts portals #g dont wait"),
                      ("|cff0070dd|Hitem:1:2|h[Some Sword]|h|r pls", "itemlink pls"), ("anal [Some Sword]", "anal itemlink"),
                      ("  A  <Guild Tag>\tB ", "a guild tag b"), ("привет  Мир", "привет Мир"), ("123 !!", None), ("", None),
                      ("aaaaaaab {star} c", "aab c"), ("[Some Sword] 5!", None)]:
        assert T.text_key(msg) == want, msg


def test_flagged_messages_are_settled_with_their_conversation(data_dir, fake_wow, llm):
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", [
        "12/19 20:09:50.000  [1. General - Orgrimmar] [Ann Lee]: who drops the bell",
        "12/19 20:09:55.000  [2. Trade - City] [Bob Ray]: WTS bread",
        "12/19 20:10:00.000  [1. General - Orgrimmar] [Cow Bell]: the big cow obviously",
        "12/19 20:10:05.000  [1. General - Orgrimmar] [Ann Lee]: ty that worked",
        "12/19 23:10:05.000  [1. General - Orgrimmar] [Late Guy]: hours later",
    ])
    save_addon(fake_wow, [
        item(1, "the big cow obviously"), item(2, "moo moo", dt=60), item(3, "Moo moo!", dt=90), item(4, "hmm what", dt=95),
        item(5, "you said no", known=True), item(6, "ruled", "hide", reasons=[["rule:always", 0, "x"]]),
        item(7, "vote stuff", topic="politics"), item(8, "join us", "hide", ch="whisper"), item(9, "old", settled=True),
        item(10, "looks normal", "pass"),
    ], known={"you said no": "junk"})
    llm.rules = {"big cow": "fine", "oo moo": "junk", "hmm": "unsure"}
    eng, res = run(data_dir, fake_wow)
    assert res.ok and "Settled 4 flagged messages, 1 left for you" in res.summary, res.summary
    model = read_model(fake_wow)
    t = lambda n, dt=0: f"{n}:{int(NOW + dt)}"
    assert model["reviews"] == {t(1): "fine", t(2, 60): "junk", t(3, 90): "junk", t(4, 95): "unsure", t(5): "junk"}
    assert model["known"] == []  # one or two answers don't settle the words for good
    # the model saw the conversation: same channel, both sides, nothing from hours later, and your decisions
    block = next(u for u in llm.reviews() if ">>> 20:10 [general] Cow Bell: the big cow" in u)
    assert block.index("who drops the bell") < block.index(">>>") < block.index("ty that worked")
    assert "WTS bread" not in block and "hours later" not in block
    assert '"you said no" -> junk' in block
    assert not any(">>> 20:10 [general] Cow Bell: you said no" in u for u in llm.reviews())  # yours: not asked
    # nothing is asked twice
    n = len(llm.reviews())
    run(data_dir, fake_wow)
    assert len(llm.reviews()) == n


def test_review_can_be_turned_off(data_dir, fake_wow, llm):
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", ["12/19 20:10:00.000  [1. General - X] [Cow Bell]: moo"])
    save_addon(fake_wow, [item(1, "moo")])
    eng = make_engine(data_dir, fake_wow, "http://127.0.0.1:1")
    eng.settings.module("chatfilter")["review"] = False
    assert eng.runner.run_modules()["chatfilter"].ok
    assert not llm.reviews() and "reviews" not in read_model(fake_wow)


def test_labels_see_one_channel_at_a_time_across_runs(data_dir, fake_wow, llm):
    log = fake_wow / "Logs" / "WoWChatLog.txt"
    write_lines(log, ["12/19 20:00:00.000  [1. General - X] [Ann Lee]: first question",
                      "12/19 20:00:01.000  [2. Trade - City] [Bob Ray]: WTS bread"])
    run(data_dir, fake_wow)
    llm.prompts.clear()
    write_lines(log, ["12/19 20:00:09.000  [1. General - X] [Cid Fox]: an answer"])
    run(data_dir, fake_wow)
    user = llm.prompts[0][1]
    assert "20:00 [general] Ann Lee: first question" in user.split("TARGETS:")[0] and "bread" not in user


def test_skipped_lines_are_asked_again(data_dir, fake_wow, llm):
    llm.skip = {"second"}
    write_lines(fake_wow / "Logs" / "WoWChatLog.txt", [
        "12/19 20:00:00.000  [1. General - X] [Ann Lee]: first", "12/19 20:00:01.000  [1. General - X] [Bob Ray]: second"])
    eng, res = run(data_dir, fake_wow)
    con = sqlite3.connect(eng.module("chatfilter").db_path(eng.ctx))
    assert dict(con.execute("SELECT msg, label FROM lines")) == {"first": "useful", "second": "useful"}


def test_known_texts_need_agreement(tmp_path):
    con = chatfilter.open_db(str(tmp_path / "x.sqlite"))
    rows = [("moo", "meme"), ("Moo!", "meme"), ("moo", "meme"), ("just twice", "meme"), ("just twice", "meme"), ("nice day", "useful"), ("nice day", "troll"), ("once", "meme"),
            ("bad player", "troll"), ("bad player", "troll"), ("wts gold", "spam"), ("wts gold", "spam"),
            ("where is it", "useful"), ("where is it", "useful"), ("mine", "meme"), ("mine", "meme"), ("mine", "meme"), ("no", "useful"), ("no", "useful")]
    for i, (msg, label) in enumerate(rows):
        con.execute("INSERT INTO lines (stamp, ch, sender, msg, feats, label) VALUES (?,?,?,?,?,?)",
                    (str(i), "general", "x", msg, json.dumps(sorted(T.prepare(msg))), label))
    for i, (k, d) in enumerate([("no", "junk"), ("hey", "fine"), ("hey", "fine"), ("ho", "junk"), ("ho", "junk")]):
        con.execute("INSERT INTO reviews (item, k, decision) VALUES (?,?,?)", (str(i), k, d))
    yours = {"mine": ("fine", 1, "mine")}
    assert T.known_texts(con, yours) == {"moo": "junk", "where is it": "fine", "hey": "fine"}
    assert T.known_texts(con, yours, use_reviews=False) == {"moo": "junk", "where is it": "fine", "no": "fine"}
    junk, *_ = T.train(con, "skip", 100, yours)
    assert "w:moo" in junk and "w:mine" not in junk  # your decision isn't argued with


def test_conversation_across_new_year():
    now = chatfilter.timegm((2027, 1, 1, 0, 5, 0))
    late = chatfilter.stamp_seconds("12/31 23:59:50.000", now)
    early = chatfilter.stamp_seconds("1/1 00:00:10.000", now)
    assert early - late == 20 and late < now


def test_old_default_batch_moves_to_10_once(data_dir):
    from idiot_suite.core.settings import Settings
    s = Settings(str(data_dir))
    s.module("chatfilter")["batch"] = 25  # chosen by the player after the move
    s.save()
    assert Settings(str(data_dir)).module("chatfilter")["batch"] == 25
    s.data.pop("batch_10_done")
    s.save()
    assert Settings(str(data_dir)).module("chatfilter")["batch"] == 10


def test_rules_around_the_llm(monkeypatch):
    def chat(msg, *others):
        line = lambda who, m: {"stamp": "12/19 20:10:00", "ch": "general", "sender": who, "msg": m}
        return {"line": line("Me", msg), "before": [line(f"P{i}", m) for i, m in enumerate(others)], "after": []}
    asked = []
    monkeypatch.setattr(T, "llm_review", lambda item, *a: asked.append(item) or "junk")
    assert T.settle(chat("ooga booga", "Ooga booga!", "ooga booga"), "m", "u") == "junk" and not asked  # counted
    T.settle(chat("no", "no", "no", "no"), "m", "u")  # could be answers: the LLM reads the conversation
    assert len(asked) == 1
    assert T.settle(chat("LFM Deadmines need healer", "moo"), "m", "u") == "unsure"  # never junk on the LLM's word
