# Developer guide

This repository holds the Idiot Suite addons and the companion app that installs them. Read [`AGENTS.md`](../AGENTS.md) for the layout and the rules that must not be broken, and [`SPEC.md`](SPEC.md) before changing how a feature works.

## Run from source

Install Python 3.12 or newer, then:

```
python -m pip install -r requirements.txt
python run_companion.py
```

On Windows, `run.bat` starts it too.

## Test

```
python -m pip install pytest
python -m pytest -q tests
bash addon-tests/run.sh
```

The addon tests need `lua5.3` or `texlua`. Run both suites before every commit.

## Build on your PC

`build.bat` makes `dist\IdiotSuiteCompanion\`, and also `dist\IdiotSuiteCompanion-Setup-<version>.exe` if [Inno Setup 6](https://jrsoftware.org/isinfo.php) is installed.

## Release

1. If an addon changed, raise `## Version` in its `.toc`.
2. Raise `VERSION` in `idiot_suite/__init__.py`.
3. Push to `main`.

GitHub Actions tests it, builds the app and the installer, and publishes the release with `SHA256SUMS.txt`. A push without a new `VERSION` publishes nothing. Pushing a tag `vX.Y.Z` works too; it must match `VERSION`, or the build stops.

`.github/workflows/build.yml` and `ci/build.yml` must stay identical.

## Command line

```
python -m idiot_suite status
python -m idiot_suite run            # run modules with new input, then exit
python -m idiot_suite run --force
python -m idiot_suite watch          # scheduler without a window
python -m idiot_suite set run_mode while_playing
python -m idiot_suite addons         # list the addons; add --install to install or update them
python -m idiot_suite import-old "C:\path\to\old\companion"
```

Settings, state and learned data live in `%LOCALAPPDATA%\IdiotSuiteCompanion`.

## Claude Code and Gemini

`AGENTS.md` is the project guide both AI tools read: Claude Code through `CLAUDE.md`, and Gemini through the Antigravity CLI (`agy`), which reads `AGENTS.md` and `GEMINI.md` itself. In Claude Code, `/gemini-design <feature>` asks Gemini for the player-facing design first, and `/gemini-review` has Gemini review the current changes. Each PC needs `agy` installed and signed in.
