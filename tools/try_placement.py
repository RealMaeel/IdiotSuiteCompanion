"""Reads the settings backups on this PC and says which windows would go back where. Changes nothing.
   python tools/try_placement.py <backup/settings folder> <WTF/Account/NAME folder>"""
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from idiot_suite.core import placement as P  # noqa: E402


def load(path):
    with open(path, "rb") as f:
        return f.read().decode("utf-8", "surrogateescape")


root, base = sys.argv[1:3]
for aid in sorted(os.listdir(root)):
    folder = os.path.join(root, aid, sorted(os.listdir(os.path.join(root, aid)))[0])
    for d, _, files in os.walk(folder):
        for f in files:
            rel = os.path.relpath(os.path.join(d, f), folder).split(os.sep)
            now = os.path.join(base, *rel[1:-1], "SavedVariables", f)
            if not f.endswith(".lua") or not os.path.isfile(now):
                continue
            t = time.time()
            try:
                old, new = load(os.path.join(d, f)), load(now)
                was, here, back = P.places(old), P.places(new), P.places(P.keep_places(new, old, drop=False))
                take = P.keep_places(old, new)
                assert P.rest_hash(take) == P.rest_hash(old)
            except (P.Unreadable, AssertionError) as e:
                print(f"!! {'/'.join(rel)}: {e!r}")
                continue
            diff = [k for k in back if back[k] != here.get(k)]
            left = [k for k in was if k in here and was[k] != back.get(k)]
            print(f"{'/'.join(rel)}: {len(new) >> 10} KB, {time.time() - t:.1f} s, {len(here)} places, {len(diff)} go back, {len(left)} don't")
            for k in diff[:12]:
                print("     ", ".".join(map(str, k))[-90:], ":", (here.get(k) or "-")[:60], "->", back[k][:60])
