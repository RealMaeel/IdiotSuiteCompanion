# Idiot Suite Companion

A free, local Windows app that does the heavy work for the Idiot Suite addons for WoW Forever, outside the game. By default it waits until you log out, so it never competes with WoW for your PC.

- **Chat Filter**: labels your chat log with an optional local LLM (Ollama) and trains Idiot Filter.
- **Play Tips**: counts your failed and stopped casts in the combat log and suggests macros you can copy. Shows which enemy casts to save your interrupt for, what killed you, which defensive spells looked ready, how many free Arcane Missiles went unused, when your damage over time is cut short, and which spells have a newer rank.
- **Mob Stats**: reads your combat log and teaches Idiot Check - Mob Stats which mobs resist what, and which ones killed you or cost you a lot of health (the **Danger list** on the Play tab, with a warning in game when you target one).
- **Gear**: stat weights simmed on your own gear and talents with [WoWSims Forever](https://github.com/wowsims/forever), handed to Pawn by the Idiot Check - Gear addon. The Gear tab installs the free sim engine (after you agree) and has a Copy button for a Pawn scale tag. It also shows **what to get next**: current recommended gear for your spec and good items for your level, each simmed on your character, with a box to ask about an item, a dungeon or a slot.

Everything stays on your PC: no account, no telemetry, no cloud AI. If you play on several computers, you can pick a folder that Google Drive, OneDrive or similar syncs (Settings, off by default) to keep your filter, player notes and what the companion learned the same on all of them. The app reads files WoW writes and writes data files the addons load at login or `/reload`. It never touches the game itself.

## Install it

**Installer (easiest):** download `IdiotSuiteCompanion-Setup-<version>.exe` from the Releases page and run it. It installs for your Windows user only (no admin prompt) into `%LOCALAPPDATA%\Programs\Idiot Suite Companion`, adds a Start menu entry, and can be uninstalled from Windows Settings. Installing a newer version over it keeps your settings. Windows may show a SmartScreen warning because the app isn't code-signed: choose *More info*, then *Run anyway*.

**Portable:** download `IdiotSuiteCompanion-<version>-portable.zip`, unzip it anywhere, and run `IdiotSuiteCompanion.exe`.

`SHA256SUMS.txt` on each release lists the checksums, and GitHub Actions builds every release from the tagged source.

**Updating:** the companion checks for a new version each time it starts (turn that off in Settings) and whenever you press **Check for updates** on the About tab. When there is one, **Update now** downloads the new installer, checks it against the release's SHA-256 checksums (no checksum, no install), installs it over the old version and starts the companion again. Nothing is downloaded until you press it. A portable copy gets a link to the release page instead.

**Closing the window** keeps the companion running in the tray, unless you tick *Closing the window quits the companion and stops Ollama* in Settings.

On first start a short setup asks for your WoW Forever folder (`...\World of Warcraft\_forever_`) and your account, **installs the Idiot Suite addons** into that WoW folder, and offers to import data from the old companion scripts. Closing the window keeps the app in the tray; quit from the tray menu.

## The addons

The six addons (Idiot Filter, Idiot Filter Notes, Idiot Check - Range, Mob Stats and Gear, and Idiot Prep) come with the companion, in `addons\`. The **Addons** tab shows what you have and installs or updates them; by default the companion also updates the ones you have each time it starts, unless WoW is running. Updates keep the files the companion writes (the Chat Filter model, Mob Stats data and gear weights), your settings in WTF, and anything else you put in an addon folder. Uninstalling the companion leaves the addons in place.

**Idiot Prep** (`/iprep`) lists, for the zones you can level in, the quest items you can buy or gather before you go, and saves what you're missing as an Auctionator shopping list. It reads quests from the QuestieDB addon, which you install yourself; Auctionator is needed for prices and lists. It never buys anything.

From the command line: `python -m idiot_suite addons` lists them, `addons --install` installs or updates them.

## Working on it with Claude Code and Gemini

`AGENTS.md` is the project guide both AI tools read: Claude Code through `CLAUDE.md`, and Gemini through the
Antigravity CLI (`agy`, which replaced Gemini CLI for Google AI Pro accounts and reads `AGENTS.md` and
`GEMINI.md` itself). In Claude Code, `/gemini-design <feature>` asks Gemini for the player-facing design
first, and `/gemini-review` has Gemini review the current changes. Each PC needs `agy` installed and signed in.

## Make a release

1. Put this folder on GitHub as `RealMaeel/IdiotSuiteCompanion`, with `ci\build.yml` copied to `.github\workflows\build.yml`.
2. Change `VERSION` in `idiot_suite\__init__.py` (and copy in any changed addons under `addons\`).
3. Commit and push to `main`.

GitHub Actions tests it, builds the app and the installer, and, because that version has no release yet, tags it `vX.Y.Z` and publishes the release. (Pushing a tag `vX.Y.Z` yourself, or publishing a release with that tag on GitHub, works too; the tag must match `VERSION`, or the build stops.) The app's update check looks at the same Releases page.

## Run or build it yourself

**From source:** install Python 3.10+ and run `python -m pip install -r requirements.txt`, then `run.bat`.

**Build on your PC:** `build.bat` makes `dist\IdiotSuiteCompanion\`, and also `dist\IdiotSuiteCompanion-Setup-<version>.exe` if [Inno Setup 6](https://jrsoftware.org/isinfo.php) is installed.

## The LLM is optional

Every feature except Chat Filter's labeling works without it, and Idiot Filter still learns in game from your own clicks. In Gear, it lets you ask in your own words, like "something for my feet, but I can't raid"; the answer comes from the sims, never from the LLM. To use it, turn it on in the setup wizard or in Settings.

**The companion can install it for you, only if you allow it.** "Let the companion download and install Ollama and AI models" is off until you tick it, and even then each download asks first (the setup wizard's tick counts as that yes). Ollama's Windows installer comes from the latest official release of [github.com/ollama/ollama](https://github.com/ollama/ollama/releases); before it runs, it must match the release's SHA-256 checksum and carry a valid signature from Ollama, or nothing is installed. It installs silently for your Windows user (no admin) and, like any Ollama install, starts with Windows. The model is downloaded by Ollama itself.

To do it yourself instead: install [Ollama](https://ollama.com), run `ollama pull phi4-mini` (or `ministral-3:3b`), and press *Check Ollama* in Settings. The app only talks to Ollama on this PC, won't install anything for an Ollama address that isn't on this PC, and warns you if Ollama can be reached from other machines.

## Command line

```
python -m idiot_suite status
python -m idiot_suite run            # run modules with new input, then exit
python -m idiot_suite run --force
python -m idiot_suite watch          # scheduler without a window
python -m idiot_suite set run_mode while_playing
python -m idiot_suite import-old "C:\path\to\old\companion"
```

Settings, state and learned data live in `%LOCALAPPDATA%\IdiotSuiteCompanion`.

## Tests

```
python -m pip install pytest
python -m pytest -q tests
```
