# Idiot Suite: project guide for AI coding agents

Shared by Claude Code (via `CLAUDE.md`) and Gemini through the Antigravity CLI, `agy` (it reads `AGENTS.md`
and `GEMINI.md` itself).
Keep project facts here; put tool-specific roles in those two files.

The owner, RealMaeel, sets the direction and decides what goes in. Explain changes in plain words, keep answers
short, and ask before anything hard to undo.

## What this is

- **Idiot Suite**: free WoW addons for **WoW: Forever** (Blizzard's classic-style servers on the modern
  "Midnight" client, interface **16001**), plus **Idiot Suite Companion**, a local Windows app.
- The repo is `RealMaeel/IdiotSuiteCompanion` (public). It holds the companion **and** the addons; the
  companion bundles the addons and installs/updates them on the player's PC.

## Layout

| Path | What |
|---|---|
| `idiot_suite/` | Companion app (Python 3.12+, PySide6). `core/` engine, `modules/` (shared, chatfilter, play, mobstats, gear, guide), `gui/`, `vendor/` |
| `addons/` | The five addons as shipped: IdiotChat (`Filter/`, `Notes/`), IdiotCombat (`Range/`, `MobStats/`), IdiotGear, IdiotLeveling, IdiotProfessions. The parts in folders each have a Lua table of their own. Saved variables keep their first names (`IdiotFilterDB`, `IdiotStashDB`...). Each addon also carries the shared `IdiotSuiteButton.lua` (minimap button and the page with a switch per part; loads first) and a `Parts.lua` that lists its parts; `addon-tests/toc_tests.lua` checks that the copies match |
| `addon-shared/` | `IdiotSuiteStyle.lua`: the addons' shared look (flat, dark, green accents). Edit it here, then copy it into every addon (listed right after `IdiotSuiteButton.lua` in each `.toc`); the tests fail if a copy differs. `IdiotSuiteSynced.lua` (every addon but Idiot Chat): takes over what other computers changed. A new saved value is shared by itself; list it in `core/savedata.py` if it belongs to one PC or needs to go deeper than one item |
| `addon-tests/` | The addons' Lua tests (mock WoW API). Not shipped |
| `tests/` | Companion tests (pytest; a stand-in Qt when PySide6 isn't installed) |
| `installer/` | Inno Setup script (per-user install, no admin) |
| `docs/SPEC.md` | Direction, current behavior and the original design. Read it before changing how a feature works; update "Current behavior" when a decision changes |
| `ci/build.yml` | The GitHub workflow. **Keep `.github/workflows/build.yml` identical to it** |

## Commands

- Companion tests: `python -m pytest -q tests`
- Addon tests: `bash addon-tests/run.sh` (texlua or lua5.3)
- Run the companion from source: `run.bat` (or `python run_companion.py`)
- Build on Windows: `build.bat` (PyInstaller; also the installer if Inno Setup 6 is installed)

Run both test suites before every commit. A change isn't done until its tests pass.

## Releasing

Bump `VERSION` in `idiot_suite/__init__.py` and push to `main`. GitHub Actions runs the addon tests,
the companion tests (Windows, real Qt), sims every spec with the real WoWSims engine (reported, not
blocking), builds the app and installer, and publishes release `vX.Y.Z` with the Setup .exe, portable zip
and `SHA256SUMS.txt` (the app's "Update now" refuses an installer not listed there). A push without a new
VERSION publishes nothing.

When an addon changes: bump its `## Version` in its `.toc`, change it under `addons/`, and release a new
companion version so installed copies update.

## Rules that must not be broken

- **Addons stay free and readable**: no obfuscation, no ads, no in-game donation asks.
- **The companion stays local.** No cloud AI: chat logs hold other players' messages. The one way out is sharing between
  the player's own computers (`core/sharing.py`): off until they pick a synced folder, plain files only, and never the
  chat log or who said something. Other addons and their settings go there only if the player picked them or turned on "Same addons on all PCs" (`core/samefiles.py`), and settings never if
  they hold chat lines (`modules/othercomputers.py`). The LLM (Ollama) is
  always optional and only ever talks to `127.0.0.1`; never install for, or send to, any other address.
- **No scraping** of Wowhead, Icy Veins, Blizzard or similar. Downloads only from the WoWSims Forever GitHub
  repo/releases, Ollama's official GitHub releases, this repo's releases, and the GitHub releases of addons the player updates or adds
  (`core/github_addons.py`), and only after the player agreed (settings `gear.downloads_ok`, `llm.allow_install`, `addons.github_auto`,
  or a press of the button). Never from CurseForge, by API or otherwise: its terms rule out other addon managers. Verify checksums/signatures before running
  anything downloaded.
- **Never delete or overwrite a player's other addons or their settings without a backup**, and only change them while WoW is closed
  (`library.swap`, `othercomputers._write`).
- **Never overwrite what the companion learned** when updating addons: `IdiotChat/Filter/LearnedModel.lua`,
  `IdiotCombat/MobStats/MobStatsLearned.lua`, `IdiotGear/GearWeights.lua`, `IdiotLeveling/GuidePicks.lua`, `IdiotLeveling/GuideFixes.lua`, `IdiotLeveling/GuideTalents.lua` and the `Synced*.lua` files (see `core/addons.py`).
  The copies under `addons/` are empty placeholders: keep them that way.
- **License**: our own code is PolyForm Noncommercial 1.0.0 (`LICENSE`), so don't call the project open source. Code taken from
  others keeps its own license.
- **Credit MIT code**: WoWSims Forever (sim engine; talent trees in `IdiotLeveling/TalentTrees.lua`, made by `tools/gen_talent_trees.py`) and WowSimsExporter (talent export in
  `IdiotGear/Talents.lua`), What's Training? and LibProfessionDB (recipe data in `IdiotProfessions/`), each with its license file.
- No personal data in the repo (real names, account names, character names in fixtures: use made-up ones). The owner is
  RealMaeel everywhere.

## WoW: Forever facts that trip people up

- `Wow.exe` has the same name as retail; the companion checks the process path contains `_forever_`.
- SavedVariables are written only at logout to character select or `/reload` (Wow.exe keeps running).
- Combat logs are one file per session (`WoWCombatLog-MMDDYY_HHMMSS.txt`); the chat log is `WoWChatLog.txt`.
- The client has "secret" values in combat: check with `issecret` before using names/GUIDs from events.
- Addons can't change friendly nameplates inside instances; nameplate features must fail quietly there.
- Pawn on Forever counts "+1%" hit/crit/haste/expertise as 1 point of the rating stat. Idiot Gear
  feeds Pawn through its plugin API, merging simmed weights into Pawn's own starter scale.
- WoWSims Forever only ships `defaults.siml` for 7 specs; the rest are assembled in `modules/gear.py`
  (`BUILT_SETUPS`). Items missing from the sim's database are left out (`sim_known_items`).

- Idiot Leveling (quests, vendors) and Idiot Professions (vendors) read QuestieDB through its public API (`GetLibQuestieDB`). Never copy QuestieDB's or Questie's data
  into this repo: their license is unclear. The game itself says what is tradable (bind type) and how many are wanted.

## Style

- Plain, short user-facing text. Settings default to the safe choice; anything that downloads, installs or
  stops a program is opt-in and says so.
- Small focused changes; match the surrounding code. Lua: no globals except the addon's SavedVariables.
