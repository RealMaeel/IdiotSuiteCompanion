"""Questions about gear, answered with sims.

A small local LLM is good at one part of this: working out what a sentence means ("something for my feet, but I
can't raid and I hate pugs"). It is not good at facts: tried on real characters, it named the wrong items and made
up reasons. So the optional LLM (Ollama on this PC only) turns the question into choices from fixed lists, the code
finds the items and sims them, and the code words the answer from the results. The answer says how the question was
understood, so a wrong reading is easy to spot.

Without the LLM, item names, places and slots are still understood, typos included.
"""
import difflib
import json
import re
import urllib.request

from ..core import llm as llmcheck
from ..vendor.trainer_core import NUM_CTX    # the same for every question: another size makes Ollama reload the model
from . import gear_picks as P

TIMEOUT = 120
SHORT_ZONES = {"sm": "Scarlet Monastery", "brd": "Blackrock Depths", "wc": "Wailing Caverns", "sfk": "Shadowfang Keep",
               "bfd": "Blackfathom Deeps", "rfc": "Ragefire Chasm", "rfk": "Razorfen Kraul", "rfd": "Razorfen Downs",
               "dm": "Dire Maul", "vc": "The Deadmines", "zf": "Zul'Farrak", "strat": "Stratholme",
               "scholo": "Scholomance", "ubrs": "Blackrock Spire", "lbrs": "Blackrock Spire",
               "brs": "Blackrock Spire", "ony": "Onyxia's Lair", "onyxia": "Onyxia's Lair", "gnomer": "Gnomeregan",
               "ulda": "Uldaman", "mara": "Maraudon",
               "sunken temple": "The Temple of Atal'Hakkar", "stocks": "The Stockade", "stockades": "The Stockade",
               "hyjal": "Hyjal Summit", "bwl": "Blackwing Lair", "mc": "Molten Core", "zg": "Zul'Gurub",
               "aq": "Ahn'Qiraj", "aq40": "Ahn'Qiraj", "aq20": "Ruins of Ahn'Qiraj", "naxx": "Naxxramas"}
SLOTS = {"head": 1, "neck": 2, "shoulders": 3, "back": 4, "chest": 5, "wrists": 6, "hands": 7, "waist": 8, "legs": 9,
         "feet": 10, "ring": 11, "trinket": 12, "weapon": 13, "ranged": 14}
SLOT_WORDS = dict(SLOTS, helm=1, helmet=1, hat=1, necklace=2, amulet=2, shoulder=3, cloak=4, cape=4, robe=5,
                  chestpiece=5, wrist=6, bracer=6, bracers=6, gloves=7, glove=7, gauntlets=7, belt=8, leggings=9,
                  pants=9, boots=10, boot=10, shoes=10, rings=11, trinkets=12, weapons=13, sword=13, axe=13, mace=13,
                  staff=13, dagger=13, shield=13, offhand=13, bow=14, gun=14, wand=14,
                  totem=14, idol=14, libram=14, relic=14)
SLOT_LABELS = {1: "head", 2: "neck", 3: "shoulders", 4: "back", 5: "chest", 6: "wrists", 7: "hands", 8: "waist",
               9: "legs", 10: "feet", 11: "rings", 12: "trinkets", 13: "weapons", 14: "ranged"}
FILLER = {"a", "an", "the", "of", "in", "on", "for", "me", "my", "i", "is", "it", "to", "any", "some", "good", "best",
          "from", "get", "should", "what", "whats", "do", "new", "and", "or", "teh", "there", "are", "that", "this",
          "thing", "first", "next", "with", "at", "than", "better", "gear", "item", "upgrade", "upgrades", "can",
          "im", "you", "not", "dont", "now", "want", "have", "need", "worth", "about", "just", "will", "go"}

READ_SYSTEM = """You sort a World of Warcraft player's gear question into three lists. Most questions leave skip and only empty.
slots: head (hat, helm), neck (amulet, necklace), shoulders, back (cloak, cape), chest (robe), wrists (bracers), hands (gloves), waist (belt), legs (pants), feet (boots, shoes), ring (finger), trinket, weapon, ranged (wand, bow).
skip: ways the player refuses, hates or can't do. Pugs or being alone means both dungeon and raid.
only: the one way the player asks about by name, or says "only". Not wanting something is skip, never only. If they name no way, leave only empty. A dungeon's name is not a way.
Ways: raid (big groups), dungeon (groups of five, pugs), outdoor (bosses and mobs in the open world), quest, crafted (professions), vendor (bought for money), reputation, pvp (battlegrounds, honor), random (world drops, auction house).
Examples:
"new gloves?" -> {"slots":["hands"],"skip":[],"only":[]}
"my cloak is awful" -> {"slots":["back"],"skip":[],"only":[]}
"are there decent pants in Uldaman" -> {"slots":["legs"],"skip":[],"only":[]}
"no raids for me, which wand" -> {"slots":["ranged"],"skip":["raid"],"only":[]}
"I won't do battlegrounds, need a robe" -> {"slots":["chest"],"skip":["pvp"],"only":[]}
"I refuse to run dungeons, what now" -> {"slots":[],"skip":["dungeon","raid"],"only":[]}
"I play alone, how do I get stronger" -> {"slots":[],"skip":["dungeon","raid"],"only":[]}
"which quests give a better robe" -> {"slots":["chest"],"skip":[],"only":["quest"]}
"honor gear only" -> {"slots":[],"skip":[],"only":["pvp"]}
"what can a vendor sell me" -> {"slots":[],"skip":[],"only":["vendor","random"]}
"shop stuff, I hate raiding" -> {"slots":[],"skip":["raid"],"only":["vendor","random"]}
"anything good in Gnomeregan" -> {"slots":[],"skip":[],"only":[]}
"is Thunderfury good" -> {"slots":[],"skip":[],"only":[]}
"whats next for me" -> {"slots":[],"skip":[],"only":[]}"""


def _choices(values):
    return {"type": "array", "items": {"type": "string", "enum": list(values)}, "maxItems": 6}


READ_SCHEMA = {"type": "object", "properties": {"slots": _choices(SLOTS), "skip": _choices(P.KINDS),
                                                "only": _choices(P.KINDS)}, "required": ["slots", "skip", "only"]}


def chat(llm, system, user, schema, timeout=TIMEOUT):
    """One answer from the local model as JSON in the given shape. Refuses any address that isn't this PC."""
    url = llm.get("url", "")
    if not llmcheck.is_local_url(url):
        raise ValueError("The Ollama address is not on this PC.")
    body = {"model": llm.get("model", "phi4-mini"), "stream": False, "format": schema,
            "think": False,     # a model that can think out loud would use up its answer on that
            "keep_alive": llm.get("keep_alive", "1m"), "options": {"temperature": 0, "num_predict": 200, "num_ctx": NUM_CTX},
            "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}
    req = urllib.request.Request(url.rstrip("/") + "/api/chat", data=json.dumps(body).encode("utf-8"),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        reply = json.loads(r.read().decode("utf-8"))
    out = json.loads((reply.get("message") or {}).get("content") or "{}")
    if not isinstance(out, dict):
        raise ValueError("The model's answer had the wrong shape.")
    return out


def read_question(llm, question):
    """{slots, skip, only} as the LLM understands the question; anything not on the lists is dropped."""
    raw = chat(llm, READ_SYSTEM, question, READ_SCHEMA)
    pick = lambda key, valid: [v for v in dict.fromkeys(raw.get(key) or []) if v in valid]
    skip, only = pick("skip", P.KINDS), pick("only", P.KINDS)
    if set(P.KINDS) <= set(skip):
        skip = []
    only = [k for k in only if k not in skip]
    if skip and len(only) > 2:  # a small model likes to list everything that's left: "skip" already says it
        only = []
    return {"slots": pick("slots", SLOTS), "skip": skip, "only": only}


# ---------------------------------------------------------------- names in the question (no LLM)
def _words(text):
    return re.findall(r"[a-z0-9']+", text.lower().replace("\u2019", "'"))


def _plain(name):
    return " ".join(w for w in _words(name) if w not in ("the", "of"))


def _find_names(words, names, cutoff):
    """Names from the list that the words spell out, allowing for typos: longest match first."""
    plain = {}
    for n in names:
        plain.setdefault(_plain(n), []).append(n)
    plain.pop("", None)
    by_size = {}
    for k in plain:
        by_size.setdefault(k.count(" ") + 1, []).append(k)
    words = [w for w in words if w not in ("the", "of")]
    for size in sorted(by_size, reverse=True):
        found = []
        for i in range(len(words) - size + 1):
            part = words[i:i + size]
            text = " ".join(part)
            if text in plain and (size > 1 or len(text) > 4):
                found.append((1.0, text))
            elif len(text) > 5 and not set(part) <= FILLER and part[0] not in FILLER and part[-1] not in FILLER:
                near = [k for k in by_size[size] if abs(len(k) - len(text)) <= 2 and k[0] == text[0]]
                hit = difflib.get_close_matches(text, near, 1, cutoff)
                if hit:
                    found.append((difflib.SequenceMatcher(None, text, hit[0]).ratio(), hit[0]))
        if found:
            best = max(f[0] for f in found)
            if best == 1.0:  # spelled right: look for other full names too ("is X better than Y")
                left = f" {' '.join(words)} "
                hits = {k for _, k in found if f" {k} " in left}
                for k in hits:
                    left = left.replace(f" {k} ", " | ")
                for k in sorted((k for k in plain if k.count(" ") and f" {k} " in left), key=len, reverse=True):
                    if f" {k} " in left:
                        hits.add(k)
                        left = left.replace(f" {k} ", " | ")
                return {n for k in hits for n in plain[k]}
            return {n for r, k in found if r >= best - 0.001 for n in plain[k]}
    return set()


GENERAL = FILLER | {"so", "how", "am", "doing", "stronger", "progression", "path", "plan", "order", "steps", "step",
                    "after", "going", "be", "which", "most", "right", "please", "show", "give", "biggest", "priority"}


def is_general(question):
    """True for "what should I do first" and the like: the whole path is the answer."""
    return set(_words(question)) <= GENERAL


def understand(question, db, read=None):
    """{items: ids, places: zone names, slots: item types, kinds: allowed ways or None}"""
    words = _words(question)
    joined = f" {' '.join(words)} "
    places = {full for short, full in SHORT_ZONES.items() if f" {short} " in joined}
    if not places:
        useful = {n for i in db.items.values() for n in db.place_names(i)}
        places = _find_names(words, useful, 0.82)
    slots = {SLOT_WORDS[w] for w in words if w in SLOT_WORDS}
    names = _find_names(words, {i["name"] for i in db.items.values() if " " in i["name"] or len(i["name"]) > 6}, 0.85)
    told = read and (read["slots"] or read["skip"] or read["only"])
    if not names and not places and not told:  # part of a name: "is Thunderfury good"
        for w in (w for w in words if len(w) >= 7 and w not in FILLER and w not in SLOT_WORDS):
            part = {i["name"] for i in db.items.values() if w in _words(i["name"])}
            if 0 < len(part) <= 3:
                names |= part
    if names and places and not any(f" {_plain(n)} " in f" {_plain(question)} " for n in names):
        names = set()  # a place was named, and the "item" is only a near miss
    kinds = None
    if read and not names:
        slots = slots or {SLOTS[s] for s in read["slots"]}
        if read["only"] and not places:  # naming a place already says where
            kinds = set(read["only"])
        elif read["skip"]:
            kinds = set(P.KINDS) - set(read["skip"])
    ids = [i for i, it in db.items.items() if it["name"] in names]
    return {"items": ids[:12], "places": sorted(places), "slots": sorted(slots), "kinds": kinds}


def find_items(want, snap, raw, db, phase=1, sets=()):
    """The item ids to sim for an understood question, or [] if it isn't about particular items."""
    if want["items"]:
        return want["items"]
    places, slots, kinds = set(want["places"]), set(want["slots"]), want["kinds"]
    if not places and not slots and kinds is None:
        return []
    worn, picked = P.worn_ids(snap), {i for s in sets for i in s["ids"]}
    pool = []
    for i, it in db.items.items():
        if (it.get("quality") or 0) not in (2, 3, 4) or (it.get("phase") or 1) > phase:
            continue
        if slots and it.get("type") not in slots or not (P.usable(it, snap, db) or (i in picked and P.allowed(it, snap, db))):
            continue
        r = P.rank(i, worn, raw, db)
        if not r:
            continue
        if any((not places or o[1] in places) and (kinds is None or o[0] in kinds) for o in P.ways(it, snap, db)):
            pool.append((i in picked, r[0], i))  # WoWSims' own picks first: weights can't see procs
    out, per_type, names = [], {}, set()
    for _, _, i in sorted(pool, reverse=True):
        kind, name = db.items[i].get("type"), db.items[i]["name"]
        if name in names:  # the same item for several levels
            continue
        names.add(name)
        per_type[kind] = per_type.get(kind, 0) + 1
        if per_type[kind] <= (8 if slots else 2):  # no slot named: a bit of everything, not ten weapons
            out.append(i)
    return out[:20]


# ---------------------------------------------------------------- the answer, from the sims
def scope(want):
    """How the question was understood, in words: 'feet, from The Deadmines, no raids'."""
    parts = [", ".join(SLOT_LABELS[s] for s in want["slots"])] if want["slots"] else []
    if want["places"]:
        parts.append("from " + " or ".join(want["places"]))
    if want["kinds"] is not None:
        left_out = [k for k in P.KINDS if k not in want["kinds"]]
        if len(left_out) <= 4:
            parts.append("without " + " or ".join(P.KINDS[k] for k in left_out))
        else:
            parts.append("only " + " and ".join(P.KINDS[k] for k in P.KINDS if k in want["kinds"]))
    return ", ".join(parts)


def verdict(want, picks, base):
    """The answer in one or two sentences, from the simmed picks (best first)."""
    noise = (base or 0) * P.MIN_GAIN
    what = scope(want)
    if want["items"]:
        out = []
        for p in picks[:3]:
            if p["gain"] > noise:
                out.append(f"Yes, {p['name']} is an upgrade: +{p['gain']:g} DPS ({p['percent']:g}%) over "
                           f"{p['replaces']}. {p['from'][:1].upper()}{p['from'][1:]}.")
            elif p["gain"] < -noise:
                out.append(f"No, {p['name']} is worse than {p['replaces']}: {p['gain']:g} DPS ({p['percent']:g}%).")
            else:
                out.append(f"{p['name']} is about the same as {p['replaces']} ({p['gain']:+g} DPS).")
        return " ".join(out)
    good = [p for p in picks if p["gain"] > noise]
    if not good:
        close = f" The closest is {picks[0]['name']} ({picks[0]['gain']:+g} DPS)." if picks else ""
        return f"Nothing better than what you wear ({what}).{close}"
    best = good[0]
    return (f"Best for you ({what}): {best['name']}, +{best['gain']:g} DPS ({best['percent']:g}%) over "
            f"{best['replaces']}. {best['from'][:1].upper()}{best['from'][1:]}.")
