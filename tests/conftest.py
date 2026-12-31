import http.server
import json
import os
import sys
import threading

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from idiot_suite.core import wowproc  # noqa: E402

CHAT_LINES = [
    "12/19 20:01:02.123  [2. Trade - City] [Bob]: WTS Enchanting Fiery Weapon 5g your mats",
    "12/19 20:01:03.000  [1. General - Orgrimmar] [Cow]: moo",
    "12/19 20:01:04.000  [1. General - Orgrimmar] [Troll]: you are so bad lol uninstall",
    "12/19 20:01:05.000  [Guild] [Friend]: hi guild",
    "12/19 20:01:06.000  [2. Trade - City] [Ann]: WTB port to UC",
]

ME = "Player-1-0000AAAA"


def combat_line(ev, rest, t="20:01:02.123"):
    return f'12/19/2026 {t}-6  {ev},{ME},"Me",0x511,0x0,{rest}'


MOB = 'Creature-0-1-2-3-1234-0000ABCD,"Training Mob",0xa48,0x0'
MOB_SRC = 'Creature-0-1-2-3-1234-0000ABCD,"Training Mob",0xa48,0x0'
ME_DST = 'Player-1-0000AAAA,"Me",0x511,0x0'


def mob_line(ev, rest, t="20:01:06.000"):
    return f"12/19/2026 {t}-6  {ev},{MOB_SRC},{rest}"


COMBAT_LINES = [
    combat_line("SWING_DAMAGE", f"{MOB},100,0,1,nil,nil,nil,nil,nil"),
    combat_line("SWING_MISSED", f"{MOB},DODGE,nil"),
    combat_line("SPELL_DAMAGE", f'{MOB},116,"Frostbolt",0x10,200,0,16,0,0,0,nil,nil,nil,nil'),
    combat_line("SPELL_MISSED", f'{MOB},116,"Frostbolt",0x10,RESIST,nil', t="20:01:05.000"),
    # the mob casts Fear on me: cast start, success and the debuff are one use
    mob_line("SPELL_CAST_START", '0000000000000000,nil,0x80000000,0x80000000,5782,"Fear",0x20'),
    mob_line("SPELL_CAST_SUCCESS", f'{ME_DST},5782,"Fear",0x20', t="20:01:07.500"),
    mob_line("SPELL_AURA_APPLIED", f'{ME_DST},5782,"Fear",0x20,DEBUFF', t="20:01:07.500"),
    # and enrages itself
    mob_line("SPELL_AURA_APPLIED", f'{MOB_SRC},8599,"Enrage",0x1,BUFF', t="20:01:09.000"),
    # my Searing Totem (a friendly "Creature") hitting the mob counts toward resists, not as a mob ability
    combat_line("SPELL_DAMAGE", f'{MOB},3606,"Attack",0x4,20,0,4,0,0,0,nil,nil,nil,nil', t="20:01:09.500").replace(
        f'{ME},"Me",0x511', 'Creature-0-1-2-3-2523-0000EEEE,"Searing Totem",0x2111'),
    # another mob's debuff on a different mob is ignored
    mob_line("SPELL_AURA_APPLIED", 'Creature-0-1-2-3-999-0000FFFF,"Other",0xa48,0x0,1,"Thing",0x1,DEBUFF', t="20:01:10.000"),
]


@pytest.fixture
def fake_wow(tmp_path):
    wow = tmp_path / "World of Warcraft" / "_forever_"
    for a in ("IdiotChat/Filter", "IdiotChat/Notes", "IdiotCombat/MobStats"):
        (wow / "Interface" / "AddOns" / a).mkdir(parents=True)
    (wow / "Logs").mkdir(parents=True)
    (wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables").mkdir(parents=True)
    (wow / "WTF" / "Account" / "SavedVariables").mkdir(parents=True)
    return wow


@pytest.fixture
def data_dir(tmp_path):
    d = tmp_path / "appdata"
    d.mkdir()
    return d


@pytest.fixture(autouse=True)
def wow_closed():
    wowproc.set_override(lambda wow_dir: False)
    yield
    wowproc.set_override(None)


class _Ollama(http.server.BaseHTTPRequestHandler):
    calls = []
    warm = []
    fail = False
    slow_over = 0  # batches with more lines than this take too long

    def log_message(self, *a):
        pass

    def do_GET(self):
        if self.path == "/api/tags":
            body = json.dumps({"models": [{"name": "phi4-mini:latest"}, {"name": "ministral-3:3b"}]}).encode()
            self.send_response(200)
            self.end_headers()
            self.wfile.write(body)
        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        req = json.loads(self.rfile.read(n))
        if self.path == "/api/generate":  # loading the model
            _Ollama.warm.append(req)
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b'{"done": true}')
            return
        _Ollama.calls.append(req)
        if self.path == "/api/pull":
            self.send_response(200)
            self.end_headers()
            for msg in ({"status": "pulling manifest"}, {"status": "downloading", "total": 2 << 20, "completed": 1 << 20},
                        {"status": "verifying sha256 digest"}, {"status": "success"}):
                self.wfile.write((json.dumps(msg) + "\n").encode())
            return
        if _Ollama.fail:
            self.send_response(_Ollama.fail if isinstance(_Ollama.fail, int) and _Ollama.fail > 1 else 500)
            self.end_headers()
            return
        targets = req["messages"][1]["content"].split("TARGETS:\n", 1)[1].splitlines()
        if _Ollama.slow_over and len(targets) > _Ollama.slow_over:
            import time
            time.sleep(1.5)
        labels = []
        for i, t in enumerate(targets):
            low = t.lower()
            lab = "meme" if "moo" in low else "troll" if "uninstall" in low else "useful"
            labels.append({"i": i + 1, "label": lab, "topic": "none"})
        body = json.dumps({"message": {"content": json.dumps({"labels": labels})}}).encode()
        self.send_response(200)
        self.end_headers()
        self.wfile.write(body)


@pytest.fixture
def ollama():
    _Ollama.calls = []
    _Ollama.warm = []
    _Ollama.fail = False
    _Ollama.slow_over = 0
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _Ollama)
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    yield srv, _Ollama
    srv.shutdown()


def write_lines(path, lines, mode="a"):
    with open(path, mode, encoding="utf-8", newline="\n") as f:
        for ln in lines:
            f.write(ln + "\n")
