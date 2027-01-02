# Idiot Suite

Five free addons for **World of Warcraft: Forever**, and a Windows app that makes them smarter. They guide you while leveling, tell you which gear and materials to get, keep junk out of your chat, help you in a fight, and show what killed you.

**[Download the latest version](https://github.com/RealMaeel/IdiotSuiteCompanion/releases/latest)** · [Player guide](docs/GUIDE.md) · [Report a problem](https://github.com/RealMaeel/IdiotSuiteCompanion/issues)

![The leveling guide: where to quest next, why, what to buy first and every stop in order](docs/images/leveling-guide.png)

*The leveling guide. Pictures of addon windows on these pages are drawn from the addons' own code with example data, so icons show as plain squares.*

## The addons

| Addon | What it does | Open it with |
|---|---|---|
| **Idiot Leveling** | A leveling guide in the game: which zone to quest in next, the next stop with an arrow to it, and what to buy before you go. Shows where the items of your quests come from. Also routes for class quests, mounts, keys and dungeon quests. Marks the next talent in the game's own talent window, and the mobs your quests still need. | `/ilevel guide` |
| **Idiot Professions** | The cheapest or fastest route to 300 for a profession, with one shopping list for all of it. Shows which of your characters or which vendor has the materials you're missing, and which gear you can craft that beats what you wear. | `/iprof` |
| **Idiot Gear** | Stat weights worked out for your own gear and talents, shown in Pawn, and a list of what to get next. Says whether a two-hander or a one-hander with an off-hand is better. Small icons in your bags say what to sell, auction, keep or send to another character. | `/igear` |
| **Idiot Combat** | Bars for which spells can reach your target, and crowd control bars you click to cast again. Reminders for missing buffs. HP and mana numbers on the target frame, with icons for what a mob resists and the dangerous things it does. | `/icrange` (range)<br>`/icmob` (mobs) |
| **Idiot Chat** | Hides or dims spam, trolling and topics you choose, and learns from your clicks. Keeps notes on players, and warns you when someone you marked is in your group. | `/if` (filter)<br>`/pnotes` (notes) |

Had the seven addons from before version 0.17, like Idiot Filter or Idiot Stash? The companion moves them into these five, with your settings. [What changed](docs/GUIDE.md#coming-from-the-seven-earlier-addons)

Install all five or just the ones you want. In the game, **Options > AddOns > Idiot Suite** turns each main part on or off.

They share one minimap button. `/isuite` shows or hides it.

## The companion app

Idiot Suite Companion installs the addons, keeps them up to date, and does the heavy work outside the game. By default it waits until you log out or close WoW, so it doesn't slow down your game.

- **Play:** tips and macros from your combat log, a recap of each death, and a list of the mobs most dangerous to you.
- **Gear:** simulates your character with [WoWSims Forever](https://github.com/wowsims/forever) and puts your upgrades in the order to get them.
- **Leveling:** follow the talent order of a guide you like, and the game marks those talents for you.
- **Mob Stats:** learns resists and abilities from your fights.
- **Chat Filter:** with an optional AI model that runs on your own PC, settles most of the messages the filter wasn't sure about.
- **Addons:** installs and updates the Idiot Suite addons you pick. Also lists your other addons, updates the ones published on GitHub, and finds addons that do the same job.
- **Several computers:** keeps your addons, settings and learned data the same on all of them, through your own synced folder.

![Play tips from a combat log, with a macro to copy](docs/images/play-tips.png)

![A death recap: what hit you, and what looked ready to use](docs/images/death-recap.png)

## Install

You need Windows and World of Warcraft: Forever.

1. Download `IdiotSuiteCompanion-Setup-<version>.exe` from the [latest release](https://github.com/RealMaeel/IdiotSuiteCompanion/releases/latest) and run it. It doesn't need administrator rights.
2. Windows may show a blue SmartScreen warning, because the app isn't code-signed. Choose **More info**, then **Run anyway**.
3. The setup asks for your WoW Forever folder (`World of Warcraft\_forever_`) and account, and which addons you want.
4. If WoW was open, close it and start it again.

Some features use other addons, which you install yourself: **Pawn** (gear weights in tooltips), **QuestieDB** (needed by Idiot Leveling, and for vendors in Idiot Professions), **Auctionator** (prices, selling tips and shopping lists), and **What's Training?** (where recipes are taught or sold).

Prefer not to install? Download the `portable.zip` instead, unzip it anywhere and run `IdiotSuiteCompanion.exe`.

## Update

The companion looks for a new version each time it starts. Press **Update now** on the About tab to install it; nothing is downloaded before that. It then updates the addons you have, or waits until WoW is closed. A portable copy links to the download page instead.

## Your privacy

- Your logs and what the app learns stay on your PC. There is no account, no tracking and no cloud AI.
- The app reads files WoW writes, and writes files the addons load. It never touches the running game.
- It goes online to check for updates, and to download the gear simulator or the AI model if you agree to that. If you update other addons with it, it asks GitHub for those too.
- If you play on several computers, you can share your filter, notes, guides, learned data and, if you want, all your addons with their settings through a folder that Google Drive, OneDrive or similar syncs. This is off until you pick a folder.
- **Good to know:** two addons turn on WoW's own log files at login. The chat log holds everything in your chat window, whispers included. You can turn both off; [the guide says how](docs/GUIDE.md#wows-log-files).

## Good to know

- Healer and tank specs aren't simulated yet. They get the recommended gear list without damage numbers.
- Some play tips are for mages only so far, and tips read English spell names.
- The suite is new and changes often. Little tested in the game so far: the profession guide and shopping plans, craftable upgrades, comparing one hand with two, selling tips in your bags, reputation notes and your own talent order in the leveling guide, where quest items come from, the danger warning and ENRAGED alert, and unused potions in death recaps. If one misbehaves, please [report it](https://github.com/RealMaeel/IdiotSuiteCompanion/issues).

## More

- [Player guide](docs/GUIDE.md): first steps, how to use each addon and tab, all commands, and fixes for common problems
- [Developer guide](docs/DEVELOPING.md): run it from source, test, build and release
- [Spec](docs/SPEC.md): where the suite is going, and how each part works and why

## License

Idiot Suite is free to use, change and share for anything noncommercial, under the [PolyForm Noncommercial License 1.0.0](LICENSE). If you pass it on, changed or not, include the license and its "Required Notice" line.

Don't use it to make money. For any commercial use, ask **RealMaeel** first by opening [an issue](https://github.com/RealMaeel/IdiotSuiteCompanion/issues).

If you use it in your own app, addon or website, please also credit **RealMaeel** where people can see it, with a link to [this project](https://github.com/RealMaeel/IdiotSuiteCompanion). That's a request, not a condition of the license.

Parts taken from other projects stay under their own MIT licenses: [WoWSims Forever](addons/IdiotLeveling/LICENSE-WoWSims.txt) (also for the spell and item data in the companion), [WowSimsExporter](addons/IdiotGear/LICENSE-WowSimsExporter.txt), [What's Training?](addons/IdiotProfessions/LICENSE-WhatsTraining.txt) and [LibProfessionDB](addons/IdiotProfessions/LICENSE-LibProfessionDB.txt). Keep their notices too if you reuse those parts.

## Credits

Gear simulations by [WoWSims Forever](https://github.com/wowsims/forever) (MIT). Talent trees and level 60 builds in Idiot Leveling are WoWSims Forever's too. Talent export code from [WowSimsExporter](https://github.com/wowsims/exporter) (MIT). Recipe and skill tier needs in Idiot Professions from What's Training? by Sveng (MIT), recipe materials and skill colors from LibProfessionDB by Pimptasty (MIT). The optional AI model runs through [Ollama](https://ollama.com). The app is built with Qt for Python (PySide6, LGPL).

Idiot Suite is a fan project. It isn't made or endorsed by Blizzard Entertainment.
