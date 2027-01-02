"""Where an addon's windows are, how big and at what scale: that belongs to one computer's screen, so it stays there when
the rest of the addon's settings is shared (modules/othercomputers.py).

Addons save this each in their own way, so it's recognized by what it looks like: numbers called x, y, width, height or scale
(also at the end of a name, as in barWidth), and anchors such as { "CENTER", nil, "CENTER", 10, -20 }. The files are changed
in the text itself; everything else in them stays as it was, byte for byte."""
import hashlib
import re

ANCHORS = {v + h for v in ("TOP", "BOTTOM", "") for h in ("LEFT", "RIGHT", "")} - {""} | {"CENTER"}
# names of numbers: x, offsetX, x_pos, PX; maxed-out words such as "max" or "index" don't count
_AXIS = r"(?:(?:^|[_ ])[xXyY]|(?<=[a-z0-9])[XY]|^P[XY])(?:_?(?i:pos|ofs|off|offset|coord))?"
AXIS = re.compile(_AXIS + "$")
NUMBER = re.compile(_AXIS + r"$|^(?i:pos|ofs|off|offset)_?[xXyY]$|(?:^|[A-Za-z0-9_ ])(?i:width|height|scale)$|(?:^|[a-z0-9_ ])[Pp]os(?:ition)?$"
                    r"|^(?:WIDTH|HEIGHT|SCALE|(?i:[a-z_ ]*minimap_?[a-z]*angle))$")
SHORT = re.compile(r"(?:[wWhH]|(?i:left|right|top|bottom))$")   # can be anything, so only next to another one or to x and y
PLACE = re.compile(r"(?i:pos|position|location|point|anchor|coords|window_?size|frame_?size)$")
# x and y next to one of these are a place in the game world, not on the screen
WORLD = re.compile(r"(?i:(?:ui)?_?(?:map|zone|area|continent|instance|npc|quest|item|spell|node)_?(?:id|name)?)$")
RELATIVE = {"relativeto", "relativeframe", "relativeframename", "relativetoframe", "pa"}
PACKED = re.compile(rf"(?:{'|'.join(sorted(ANCHORS, key=len, reverse=True))})[^A-Za-z0-9].*-?\d", re.S)   # "TOP,UIParent,TOP,0,-20"
SAME_ONE = ("uid", "id", "name", "title", "key")
TOKEN = re.compile(r'\s+|--\[\[.*?\]\]|--[^\n]*|("(?:[^"\\]|\\.)*"|\'(?:[^\'\\]|\\.)*\')|([{}\[\]=,;])|([^\s{}\[\]=,;"\']+)', re.S)
WORD = re.compile(r"(?:true|false|nil|-?[\d.].*|-?(?:inf|nan).*|[A-Za-z_]\w*)$", re.S)
DEEP = 150


class Unreadable(ValueError):
    pass


class Node:
    """A value: its place in the text and, for a table, {key: [start, end with the comma, value, has its key written]}."""
    __slots__ = ("start", "end", "word", "rows", "about", "full")

    def __init__(self, start, end, word, rows=None):
        self.start, self.end, self.word, self.rows = start, end, word, rows
        self.about = self.full = None


def _words(text):
    """[(word, start, end)] without spaces and comments."""
    out, at = [], 0
    for m in TOKEN.finditer(text):
        if m.start() != at:
            raise Unreadable("unexpected text")
        at = m.end()
        if m.lastindex:
            out.append((m.group(m.lastindex), m.start(), m.end()))
    if at != len(text):
        raise Unreadable("unexpected text")
    return out


def read(text):
    """The saved variables in a file as one table. Raises Unreadable."""
    tokens = _words(text)
    at = len(text)
    tokens.append(("", at, at))
    i = 0

    def key_of(word):
        if word[0] in "\"'":
            return word[1:-1]
        try:
            return float(word)
        except ValueError:
            if not re.fullmatch(r"[A-Za-z_]\w*", word):
                raise Unreadable("unexpected key")
            return word

    def value(deep):
        nonlocal i
        word, start, end = tokens[i]
        i += 1
        if word != "{":
            if not word or word in "}[]=,;" or word[0] not in "\"'" and not WORD.match(word):
                raise Unreadable("unexpected value")
            return Node(start, end, word)
        if deep > DEEP:
            raise Unreadable("too deep")
        rows, n = {}, 0
        while tokens[i][0] != "}":
            begin, named = tokens[i][1], True
            if tokens[i][0] == "[":
                if tokens[i + 2][0] != "]" or tokens[i + 3][0] != "=" or tokens[i + 1][0] in ("", "{", "}"):
                    raise Unreadable("unexpected key")
                k = key_of(tokens[i + 1][0])
                i += 4
            elif tokens[i + 1][0] == "=":
                k = key_of(tokens[i][0])
                i += 2
            else:
                n, named = n + 1, False
                k = float(n)
            v = value(deep + 1)
            stop = v.end
            if tokens[i][0] in (",", ";"):
                stop = tokens[i][2]
                i += 1
            elif tokens[i][0] != "}":
                raise Unreadable("no comma")
            if k in rows:
                raise Unreadable("the same key twice")
            rows[k] = [begin, stop, v, named]
        i += 1
        return Node(start, tokens[i - 1][2], None, rows)

    try:
        rows = {}
        while tokens[i][0]:
            k, begin = key_of(tokens[i][0]), tokens[i][1]
            if tokens[i + 1][0] != "=" or k in rows:
                raise Unreadable("no saved variable")
            i += 2
            v = value(1)
            rows[k] = [begin, v.end, v, True]
    except IndexError:
        raise Unreadable("it stops halfway")
    return Node(0, len(text), None, rows)


# ------------------------------------------------------------ what is a place
def _is_number(v):
    return v.word is not None and (v.word[0].isdigit() or v.word[0] in "-." and len(v.word) > 1)


def _is_text(v):
    return v.word is not None and v.word[0] in "\"'"


def _plain(v):
    return v.word[1:-1] if _is_text(v) else None


def _anchored(v):
    """{ "CENTER", nil, "CENTER", 10, -20 }, in whatever order."""
    vals = [r[2] for r in v.rows.values()]
    return bool(vals) and all(isinstance(k, float) for k in v.rows) and all(x.word is not None for x in vals) \
        and any((_plain(x) or "").upper() in ANCHORS for x in vals) and any(map(_is_number, vals))


def _whole(k, v):
    """Is this value one place, that only makes sense as a whole?"""
    if v.rows is not None:
        vals = [r[2] for r in v.rows.values()]
        return _anchored(v) or (isinstance(k, str) and bool(PLACE.search(k)) and len(vals) > 1
                                and all(isinstance(x, float) for x in v.rows) and all(map(_is_number, vals)))
    if v.word == "false":  # never moved
        return isinstance(k, str) and bool(PLACE.search(k))
    return _is_text(v) and bool(PACKED.match(_plain(v)))


def _about(table):
    """(is it about the game world, does it have an x or y, how many w, h, left...), worked out once per table"""
    if table.about is None:
        words = [(x, _is_number(r[2])) for x, r in table.rows.items() if isinstance(x, str)]
        table.about = (any(WORLD.match(x) for x, _ in words), any(n and AXIS.search(x) for x, n in words),
                       sum(1 for x, n in words if n and SHORT.match(x)))
    return table.about


def is_place(k, v, table):
    """Is the entry k = v of this table about a window's place or size?"""
    if _whole(k, v):
        return True
    if not isinstance(k, str):
        return False
    world, axis, short = _about(table)
    if world:
        return False
    if v.rows is not None:  # a table with nothing else in it
        if v.full is None:
            v.full = bool(v.rows) and all(is_place(x, r[2], v) for x, r in v.rows.items())
        return v.full
    if _is_number(v):
        return bool(NUMBER.search(k)) or bool(SHORT.match(k)) and (axis or short > 1)
    # an anchor's name only counts next to its numbers: "LEFT" alone can be how a text is set
    if _is_text(v) and (_plain(v).upper() in ANCHORS or k.lower() in RELATIVE):
        return axis
    return False


# ------------------------------------------------------------ comparing and putting together
def _rest(v, text):
    """A table without places and empty tables, always written the same way: the game saves in any order."""
    if v.rows is None:
        return v.word
    out = []
    for k, r in v.rows.items():
        if r[2].word != "nil" and not is_place(k, r[2], v):
            x = _rest(r[2], text)
            if x:
                out.append((isinstance(k, str), k, x))
    return "{" + ",".join(f"[{k!r}]={x}" for _, k, x in sorted(out)) + "}" if out else ""


def rest_hash(text):
    """Two files with the same one differ at most in where windows are. Raises Unreadable."""
    try:
        return hashlib.sha256(_rest(read(text), text).encode("utf-8", "surrogateescape")).hexdigest()[:32]
    except RecursionError:
        raise Unreadable("too deep")


def places(text):
    """{where in the saved data: the place as it's written there}, to see if two files have their windows in the same spots."""
    out = {}

    def look(v, at):
        for k, r in v.rows.items():
            here = (*at, k)
            if r[2].rows is not None and not _whole(k, r[2]):
                look(r[2], here)
            elif is_place(k, r[2], v):
                out[here] = "".join(w for w, *_ in _words(text[r[2].start:r[2].end]))
    look(read(text), ())
    return out


def _another(a, b):
    """Two entries with the same number in a list, but about different things?"""
    for f in SAME_ONE:
        if f in a.rows and f in b.rows and a.rows[f][2].word is not None:
            return a.rows[f][2].word != b.rows[f][2].word
    return False


def keep_places(new, here, drop=True):
    """The settings in `new` with the windows where `here` has them. drop: a window that isn't in `here` goes back to where
    the addon puts it by itself. Raises Unreadable."""
    try:
        a, b = read(new), read(here)
        edits = []
        _merge(a, b, new, here, edits, drop, True)
        out, at = [], 0
        for start, end, text in sorted(edits, key=lambda e: e[:2]):
            out += [new[at:start], text]
            at = end
        done = "".join(out) + new[at:]
        if edits and rest_hash(done) != rest_hash(new):
            raise Unreadable("it didn't read back right")
        return done
    except RecursionError:
        raise Unreadable("too deep")


def _merge(a, b, new, here, edits, drop, top=False):
    eol = "\r\n" if "\r\n" in new else "\n"
    for k, (start, end, v, named) in a.rows.items():
        mine = b.rows.get(k)
        mine = mine and mine[2]
        if v.rows is not None and mine and mine.rows is not None and not _whole(k, v) and not _whole(k, mine):
            if isinstance(k, str) or not _another(v, mine):
                _merge(v, mine, new, here, edits, drop)
        elif is_place(k, v, a):
            if mine:
                if is_place(k, mine, b) or mine.word == "nil":
                    edits.append((v.start, v.end, here[mine.start:mine.end]))
            elif named and drop and not top:  # here it's where the addon puts it by itself
                edits.append((start, end, ""))
    extra = [here[r[0]:r[2].end] for k, r in b.rows.items() if k not in a.rows and r[3] and is_place(k, r[2], b)
             and (_about(a)[1] or not isinstance(k, str) or not SHORT.match(k))]
    if extra and top:
        edits.append((len(new), len(new), "".join(eol + x for x in extra) + eol))
    elif extra:
        edits.append((a.start + 1, a.start + 1, "".join(eol + x + "," for x in extra)))
