"""Per-module state (read positions, last run, last summary), one JSON file per module."""
import os
import time

from . import atomic


class ModuleState:
    def __init__(self, folder, mid):
        self.dir = os.path.join(folder, "modules", mid)
        os.makedirs(self.dir, exist_ok=True)
        self.path = os.path.join(self.dir, "state.json")
        self.data = atomic.read_json(self.path)

    def save(self):
        atomic.write_json(self.path, self.data)

    def get(self, key, default=None):
        return self.data.get(key, default)

    def set(self, key, value):
        self.data[key] = value

    def mark_run(self, summary, ok=True):
        self.data["last_run"] = time.time()
        self.data["last_summary"] = summary
        self.data["last_ok"] = ok
        self.save()

    def file(self, name):
        return os.path.join(self.dir, name)
