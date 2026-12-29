"""Shared log-file helpers: reading new lines from a saved position, and size-based cleanup."""
import os

from . import wowproc


def read_new(path, offset):
    """Read complete new lines after offset. Returns (lines, new_offset). A shrunk file starts over."""
    size = os.path.getsize(path)
    if size < offset:
        offset = 0
    with open(path, "rb") as f:
        f.seek(offset)
        data = f.read()
    cut = data.rfind(b"\n")
    if cut < 0:
        return [], offset
    return data[:cut + 1].decode("utf-8", errors="replace").splitlines(), offset + cut + 1


def read_before(path, offset):
    """The lines before offset: what was already read, for a count that is new and has to catch up."""
    with open(path, "rb") as f:
        return f.read(offset).decode("utf-8", errors="replace").splitlines()


def has_new(path, offset):
    """True if the file has bytes past offset, or was replaced (shrunk)."""
    if not os.path.isfile(path):
        return False
    size = os.path.getsize(path)
    return size != offset


def cleanup_many(files, max_mb, wow_dir, say=print):
    """For logs split into several files (WoW Forever starts a new WoWCombatLog-<date>_<time>.txt each
    session): when all of them together are at least max_mb and WoW Forever is closed, delete fully read
    files, oldest first, until the total is under the limit.
    files: list of (path, offset), oldest first. Returns the paths deleted."""
    if max_mb <= 0:
        return []
    files = [(p, o) for p, o in files if os.path.isfile(p)]
    sizes = {p: os.path.getsize(p) for p, _ in files}
    total = sum(sizes.values())
    limit = max_mb * 1024 * 1024
    if total < limit:
        return []
    read = [p for p, o in files if o >= sizes[p]]
    if not read:
        return []
    if wowproc.forever_running(wow_dir):
        say(f"Combat logs total {total / 1048576:.0f} MB: fully read ones will be deleted after you close WoW.")
        return []
    deleted = []
    for p in read:
        if total < limit:
            break
        try:
            os.remove(p)
        except OSError as ex:
            say(f"Couldn't delete {os.path.basename(p)} yet ({ex}); will try again next run.")
            continue
        total -= sizes[p]
        deleted.append(p)
        say(f"Deleted {os.path.basename(p)} ({sizes[p] / 1048576:.1f} MB, all of it already learned from).")
    return deleted


def cleanup(path, offset, max_mb, wow_dir, say=print):
    """Delete the log if it is at least max_mb, every line has been read, and WoW Forever is closed.
    Returns True if deleted; the caller then resets its read position to 0."""
    if max_mb <= 0 or not os.path.isfile(path):
        return False
    size = os.path.getsize(path)
    if size < max_mb * 1024 * 1024 or offset < size:
        return False
    name = os.path.basename(path)
    if wowproc.forever_running(wow_dir):
        say(f"{name} is {size / 1048576:.0f} MB: it will be deleted after you close WoW.")
        return False
    try:
        os.remove(path)
    except OSError as ex:
        say(f"Couldn't delete {name} yet ({ex}); will try again next run.")
        return False
    say(f"Deleted {name} ({size / 1048576:.0f} MB, all of it already learned from).")
    return True
