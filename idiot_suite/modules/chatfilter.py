"""Chat Filter module: the Idiot Filter trainer, moved into the app with the same behavior.

Reads new lines in the watched channels of WoWChatLog.txt, has the local LLM label them, trains,
and writes IdiotFilter\\LearnedModel.lua plus IdiotFilter_Report.md. Without the LLM it does
nothing: the addon already learns in game from your own hide and rescue clicks.
"""
import contextlib
import json
import os
import sqlite3
import urllib.error
import urllib.request

from ..core import atomic, logs, paths
from ..core.module import Module, RunResult
from ..vendor import trainer_core as T

LOG_NAME = "WoWChatLog.txt"


def open_db(path):
    con = sqlite3.connect(path)
    con.execute("""CREATE TABLE IF NOT EXISTS lines (
        id INTEGER PRIMARY KEY, stamp TEXT, ch TEXT, sender TEXT, msg TEXT,
        feats TEXT, label TEXT, UNIQUE(stamp, sender, msg))""")
    cols = {row[1] for row in con.execute("PRAGMA table_info(lines)")}
    if "topic" not in cols:
        con.execute("ALTER TABLE lines ADD COLUMN topic TEXT")
    return con


def watched_channels(cfg):
    return {c.strip().lower() for c in str(cfg.get("channels", "general,trade")).split(",") if c.strip()}


LLM_TIMEOUT = 300  # seconds per batch
WARM_TIMEOUT = 600  # loading a model from disk can take minutes on a slower PC
MIN_BATCH = 5


def is_timeout(ex):
    return "timed out" in str(ex).lower() or isinstance(getattr(ex, "reason", ex), TimeoutError)


def warm_up(url, model, keep_alive):
    """Load the model with an empty request, so loading time isn't charged to the first batch."""
    req = urllib.request.Request(url.rstrip("/") + "/api/generate",
                                 data=json.dumps({"model": model, "keep_alive": keep_alive}).encode("utf-8"),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=WARM_TIMEOUT) as r:
        r.read()


def llm_error_reason(ex, model):
    """What went wrong talking to Ollama, in plain words, with what to do about it."""
    text = str(ex)
    code = getattr(ex, "code", None)
    if code == 404 or "not found" in text.lower():
        return f"the model '{model}' isn't downloaded. In a Command Prompt run: ollama pull {model}"
    if "timed out" in text.lower() or isinstance(getattr(ex, "reason", ex), TimeoutError):
        return (f"Ollama took too long to answer, even with only {MIN_BATCH} lines at a time. It may be running on "
                "the processor instead of the graphics card; a smaller model (ministral-3:3b) is faster.")
    if any(w in text.lower() for w in ("refused", "10061", "actively refused", "connection reset")):
        from ..core import ollama_setup
        if os.name == "nt" and not ollama_setup.find_ollama():
            return ("Ollama isn't installed. Install it from Settings > Local LLM (the companion can do it for you), "
                    "or turn the LLM off there.")
        return "Ollama isn't running. Start Ollama, or turn the LLM off in Settings."
    if isinstance(ex, ValueError):
        return "Ollama's answer couldn't be read; the model may be too small for this job."
    return f"couldn't reach Ollama at the address in Settings ({text})."


class ChatFilter(Module):
    id = "chatfilter"
    name = "Chat Filter"
    addon = "IdiotFilter"
    needs_llm = True

    def log_path(self, ctx):
        return os.path.join(paths.logs_dir(ctx.wow_dir), LOG_NAME)

    def db_path(self, ctx):
        return self.state(ctx).file("labels.sqlite")

    # -- scheduling ------------------------------------------------------
    def pending_lines(self, ctx):
        """New watched-channel lines since the last run, counted without consuming them.
        Only the part of the log added since the previous count is read."""
        st = self.state(ctx)
        path = self.log_path(ctx)
        if not os.path.isfile(path):
            return 0
        offset = st.get("offset", 0)
        size = os.path.getsize(path)
        if size < offset:
            offset = 0
        cache = st.data.setdefault("_pending", {})
        if cache.get("base") != offset or not (offset <= cache.get("pos", -1) <= size):
            cache.update(base=offset, pos=offset, count=0)
        watched = watched_channels(self.cfg(ctx))
        with open(path, "rb") as f:
            f.seek(cache["pos"])
            data = f.read()
        cut = data.rfind(b"\n")
        if cut >= 0:
            for line in data[:cut + 1].decode("utf-8", errors="replace").splitlines():
                m = T.LOG_LINE.match(line)
                if m and T.channel_key(m.group("chan")) in watched:
                    cache["count"] += 1
            cache["pos"] += cut + 1
        return cache["count"]

    def needs_run(self, ctx, playing=False):
        path = self.log_path(ctx)
        if not os.path.isfile(path):
            return False
        if playing:
            return self.pending_lines(ctx) >= max(1, int(self.cfg(ctx).get("every_lines", 200)))
        return logs.has_new(path, self.state(ctx).get("offset", 0))

    # -- work ------------------------------------------------------------
    def run(self, ctx):
        say = ctx.say(self.id)
        cfg = self.cfg(ctx)
        llm = ctx.settings.llm
        st = self.state(ctx)
        wow = ctx.wow_dir
        addon_path = paths.addon_dir(wow, self.addon)
        log_path = self.log_path(ctx)
        watched = watched_channels(cfg)

        from ..core import llm as llmcheck
        if not llmcheck.is_local_url(llm.get("url", "")):
            say("The Ollama address is not on this PC; refusing to send chat there.", "error")
            return RunResult(False, "Ollama address is not local.")

        con = open_db(self.db_path(ctx))
        new_items = []
        old_offset = st.get("offset", 0)
        if not os.path.isfile(log_path):
            say(f"No chat log yet. Idiot Filter turns chat logging on in game (or type /chatlog).")
        else:
            lines, new_offset = logs.read_new(log_path, old_offset)
            active = {}
            for line in lines:
                m = T.LOG_LINE.match(line)
                if not m:
                    continue
                ch = T.channel_key(m.group("chan"))
                if ch not in watched:
                    continue
                sender = T.parse_sender(m.group("sender"))
                now = T.log_seconds(m.group("time"))
                item = {"stamp": f"{m.group('date')} {m.group('time')}", "ch": ch, "sender": sender,
                        "msg": m.group("msg")}
                key = T.name_key(sender)
                item["feats"] = sorted(T.prepare(item["msg"], key, active, now))
                if key:
                    active[T.first_name(key)] = (key, now)
                new_items.append(item)
            st.set("offset", new_offset)
            say(f"{len(new_items)} new channel messages to label.")

        labeled = 0
        model, url, keep = llm.get("model", "phi4-mini"), llm.get("url"), llm.get("keep_alive", "1m")
        # a batch that timed out before is split; the size that worked is remembered (never above your setting)
        batch_n = max(1, min(int(cfg.get("batch", 25)), int(st.get("auto_batch") or 10 ** 6)))
        failed = False
        if new_items:
            try:
                say("Loading the model...")
                warm_up(url, model, keep)
            except (urllib.error.URLError, OSError, ValueError):
                pass  # the first batch reports what's wrong
        start = 0
        while start < len(new_items):
            batch = new_items[start:start + batch_n]
            context = new_items[max(0, start - 8):start]
            try:
                labels = T.llm_label(batch, context, model, url, keep, timeout=LLM_TIMEOUT)
            except (urllib.error.URLError, OSError, ValueError) as ex:
                if is_timeout(ex) and batch_n > MIN_BATCH:
                    batch_n = max(MIN_BATCH, batch_n // 2)
                    st.set("auto_batch", batch_n)
                    say(f"Ollama was slow with that many lines; trying {batch_n} at a time.")
                    continue
                reason = llm_error_reason(ex, model)
                say(f"LLM call failed: {reason} These lines get another try next run. (Details: {ex})", "error")
                st.set("offset", old_offset)
                failed = True
                break
            for i, b in enumerate(batch):
                lab, top = labels.get(i, (None, None))
                con.execute("INSERT OR IGNORE INTO lines (stamp, ch, sender, msg, feats, label, topic) "
                            "VALUES (?,?,?,?,?,?,?)",
                            (b["stamp"], b["ch"], b["sender"], b["msg"], json.dumps(b["feats"]), lab, top))
                labeled += 1 if lab else 0
            con.commit()
            start += len(batch)
            say(f"Labeled {start}/{len(new_items)}.")

        if logs.cleanup(log_path, st.get("offset", 0), float(cfg.get("max_log_mb", 10)), wow, say):
            st.set("offset", 0)
        st.data.pop("_pending", None)
        st.save()

        total = con.execute("SELECT COUNT(*) FROM lines WHERE label IS NOT NULL").fetchone()[0]
        if total == 0:
            # nothing learned yet: leave LearnedModel.lua as it is rather than writing an empty one over it
            con.close()
            st.save()
            if failed:
                return RunResult(False, "LLM call failed: " + reason + " Nothing learned yet, so the model file was left as it is.")
            return RunResult(True, "No lines labeled yet, so the model file was left as it is.")

        out = ctx.activity.writer(self.id)
        with contextlib.redirect_stdout(out):
            junk, fine, nj, nf, topics = T.train(con, cfg.get("chatter", "skip"),
                                                 int(cfg.get("max_features", 25000)))
            total = con.execute("SELECT COUNT(*) FROM lines WHERE label IS NOT NULL").fetchone()[0]
            n_topic_words = sum(len(v) for v in topics.values())
            import time
            note = (f"{time.strftime('%Y-%m-%d %H:%M')}: {total} LLM-labeled lines, {len(junk) + len(fine)} clues, "
                    f"{n_topic_words} topic words")
            T.write_model(os.path.join(addon_path, "LearnedModel.lua"), junk, fine, nj, nf, topics, note)
            report = os.path.join(addon_path, "IdiotFilter_Report.md")
            tmp = report + ".tmp"
            T.write_report(tmp, con, junk, fine, topics, labeled, wow)
            os.replace(tmp, report)
        out.flush()
        con.close()
        st.set("labeled_total", total)
        st.set("clues", len(junk) + len(fine))
        summary = f"{labeled} new lines labeled; model has {len(junk) + len(fine)} clues from {total} lines."
        say(f"Wrote LearnedModel.lua and the report. /reload in game to use it.")
        if failed:
            return RunResult(False, "LLM call failed: " + reason + " Will retry next run. " + summary)
        return RunResult(True, summary)

    def status(self, ctx):
        st = self.state(ctx)
        d = []
        if st.get("labeled_total") is not None:
            d.append(f"{st.get('labeled_total')} labeled lines, {st.get('clues', 0)} clues in the model")
        if not ctx.llm_on:
            d.append("Labeling is off because the LLM is off. The addon still learns from your own clicks in game.")
        return {"line": st.get("last_summary") or "Not run yet.", "details": d}

    def report_path(self, ctx):
        return os.path.join(paths.addon_dir(ctx.wow_dir, self.addon), "IdiotFilter_Report.md")
