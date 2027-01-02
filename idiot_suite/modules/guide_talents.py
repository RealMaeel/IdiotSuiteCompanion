"""Leveling guide: a talent order the player takes from a guide of their choice, instead of the one that comes with Idiot Leveling.

The player opens the guide in their own browser and pastes or types its order here; the companion itself never visits the page.
It stays in this PC's settings and in GuideTalents.lua, with the guide's link, which the game shows as the source.
"""
import functools
import os
import re
from urllib.parse import urlsplit

from ..core import addons, atomic, paths
from ..core.choices import lua

OUT = "GuideTalents.lua"
FIRST, LAST = 10, 60             # the levels that bring a talent point
TOTAL = LAST - FIRST + 1
LONGEST = 200000                 # characters of pasted text that are read: a whole page fits
PAGE = 15                        # this many lines without a talent: a pasted page, not an order typed by hand
EMPTY = ("-- Written by the Idiot Suite companion when you gave it a guide to take a talent order from. Empty: the orders in "
         "Classes.lua are used.\n")


def _read(name):
    with open(os.path.join(addons.bundle_dir(), "IdiotLeveling", name), encoding="utf-8") as f:
        return f.read()


@functools.lru_cache(maxsize=1)
def classes():
    """{"PALADIN": {"name", "specs": [(key, name)], "trees": [(tree, [(talent, most points)])]}}, as the addon has them."""
    out, cls = {}, None
    for line in _read("TalentTrees.lua").splitlines():
        if m := re.match(r"    ([A-Z]+) = \{", line):
            cls = out[m[1]] = {"name": m[1].capitalize(), "specs": [], "trees": []}
        elif cls and (m := re.match(r'\s+\{ name = "([^"]+)"', line)):
            cls["trees"].append((m[1], []))
        elif cls and (m := re.match(r'\s+\{ \d+, (\d+), \d+, \d+, \d+, "([^"]+)" \}', line)):
            cls["trees"][-1][1].append((m[2], int(m[1])))
    spec = None
    for line in _read("Classes.lua").splitlines():
        if m := re.match(r"    ([A-Z]+) = \{", line):
            cls = out[m[1]]
        elif m := re.match(r"        ([a-z]+) = \{$", line):
            spec = m[1]
        elif spec and (m := re.match(r'            name = "([^"]+)"', line)):
            cls["specs"].append((spec, m[1]))
            spec = None
    return out


def _plain(text):
    return re.sub(r"\s+", " ", re.sub("[\u2018\u2019\u00b4`]", "'", re.sub("[\u2010-\u2015]", "-", text))).strip().lower()


def read(cls, text):
    """The order in a pasted or typed text: (steps [[tree, talent, points]], remarks). One talent per line, or split by commas or arrows.

    Points: "5/5" means up to 5, "x5" or "5 points" 5 more, "10-14" the points of those levels, "level 10" one, and nothing at all
    the whole talent, unless it is named more than once like that. Sentences that mention a talent aren't part of an order, and in a whole
    page only what comes with a number or a level counts."""
    known = {}
    for t, (_, talents) in enumerate(classes()[cls]["trees"], 1):
        for name, most in talents:
            known.setdefault(_plain(name), (t, name, most))
    names = re.compile(r"(?<![\w'])(" + "|".join(re.escape(n) for n in sorted(known, key=len, reverse=True)) + r")(?![\w'])")
    found, remarks, other = [], [], 0
    for line in text[:LONGEST].splitlines():
        for part in re.split(r"[,;>|\u2192]", line):
            p = _plain(part)
            hits = names.findall(p)
            if not hits:
                if re.search(r"[a-z]{3}", re.sub(r"\b(levels?|points?|then|ranks?)\b", "", p)):
                    remarks.append(f"Skipped, no talent of this class in it: \"{part.strip()[:60]}\"")
                    other += 1
                continue
            if len(set(hits)) > 1:
                remarks.append(f"Skipped, more than one talent in it: \"{part.strip()[:60]}\"")
                continue
            rest = names.sub(" ", p)
            if len(re.findall(r"[a-z]{2,}", re.sub(r"\b(levels?|points?|ranks?|then|in|into|put|take|at|from|to|of)\b", "", rest))) > 2:
                remarks.append(f"Skipped, it reads like a sentence: \"{part.strip()[:60]}\"")
                other += 1
                continue
            if m := re.search(r"(\d+)\s*(?:/|of)\s*\d+", rest):
                how = ("to", int(m[1]))
            elif m := re.search(r"\bx\s*(\d+)|(\d+)\s*(?:x\b|points?\b|ranks?\b)", rest):
                how = ("add", int(m[1] or m[2]))
            elif m := re.search(r"\b(\d+)\s*(?:-|to)\s*(\d+)\b", rest):
                how = ("add", int(m[2]) - int(m[1]) + 1)
            elif re.search(r"\d", rest):
                how = ("add", 1)
            else:
                how = ("all", 0)
            found.append((hits[0], how))
    if other >= PAGE:
        found = [f for f in found if f[1][0] != "all"]
        remarks = [] if found else ["There's no talent order in this text, only other words. Guides often show it as pictures, which can't be "
                                    "copied: click the talents above in the guide's order instead."]
    bare = [n for n, how in found if how[0] == "all"]
    steps, have, total = [], {}, 0
    full = f"Stopped at {TOTAL} points: that's all you have at level {LAST}."
    for n, (kind, k) in found:
        if total == TOTAL:
            remarks.append(full)
            break
        tree, name, most = known[n]
        had = have.get(n, 0)
        want = k - had if kind == "to" else k if kind == "add" else 1 if bare.count(n) > 1 else most - had
        add = min(want, most - had)
        if want > add:
            remarks.append(f"{name} only takes {most} point{'' if most == 1 else 's'}.")
        if add > TOTAL - total:
            add = TOTAL - total
            remarks.append(full)
        if add > 0:
            have[n], total = had + add, total + add
            if steps and steps[-1][:2] == [tree, name]:
                steps[-1][2] += add
            else:
                steps.append([tree, name, add])
    return steps, list(dict.fromkeys(remarks))


def add_point(text, name):
    """The text with one more point in this talent at the end, for a click on it."""
    lines = text.rstrip().splitlines()
    m = re.fullmatch(re.escape(name) + r" x(\d+)", lines[-1].strip()) if lines else None
    if m:
        lines[-1] = f"{name} x{int(m[1]) + 1}"
    else:
        lines.append(f"{name} x1")
    return "\n".join(lines)


def take_back(text):
    """The text without its last point if that was clicked in, else without its last line."""
    lines = text.rstrip().splitlines()
    m = re.fullmatch(r"(.+) x(\d+)", lines[-1].strip()) if lines else None
    if m and int(m[2]) > 1:
        lines[-1] = f"{m[1]} x{int(m[2]) - 1}"
    else:
        lines = lines[:-1]
    return "\n".join(lines)


def preview(steps):
    """The order as lines with levels, for the player to compare with the guide."""
    out, level = [], FIRST
    for _, name, n in steps:
        out.append(f"{'Level ' + str(level) if n == 1 else f'Levels {level}-{level + n - 1}'}: {name}" + (f" x{n}" if n > 1 else ""))
        level += n
    return out


def link(text):
    """A web address as typed, or "" if it isn't one."""
    text = text.strip()
    if text and "://" not in text:
        text = "https://" + text
    try:
        u = urlsplit(text)
        host = u.hostname or ""
    except ValueError:
        return ""
    ok = u.scheme in ("http", "https") and "." in host and not u.username and not re.search(r"[\s|\x00-\x1f]", text) and len(text) <= 300
    return text if ok else ""


def title(url):
    """What the game calls the source: the site's name."""
    host = urlsplit(url).hostname if url else ""
    return re.sub(r"^www\.", "", host or "") or "your own order"


def saved(settings):
    return settings.data.setdefault("guide_talents", {})


def valid(key, own):
    cls, _, spec = key.partition("/")
    known = classes().get(cls)
    if not known or spec not in dict(known["specs"]) or not isinstance(own, dict) or not isinstance(own.get("talents"), list):
        return False
    sums = {}
    for s in own["talents"]:
        if not (isinstance(s, list) and len(s) == 3 and type(s[0]) is int and type(s[2]) is int and 1 <= s[0] <= len(known["trees"]) and s[2] > 0):
            return False
        sums[s[0], s[1]] = sums.get((s[0], s[1]), 0) + s[2]
        if sums[s[0], s[1]] > dict(known["trees"][s[0] - 1][1]).get(s[1], 0):
            return False
    return 0 < sum(sums.values()) <= TOTAL


def orders_lua(orders):
    good = [(k, v) for k, v in sorted(orders.items()) if valid(k, v)]
    if not good:
        return EMPTY
    lines = ["-- Written by the Idiot Suite Companion: talent orders you took from a guide of your choice. Read at login or /reload.",
             "IdiotLeveling_Talents = { format = 1, orders = {"]
    for key, own in good:
        url = link(str(own.get("url") or ""))
        lines.append(f"  [{lua(key)}] = {lua({'title': title(url), 'url': url, 'talents': own['talents']})},")
    return "\n".join(lines + ["} }", ""])


def sync(settings):
    """Writes the orders into the installed addon if they aren't there yet. Returns "written", "same", or why not."""
    if not settings.wow_dir:
        return "Set your WoW folder on the Settings tab first."
    path = os.path.join(paths.addon_dir(settings.wow_dir, "IdiotLeveling"), OUT)
    with addons.LOCK:
        if not os.path.isfile(path):     # the game only reads files it knew when it started
            return "Install or update Idiot Leveling on the Addons tab first."
        text = orders_lua(saved(settings))
        with open(path, encoding="utf-8", errors="replace") as f:
            if f.read() == text:
                return "same"
        atomic.write_text(path, text)
    return "written"
