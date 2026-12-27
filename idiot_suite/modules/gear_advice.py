"""The optional LLM part of the gear check (Ollama on this PC only).

The code finds and sims the items (gear_picks.py); the LLM does what code is bad at:
  * a written plan: what to go for first and why, grouped by where things come from
  * understanding a question in the player's own words ("anything good for me in SM?", typos and all), which the
    code then answers with sims, and the LLM explains

It can't invent gear: it chooses from numbered items, and any text with a number or an item name that isn't in the
facts it was given is thrown away.
"""
import difflib
import json
import re
import urllib.request

from ..core import llm as llmcheck
from . import gear_picks as P

TIMEOUT = 240
SHORT_ZONES = {"sm": "Scarlet Monastery", "brd": "Blackrock Depths", "wc": "Wailing Caverns", "sfk": "Shadowfang Keep",
               "bfd": "Blackfathom Deeps", "rfc": "Ragefire Chasm", "rfk": "Razorfen Kraul", "rfd": "Razorfen Downs",
               "dm": "Dire Maul", "zf": "Zul'Farrak", "strat": "Stratholme", "scholo": "Scholomance",
               "ubrs": "Blackrock Spire", "lbrs": "Blackrock Spire", "brs": "Blackrock Spire",
               "ony": "Onyxia's Lair", "gnomer": "Gnomeregan", "ulda": "Uldaman", "mara": "Maraudon",
               "st": "The Temple of Atal'Hakkar"}
SLOT_WORDS = {"helm": 1, "head": 1, "neck": 2, "necklace": 2, "shoulder": 3, "shoulders": 3, "cloak": 4, "back": 4,
              "chest": 5, "robe": 5, "wrist": 6, "bracer": 6, "bracers": 6, "gloves": 7, "hands": 7, "belt": 8,
              "waist": 8, "legs": 9, "pants": 9, "boots": 10, "feet": 10, "ring": 11, "rings": 11, "trinket": 12,
              "trinkets": 12, "weapon": 13, "sword": 13, "axe": 13, "mace": 13, "staff": 13, "dagger": 13,
              "bow": 14, "gun": 14, "wand": 14, "ranged": 14}

PLAN_SYSTEM = (
    "You help a World of Warcraft player decide which gear to get next. You get facts: their character, and a "
    "numbered list of upgrades already simulated on it. Choose the 3 to 5 best next steps, in the order to do them. "
    "Weigh the gain against the effort: things that come from the same place belong together, vendors, crafting and "
    "quests are surer than rare drops, and raid items come after what can be had outside raids. For each step give the "
    "item's number and one short, plain sentence on why it's next. Use only the facts. Never mention an item, "
    "place or number that isn't in them. Then write a summary of one or two sentences.")
READ_SYSTEM = (
    "A World of Warcraft player asks about gear. Pull out what they mention: item names, places (dungeons, raids, "
    "zones; write abbreviations out in full) and gear slots. Fix obvious typos. Leave a list empty if there's nothing.")
ANSWER_SYSTEM = (
    "You answer a World of Warcraft player's gear question in 1 to 4 short, plain sentences, starting with the "
    "answer itself. Every gain in the facts was simulated on this player's own character: positive is an "
    "upgrade, negative is a downgrade. Use only the facts. Never mention an item, place or number that isn't in "
    "them. If the facts don't answer the question, say so.")


def _strings():
    return {"type": "array", "items": {"type": "string"}, "maxItems": 5}


READ_SCHEMA = {"type": "object", "properties": {"items": _strings(), "places": _strings(), "slots": _strings()},
               "required": ["items", "places", "slots"]}
ANSWER_SCHEMA = {"type": "object", "properties": {"answer": {"type": "string"}}, "required": ["answer"]}


def plan_schema(n):
    step = {"type": "object", "properties": {"item": {"type": "integer", "enum": list(range(1, n + 1))},
                                             "why": {"type": "string"}}, "required": ["item", "why"]}
    return {"type": "object", "properties": {"steps": {"type": "array", "items": step, "maxItems": 5},
                                             "summary": {"type": "string"}}, "required": ["steps", "summary"]}


def chat(llm, system, user, schema, timeout=TIMEOUT):
    """One answer from the local model as JSON in the given shape. Refuses any address that isn't this PC."""
    url = llm.get("url", "")
    if not llmcheck.is_local_url(url):
        raise ValueError("The Ollama address is not on this PC.")
    body = {"model": llm.get("model", "phi4-mini"), "stream": False, "format": schema,
            "keep_alive": llm.get("keep_alive", "1m"), "options": {"temperature": 0, "num_ctx": 8192},
            "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}]}
    req = urllib.request.Request(url.rstrip("/") + "/api/chat", data=json.dumps(body).encode("utf-8"),
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        reply = json.loads(r.read().decode("utf-8"))
    out = json.loads((reply.get("message") or {}).get("content") or "{}")
    if not isinstance(out, dict):
        raise ValueError("The model's answer had the wrong shape.")
    return out


NUM = re.compile(r"\d+(?:[.,]\d+)?")


def grounded(text, facts, names=()):
    """True if every number in the text is in the facts, and so is every known item name it mentions."""
    known = {n.replace(",", ".") for n in NUM.findall(facts)}
    known |= {n.split(".")[0] for n in known}
    if any(n.replace(",", ".") not in known for n in NUM.findall(text)):
        return False
    low, fact_low = text.lower(), facts.lower()
    return not any(n.lower() in low and n.lower() not in fact_low for n in names if len(n) > 7 and " " in n)


def character_facts(name, r):
    top = ", ".join(k for k, _ in sorted((r.get("scale") or {}).items(), key=lambda kv: -kv[1])[:4])
    out = f"Character: level {r.get('level')} {r.get('spec_name') or (r.get('advice') or {}).get('spec', '')}."
    if r.get("base_dps"):
        out += f" {r['base_dps']} DPS as geared."
    return out + (f" Stats that help most: {top}." if top else "")


def make_plan(llm, name, r, names=()):
    """{"steps": [{"id", "name", "why"}], "summary"} from the simmed picks, or None if there's nothing to plan."""
    picks = (r.get("advice") or {}).get("picks") or []
    if len(picks) < 2:
        return None
    facts = character_facts(name, r) + "\nUpgrades:\n" + "\n".join(
        f"{i}. {P.pick_line(p)}" for i, p in enumerate(picks, 1))
    for c in (r["advice"].get("changes") or []):
        facts += (f"\nRecently changed in the community's {c['set']} set: added {', '.join(c['added']) or 'nothing'}, "
                  f"dropped {', '.join(c['removed']) or 'nothing'}.")
    out = chat(llm, PLAN_SYSTEM, facts, plan_schema(len(picks)))
    steps, seen = [], set()
    for s in out.get("steps") or []:
        try:
            p = picks[int(s.get("item")) - 1]
        except (AttributeError, IndexError, TypeError, ValueError):
            continue
        if int(s["item"]) < 1 or p["id"] in seen:
            continue
        seen.add(p["id"])
        why = str(s.get("why") or "").strip()
        steps.append({"id": p["id"], "name": p["name"], "slot": p["slot"], "from": p["from"], "gain": p.get("gain"),
                      "why": why if grounded(why, facts, names) else ""})
    if not steps:
        return None
    summary = str(out.get("summary") or "").strip()
    return {"steps": steps, "summary": summary if grounded(summary, facts, names) else ""}


def plan_lines(plan):
    if not plan:
        return []
    out = [plan["summary"]] if plan.get("summary") else []
    for i, s in enumerate(plan["steps"], 1):
        gain = f", +{s['gain']:g} DPS" if s.get("gain") else ""
        out.append(f"{i}. {s['name']} ({s['slot']}{gain}; {s['from']})" + (f": {s['why']}" if s.get("why") else ""))
    return out


# ---------------------------------------------------------------- questions
def _match(word, names):
    """The names a phrase means: exact, contained, or a close typo."""
    w = word.strip().lower()
    if len(w) < 3:
        return []
    low = {}
    for n in names:
        low.setdefault(n.lower(), n)
    if w in low:
        return [low[w]]
    inside = [n for k, n in low.items() if w in k]
    if inside and len(w) > 4:
        return inside[:6]
    return [low[k] for k in difflib.get_close_matches(w, list(low), n=2, cutoff=0.8)]


def find_items(question, snap, raw, db, read=None, phase=1):
    """Item ids a question is about. read: what the LLM pulled out of it ({items, places, slots}); without it only
    names written out in full, common dungeon abbreviations and slot words are understood."""
    names = {i["name"] for i in db.items.values()}
    q = f" {re.sub(r'[^a-z0-9 ]+', lambda m: chr(39) if m.group(0) == chr(39) else ' ', question.lower())} "
    wanted = {n for n in names if len(n) > 4 and f" {n.lower()} " in q}
    zones = {z for z in db.zones.values() if len(z) > 4 and f" {z.lower()} " in q}
    zones |= {full for short, full in SHORT_ZONES.items() if f" {short} " in q}
    kinds = {k for w, k in SLOT_WORDS.items() if f" {w} " in q}
    for word in (read or {}).get("items") or []:
        wanted.update(_match(str(word), names))
    for word in (read or {}).get("places") or []:
        zones.update(_match(SHORT_ZONES.get(str(word).lower(), str(word)), [z for z in db.zones.values() if z]))
    for word in (read or {}).get("slots") or []:
        kinds |= {SLOT_WORDS[w] for w in str(word).lower().split() if w in SLOT_WORDS}
    ids = [i for i, it in db.items.items() if it["name"] in wanted]
    if ids:
        return ids[:12]
    if not zones and not kinds:
        return []
    zone_ids = {z for z, n in db.zones.items() if n in zones}
    pool = [i for i, it in db.items.items() if P.usable(it, snap, db)
            and (it.get("quality") or 0) in (2, 3, 4) and (it.get("phase") or 1) <= phase
            and (not zones or db.zone_ids(it) & zone_ids) and (not kinds or it.get("type") in kinds)
            and db.source(it, snap.get("race") in P.HORDE)]
    out, per_type = [], {}
    for i in sorted(pool, key=lambda i: -P.score(db.items[i], raw, db)):
        kind = db.items[i].get("type")
        per_type[kind] = per_type.get(kind, 0) + 1
        if kinds or per_type[kind] <= 2:  # a dungeon: a bit of everything, not ten weapons
            out.append(i)
    return out[:12]


def read_question(llm, question):
    return chat(llm, READ_SYSTEM, question, READ_SCHEMA)


def answer(llm, question, name, r, picks, worn, names=()):
    """The LLM's answer to a question from simmed facts, or '' if it strayed from them."""
    facts = character_facts(name, r) + f"\nWearing: {worn}\n"
    facts += "Items the question is about:\n" + ("\n".join(P.pick_line(p) for p in picks) or "none found") + "\n"
    best = (r.get("advice") or {}).get("picks") or []
    facts += "Best upgrades overall:\n" + ("\n".join(P.pick_line(p) for p in best[:8]) or "none found")
    text = str(chat(llm, ANSWER_SYSTEM, f"FACTS:\n{facts}\n\nQUESTION: {question}", ANSWER_SCHEMA)
               .get("answer") or "").strip()
    return text if text and grounded(text, facts + question, names) else ""
