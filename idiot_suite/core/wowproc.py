"""Is WoW Forever running?

WoW Forever runs as Wow.exe, the same name as retail, so a name check alone would make the
companion wait whenever retail is open. We read each Wow.exe's full path and only count one
that runs from the player's _forever_ folder.

When we can't tell, we answer True ("running"): every caller then waits, which is the safe side.
"""
import os
import subprocess

_override = None  # tests set this to a function(wow_dir) -> bool


def set_override(fn):
    global _override
    _override = fn


def _same_dir(exe_path, wow_dir):
    exe_dir = os.path.normcase(os.path.normpath(os.path.dirname(exe_path)))
    if wow_dir:
        return exe_dir == os.path.normcase(os.path.normpath(wow_dir))
    return os.path.basename(exe_dir) == "_forever_"


def _windows_wow_paths():
    """Full paths of running Wow*.exe processes, via the Windows API (no extra packages).
    Returns None if the API calls fail."""
    import ctypes
    from ctypes import wintypes

    psapi = ctypes.WinDLL("psapi", use_last_error=True)
    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    PROCESS_QUERY_LIMITED_INFORMATION = 0x1000

    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel32.QueryFullProcessImageNameW.argtypes = [wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR,
                                                    ctypes.POINTER(wintypes.DWORD)]
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]

    count = 4096
    while True:
        arr = (wintypes.DWORD * count)()
        needed = wintypes.DWORD()
        if not psapi.EnumProcesses(arr, ctypes.sizeof(arr), ctypes.byref(needed)):
            return None
        n = needed.value // ctypes.sizeof(wintypes.DWORD)
        if n < count:
            break
        count *= 2

    out = []
    for pid in arr[:n]:
        if not pid:
            continue
        h = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if not h:
            continue
        try:
            buf = ctypes.create_unicode_buffer(1024)
            size = wintypes.DWORD(len(buf))
            if kernel32.QueryFullProcessImageNameW(h, 0, buf, ctypes.byref(size)):
                path = buf.value
                name = os.path.basename(path).lower()
                if name.startswith("wow") and name.endswith(".exe"):
                    out.append(path)
        finally:
            kernel32.CloseHandle(h)
    return out


def _tasklist_has_wow():
    """Fallback: any Wow*.exe by name (can't see the folder). None if tasklist fails."""
    try:
        res = subprocess.run(["tasklist", "/FO", "CSV", "/NH"], capture_output=True, text=True, timeout=15,
                             creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    except Exception:
        return None
    for line in res.stdout.splitlines():
        name = line.split(",", 1)[0].strip('"').lower()
        if name.startswith("wow") and name.endswith(".exe"):
            return True
    return False


def forever_running(wow_dir=""):
    """True if WoW Forever (a Wow.exe in wow_dir, or in any _forever_ folder) is running."""
    if _override:
        return bool(_override(wow_dir))
    if os.name != "nt":
        return False  # development on Linux/macOS: WoW can't be running here
    try:
        procs = _windows_wow_paths()
    except Exception:
        procs = None
    if procs is not None:
        return any(_same_dir(p, wow_dir) for p in procs)
    by_name = _tasklist_has_wow()
    return True if by_name is None else by_name
