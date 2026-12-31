"""Command line. With no command, opens the window (or the tray with --tray).

  python -m idiot_suite                 open the window
  python -m idiot_suite --tray          start in the tray (used by "start with Windows")
  python -m idiot_suite run             run every module that has new input, then exit
  python -m idiot_suite run --force     run every active module, then exit
  python -m idiot_suite watch           run the scheduler without a window (Ctrl+C to stop)
  python -m idiot_suite status          show settings and each module's status
  python -m idiot_suite set wow_dir "C:\\...\\_forever_"     change a setting (dotted keys work)
  python -m idiot_suite import-old "C:\\...\\companion"      import data from the old scripts
  python -m idiot_suite addons [--install]                 show (or install/update) the bundled addons
  python -m idiot_suite addons --only IdiotGear IdiotChat  have just these: installs them, removes the others
  python -m idiot_suite gear-install [--zip wowsimcli_windows_amd64.zip]   install the sim engine
"""
import argparse
import json
import sys
import time

from . import APP_NAME, VERSION
from .core import migrate, paths
from .core.lock import AlreadyRunning, InstanceLock


def _engine(args, echo=True):
    from .engine import Engine
    return Engine(args.data_dir, echo=echo)


def cmd_run(args):
    eng = _engine(args)
    with InstanceLock(eng.data_dir):
        if not eng.settings.wow_dir:
            print("WoW folder not set. Use: set wow_dir \"C:\\...\\_forever_\"")
            return 2
        res = eng.runner.run_modules(force=args.force, only=set(args.module) if args.module else None)
        if not res:
            print("Nothing new to do.")
        bad = [m for m, r in res.items() if not r.ok]
        return 1 if bad else 0


def cmd_watch(args):
    eng = _engine(args)
    with InstanceLock(eng.data_dir):
        eng.runner.on_state = lambda s, t: print(f"[{time.strftime('%H:%M:%S')}] {t}", flush=True)
        eng.runner.start()
        try:
            while True:
                time.sleep(1)
        except KeyboardInterrupt:
            eng.runner.stop()
            print("Stopped.")
    return 0


def cmd_status(args):
    eng = _engine(args, echo=False)
    s = eng.settings
    print(f"{APP_NAME} {VERSION}")
    print(f"Data folder: {eng.data_dir}")
    print(f"WoW folder:  {s.wow_dir or '(not set)'}")
    print(f"Run mode:    {s.get('run_mode')}")
    print(f"LLM:         {'on, ' + s.llm.get('model', '') if s.llm.get('enabled') else 'off'}")
    for m in eng.modules:
        reason = m.inactive_reason(eng.ctx)
        st = m.status(eng.ctx)
        print(f"- {m.name}: {reason or 'active'} | {st['line']}")
        for d in st["details"]:
            print(f"    {d}")
    return 0


def _coerce(v):
    low = v.lower()
    if low in ("true", "false"):
        return low == "true"
    try:
        return int(v)
    except ValueError:
        pass
    try:
        return float(v)
    except ValueError:
        return v


def cmd_set(args):
    eng = _engine(args, echo=False)
    keys = args.key.split(".")
    node = eng.settings.data
    for k in keys[:-1]:
        node = node.setdefault(k, {})
    val = _coerce(args.value)
    if args.key == "wow_dir":
        val = paths.normalize_wow_dir(args.value)
    node[keys[-1]] = val
    eng.settings.save()
    print(f"{args.key} = {json.dumps(val)}")
    return 0


def cmd_import_old(args):
    eng = _engine(args)
    folder = args.folder or migrate.find_old_companion()
    if not migrate.looks_like_old_companion(folder):
        print("No old companion data found. Give the folder that holds idiot_filter_trainer.py.")
        return 1
    done = migrate.import_old(folder, eng.ctx.states, say=lambda t: eng.activity.add(t, "app"))
    if not done:
        print("Nothing to import.")
    return 0


def cmd_addons(args):
    from .core import addons
    eng = _engine(args, echo=False)
    wow = eng.settings.wow_dir
    if not wow:
        print("WoW folder not set. Use: set wow_dir \"C:\\...\\_forever_\"")
        return 2
    if args.only:
        wanted = [n for n in paths.SUITE_ADDONS if n.lower() in {a.lower().replace(" ", "") for a in args.only}]
        if len(wanted) != len(set(a.lower().replace(" ", "") for a in args.only)):
            print("Choose from: " + ", ".join(paths.SUITE_ADDONS))
            return 2
        res = addons.choose(wow, wanted, say=print, data_dir=eng.data_dir)
        if not res:
            print("Those are the ones you have, and they're up to date.")
        return 1 if any(err for _, _, err in res) else 0
    if args.install:
        res = addons.install_all(wow, say=print, data_dir=eng.data_dir)
        if not res:
            print("All the Idiot Suite addons are up to date.")
        return 1 if any(err for _, _, err in res) else 0
    for st in addons.status(wow):
        print(f"{st['title']:<26} installed {st['installed'] or '-'} bundled {st['bundled'] or '-':<8} {st['action']}")
    return 0


def cmd_gear_install(args):
    from .core import wowsims
    eng = _engine(args)
    say = lambda t: eng.activity.add(t, "gear")
    if args.zip:
        path = wowsims.install_from_zip(args.zip, eng.data_dir)
        say(f"Installed the sim engine from {args.zip}.")
    else:
        path, _ = wowsims.download_latest(eng.data_dir, say)
    eng.settings.module("gear")["downloads_ok"] = True
    eng.settings.save()
    print(f"Sim engine: {path} ({wowsims.cli_version(path) or 'version unknown'})")
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(prog="idiot_suite", description=f"{APP_NAME} {VERSION}")
    ap.add_argument("--data-dir", default=None, help="use another data folder (for testing)")
    ap.add_argument("--tray", action="store_true", help="start hidden in the tray")
    sub = ap.add_subparsers(dest="cmd")
    p = sub.add_parser("run", help="run modules that have new input, then exit")
    p.add_argument("--force", action="store_true", help="run every active module")
    p.add_argument("--module", action="append", help="only this module (chatfilter, play, mobstats, gear)")
    sub.add_parser("watch", help="run the scheduler without a window")
    sub.add_parser("status", help="show settings and module status")
    p = sub.add_parser("set", help="change a setting")
    p.add_argument("key")
    p.add_argument("value")
    p = sub.add_parser("addons", help="show the bundled addons, or install/update them with --install")
    p.add_argument("--install", action="store_true")
    p.add_argument("--only", nargs="+", metavar="ADDON", help="have just these: installs them, removes the others")
    p = sub.add_parser("gear-install", help="install the WoWSims sim engine (downloads it, or from --zip)")
    p.add_argument("--zip", default="", help="a wowsimcli zip you downloaded yourself")
    p = sub.add_parser("import-old", help="import data from the old companion scripts")
    p.add_argument("folder", nargs="?", default="")
    args = ap.parse_args(argv)

    try:
        if args.cmd == "run":
            return cmd_run(args)
        if args.cmd == "watch":
            return cmd_watch(args)
        if args.cmd == "status":
            return cmd_status(args)
        if args.cmd == "set":
            return cmd_set(args)
        if args.cmd == "addons":
            return cmd_addons(args)
        if args.cmd == "gear-install":
            return cmd_gear_install(args)
        if args.cmd == "import-old":
            return cmd_import_old(args)
    except AlreadyRunning as ex:
        print(f"{ex} Close it first, or use Run now in its window.")
        return 3
    from .gui.app import run_gui
    return run_gui(data_dir=args.data_dir, start_hidden=args.tray)


if __name__ == "__main__":
    sys.exit(main())
