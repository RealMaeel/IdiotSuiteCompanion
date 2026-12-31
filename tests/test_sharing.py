"""Sharing between the player's own computers: two companions, two WoW folders and one synced folder."""
import gzip
import json
import os
import shutil
import subprocess
import time

import pytest

from conftest import COMBAT_LINES, write_lines
from idiot_suite.core import atomic, choices, sharing
from idiot_suite.modules.mobstats import shared_mobs
from idiot_suite.modules.play import VERSION as PLAY_VERSION
from idiot_suite.modules.shared import folder_problem, read_saved
from idiot_suite.vendor import trainer_core as T
from test_engine import make_engine

LUA = shutil.which("lua5.3") or shutil.which("texlua") or shutil.which("lua")
REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
START = time.time() - 50000
needs_lua = pytest.mark.skipif(not LUA, reason="needs Lua")


class PC:
    def __init__(self, base, name, drive):
        self.wow = base / name / "_forever_"
        for a in ("IdiotChat/Filter", "IdiotChat/Notes", "IdiotCombat/MobStats"):
            (self.wow / "Interface" / "AddOns" / a).mkdir(parents=True)
        (self.wow / "Logs").mkdir()
        self.saved = self.wow / "WTF" / "Account" / "TESTACCT" / "SavedVariables"
        self.saved.mkdir(parents=True)
        self.data = base / name / "data"
        self.data.mkdir()
        self.name, self.drive = name, drive
        self.open()

    def open(self):
        """Start the companion (again)."""
        self.eng = make_engine(self.data, self.wow)
        self.sharing = self.eng.ctx.sharing

    def share(self, joined):
        self.eng.settings.data["sharing"] = {"folder": str(self.drive)}
        self.eng.settings.save()
        self.sharing.me.update(name=self.name, joined=joined)
        atomic.write_json(str(self.data / "sharing" / "this-computer.json"), self.sharing.me)

    def sync(self):
        return self.eng.runner.run_modules()

    def play(self, at, code=""):
        """Log in, do something, log out."""
        r = subprocess.run([LUA, "addon-tests/chat/play_session.lua", str(self.wow), str(int(at)), code],
                           cwd=REPO, capture_output=True, text=True)
        assert r.returncode == 0, r.stderr
        for f in self.saved.iterdir():
            os.utime(f, (at, at))

    def filter(self):
        return read_saved(str(self.saved / "IdiotChat.lua"), "IdiotFilterDB")

    def notes(self):
        return read_saved(str(self.saved / "IdiotChat.lua"), "IdiotFilterNotesDB")

    def items(self):
        return {**choices.filter_items(self.filter()), **{"n:" + k: v for k, v in choices.notes_items(self.notes()).items()}}

    def synced(self, part="Filter"):
        p = self.wow / "Interface" / "AddOns" / "IdiotChat" / part / "Synced.lua"
        return p.read_text(encoding="utf-8") if p.exists() else ""


@pytest.fixture
def pcs(tmp_path):
    drive = tmp_path / "My Drive"
    drive.mkdir()
    return PC(tmp_path, "desktop", drive), PC(tmp_path, "laptop", drive)


@needs_lua
def test_two_computers_end_up_the_same(pcs):
    a, b = pcs
    a.play(START, 'ns.Remember("Moo moo cow", "junk"); ns.AddRule("always", "buy gold"); ns.AddRule("never", "arena")'
                  'ns.db.settings.threshold = 0.9; ns.db.topics.sports.enabled = true; ns.Topics.Create("Pets")'
                  'notes.SetEntry("Bob Stone", "avoid", "ninja \\"looter\\""); notes.AddCategory("Healer", "good")')
    b.play(START + 10, 'ns.Remember("nice bread", "fine"); ns.AddRule("always", "free mount")'
                       'notes.SetEntry("Ann Lee", "friend", "")')
    a.share(START + 100)
    b.share(START + 200)
    a.sync(), b.sync(), a.sync()
    # the laptop's plain default settings don't undo what was set on the desktop
    a.play(START + 1000), b.play(START + 1000)
    assert a.items() == b.items()
    db = b.filter()
    assert sorted(v["cls"] for v in db["known"].values()) == ["fine", "junk"]
    assert sorted(db["rules"]["always"]) == ["buy gold", "free mount"] and db["rules"]["never"] == ["arena"]
    assert db["settings"]["threshold"] == 0.9 and db["topics"]["sports"]["enabled"] and "pets" in db["topics"]
    n = b.notes()
    assert set(n["players"]) == {"bob stone", "ann lee"} and "healer" in n["categories"]
    assert n["players"]["bob stone"]["note"] == 'ninja "looter"'
    # nothing left to do, and it stays quiet
    a.sync(), b.sync(), a.sync(), b.sync()
    before = {f.name: f.stat().st_mtime_ns for f in (a.drive / sharing.FOLDER).iterdir()}
    assert a.sync() == {} and b.sync() == {} and "kind" not in a.synced() + b.synced()
    assert before == {f.name: f.stat().st_mtime_ns for f in (a.drive / sharing.FOLDER).iterdir()}
    assert list((b.data / "sharing").glob("backup *"))  # the laptop's own choices from before


@pytest.fixture
def joined(pcs):
    a, b = pcs
    a.play(START, 'ns.Remember("Moo moo cow", "junk"); ns.AddRule("always", "buy gold"); '
                  'notes.SetEntry("Bob Stone", "avoid", "x"); notes.SetEntry("Ann Lee", "friend", "y")')
    b.play(START)
    a.share(START + 1), b.share(START + 2)
    a.sync(), b.sync()
    a.play(START + 100), b.play(START + 100)
    a.sync(), b.sync(), a.sync()
    assert a.items() == b.items()
    return a, b


@needs_lua
def test_changes_and_removals_travel(joined):
    a, b = joined
    b.play(START + 1000, 'ns.RemoveRule("always", "buy gold"); notes.RemoveEntry("ann lee"); '
                         'notes.SetEntry("Bob Stone", "trusted", "was a misunderstanding")')
    b.sync(), a.sync()
    a.play(START + 2000)
    assert a.filter()["rules"]["always"] == [] and set(a.notes()["players"]) == {"bob stone"}
    assert a.notes()["players"]["bob stone"]["tag"] == "trusted"
    # nothing comes back
    a.sync(), b.sync()
    b.play(START + 3000)
    assert a.items() == b.items() and "ann lee" not in b.notes()["players"]


@needs_lua
def test_the_newest_change_wins_whatever_syncs_first(joined):
    a, b = joined
    a.play(START + 1000, 'ns.db.settings.throttleMinutes = 7')   # older, but synced last
    b.play(START + 2000, 'ns.db.settings.throttleMinutes = 9')
    b.sync(), a.sync(), b.sync()
    a.play(START + 3000), b.play(START + 3000)
    assert a.filter()["settings"]["throttleMinutes"] == b.filter()["settings"]["throttleMinutes"] == 9


@needs_lua
def test_a_change_waiting_to_load_never_beats_one_made_here(joined):
    a, b = joined
    a.play(START + 1000, 'ns.db.settings.throttleMinutes = 7')
    a.sync(), b.sync()
    assert "throttleMinutes" in b.synced()
    # undone in the very session that loaded it: that is a new choice
    b.play(START + 2000, 'assert(ns.db.settings.throttleMinutes == 7); ns.db.settings.throttleMinutes = 5')
    b.sync(), a.sync()
    a.play(START + 3000)
    assert a.filter()["settings"]["throttleMinutes"] == 5


@needs_lua
def test_a_fresh_or_wiped_game_folder_removes_nothing_elsewhere(joined):
    a, b = joined
    shutil.rmtree(b.saved)
    b.saved.mkdir()
    b.sync(), a.sync()                  # no saved data at all
    b.play(START + 5000)                # the addon starts over with its defaults
    b.sync(), a.sync()
    assert "kind" not in a.synced() + a.synced("Notes")
    b.play(START + 6000)
    a.play(START + 6000)
    assert a.items() == b.items() and "bob stone" in b.notes()["players"] and b.filter()["known"]


@needs_lua
def test_undoing_a_loaded_change_counts_even_when_more_arrived_meanwhile(joined):
    a, b = joined
    a.play(START + 1000, 'ns.db.settings.throttleMinutes = 7')
    a.sync(), b.sync()
    old = {f: (f.read_bytes(), f.stat().st_mtime) for f in b.saved.iterdir()}
    b.play(START + 2000, 'ns.db.settings.throttleMinutes = 5')
    new = {f: (f.read_bytes(), f.stat().st_mtime) for f in b.saved.iterdir()}

    def on_disk(files):
        for f, (data, at) in files.items():
            f.write_bytes(data)
            os.utime(f, (at, at))
    on_disk(old)     # during that session the game hasn't saved yet, and a second change comes in
    first = b.synced()
    a.play(START + 1500, 'ns.db.settings.threshold = 0.8')
    a.sync(), b.sync()
    assert b.synced() != first and "threshold" in b.synced()
    on_disk(new)     # logout
    b.sync(), a.sync()
    a.play(START + 3000), b.play(START + 3000)
    assert a.filter()["settings"]["throttleMinutes"] == b.filter()["settings"]["throttleMinutes"] == 5
    assert b.filter()["settings"]["threshold"] == 0.8


@needs_lua
def test_a_part_added_later_on_the_first_pc_does_not_bring_its_defaults(pcs):
    a, b = pcs
    a.play(START), b.play(START, 'notes.db.settings.plateBig = false')
    saved = a.saved / "IdiotChat.lua"
    text = saved.read_text(encoding="utf-8")
    saved.write_text(text[:text.index("\nIdiotFilterNotesDB = ")], encoding="utf-8")
    a.share(START + 1), b.share(START + 2)
    a.sync(), b.sync(), a.sync()
    assert "play once on this PC" in a.eng.module("sharing").note(a.eng.ctx)
    a.play(START + 1000)
    a.sync(), b.sync()
    a.play(START + 2000), b.play(START + 2000)
    assert a.notes()["settings"]["plateBig"] is b.notes()["settings"]["plateBig"] is False


@needs_lua
def test_another_account_on_the_same_pc_is_left_alone(joined):
    a, b = joined
    a.play(START + 1000, 'notes.SetEntry("New One", "friend", "")')
    a.sync(), b.sync()
    for f in b.saved.iterdir():
        f.unlink()
    b.play(START + 2000)  # someone else's fresh saved data
    assert "players" in b.notes() and not b.notes()["players"]


ANSWER = ('local it = { n = 1, t = time(), sender = "Some One", ch = "general", msg = "purple cow parade", action = "dim", '
          'score = 90, reasons = { { "w:x", 1 } } } table.insert(ns.db.history, it) ns.ConfirmJunk(it)')


@needs_lua
def test_answers_teach_the_other_computer_without_any_llm(joined):
    a, b = joined
    a.play(START + 1000, ANSWER)
    a.play(START + 1100, "ns.db.known = {}; wipe(ns.db.history)")  # answered long ago: only the words are left
    a.sync()
    assert "chatfilter" in b.sync() and "chatfilter" not in a.sync()
    assert model(b)["junk"]["w:purple"] == 3 and model(b)["nJunk"] == 3
    # not counted twice after a round trip, and both computers' answers add up
    b.play(START + 2000, ANSWER)
    for _ in range(3):
        a.sync(), b.sync()
    assert model(a)["junk"]["w:purple"] == model(b)["junk"]["w:purple"] == 3
    # a wiped game folder loses nothing, here or there
    shutil.rmtree(a.saved)
    a.saved.mkdir()
    a.play(START + 3000)
    for _ in range(3):
        a.sync(), b.sync()
    assert model(b)["junk"]["w:purple"] == 3
    a.eng.runner.run_modules(force=True)
    assert model(a)["junk"]["w:purple"] == 6
    # Reset learning there takes its share back out
    b.play(START + 4000, "ns.Model.ResetLearning()")
    b.sync(), a.sync()
    assert model(a)["junk"]["w:purple"] == 3


def test_a_file_the_sync_app_holds_is_read_later(pcs, monkeypatch):
    a, b = pcs
    write_lines(a.wow / "Logs" / "WoWCombatLog-121926_200000.txt", COMBAT_LINES)
    a.share(1), b.share(2)
    a.sync(), a.sync()
    real = gzip.open

    def busy(*args, **kw):
        raise PermissionError("in use")
    monkeypatch.setattr(gzip, "open", busy)
    assert b.sharing.pull() is False
    monkeypatch.setattr(gzip, "open", real)
    assert b.sharing.pull() is True


@needs_lua
def test_reset_learning_clears_decisions_everywhere(joined):
    a, b = joined
    a.play(START + 1000, "ns.Model.ResetLearning()")
    a.sync(), b.sync()
    b.play(START + 2000)
    assert not b.filter()["known"]


@needs_lua
def test_the_addon_making_room_is_not_a_removal(joined):
    a, b = joined
    a.play(START + 1000, 'local L = { "a", "e", "i", "o", "u", "y", "ba", "be", "bi", "bo" } '
                         'for _, x in ipairs(L) do for _, y in ipairs(L) do for _, z in ipairs(L) do '
                         'wall = wall + 1; ns.Remember(x .. " " .. y .. " " .. z .. " zz", "junk") end end end')
    assert len(a.filter()["known"]) == 1000 and "moo moo cow" not in a.filter()["known"]
    a.sync(), b.sync()
    b.play(START + 3000)
    table = choices.load(b.sharing).table["filter"]
    assert table["known|moo moo cow"][0] and len(b.filter()["known"]) == 1000
    b.sync(), a.sync()
    assert "kind" not in a.synced() + b.synced()


def model(pc):
    text = (pc.wow / "Interface" / "AddOns" / "IdiotChat" / "Filter" / "LearnedModel.lua").read_text(encoding="utf-8")
    r = T.LuaReader(text)
    r.i = text.index("{", text.index("IdiotFilter_LearnedModel"))
    return r.value()


def learn(pc, rows):
    from idiot_suite.modules.chatfilter import open_db
    con = open_db(pc.eng.module("chatfilter").db_path(pc.eng.ctx))
    for i, (msg, label) in enumerate(rows):
        con.execute("INSERT INTO lines (stamp, ch, sender, msg, feats, label) VALUES (?,?,?,?,?,?)",
                    (str(i), "general", "Secret Sender", msg, json.dumps(sorted(T.prepare(msg))), label))
    con.commit()
    con.close()


def test_a_computer_without_the_llm_uses_what_the_other_learned(pcs):
    a, b = pcs
    learn(a, [("moo cow says moo", "meme")] * 3 + [("anyone for deadmines", "useful")] * 2)
    a.share(1), b.share(2)
    assert "LLM" in b.eng.module("chatfilter").inactive_reason(b.eng.ctx)
    a.eng.settings.llm.update(enabled=True, url="http://127.0.0.1:1")
    assert a.sync()["chatfilter"].ok
    res = b.sync()["chatfilter"]
    assert res.ok, res.summary
    ma, mb = model(a), model(b)
    assert mb["junk"]["w:moo"] == ma["junk"]["w:moo"] == 3 and mb["nJunk"] == 3
    assert mb["known"] == {"moo cow says moo": "junk", "anyone for deadmines": "fine"}
    # the counts don't grow by going back and forth, and no sender or chat log leaves the PC
    for _ in range(3):
        a.sync(), b.sync()
    assert a.sync() == {} and model(a)["junk"]["w:moo"] == 3
    shared = b"".join(gzip.decompress(f.read_bytes()) for f in (a.drive / sharing.FOLDER).iterdir())
    assert b"Secret" not in shared
    # both learned: added up
    learn(b, [("moo cow says moo", "meme")])
    b.eng.settings.llm.update(enabled=True, url="http://127.0.0.1:1")
    b.eng.runner.run_modules(force=True, only={"chatfilter"})
    a.sync()
    assert model(a)["junk"]["w:moo"] == model(b)["junk"]["w:moo"] == 4


def mobs(pc):
    return (pc.wow / "Interface" / "AddOns" / "IdiotCombat" / "MobStats" / "MobStatsLearned.lua").read_text(encoding="utf-8")


def test_counts_are_added_once(pcs):
    a, b = pcs
    write_lines(a.wow / "Logs" / "WoWCombatLog-121926_200000.txt", COMBAT_LINES)
    a.sync()
    alone = mobs(a)
    write_lines(b.wow / "Logs" / "WoWCombatLog-121926_210000.txt", COMBAT_LINES)
    a.share(1), b.share(2)
    for _ in range(4):
        a.sync(), b.sync()
    assert "n = 2" in alone and "n = 4" not in alone
    for pc in (a, b):
        physical = mobs(pc).split("physical = { ")[1].split(" }")[0]
        assert sorted(physical.split(", ")) == ["d = 2", "h = 2", "n = 4"]
    # each only ever sends its own, and the app's own data stays its own
    own = atomic.read_json(a.eng.module("mobstats").data_path(a.eng.ctx))
    assert own["mobs"]["1234"]["s"]["physical"]["n"] == 2
    # turning it off, or losing the folder, keeps what was learned
    shutil.rmtree(a.drive)
    a.open()
    a.eng.runner.run_modules(force=True, only={"mobstats"})
    assert "n = 4" in mobs(a)
    a.eng.settings.data["sharing"] = {"folder": ""}
    a.eng.runner.run_modules(force=True, only={"mobstats"})
    assert "n = 4" in mobs(a) and not a.drive.exists()


def test_play_tips_comments_and_counts(pcs):
    a, b = pcs
    guid, note = "Player-1-0000AAAA", {"title": "T", "text": "on purpose", "action": "hide", "spell": ""}
    for pc, day in ((a, "2026-12-20"), (b, "2026-12-21")):
        atomic.write_json(pc.eng.module("play").data_path(pc.eng.ctx), {"version": PLAY_VERSION, "chars": {
            guid: {"name": "Me", "days": {day: {"cast": {"Fireball": 5}, "failed": {"Fireball": {"Interrupted": 1}}}}}}})
    pa, pb = a.eng.module("play"), b.eng.module("play")
    pa.set_note(a.eng.ctx, guid, "mana", **{k: note[k] for k in ("title", "text", "action", "spell")})
    pb.hide(b.eng.ctx, guid, "range")
    a.share(1), b.share(2)
    for _ in range(3):
        a.sync(), b.sync()
    for pc, p in ((a, pa), (b, pb)):
        assert p.totals(pc.eng.ctx, guid)["cast"]["Fireball"] == 10
        assert p.notes(pc.eng.ctx, guid) == {"mana": note} and pc.eng.ctx.states["play"].get("hidden") == {guid: ["range"]}
    pb.remove_note(b.eng.ctx, guid, "mana")
    pa.unhide_all(a.eng.ctx, guid)
    b.sync(), a.sync(), b.sync()
    for pc, p in ((a, pa), (b, pb)):
        assert not p.notes(pc.eng.ctx, guid) and not pc.eng.ctx.states["play"].get("hidden")


def test_the_scheduler_picks_up_a_late_sync_and_a_missing_drive(pcs):
    a, b = pcs
    write_lines(a.wow / "Logs" / "WoWCombatLog-121926_200000.txt", COMBAT_LINES)
    a.share(1), b.share(2)
    b.eng.runner.step()
    assert b.eng.runner.step() == {}
    away = a.drive.with_name("unmounted")
    a.drive.rename(away)                     # Google Drive isn't running yet
    a.eng.runner.step()
    assert not a.drive.exists() and "isn't there" in a.eng.module("sharing").note(a.eng.ctx)
    away.rename(a.drive)
    a.eng.runner.step(), a.eng.runner.step()
    assert "mobstats" in b.eng.runner.step() and "n = 2" in mobs(b)
    assert "desktop: newest data" in b.eng.module("sharing").note(b.eng.ctx)


def test_files_from_the_folder_are_not_trusted(pcs, tmp_path):
    a, b = pcs
    folder = a.drive / sharing.FOLDER
    folder.mkdir()
    evil = 'x"] = 1 } os.execute("boom") --'
    head = {"app": "IdiotSuite", "format": 1, "computer": "e" * 32, "name": "x", "written": 5}
    (folder / "half.json.gz").write_bytes(b"\x1f\x8b\x08half a file")
    (folder / "list.json.gz").write_bytes(gzip.compress(b"[1]"))
    (folder / "id.json.gz").write_bytes(sharing.pack({**head, "computer": "../../x", "part": "mobs", "data": {}}))
    (folder / "future.json.gz").write_bytes(sharing.pack({**head, "computer": "f" * 32, "name": "New PC", "format": 99,
                                                          "part": "mobs", "data": {}}))
    (folder / "mobs.json.gz").write_bytes(sharing.pack({**head, "part": "mobs", "data": {"mobs": {
        "12": {"name": evil, "s": {evil: {"n": 1}, "fire": {"n": evil, "h": 1, evil: 2}}, "ab": {evil: {}, "5": {"n": 1}}},
        evil: {"name": "x"}, "13": [1]}}}))
    (folder / "choices.json.gz").write_bytes(sharing.pack({**head, "part": "choices", "data": {"filter": {
        "known|" + evil: [{"cls": "junk", "t": 5, "msg": evil}, 5, "e"], "known|bad": [{"cls": evil}, 5, "e"],
        "set|threshold": ["loud", 5, "e"], "topic|x": [{"name": 3}, 5, "e"], "always|soon": [True, 1e12, "e"],
        "nonsense": [1], "word|x": [[1, 2], 5, "e"]}, "play": {"always|spam": [True, 5, "e"], "hidden": [None, 5, "e"]}}}))
    (folder / "inf.json.gz").write_bytes(gzip.compress(json.dumps({**head, "computer": "d" * 32, "part": "choices", "data": {
        "filter": {"set|threshold": [float("inf"), 5, "d"]}}}).encode()))
    (folder / "play.json.gz").write_bytes(sharing.pack({**head, "part": "play", "data": {"version": PLAY_VERSION, "chars": {
        "g": {"name": "x", "days": {"2026-12-20": {"odd": {"x": 1}}}}, "h": {"name": "x", "days": {"d": {"cast": {"x": True}}}}}}}))
    (folder / "chars.json.gz").write_bytes(sharing.pack({**head, "computer": "c" * 32, "part": "play", "data": {
        "version": PLAY_VERSION, "chars": [1]}}))
    a.share(1)
    a.sync()
    assert all(r.ok for r in a.eng.runner.run_modules(force=True).values())
    text = mobs(a)
    assert "fire = { h = 1 }" in text and "[13]" not in text and T.lua_str(evil) in text
    table = choices.load(a.sharing).table["filter"]
    assert set(table) == {"known|" + evil}
    assert a.eng.module("play").chars(a.eng.ctx) == {} and shared_mobs({"mobs": [1]}) == {}
    assert "New PC has a newer companion" in a.eng.module("sharing").note(a.eng.ctx)
    assert shared_mobs({"mobs": {"1": {"name": "a", "s": {"fire": {"n": True}}}}})["1"]["s"]["fire"] == {}


def test_off_by_default_and_bad_folders(pcs, tmp_path):
    a, _ = pcs
    assert "sharing" not in a.eng.runner.run_modules(force=True) and not (a.data / "sharing").exists()
    assert folder_problem(str(a.drive), str(a.wow), str(a.data)) == ""
    assert "WoW folder" in folder_problem(str(a.wow / "Logs"), str(a.wow), str(a.data))
    assert "own data" in folder_problem(str(a.data), str(a.wow), str(a.data))
    assert "doesn't exist" in folder_problem(str(tmp_path / "nope"), str(a.wow), str(a.data))
    # picking our own folder inside the synced one works too
    assert sharing.shared_dir(str(a.drive / sharing.FOLDER)) == sharing.shared_dir(str(a.drive))


@needs_lua
def test_topic_words_taught_on_both_are_put_together(pcs):
    a, b = pcs
    a.play(START), b.play(START)
    a.share(START + 1), b.share(START + 2)
    a.sync(), b.sync(), a.sync(), b.play(START + 50), b.sync(), a.sync()
    a.play(START + 100, "ns.db.topics.sports.tokens.touchdown = { 3, 1 }; ns.db.topics.sports.tokens.puck = { 1, 0 }")
    b.play(START + 200, "ns.db.topics.sports.tokens.touchdown = { 1, 2 }; ns.db.topics.sports.tokens.goalie = { 1, 0 }")
    for i in range(3):
        a.sync(), b.sync(), a.sync()
        a.play(START + 300 + i), b.play(START + 300 + i)
    for pc in (a, b):
        words = pc.filter()["topics"]["sports"]["tokens"]
        assert (words["touchdown"], words["puck"], words["goalie"]) == ([3, 2], [1, 0], [1, 0])
