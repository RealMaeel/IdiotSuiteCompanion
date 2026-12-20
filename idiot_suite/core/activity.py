"""Plain-language activity log: kept in memory for the window, and on disk (last 1,000 entries)."""
import json
import os
import threading
import time

MAX_KEEP = 1000


class Activity:
    def __init__(self, folder, echo=False):
        self.path = os.path.join(folder, "activity.jsonl")
        self.echo = echo
        self.lock = threading.Lock()
        self.listeners = []
        self.entries = []
        try:
            with open(self.path, encoding="utf-8") as f:
                for line in f:
                    try:
                        self.entries.append(json.loads(line))
                    except ValueError:
                        pass
        except OSError:
            pass
        self.entries = self.entries[-MAX_KEEP:]

    def add(self, text, module="app", level="info"):
        e = {"t": time.time(), "module": module, "level": level, "text": str(text)}
        with self.lock:
            self.entries.append(e)
            trim = len(self.entries) > MAX_KEEP * 1.2
            if trim:
                self.entries = self.entries[-MAX_KEEP:]
            try:
                if trim:
                    with open(self.path, "w", encoding="utf-8") as f:
                        f.writelines(json.dumps(x) + "\n" for x in self.entries)
                else:
                    with open(self.path, "a", encoding="utf-8") as f:
                        f.write(json.dumps(e) + "\n")
            except OSError:
                pass
        if self.echo:
            stamp = time.strftime("%H:%M:%S", time.localtime(e["t"]))
            print(f"{stamp} [{module}] {text}", flush=True)
        for fn in list(self.listeners):
            try:
                fn(e)
            except Exception:
                pass
        return e

    def recent(self, n=200):
        with self.lock:
            return list(self.entries[-n:])

    def writer(self, module):
        """A file-like object that turns print() output into activity entries."""
        act = self

        class _W:
            def __init__(self):
                self.buf = ""

            def write(self, s):
                self.buf += s
                while "\n" in self.buf:
                    line, self.buf = self.buf.split("\n", 1)
                    line = line.strip("\r ").strip()
                    if line:
                        act.add(line, module)
                return len(s)

            def flush(self):
                if self.buf.strip():
                    act.add(self.buf.strip(), module)
                self.buf = ""

        return _W()
