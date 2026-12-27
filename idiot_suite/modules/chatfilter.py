"""Chat Filter module: the Idiot Filter trainer, moved into the app with the same behavior.

Reads new lines in the watched channels of WoWChatLog.txt, has the local LLM label them, has it settle the
messages the addon hid or dimmed (so the player only sees the ones it isn't sure about), trains, and writes IdiotFilter\\LearnedModel.lua plus IdiotFilter_Report.md. Without the LLM it does
nothing: the addon already learns in game from your own hide and rescue clicks.
"""
import contextlib
import json
import os
import sqlite3
import time
import urllib.error
import urllib.request
from bisect import bisect_left
from calendar import timegm

from ..core import atomic, choices, logs, paths
from ..core.module import Module, RunResult
from ..core.sharing import add_counts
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
    # what the LLM decided about messages in the addon's Review list; item = "<number>:<time>" there
    con.execute("""CREATE TABLE IF NOT EXISTS reviews (
        id INTEGER PRIMARY KEY, item TEXT UNIQUE, k TEXT, decision TEXT)""")
    return con


def watched_channels(cfg):
    return {c.strip().lower() for c in str(cfg.get("channels", "general,trade")).split(",") if c.strip()}


YOUR_WEIGHT = 3.0  # one Confirm or Rescue, same as M.MANUAL_W in Model.lua
LLM_TIMEOUT = 300  # seconds per batch
WARM_TIMEOUT = 600  # loading a model from disk can take minutes on a slower PC
MIN_BATCH = 5
CONTEXT_BEFORE, CONTEXT_AFTER = 10, 4  # lines of the same channel around each batch
REVIEW_BEFORE, REVIEW_AFTER = 8, 4     # chat lines around each flagged message
REVIEW_WINDOW = 600                    # seconds: older or newer lines are another conversation


def is_timeout(ex):
    return "timed out" in str(ex).lower() or isinstance(getattr(ex, "reason", ex), TimeoutError)


def warm_up(url, model, keep_alive):
    """Load the model with an empty request, so loading time isn't charged to the first batch."""
    req = urllib.request.Request(url.rstrip("/") + "/api/generate",
                                 data=json.dumps({"model": model, "keep_alive": keep_alive,
                                                  "options": {"num_ctx": T.NUM_CTX}}).encode("utf-8"),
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


# ---------------------------------------------------------------- the addon's Review list
def player_decisions(dbs):
    """The player's own Confirm / Rescue choices: {text key: (cls, time, message)}, newest wins."""
    out = {}

    def put(msg, cls, t):
        k = T.text_key(msg) if isinstance(msg, str) else None
        if k and cls in ("junk", "fine") and (k not in out or t >= out[k][1]):
            out[k] = (cls, t, msg)

    for db in dbs:
        known = db.get("known")
        if known is None:  # an addon from before 1.4: only what is still listed
            for it in T.as_list(db.get("history")):
                if isinstance(it, dict) and it.get("ch") != "whisper":
                    put(it.get("msg"), {"confirmed": "junk", "rescued": "fine"}.get(it.get("action")), it.get("t") or 0)
        elif isinstance(known, dict):
            for v in known.values():
                if isinstance(v, dict):
                    put(v.get("msg"), v.get("cls"), v.get("t") or 0)
    return out


def with_shared(yours, ctx):
    """Add what the player decided on their other computers. Returns (all decisions, the ones made elsewhere)."""
    if not ctx.sharing.version("choices"):
        return yours, {}
    made, gone = choices.load(ctx.sharing).decisions()
    out = {k: v for k, v in yours.items() if k in made or gone.get(k, -1) < v[1]}
    elsewhere = {}
    for k, (cls, t, msg, here) in made.items():
        if k not in out or t >= out[k][1]:
            out[k] = (cls, t, msg)
            if not here:
                elsewhere[k] = (cls, t, msg)
    return out, elsewhere


def made_elsewhere(ctx):
    return {k: v[0] for k, v in with_shared({}, ctx)[1].items()}


def shared_model(data):
    """Another computer's counts, checked: only what write_model can put in the addon's file."""
    def counts(v):
        return {k: float(n) for k, n in v.items() if isinstance(n, (int, float)) and 0 < n < 1e9} \
            if isinstance(v, dict) else {}

    def total(v):
        return float(v) if isinstance(v, (int, float)) and 0 <= v < 1e9 else 0.0

    topics = data.get("topics") if isinstance(data.get("topics"), dict) else {}
    known = data.get("known") if isinstance(data.get("known"), dict) else {}
    return {"junk": counts(data.get("junk")), "fine": counts(data.get("fine")),
            "n_junk": total(data.get("n_junk")), "n_fine": total(data.get("n_fine")), "lines": total(data.get("lines")),
            "topics": {t: counts(w) for t, w in topics.items() if t in T.TOPICS},
            "known": {k: v for k, v in known.items() if v in ("junk", "fine")}}


def item_key(it):
    return f"{int(it.get('n') or 0)}:{int(it.get('t') or 0)}"


def open_items(dbs):
    """Hidden or dimmed messages nobody settled: not whispers, your rules, topics or known messages."""
    out = []
    for db in dbs:
        for it in T.as_list(db.get("history")):
            if not isinstance(it, dict) or it.get("action") not in ("hide", "dim") or not isinstance(it.get("msg"), str):
                continue
            if it.get("settled") or it.get("ai") or it.get("topic") or it.get("ch") == "whisper":
                continue
            top = T.as_list((T.as_list(it.get("reasons")) or [None])[0])
            if top and str(top[0]).startswith("rule:"):
                continue
            out.append(it)
    out.sort(key=lambda it: -(it.get("t") or 0))
    return out


def unasked(con, dbs):
    done = {row[0] for row in con.execute("SELECT item FROM reviews")}
    return [it for it in open_items(dbs) if item_key(it) not in done]


def stamp_seconds(stamp, now):
    """'12/19 20:01:02.123' (or with a year) as local seconds. Without a year: the last such day before now.
    None if unreadable."""
    try:
        day, clock = stamp.split(" ", 1)
        parts = [int(x) for x in day.split("/")]
        year = parts[2] if len(parts) > 2 else time.gmtime(now).tm_year
        t = timegm((year, parts[0], parts[1], 0, 0, 0)) + T.log_seconds(clock)
        if len(parts) < 3 and t > now + 86400:
            t = timegm((year - 1, parts[0], parts[1], 0, 0, 0)) + T.log_seconds(clock)
        return t
    except (ValueError, IndexError):
        return None


class Conversations:
    """Finds the chat around a listed message, from the lines read out of the chat log."""

    def __init__(self, con, limit=20000):
        self.by_channel = {}
        now = timegm(time.localtime())
        rows = con.execute("SELECT stamp, ch, sender, msg FROM lines ORDER BY id DESC LIMIT ?", (limit,)).fetchall()
        for stamp, ch, sender, msg in rows:
            t = stamp_seconds(stamp, now)
            if t is not None:
                self.by_channel.setdefault(ch, []).append((t, {"stamp": stamp, "ch": ch, "sender": sender, "msg": msg}))
        for lines in self.by_channel.values():
            lines.sort(key=lambda x: x[0])

    def around(self, it):
        when = time.localtime(it.get("t") or 0)
        at = timegm(when)
        lines = self.by_channel.get(it.get("ch"), [])
        me, k = T.name_key(str(it.get("sender") or "")), T.text_key(it["msg"])
        lo = bisect_left(lines, at - REVIEW_WINDOW, key=lambda x: x[0])
        hi = bisect_left(lines, at + REVIEW_WINDOW, key=lambda x: x[0])
        near = lines[lo:hi]
        same = [i for i, (_, c) in enumerate(near) if T.name_key(c["sender"]) == me and T.text_key(c["msg"]) == k]
        if same:
            i = min(same, key=lambda j: abs(near[j][0] - at))
            before, after = near[:i], near[i + 1:]
        else:
            before, after = [x for x in near if x[0] <= at], [x for x in near if x[0] > at]
        line = {"stamp": time.strftime("%m/%d %H:%M:%S", when), "ch": str(it.get("ch") or "?"),
                "sender": str(it.get("sender") or "?"), "msg": it["msg"]}
        return {"line": line, "before": [c for _, c in before[-REVIEW_BEFORE:]], "after": [c for _, c in after[:REVIEW_AFTER]]}


class ChatFilter(Module):
    id = "chatfilter"
    name = "Chat Filter"
    addon = "IdiotFilter"
    needs_llm = True

    def log_path(self, ctx):
        return os.path.join(paths.logs_dir(ctx.wow_dir), LOG_NAME)

    def db_path(self, ctx):
        return self.state(ctx).file("labels.sqlite")

    @staticmethod
    def from_others(ctx):
        """True if the player's other computers sent something this module can use."""
        return bool(ctx.sharing.version("chat") or ctx.states["sharing"].get("elsewhere"))

    def inactive_reason(self, ctx):
        reason = super().inactive_reason(ctx)
        if reason and not ctx.llm_on and self.from_others(ctx) and self.enabled(ctx) and ctx.wow_dir \
                and self.addon_installed(ctx):
            return ""  # no LLM here, but another of the player's computers has learned something to use
        return reason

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
        if not playing and self.shared_due(ctx):
            return True
        path = self.log_path(ctx)
        if not ctx.llm_on or not os.path.isfile(path):
            return False
        if playing:
            return self.pending_lines(ctx) >= max(1, int(self.cfg(ctx).get("every_lines", 200)))
        return logs.has_new(path, self.state(ctx).get("offset", 0))

    def shared_due(self, ctx):
        """Another computer sent something new to learn from, or sharing was just turned on."""
        st = self.state(ctx)
        return ctx.sharing.due(st, "chat") or (ctx.sharing.on() and st.get("elsewhere", {}) != made_elsewhere(ctx))

    # -- the LLM settles what the addon flagged ----------------------------
    def review(self, con, dbs, yours, ask, say):
        """Have the LLM decide the open items of the addon's Review list. Returns (settled, unsure, error)."""
        todo = unasked(con, dbs)
        if not todo:
            return 0, 0, None
        say(f"Checking {len(todo)} messages Idiot Filter hid or dimmed.")
        talk = Conversations(con)
        settled = unsure = 0
        for it in todo:
            k = T.text_key(it["msg"])
            if k in yours:
                decision = yours[k][0]  # the player already decided on this exact message
            else:
                try:
                    decision = ask(T.settle, talk.around(it), T.pick_examples(yours, [it["msg"]]))
                except (urllib.error.URLError, OSError, ValueError) as ex:
                    con.commit()
                    return settled, unsure, ex
            if decision is None:
                continue  # no usable answer: asked again next run
            con.execute("INSERT OR REPLACE INTO reviews (item, k, decision) VALUES (?,?,?)",
                        (item_key(it), None if k in yours else k, decision))
            con.commit()
            if decision == "unsure":
                unsure += 1
            else:
                settled += 1
        return settled, unsure, None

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
        if ctx.llm_on and not llmcheck.is_local_url(llm.get("url", "")):
            say("The Ollama address is not on this PC; refusing to send chat there.", "error")
            return RunResult(False, "Ollama address is not local.")

        review = bool(ctx.llm_on and cfg.get("review", True))
        con = open_db(self.db_path(ctx))
        new_items = []
        old_offset = st.get("offset", 0)
        if not ctx.llm_on:
            pass  # only what the other computers learned; the chat log waits until the LLM is on
        elif not os.path.isfile(log_path):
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
            # lines labeled before a failed run stopped are not asked about again
            new_items = [x for x in new_items if not con.execute(
                "SELECT 1 FROM lines WHERE stamp=? AND sender=? AND msg=? AND label IS NOT NULL",
                (x["stamp"], x["sender"], x["msg"])).fetchone()]
            say(f"{len(new_items)} new channel messages to label.")

        # each channel is its own conversation: label them one at a time, in order
        channels = {}
        for x in new_items:
            channels.setdefault(x["ch"], []).append(x)
        earlier = {}
        for ch in channels:
            rows = con.execute("SELECT stamp, ch, sender, msg FROM lines WHERE ch=? ORDER BY id DESC LIMIT ?",
                               (ch, CONTEXT_BEFORE)).fetchall()
            earlier[ch] = [dict(zip(("stamp", "ch", "sender", "msg"), r)) for r in reversed(rows)]
        dbs = T.read_addon_dbs(wow)
        yours, elsewhere = with_shared(player_decisions(dbs), ctx)

        labeled = 0
        model, url, keep = llm.get("model", "phi4-mini"), llm.get("url"), llm.get("keep_alive", "1m")
        # a batch that timed out before is split; the size that worked is remembered (never above your setting)
        batch_n = max(1, min(int(cfg.get("batch", 10)), int(st.get("auto_batch") or 10 ** 6)))
        failed = False

        def ask(fn, items, examples, **kw):
            return fn(items, model=model, url=url, keep_alive=keep, timeout=LLM_TIMEOUT, examples=examples, **kw)

        if new_items or (review and unasked(con, dbs)):
            try:
                say("Loading the model...")
                warm_up(url, model, keep)
            except (urllib.error.URLError, OSError, ValueError):
                pass  # the first batch reports what's wrong
        done = 0
        ch, start = next(iter(channels), None), 0
        while ch is not None:
            talk = channels[ch]
            batch = talk[start:start + batch_n]
            context = (earlier[ch] + talk[:start])[-CONTEXT_BEFORE:]
            after = talk[start + len(batch):start + len(batch) + CONTEXT_AFTER]
            examples = T.pick_examples(yours, [b["msg"] for b in batch])
            try:
                labels = ask(T.llm_label, batch, examples, context=context, after=after)
                # small models sometimes skip lines: ask once more for just those
                missed = [i for i in range(len(batch)) if i not in labels]
                if labels and missed:
                    again = ask(T.llm_label, [batch[i] for i in missed], examples, context=context, after=after)
                    labels.update({missed[i]: v for i, v in again.items()})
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
                con.execute("INSERT INTO lines (stamp, ch, sender, msg, feats, label, topic) "
                            "VALUES (?,?,?,?,?,?,?) ON CONFLICT DO UPDATE SET label=excluded.label, "
                            "topic=excluded.topic WHERE label IS NULL",
                            (b["stamp"], b["ch"], b["sender"], b["msg"], json.dumps(b["feats"]), lab, top))
                labeled += 1 if lab else 0
            con.commit()
            start += len(batch)
            done += len(batch)
            say(f"Labeled {done}/{len(new_items)}.")
            if start >= len(talk):
                order = list(channels)
                ch, start = next(iter(order[order.index(ch) + 1:]), None), 0

        settled = unsure = 0
        if review and not failed:
            settled, unsure, ex = self.review(con, dbs, yours, ask, say)
            if ex:
                failed, reason = True, llm_error_reason(ex, model)
                say(f"LLM call failed: {reason} The other messages get checked next run. (Details: {ex})", "error")

        if logs.cleanup(log_path, st.get("offset", 0), float(cfg.get("max_log_mb", 10)), wow, say):
            st.set("offset", 0)
        st.data.pop("_pending", None)
        st.save()

        total = con.execute("SELECT COUNT(*) FROM lines WHERE label IS NOT NULL").fetchone()[0]
        others = [shared_model(d) for d in ctx.sharing.others("chat")]
        ctx.sharing.mark(st, "chat")
        st.set("elsewhere", made_elsewhere(ctx))
        if total == 0 and not others and not elsewhere:
            ctx.sharing.put("chat", None)
            # nothing learned yet: leave LearnedModel.lua as it is rather than writing an empty one over it
            con.close()
            st.save()
            if failed:
                return RunResult(False, "LLM call failed: " + reason + " Nothing learned yet, so the model file was left as it is.")
            return RunResult(True, "No lines labeled yet, so the model file was left as it is.")

        out = ctx.activity.writer(self.id)
        with contextlib.redirect_stdout(out):
            junk, fine, nj, nf, topics = T.train(con, cfg.get("chatter", "skip"),
                                                 int(cfg.get("max_features", 25000)), yours)
            known = T.known_texts(con, yours, use_reviews=bool(cfg.get("review", True)))
            # only what was learned here goes out; the others' share is added below and never sent back
            ctx.sharing.put("chat", {"junk": junk, "fine": fine, "n_junk": nj, "n_fine": nf, "topics": topics,
                                     "known": known, "lines": total} if total else None)
            differ = set()
            for o in others:
                junk, fine = add_counts(junk, o["junk"], ()), add_counts(fine, o["fine"], ())
                nj, nf, topics = nj + o["n_junk"], nf + o["n_fine"], add_counts(topics, o["topics"], ())
                differ |= {k for k, v in o["known"].items() if known.get(k, v) != v}
                known = {k: v for k, v in {**known, **o["known"]}.items() if k not in differ and k not in yours}
            for cls, _, msg in elsewhere.values():  # counts as much as a Confirm or Rescue made here
                side = junk if cls == "junk" else fine
                for f in T.prepare(msg):
                    side[f] = side.get(f, 0.0) + YOUR_WEIGHT
                nj, nf = (nj + YOUR_WEIGHT, nf) if cls == "junk" else (nj, nf + YOUR_WEIGHT)
            junk, fine = T.strongest(junk, fine, int(cfg.get("max_features", 25000)))
            reviews = None
            if review:
                listed = {item_key(it) for db in dbs for it in T.as_list(db.get("history")) if isinstance(it, dict)}
                reviews = {k: d for k, d in con.execute("SELECT item, decision FROM reviews") if k in listed}
            total = con.execute("SELECT COUNT(*) FROM lines WHERE label IS NOT NULL").fetchone()[0]
            n_topic_words = sum(len(v) for v in topics.values())
            note = (f"{time.strftime('%Y-%m-%d %H:%M')}: {total} LLM-labeled lines, {len(junk) + len(fine)} clues, "
                    f"{n_topic_words} topic words")
            T.write_model(os.path.join(addon_path, "LearnedModel.lua"), junk, fine, nj, nf, topics, note,
                          known, reviews)
            report = os.path.join(addon_path, "IdiotFilter_Report.md")
            tmp = report + ".tmp"
            T.write_report(tmp, con, junk, fine, topics, labeled, wow)
            os.replace(tmp, report)
        out.flush()
        con.close()
        st.set("labeled_total", total)
        st.set("clues", len(junk) + len(fine))
        st.set("far_total", int(sum(o["lines"] for o in others)))
        summary = f"{labeled} new lines labeled; model has {len(junk) + len(fine)} clues from {total} lines."
        far = int(sum(o["lines"] for o in others))
        if far:
            summary = summary[:-1] + f" here and {far} on your other computers."
        if settled or unsure:
            summary += f" Settled {settled} flagged messages" + (f", {unsure} left for you." if unsure else ", none left for you.")
        st.set("settled_total", (st.get("settled_total") or 0) + settled)
        say(f"Wrote LearnedModel.lua and the report. /reload in game to use it.")
        if failed:
            return RunResult(False, "LLM call failed: " + reason + " Will retry next run. " + summary)
        return RunResult(True, summary)

    def status(self, ctx):
        st = self.state(ctx)
        d = []
        if st.get("labeled_total") is not None:
            far = f" here, {st.get('far_total')} on your other computers" if st.get("far_total") else ""
            d.append(f"{st.get('labeled_total')} labeled lines{far}, {st.get('clues', 0)} clues in the model")
        if st.get("settled_total"):
            d.append(f"{st.get('settled_total')} hidden or dimmed messages settled for you")
        if not ctx.llm_on:
            d.append("Labeling is off because the LLM is off. The addon still learns from your own clicks in game"
                     + (", and uses what your other computers learned." if self.from_others(ctx) else "."))
        return {"line": st.get("last_summary") or "Not run yet.", "details": d}

    def report_path(self, ctx):
        return os.path.join(paths.addon_dir(ctx.wow_dir, self.addon), "IdiotFilter_Report.md")
