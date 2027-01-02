# Idiot Suite: direction and design

Idiot Suite makes WoW: Forever easier to play well: less junk in chat, clear information in a fight, and honest advice about your gear and your play. The addons do what has to happen in the game. The companion does the heavy work outside it, on the player's own PC.

**Where it's going**

- **Learn, then stop asking.** Anything the player has settled once stays settled, and the suite takes on more of the reviewing itself.
- **Advice from real data.** Tips, warnings and upgrades come from the player's own logs, their own gear and real simulations, and say what the data can't show.
- **Show the one thing that matters next**, not a wall of numbers.
- **Never in the way.** No doubled displays, no load while playing by default, and nothing that acts for the player.
- **Private and free.** Local by default, with the LLM useful but always optional.

**How to read this document:** [Current behavior](#current-behavior) says how things work today and why. The [original design](#original-design) below it is the first version's plan, kept for its technical detail. Where the two disagree, current behavior and `AGENTS.md` win. When a decision changes, update current behavior.

## Current behavior

- **One look for all addons**: flat, dark, green accents, drawn by one shared file (`addon-shared/IdiotSuiteStyle.lua`) that
  every addon carries. Windows use its pieces instead of drawing their own. Item tooltips and the game's own Settings pages
  keep WoW's look, because other addons share them. Windows are solid, and the one opened or clicked last is in front of the others.
  The larger ones can be resized by the right edge, the bottom edge or the corner, down to a size where everything fits, and keep their size.
  Small boxes and the panels beside the profession window have a fixed size.
- **Addons ship inside the companion.** Setup installs them; the Addons tab and each
  start update the ones a player has, never overwriting what the companion learned.
- **Five addons, one per job** (from 0.17.0): Idiot Chat (filter, player notes), Idiot Combat (range, Mob Stats), Idiot Gear,
  Idiot Leveling (quest shopping lists, quest icons and nameplate bars) and Idiot Professions (materials, plans, profession
  leveling). They replace seven whose names didn't say what they were for. An addon made of two parts keeps each in a
  folder and a Lua table of its own (`Filter/`, `Notes/`, `Range/`, `MobStats/`). Saved variables and old commands kept their names.
- **Choosing addons and parts:** setup and the Addons tab have a tick per addon. Unticking one takes its folder out (WoW closed)
  into the companion's backup; the game keeps its saved data, and installing it again brings back what the companion had written.
  Automatic updates never install an addon the player doesn't have. In the game, one page (Options > AddOns > Idiot Suite) has a
  switch for each addon's main parts, all on by default. Kept simple on purpose: two to four switches per addon, no switch for a
  detail; those stay in each part's own options. An addon lists its parts in `Parts.lua` with `IdiotSuiteButton.AddPart`. A part
  that is off shows nothing, does no work and keeps its saved data; its command says how to turn it on (`IdiotSuiteButton.SayOff`).
- **Moving from the seven** (`core/regroup.py`): with WoW closed, the companion backs up, puts the old saved data together under
  the new addons' names, brings over what it learned, and takes the old folders out, because old and new must never load
  together. If a step fails the old addons go back. A half the player didn't have starts turned off, so nobody gets chat
  or combat logging they never chose.
- **AI model advice** (`core/specs.py`): setup and Settings read the graphics card and its memory (DXGI), the RAM and WoW's
  graphics settings (`WTF/Config.wtf`, only read), and recommend a model and whether it can work beside the game. What WoW uses is
  estimated from quality, screen size and render scale, set to match one measurement (3.9 GB at 1920x1200, quality 7). Only models
  that did well in `tests/try_*_llm.py` are recommended, because the prompts are tuned per model. "No model" is a valid answer
  for a weak PC. The first setup starts from the recommendation; after that it only changes something when the player clicks. It
  never turns the LLM on and never downloads. The player picks the model: the list shows every tested one with its maker,
  country, size and whether it fits this PC, and the recommendation is only marked.
- **Updates:** a check at every start plus "Check for updates"; **Update now** downloads the installer, checks it
  against the release's SHA-256 list, installs and restarts (only when the player presses it). Releases are
  published automatically when `VERSION` changes on `main`.
- **Ollama can be installed by the companion**, only with the player's permission ("Let the companion download
  and install Ollama and AI models", off by default; asks before each download). Official GitHub release only,
  checksum and signature checked. The companion starts Ollama when it starts (setting, on), and "Closing the
  window quits the companion and stops Ollama" is an option (off).
- **Chat Filter:** loads the model before labeling, splits batches that time out (down to 5), remembers the size;
  never writes an empty model over a learned one.
- **Gear:** runs as soon as the player logs out to character select (Wow.exe keeps running). Simmed weights are
  merged into Pawn's own starter scale for the spec (stats the sim doesn't measure keep Pawn's values; hit and
  expertise below 60 too), with no normalization. **Set bonuses** are scored and added to the Idiot Gear score
  in Pawn. All classes' damage specs sim: specs without a `defaults.siml` are assembled from WoWSims' rotation
  files and builds; Retribution uses its APL. Items the sim doesn't know are left out. Tank and healer specs keep
  Pawn's scales. No built-in default weight table: without the companion, Pawn's own scales apply.
- **One hand or two** (`IdiotGear/Hands.lua`): Pawn skips weapons of the other kind than the one held, so Idiot Gear compares both hands
  together, before and after, with the best partner from the bags. Plain sums overrate one-handers for retribution paladins (about 6% at
  level 21, 12 to 19% at 60) and warriors, so the companion sims three plain two-handers and three one-handers (and pairs, for warriors)
  on the character and writes the gap as `hands` in `GearWeights.lua`. That brought other one-handers within about 1% for the paladin
  at 21 and about 5% for warriors. Without sims a fixed share stands in. Protection always keeps the shield. Closer than 3% is "about as good".
  Used in tooltips, bag tips, mail to other characters, craftable upgrades and quest rewards. Weapons of the other kind are never marked to sell.
- **Crowd control bars** (`Range/Control.lua`): a clickable bar per crowd control spell the player knows. The client ignores
  clicks aimed at nameplates, so a bar aims at the focus: the first click makes the target the focus, later ones stay on it.
  A bar must never hit another mob than the one it names, so when it can't be sure it does nothing and says so. Addons can't
  read a mob's debuffs in combat: the game's aura container draws the time, and the addon only follows its own casts. What a click does can
  only change out of combat; a cast that starts a fight is sent just before it, which is when the bar is aimed by name.
  The group's crowd control isn't shown. A strip above the bars drags them, out of combat only (the client's rule for clickable
  windows); until they've been moved once, they stay 20 seconds after a fight so that it can be found.
- **Mob Stats:** learns mob abilities (enrage, fear, stun, sleep, charm, extra attacks, heals, flees and more) and
  shows them as icons; says "no resists" for learned mobs that resist nothing. Shows ENRAGED while the target is.
- **Mob Stats, one set of numbers:** Idiot Combat's HP and mana numbers win on the target frame. The game's and other
  addons' numbers on those bars are made invisible while ours show; no game setting is changed.
- **Quest icons on nameplates** (Idiot Leveling, `Plates.lua`): a small icon on mobs the player's quests still need, removed when
  that part is done: crossed swords to kill, a bag to loot, a shield for an escort (`ns.SIGNS`, shared with the guide). Never "!" or
  "?", which mean quest givers. The game's own unit tooltip says so; Questie's public API is asked where it says nothing. The game's
  raid marks aren't used: addons can't place them on their own, and there are only 8. Questie's nameplate icon is made
  invisible while ours shows. Health bars show only on mobs the player fights (default; names stay), or bars and names are
  hidden in crowds, always or never, by making them invisible: the target, mobs fighting the player, players and raid marks stay, and nothing is hidden inside instances.
  Mob names are colored like the game's floating names (hostile red, neutral yellow, tagged grey), because
  the game writes them white on a nameplate and leaves the color to the bar.
  While quest icons are on, `nameplateMaxDistance` (45 yards by default) is raised as far as the client takes it, unless the player
  set a distance; it goes back when they are turned off.
  The guide window has one tick for it. When nameplates are off and a quest needs mobs, the addon asks once per login whether to
  turn them on, and the guide window shows a button for it; nothing changes without a click.
  The icon sits above the name, because the level box, raid marks and elite mark are beside the bar. An escorted character gets a
  bigger one: the giver of a quest on the log with specialFlags 2 whose text asks to keep them safe, until it is complete or failed.
  Friendly NPC nameplates are turned on for that and put back afterwards, with the other friendly bars hidden meanwhile.
- **Chat filter:** guild-recruitment topic and a limit on repeated ads.
- **Chat filter, combinations instead of words** (`Filter/Senses.lua`): "head" is the Onyxia world buff or a sexual joke, so words like it
  are read from the words around them, then from the last 3 minutes of that channel; still unclear is gray. A clear joke is hidden by the
  Sexual Jokes topic (on by default), also in questions, group calls and links. Where the game is meant, what was learned about
  the word and the LLM's earlier verdict on that exact message don't count as junk. A word with two meanings is never evidence by itself, and one learned
  word can only gray out a message with more than 3 real words. The LLM's prompts don't mention these words: with an
  explanation of "head", phi4-mini called more buff messages junk (4 of 8 right instead of 6; `tests/try_local_llm.py`).
- **Player notes:** marks above tagged players' nameplates (bigger, glow for bad categories, optional
  label), a switch for friendly nameplates, icons next to names in chat.
- **Notes use first and last names.** Forever's right-click menu gives the last name as
  `surname`, not `server`; reading the wrong one saved first names only, so chat icons never matched. Old
  first-name notes are kept but not guessed at: the player's menu offers "Use Your Old ... Note", or add the last
  name with Edit. The chat icon now sits inside the name's brackets.
- **Addon updates wait for WoW to close.** The companion updates the installed addons when it
  starts; if WoW is open then, it says so and does it as soon as WoW closes. Before, it skipped them silently.
- **Idiot Suite minimap button** shared by all the addons, with an option to hide it.
- **Working on it:** the repo is set up for Claude Code (builds) and Gemini through the Antigravity CLI (design
  and review); see `AGENTS.md`.
- **Update check:** runs every time the companion starts, plus "Check for updates" on the
  About tab. Installing still takes a press of **Update now**.
- **Gear follows what's current**: after the weights, the companion looks for upgrades in
  WoWSims Forever's recommended gear sets for the spec (pre-raid, raid) and its item list, and sims each one on the
  character; leveling characters get the best items for their level. Shown on the Gear tab, in item tooltips and with
  `/igear next`. Healers and tanks get the recommended list without gains. The lists come with the engine's
  release, so "Download new sim engine and gear list versions automatically" (off by default, about once a week) keeps rotations,
  weights and lists current together, and a new engine sims everyone again. Changes in the lists are shown.
  Not used: Warcraft Logs, because its API terms don't allow showing its data in add-ons or keeping copies, or
  putting a key in a project whose code is public; guide sites, because of the no-scraping rule.
- **An ordered path of upgrades**: this item in this zone next, then that one. What the
  character's level can do comes first (the places that help most first), then dungeons still too hard, then raids.
  Each step is simmed with the earlier ones already worn, and nothing is listed that is replaced right after. Random
  world drops are mentioned under the path. The addon saves professions, so gear only its crafter can wear shows for
  crafters only; until a character's professions are known, it is mentioned under the path. A two-hander is never
  paired with an off hand, and at 60 easier places are listed as well as raids. The order comes from the
  sims and the item list, never from the LLM; with the LLM on, "I can't raid" and the like give a path that fits.
- **The LLM in Gear** (optional) only works out what a question in the Ask box means, choosing from fixed lists (slots,
  and ways of getting gear to skip or keep, like "I can't raid"). The sims give the answer and the code words it.
  Letting phi4-mini write plans and answers was tried on real characters and dropped: it
  named wrong items and made up reasons. Without the LLM, item names, places and slots still work, typos included.
- **Chat check decides by itself.** Only dimmed (unsure) messages count as **Needs you**; confident hides, your rules and your
  topics don't. Confirm or Rescue settles that exact message for good, with or without the LLM. With the LLM on, the
  companion also settles what was hidden or dimmed: it reads the lines around each message in its own channel, follows
  your earlier decisions, and leaves only the unsure ones. phi4-mini mixes messages up
  when asked about several at once, so each gets its own question, and an exact message is only settled for later
  after several matching answers. `tests/try_local_llm.py` scores an installed model on made-up chat. The LLM alone never fully hides trade posts, links, group
  calls or questions. Labeling goes channel by channel with the lines before and after, and asks Ollama for an
  8,192-token window (a longer prompt is silently cut). The LLM stays optional.
- **Play Tips**: the companion counts your own casts in the combat log and shows tips with the
  count behind each, plus a macro to copy where one helps. Tips and macros are fixed rules in `modules/play.py`, not
  written by the LLM, and a macro you already have hides its tip. Press and hold
  doesn't seem to repeat macros (player reports, not confirmed by Blizzard), so each macro says so, and a spell you spam (20 or more
  casts and 15% of all your casts) gets plain advice or no tip instead of a macro. Ground-target, focus and interrupt
  macros are always offered. A box to ask the LLM
  about your play was tried and left out: phi4-mini sorted only 12 of 20 new questions right. General tips work for every class; the
  ground-target, focus, channel and mana tips are mage only so far. Spell names and error texts are matched in English.
  The log has no key presses, macros used or current target, and no reason for a stopped cast, so tips say so.
- **Comments on Play tips**: a comment can stop some casts from counting
  (stops to cast a named spell), hide the tip, or just be kept; it applies to later logs too. The app looks for a spell
  name in the text and the player confirms the effect, so it works without the LLM. Stopping a cast to use a Missile
  Barrage proc is seen in the log and never counts. Arcane Missiles is logged once per missile and counted per cast.
- **Missed interrupts**, one tip on the Play tab (`modules/interrupts.py`): enemy casts that landed
  on you, by enemy and spell, and which to save your interrupt for. The log doesn't say which casts can be stopped, so
  physical ones are left out and spells seen being stopped are named. What the interrupt could have stopped counts one
  cast per cooldown and only casts that took 5% of your health or more; the log doesn't show range, so it reads "up to".
  The tip appears from 5 such casts. Pet interrupts, stuns and enemy heals aren't covered, and enemy players never are.
- **Death recaps and unused procs**, on the Play tab. A recap (`modules/deaths.py`) covers up to 10
  seconds before a death: health, damage by enemy and ability, stuns, mana, and defensive spells used or that looked
  ready. "Ready" comes from the last use and the normal cooldown (from WoWSims Forever's spell data), so the tab says so;
  a spell never cast in a log can't show. The last 20 deaths are kept, 10 shown, and enemy players are never named.
  Free Arcane Missiles (Missile Barrage, 15 seconds) are counted as used, run out in or after a fight, or replaced. The
  tab always shows the count; a tip appears only from 5 wasted in fights and 10%.
- **Missed consumables**, on the Play tab. The log shows a potion you drink but not one left in your
  bags, so Mob Stats records the consumables you carry (`Bags.lua`, a setting, on, kept 7 days) and the companion
  matches it with the log by time (`modules/consumables.py`). A death recap names the best healing potion and healthstone
  that looked ready, and a bandage only after 8 seconds without damage if you've used one before; never for deaths within 2 seconds. A tip
  appears after 2 fights in which casts were refused for lack of mana while a mana potion or gem looked ready. Without a
  bag record (older deaths, setting off) nothing is said. Items and cooldowns come from WoWSims Forever's data. "3 refused casts in one
  fight" isn't used as a rule, because pressing a key a few times reaches it.
- **Damage over time, spell ranks, broken crowd control**, on the Play tab. Five ideas were first
  checked on a real log. Left out: avoidable damage (the log can't tell what could be dodged) and fights above your level
  (the danger list covers the mobs that hurt you). `modules/spells.py` counts, for spells that only do damage over
  time, how many enemies died before one finished and how many of its ticks landed. The tip needs 10 landed, 5 and 40%
  that died first, and at most 65% of the ticks. The rank tip compares the highest rank you cast with your level, which the
  log doesn't have: it comes from Idiot Gear, or at least from the ranks you cast. A spell also cast at its
  newest rank never counts, and ranks from level 60 are left out because many come from books. Hiding it hides
  just the spells and ranks shown. Ranks and ticks are in `modules/spell_data.py`, generated from WoWSims Forever's data. A death
  recap says who broke your last crowd control and with what, only if that mob then hit you; roots are left out, and other
  players are never named. Counting only casts made after you reached the level was left
  out, because the log doesn't say when that was. Counts made by 0.10.0 are kept, and the logs still there are read once more for these.
- **Danger list**: `modules/danger.py`, counted by Mob Stats from the same log lines, per
  character, over the last 20 fights with each kind of mob. A mob is dangerous if its kind had a part in a death (30% of the
  damage in the last 15 seconds, and 20% of your health then or over the fight), or costs 40% of your health on average (60% if
  there was only one fight). Shown on the Play tab; `MobStatsLearned.lua` hands the dangerous ones to the addon, which
  shows KILLED YOU or HITS HARD above the target, not for mobs 8+ levels below. Mobs not fought for 30 days drop
  off. A stricter rule,
  50% over 3 fights, was tried: on real logs it missed the elites met once or twice, which are the ones worth a warning.
- **Sharing between the player's own computers.** Off until the player picks a folder that Google
  Drive, OneDrive or similar syncs; the companion has no sign-in and sends nothing itself. This is the one exception to
  "nothing leaves the PC", so the companion first says what goes in the folder: player notes and whitelisted players
  (names), the text of messages the player confirmed or rescued, rules, topics, settings, Play tab comments, and learned
  counts. Never the chat log, or who said something. Settings of the PC itself (paths, account, LLM and model, run mode)
  and simmed stat weights stay local. What clicks in game taught (Confirm, Rescue, right-click, reset clues) travels as word
  counts, so older answers count too.
  Each computer writes only its own files (`core/sharing.py`), so there are no conflict copies. Choices are merged item
  by item, newest change first, and removals are remembered (`core/choices.py`); counts are kept apart per computer and
  added up by the reader. The addons take over changes from `Synced.lua` at login or `/reload`, and skip any the player
  changed there meanwhile. When two computers start sharing with different settings, the one that started first wins.
  Changes count from the logout or `/reload` that saved them. A wiped WTF folder removes nothing elsewhere. A computer
  without the LLM uses what the others' LLM learned. With several WoW accounts on one PC, only the account picked in
  Settings is shared.
  Idiot Combat, Gear, Leveling and Professions are shared item by item as well (`core/savedata.py`): settings and switches, each character's gear,
  bags, bank and mail, bag marks, shopping plans, and what the leveling guide learned or was told. So bag tips know every character on every PC. Values
  travel as Lua text that must read back as plain data before it's written into a file the game runs. When two PCs first meet, the
  newest look at a character wins. Crafts for the skill-up estimate are counts: each PC sends its own, and the addon adds the others' (`SyncedCrafts.lua`)
  without saving them. The kill times behind a character's pace work the same way (`SyncedPace.lua`). What was learned about a quest is an item per
  thing: places found, wrong places, what the player said, how it ended; so what two PCs learned about the same quest on the same character is put
  together. Topic words of the chat filter keep the higher count of each. Only the same thing changed on both PCs before they synced goes to the newest. Window places, typed notes that wait for the local AI, and Mob Stats' bag records stay on their PC.
- **Addon updates don't wait for other work.** Once WoW closes, the waiting addon update installs even
  while chat is being labeled. Swapping an addon folder and writing a learned file into it never happen at once
  (`addons.LOCK`), also when the player presses the button in the Addons tab.
- **Shopping lists by zone** (Idiot Leveling): for the zones a character can level in, the quest items to buy or
  gather beforehand, and Auctionator shopping lists of what is missing. In game only; the companion just installs it.
  Quests come from the player's own QuestieDB addon at run time, never bundled. "Instant" means bringing the items
  finishes the quest; only those show at first. A "Send All Zones" button makes one combined list,
  for shopping for many zones in one trip. Vendor items stay off the lists unless asked for.
  With Idiot Professions on (`IdiotSuiteButton.buyOrMake`), its "Buy it or make it" choices show below each item, and the cost and the Auctionator lists count what is bought then.
  Each vendor item names a vendor of the player's faction and where they stand, the quest's zone first, so players don't overpay. An item only the other faction's vendors sell counts as an auction house item.
- **Leveling guide** (Idiot Leveling, `/ilevel guide`): all of it in game, with one switch. `Route.lua` goes through each zone's open quests
  the way a player would (nearest stop with the most to do), adds up XP and time, and plans up to six zones ahead, a bit per frame.
  Time per mob depends on the class, on what Mob Stats learned in the player's own fights (resists, deaths, silences) and, without that, on
  the mob's name for casters. A quest reward that beats what is worn counts as time saved later; stat values come from the companion's
  sims when there are any (`Rewards.lua`). The guide itself says what to buy before going to a zone: a count on the zone in the route, the
  items at the top of the zone's page with a button to its shopping list, and a button in the next-stop box. These come from the shopping
  list (`ns.ToBuy`), vendor items included, and disappear with its switch. The route is live: it starts
  where the player stands, takes what lies on the way first, and is worked out again after 100 yards, sooner when something to hand in is clearly closer than the next stop (that then goes first), on entering a zone (never during a flight or
  a fight). The place the player is heading for is kept unless another is much better, so it doesn't swing back and forth. Work in an area is put off while quests that open for the
  same area can be opened elsewhere in the zone first, but only when going through the whole zone that way comes out faster (`wait` in `R.WAYS`). Coming from more than
  5000 yards away, a zone starts where most is to do. Questing in another good zone makes that the current one. Group, elite and dungeon quests
  are not routed; every quest of a zone that is left out is listed with its reason (`R.LeftOut`). The window and the next-stop box's title bar show how much of a zone is done (`R.Progress`): quests handed in out of those the guide would route there at any level, without group, unplannable and skipped ones. Escorts are part of the route; repeatable quests, those of the other faction, of events, and those that need a
  profession or standing the player lacks are not listed. All times are estimates, only
  meant to compare zones. Quests come from the player's QuestieDB at run time, never bundled. `Classes.lua` holds talent order and
  spell advice per class in the project's own words; trees and level 60 builds are WoWSims Forever's (MIT), and a test
  checks that every point can be taken when it's its turn. The local LLM will only pick, and is switched off (`READY` in
  `modules/guide.py`) until a model has done well on it: `modules/guide.py` gives it up to five zones that are
  all at least 70% as good as the best, with plain facts, and it answers with a zone and reasons from fixed lists. The addon checks the
  pick again, shows only reasons that are true, and never lets it move the player out of a zone they've started or override their own pick.
  `tests/try_guide_llm.py` scores a model on this. The arrow to the next stop (TomTom, else the map pin) is an option of its own, apart from the next-stop box. Work that is spread over a place (two or more
  spawns near each other) is shaded as an area on the minimap (`R.Areas`, `G.Shade`), drawn by the addon because TomTom only knows points; its dot is hidden then. Single places keep TomTom's dot, a bit smaller.
- **Order of the stops** (`Route.lua`: `Stay`, `BestStay`): each step weighs distance, how much is to do there and whether handing in now means
  coming back once more. The zone being quested in is gone through with several weightings (`R.WAYS`) and the best XP for the time wins. Zones are
  compared with the first weighting only. Replays of eight characters: 12% less walking, 4% less time than without it.
- **Where quest items come from** (`Sources.lua`): for each item a quest still misses, the best way to get it, and one more: mob, object, vendor,
  container, or the quest that rewards it with what that one takes, all read from QuestieDB at run time (never copied). Preferred are the
  quest's own zone, normal mobs and higher drop rates. Who of the player's characters can make it comes from Idiot Professions
  (`IdiotSuiteButton.makers`, `ns.WhoMakes` in `Make.lua`). Disenchanting, fishing and battleground items are a short list by hand. Without any
  source it says so, and names who to talk to when the objective is a talk. Items without a source are learned from looting and from
  talking to someone (`IdiotPrepDB.found`). Shown on the tooltips of the quest log, the tracker and the item, in the guide window, and in the
  next-stop box only for where the player is or the quest they follow. Quests are looked up one per frame.
- **Important and dungeon quests in the leveling guide** (`Goals.lua`): one list in the guide window chooses what the route is for: leveling
  (the default), important quests, or one dungeon. Important are class quests (QuestieDB's class sort), mounts (by their text) and keys (what
  each opens is written in `O.OPENS`). A dungeon's quests are those sorted under it, or with something that can only be done inside. `O.Before`
  follows what comes before a quest and `O.Path` puts it in order, across zones, at any level: closest first, the dungeon once nothing
  outside is left. Each quest says who gives it and where. Quests from another season that nobody was seen doing in Forever are left out.
  In the leveling route important quests are marked, weigh more, and are suggested when they start elsewhere.
  Each says what it is for (`O.Gives`): the game's own reward spells once it has loaded the quest, else a short list written by hand (`O.TEACHES`,
  `O.LEADS`, by ID, so names come in the player's language), then QuestieDB's reward items. Quests before it say what they teach or lead to.
  Spells the character already has aren't named, and when nothing is known it says so.
- **Reputation in the leveling guide** (`ns.Lacks`): the reputation a quest asks for comes from QuestieDB, the character's standing from the game.
  Quests without it are not routed but named with what is missing: under the zone, and in the dungeon and important lists (also for quests that
  come after one). `UPDATE_FACTION` brings them in, or takes them out when reputation is lost. Where QuestieDB doesn't know a condition, the giver does:
  a quest the route goes to that isn't in the giver's list is set aside until the next level or change in reputation (`G.refused`, not saved).
- **Level 60 is the last one** (`ns.Route.MAX`): no talent is listed or marked for a level after it; with all points spent the talent window says so.
- **Group quests in the leveling guide**: left out until the player takes one; from then on it's routed like the others and marked "bring a group"
  (not in a dungeon, and only up to a level above the character). The box names one at its giver when its place is on the route (`R.Also`).
- **Trips and quest log in the leveling guide** (`Route.lua`: `Trip`, `Away`, `Start`): a quest that is ready to be handed in elsewhere
  becomes a trip when its XP, with what follows there, is at least as good as killing mobs for that long (less is asked when the zone is
  done, and hardly anything when the player is already there). Otherwise the next-stop box names it under "Hand in later". Trips don't count when
  zones are compared. Every quest in the log is part of the plan, however it got there; failed quests and a full log are said in the box.
  Flight masters come from QuestieDB, and which ones the character knows from the game's own flight map.
- **Learning from play** (Idiot Leveling, `Learn.lua`): the addon notes, per character, where play went against the guide, and corrects what
  it can be sure of by itself, for all characters of the account: a place more than 400 yards from every known one where a quest moved on twice
  (or was finished at once), a quest left out as slow that paid like one in the route or was done on two characters, and a quest dropped on two
  characters. One left out because it takes a group, but done alone, is in the route for characters
  of at least that level; done alone with a world buff, only while they have one too. Quests that had only just opened, or only wait to be handed in, don't count as left out. Three slow quests done lower the bar for slow ones for that character. Kills for quests are timed
  (solo, one kill to the next); the average of the last 40 corrects how long a kill takes that character, from 15 on, between 0.6 and 1.7 times
  the usual. `IdiotPrepDB.learnTally` counts what was seen, to tell "nothing to correct" from "nothing noticed". A quest that opens others is never left out. A corrected
  place says so in the next-stop box. A quest dropped only once goes to the local LLM (`modules/guide_notes.py`), which reads its text and says
  what kind of quest it is (all but ordinary ones are bad for leveling alone; 25 or more of something is counted without it); the answer comes back in `GuideFixes.lua` and only counts for quests that were dropped.
  phi4-mini sorted all 40 quests of `tests/try_guide_notes_llm.py` right, a plain rule 31. Missed hand-ins and quests done out of order
  need no learning: the route starts from the quest log as it is.
- **When each part uses the local LLM** (Settings, Local LLM): chat, the leveling guide with the player's notes, and gear questions each have a
  choice of their own: as I play, after I log out, or off (gear questions: when I ask, or off). `core/settings.py` lists them (`LLM_PARTS`), `llm.parts`
  holds what was chosen, and an unset chat follows the run mode. The run mode is for everything else; "Only when I click Run now" goes for the LLM too.
  A part only uses the LLM where it learns or decides something the rest can't calculate.
- **What's wrong with a step** (Idiot Leveling): each step in the next-stop box has a "..." menu: it isn't here, it's here where I stand, too hard
  (at this level, for a caster, for melee, or fine with world buffs), takes too long, already done, leave it out. The addon corrects the route at once, for the account's other
  characters too where it's a fact about the quest, and the last pick can be undone in the same menu; "Bring back" in the guide window takes all of
  them back. A quest that's too hard comes back two levels later; said for casters or melee it only goes for characters of that kind. One that's fine
  with world buffs is in the route from the level it was said at while such a buff lasts another five minutes, comes sooner than the rest, and its step names the buff. "Something else..." takes a typed note. The companion's local LLM (`modules/guide_words.py`) sorts it into one of those entries or none,
  reading it twice in different ways and only going by what both say,
  after a /reload, and the addon applies it at the next login or /reload and says how it was read. `tests/try_guide_words_llm.py` scores a model,
  and only models that did well there are used (`GOOD` in guide_words.py; phi4-mini isn't one). With another model, or none, the menu doesn't offer typed notes.
- **Next talent on the talent window** (Idiot Leveling, `Talents.lua`): the talents to take now are marked in the game's own window,
  with a line and a button for the build at the bottom left. It only draws its own frames there and calls plain getters, so the
  game's Apply button isn't tainted; points are always spent by the player. Points placed but not applied count. A talent the game
  doesn't allow yet waits its turn. Hidden on someone else's talents and with the guide switched off.
- **A talent order from the player's own guide** (Leveling tab, `modules/guide_talents.py`): the player copies the guide's page in their own browser and pastes it
  (or picks a saved copy), which fills in the order if the page's talent calculator spells it, or clicks, pastes or types the order; only the order and link are kept; it replaces the built-in one for that class and spec, and the game names the site and link. The companion never fetches the page:
  guide sites turn programs away, and that isn't worked around. Orders live in this PC's settings and the generated `GuideTalents.lua`, aren't
  shared, and never come with the app. The addon ignores one that doesn't fit its talent trees.
  The tab says so while the installed Idiot Leveling is too old to read one; the order goes in right after the update. While an addon update
  waits for WoW to close, the companion looks every 2 seconds. The talent window names the guide's site next to the next talent.
- **Selling tips in the bags** (`IdiotGear/Bags.lua`): an icon per item for sell, auction, send to another character or keep, with the
  reason in the tooltip. Fixed rules decide in the game, so tips follow each looted item at once; no AI, because every answer can be looked
  up. Pawn scores the item for this character and, with the scales and gear saved at each character's last login, for the others on the
  same realm and faction. The auction limit is compared with what auctioning pays on top of the vendor price, after the 5% cut. Before
  something is called sellable it is checked against QuestieDB's quests (read at run time), item and equipment sets, "Use:" effects and
  a short list of known secrets; rare soulbound gear new in Forever is kept. In doubt it shows nothing. It never sells or mails.
  Recipe items (`IdiotProfessions/Books.lua`) go to this character if it can learn them, skill high enough or not, then to the others, one
  copy each. They are only called spare when every character with the profession is known to have the recipe, from its last opened
  profession window or a skill still too low for it; for the character being played the game's own "Already known" decides.
  The character's bank shows the same icons while it is open. With ItemTree loaded, which can use all four corners, the icon sits at the
  middle of the right edge; a corner the player picked in Baganator is left alone.
  Full bags offer to delete the cheapest item in the bags marked for the vendor, below rare quality and only on a click.
  Profession materials go by what Idiot Professions knows (`IdiotProfessions/Needs.lua`, asked through `IdiotSuiteButton.materials`):
  each character saves what its leveling routes take, and shopping plans count too. Stacks are handed out in order: this character,
  the others (by mail, unless a vendor sells it). This character's share comes from the bank first and the others' from the bags
  first, so opening the bank doesn't change what the bags say. What is left is kept too while any recipe that still gives skill takes it, learned or
  not and on the route or not: nobody can say how many, and the route changes. Only what no such recipe takes is sold, with the auction
  limit on the whole rest. Ore counts for bars, cloth for bolts and so on. While a known character hasn't saved its professions, or the guide is off, nothing is called spare.
- **Idiot Professions**: where to get what a recipe still needs. A panel beside the profession window
  lists the player's own bank, the other characters that have it, and the handiest vendor; item tooltips say the same,
  and `/iprof` searches everything. The panel goes on the side with room and never covers the window; with no room it stays away. In game only; the companion just installs it. Bags are saved as they change and the
  bank when it is opened; counts older than a day say how old they are. Only what can be mailed is shown: nothing soulbound, and only
  characters of the same realm and faction, as Forever's mail works. Vendors come from QuestieDB at run time, never
  bundled. A shopping plan (`Plan.lua`, `/iprof plan`) keeps "make N of this" for every character on the account: crafters keep their
  own materials first, the rest is shared out over the others once, across all plans, so amounts add up exactly. Sent mail (`Mail.lua`)
  counts as on its way when the game confirms it, and opening the crafter's mailbox replaces that with what is really there.
  It can fill in the mail, but the player always presses Send. What each computer saw stays on that computer; it isn't part of sharing yet. Forever has
  no account bank yet, so none is read. The recipe panel says how to learn a recipe the player doesn't
  know, with its auction price from Auctionator. The next leveling step is always on the profession window (`Strip.lua`): above it, below it or on its title bar, so it needs
  no room beside the window and doesn't depend on the recipe panel. The leveling guide (the button on that line, or `/iprof level`) is a profession's whole route to
  300 at the lowest cost or in the least crafting time (the player picks; kept as `IdiotStashDB.levelFor`), with the materials of all the player's characters as free and used up along the way. `Route.lua` works it out five
  points at a time from bundled recipe data: `SkillData.lua` (LibProfessionDB, MIT) for materials and the skills where a recipe turns yellow,
  green and gray, `RecipeData.lua` (What's Training?, MIT) for what learning it needs. Between yellow and gray the chance of a skill-up is
  taken to fall evenly, which is an assumption. `Skillups.lua` corrects it live: every craft is saved with the skill it was made at and the points
  it gave (all characters on the account), and the estimate weighs as much as 10 points that went as expected. Other recipes of the same color correct a
  recipe first, its own results on top. Counting does this exactly, so no LLM is involved. Something without a price is guessed on the high side and marked `~`. `Guide.lua` turns the route into text and draws it.
  `ns.Route` compares up to 40 whole routes (price of learning spread over 5 to 60 points, owned materials counted or not, then without each
  recipe that has to be paid for), a few milliseconds per frame. A pattern to buy must save its price plus 50 copper per skill point, as getting it is a trip.
  Auction prices of patterns older than three weeks don't count, nor vendors of the other faction. What vendors pay for the crafted items is taken off, never more than they cost.
  Craft times come from the game (`C_Spell.GetSpellInfo`); "Fastest" weighs a minute at 10 gold at skill 300, less below. Known recipes are saved per character
  (`chars[GUID].known`) while the profession window is open, because the game doesn't tell them before. The shopping list (`ns.RouteList`) adds up what the steps still need, to the current
  cap or to 300, and buys again what shopping plans for other things have set aside. Tooltips show at a step's icon only, beside the window, so they don't cover the steps.
  A click on a step, or on the line, goes to that recipe in the game's own window (`ns.ShowRecipe`); a recipe still to be learned opens the step instead, with where to learn it.
  Both data files are made by `tools/gen_skill_data.py` and `tools/gen_recipe_data.py`; the first corrects where a quarter of the recipes turn yellow and green in the library. While the
  profession window is open, the colors the game shows for known recipes beat the bundled numbers (`IdiotStashDB.colors`, only where they differ). A recipe only counts as
  within reach if the character meets what it asks for (`ns.RecipeNeeds`): faction, specialization, the vendor's reputation. What a vendor sells for another currency is left out.
  Recipes that need a camp object (loom, tanning rack...; `STATIONS` in `Route.lua`) are recognised by asking the game what a recipe requires and comparing the names; kept in
  `IdiotStashDB.stations`. The route counts one such item per 15 minutes of crafting, as that is how long it stands, and the step says so, also when the player's skill is too low to
  place it. "Avoid campfire items" (`IdiotStashDB.avoidCamp`, off by default) leaves those recipes out. Anvils don't count: towns have them.
  What the current step still needs from the auction house or a vendor is in a box above the steps, with a button for an Auctionator list.
  People and places are read from the installed What's Training? at run time. `ns.Route` can also be given choices made elsewhere, such as by the companion's
  local LLM: a choice is only followed where the addon's own calculation allows it. Nothing writes such choices yet.
  Craftable gear upgrades (`Upgrades.lua`, `/iprof upgrades`): known recipes, and those the player can get and will have the skill for within the
  chosen number of levels (0 to 20, 5 at first; five skill points a level), whose item beats what is worn. Idiot Gear compares (`Crafted.lua`, asked through
  `IdiotSuiteButton.upgrades`) with every scale shown in Pawn, also for items above the player's level. All of them are marked in the
  game's recipe list; the list beside the window shows the best per slot, leaving out what something as easy to get beats. Its switch is with Idiot Gear.
  Each can go on the shopping plan with one click, with the recipe item itself if that has to be bought or mailed. The plan adds up what is left to buy, with
  prices, and can hand it to Auctionator as a list. A material nobody has is made or bought as under "Buy it or make it".
  All of it is in game: nothing needs a switch to the companion.
- **Buy it or make it** (`Make.lua`, one answer for every list in Idiot Professions): for a material nobody has, `ns.MakeOrBuy` lists buying it and each character
  on this realm and faction who can make it, with the cost down to the raw materials, five steps deep; what characters own is free. Who can make what comes from
  `chars[GUID].known`; without it, skill alone makes a character an unsure option that is never the default. Recipes with a cooldown of days are left out. Default: the
  cheapest, and making has to cost at most 95% of buying. A click is kept in `IdiotStashDB.makeOrBuy[itemID]` (`"buy"` or a GUID) for all lists. The plan gives each step an
  owner, so ore is sent to the smelter and bars to the crafter; the guide runs its steps and list through `ns.MakeList`. The route itself (`Route.lua`) still compares
  recipes by bought materials, so its choice of recipes does not change with other characters' professions.
- **Addon checkup**, on the Addons tab (`core/checkup.py`): which of all the player's addons do the
  same job at once, which to keep, and where to turn the others off. Names aren't enough: for
  example, EnhanceQoL can do most of these jobs but may have them off. So a fixed list says, per job, which saved
  setting (or default) means an addon does it, read from the addons' own code. Checked per character. Unreadable or
  unclear settings leave an addon out, and addons not on the list aren't judged. Doubled HP numbers aren't on it because
  Mob Stats already hides the others. "I want both" hides an overlap until another addon joins in. No LLM.
  **Fix for me** (`core/checkup_fix.py`) turns the others off for the player. It first lists every setting or addon that
  goes off, in which addon and for which characters, what stays on, and any other character a shared setting touches;
  nothing changes without a yes. WoW must be closed, because it rewrites these files when it closes; otherwise the fix
  waits (also across a restart of the companion) and can be cancelled. Only that one switch in the file changes, the
  result is read back before it's saved, a copy is kept in the backup folder, and several files change together or not at
  all. Undo turns the same switches back on. A setting that isn't where it's expected is left to the player, with the
  written steps.
  It also spots Questie Automatic Arrow taking TomTom's arrow away from Idiot Leveling's guide, only for characters with the
  guide's arrow on. Questie's saved data links a character's name to the id the guide saves under.
- **The player's other addons**, on the Addons tab under All addons (`core/library.py`, `gui/library_view.py`), so one app can look
  after most addons. It lists them with their versions; folders that belong together count as one. **Remove** moves an addon to the
  companion's backup folder and says which others need it; its settings stay, and **Put back** undoes it. One backup is kept per addon.
  Folders only change while WoW is closed, all of an addon's folders or none, and links to other folders are left alone.
- **Addons from GitHub** (`core/github_addons.py`): installs and updates addons whose authors publish them as GitHub releases. A short
  list of known projects is built in, each checked to build its releases there; others can be added by pasting the address, and the app
  shows name, author and version before installing. Asks GitHub only on a press of a button, or once a day if the player turns that on (off by
  default). The release file for Forever is chosen from the `release.json` most build tools add, else by its name; size and checksum
  must match what GitHub lists, the addon must say it supports Forever, and a zip with programs, links or other addons' folders is
  refused. Going back to the earlier version also stops that release from being offered again. Not used: CurseForge, because its API terms
  rule out competing addon managers and sharing the key; Wago, because it needs a key per player; WoWInterface, because no terms
  for other addon managers were found.
- **Comparing computers** (`modules/othercomputers.py`): on top of sharing, and off until turned on for each PC. Each PC shows its addon
  names and versions to the others, and the list says what's missing, older or newer where. Per addon, **Same settings on all PCs** also
  shares its saved settings. Each file carries the versions it came from, so a PC only takes a file made from the one it has.
  If two PCs changed it, nothing is overwritten and the player picks one. Written only while WoW is closed, with a backup (5
  per addon). It and **Fix for me** never write at the same time: settings that wait to come in go first, then the fix, which
  then reaches the other PCs like any other change. Settings that hold chat lines are never shared, whichever addon saved them. The Idiot Suite's own addons keep their own,
  finer sharing. Where windows are, their size and their scale stay with each PC (`core/placement.py`), because screens differ. Every addon saves
  them its own way, so they are recognized by how they look: numbers called x, y, width, height or scale, and anchor lists. A file that
  differs in nothing else counts as the same, and one that's taken over keeps this PC's places. An addon new to a PC brings its places along. What this can't see are layouts packed
  into one coded text. Versions 0.20 to 0.22 copied the places too; from their oldest backup the Addons tab offers once to put them back.
- **Same addons on all PCs** (`core/samefiles.py`, a button under All addons): one switch instead of a choice per addon, turned on on each PC.
  Every addon's settings are shared (a choice made for one addon still counts), and so is each character's list of addons that are
  turned on. A PC that has an addon another one lacks, or a newer version, packs it into the shared folder; the other puts it in
  while WoW is closed, with a backup, and the packed copy is deleted once every PC has it. These are copies between one player's own PCs through
  their own private folder; the companion never offers them to anyone else. An addon with a program in it, or one that is a link to another folder, isn't
  copied, and the list says so. Settings wait while the other PC has a newer version of the addon. Removing is never copied
  by itself: the other PCs ask. When more than three addons vanish at once the game was reinstalled, and they come back.
  If settings differ on several addons, one pick covers them all. Versions that can't be put in order are left as they are.
- **"What next" card**, at the top of the Home tab, so the player doesn't have to read every tip. It covers
  the last play session (`modules/sessions.py`, counted by Play Tips; an hour without a fight ends one) of the character
  played last: deaths, the best fight, and the one thing to work on. That is the spell or potion that looked ready in most
  of the session's deaths, else a mob that killed you twice, else the top tip that also holds on the day of the session,
  with tips that only offer a handier macro last. The best fight is the won one with the most damage by you and your pet
  to enemies that died. Its button opens the recap or tip, and Dismiss hides it until you've played again. No LLM. Logs read
  before this version are read once more for it. Letting any solo win beat any win with
  help was left out, because one straggler killed alone would then beat every dungeon boss.
- **The sim engine's own error reporting is turned off** (`DO_NOT_TRACK`), so nothing leaves the PC.

## Original design

The plan for version 1, from December 2026. It uses the addons' names from then; the five of today are under current behavior.

### Overview

Idiot Suite Companion is one free, local Windows app that replaces the separate companion scripts and adds a new Gear module. It does the heavy work for the Idiot Suite addons outside the game, by default after the player logs out, and hands the results back at the next login.

It serves these addons:

| Addon | What the companion does for it | Status |
| --- | --- | --- |
| Idiot Filter | Labels logged chat with an optional local LLM and writes the learned model | Exists as idiot\_filter\_trainer.py |
| Idiot Check - Mob Stats | Reads the combat log and writes learned resist and avoidance data | Exists as mobstats\_learner.py |
| Idiot Check - Gear (new) | Runs stat-weight sims and ranks upgrades for the player’s own gear | New |
| Idiot Filter Notes, Idiot Check - Range | Nothing yet; listed so the app shows them as installed | No companion work |

**Goals for version 1:**

- One app with a tray icon and a window, instead of scripts and command-line flags.
- The two existing companions move in unchanged in behavior.
- Gear module v1: upgrade % in item tooltips, based on weights simmed from the player’s current gear.
- Runs well on low-end PCs, and every feature works without an LLM.

**Not in version 1:** leveling help (talent reminders, gear to hunt), LLM explanations of gear choices, and a guide-notes library. These are planned for later phases.

### Ground rules

Every design choice below follows these rules; a feature that breaks one is cut or changed.

1. **Local only.** Nothing leaves the player’s PC. No cloud LLM, no telemetry, no account. Other players’ chat never goes anywhere.
2. **LLM always optional.** Every feature works with the LLM switched off. The LLM only adds explanations and nicer answers on top of results that code already produced.
3. **Low-end PCs first.** The default is to work after the player logs out, so the companion never competes with the game. A slow PC just takes longer; nobody is waiting.
4. **Free, with public code.** Noncommercial use only (PolyForm Noncommercial 1.0.0). No ads, no paywall, no donation asks inside the game, unobfuscated addon code, in line with Blizzard’s UI Add-On Development Policy. Source on GitHub.
5. **Advice, never automation.** The companion reads files the game writes and writes Lua data files the addons load. It never touches the game process, its memory or its input.
6. **No scraping.** No bots crawling Wowhead, Icy Veins or Blizzard sites. Game data comes from the client itself (through the addons) and from openly licensed projects. Guide notes, when added later, are pages the player saves for personal use and are never shipped with the app.
7. **Credit what we use.** WoWSims Forever is MIT licensed and asks projects that use it to keep a visible link back to it; the app’s About page and the Gear tab carry that link.

### Architecture

The addons and the companion never talk directly: the game writes logs and SavedVariables, the companion reads them, and it writes Lua files the addons load at the next login or `/reload`.

*(A diagram in the original doc; its labels follow.)*

In game (addons)\
Files on disk\
Idiot Suite Companion\
Idiot Filter · chat filtering\
Mob Stats · resist icons, HP and mana\
Gear (new) · tooltip upgrade %\
Chat and combat logs · game writes as you play\
SavedVariables · addons write on logout\
companion reads after logout\
Learned Lua files · companion writes them\
addons load them at login\
Window and tray · settings and status only\
Engine · Chat trainer · Mob learner, Gear sim\
WoWSims Forever · stat-weight sims\
Local LLM (optional) · Ollama on this PC\
writes\
saves

The window sits on top of the engine and only shows status and settings; the engine runs the same with or without it. The dashed LLM is optional.

**Engine and GUI are separate.** The engine is a plain Python package with one module per addon. Each module declares its inputs (files it watches), its outputs (files it writes), and a `run()` step. The GUI only starts runs, shows status and edits settings, so the engine also runs from the command line and in tests.

**Module contract**

- `needs_run()`: true when any input changed since the last successful run.
- `run(settings, llm or None)`: does the work; must succeed with no LLM unless the module is LLM-only.
- `status()`: a short summary for the Home card and the Activity log.
- State (read positions, caches) lives in the app’s own data folder, not in the WoW folder.

**Detecting logout:** the app checks for a running WoW process, as the log cleanup already does. When it can’t tell, it assumes WoW is running and waits. After the process exits it waits about 3 seconds before reading, so Windows finishes writing the files. WoW Forever runs as Wow.exe (confirmed on client 1.60.1.71542). Retail WoW uses the same name, so the check also looks at the process’s folder and only waits for a Wow.exe running from \_forever\_.

**Settings** are one JSON file in the app’s data folder, with sensible defaults so the app works after first-run setup with no further changes. Settings and state files are written to a temporary file and swapped in with os.replace, like the Lua outputs, so a crash or power cut can’t wipe saved read positions.

### App shell

The window is a settings-and-status panel; most of the time the app sits in the tray and works on its own.

**Tray icon**

- Icon shows the state: idle, waiting for WoW to close, working, or needs attention.
- Right-click menu: Open, Run now, Pause until restart, Quit.
- Optional start with Windows (off by default). Only one copy runs: starting the .exe again opens the existing window instead of a second copy that would fight over state files.

**First-run setup**

1. Find the WoW install. Check the usual paths, then let the player browse. Confirm it holds `_forever_`.
2. Pick the account folder under `WTF\Account` (most players have one).
3. Show which Idiot Suite addons are installed and turn on the matching modules.
4. Ask whether to use a local LLM. Default is off; turning it on checks for Ollama and lists installed models.

**Window tabs**

| Tab | Holds |
| --- | --- |
| Home | One status card per module: on/off, last run, what changed, any problem |
| Chat Filter | Trainer settings (channels, batch size, model), last labels, link to the report |
| Mob Stats | Mobs known, last log read, settings |
| Gear | Characters seen, last sim, current weights, speed vs. accuracy |
| Settings | When to run, log cleanup limits, LLM on/off and model, folders |
| Activity | Plain-language log of what the app did, newest first |
| About | Version, licenses, credits and links (including WoWSims Forever) |

**When to run** (Settings tab, applies to all modules)

- *After logout* (default): wait until no WoW process is running, then run every module that has new input.
- *While playing*: run on a timer or every N new lines, as the scripts do today. Results show after `/reload`.
- *Manual*: only when the player clicks Run now.

A module only runs when its input changed since its last run (new log lines, new gear export). Unchanged input means no work.

### Existing modules

Both scripts move into the app with their behavior unchanged; their command-line flags become settings, and their current tests keep passing.

|  | Chat Filter trainer | Mob Stats learner |
| --- | --- | --- |
| Today | idiot\_filter\_trainer.py | mobstats\_learner.py |
| Reads | WoWChatLog.txt, IdiotFilter SavedVariables | WoWCombatLog.txt |
| Writes | IdiotFilter\\LearnedModel.lua, report | IdiotCheck\_MobStats\\MobStatsLearned.lua, mobstats\_data.json |
| Needs the LLM | Yes, for labeling (see below) | No |
| Log cleanup default | 10 MB | 50 MB |

**Chat Filter without the LLM.** The addon already learns in game from the player’s own hide and rescue clicks, so it stays useful with no companion. With the LLM off, the trainer tab says labeling is off and the module does nothing else. No separate no-LLM trainer: the addon already keeps its learned adjustments across sessions in SavedVariables, so one would only duplicate it.

**Carried over unchanged:**

- Resume from the saved read position; never re-read old lines.
- Log cleanup only when the log is fully read, over its size limit, and WoW is closed.
- Trade-channel guard: ads in Trade are not labeled as spam.
- New in the app: output files are written whole to a temporary name, then swapped in, so the game never loads half a file. Also new: WoW Forever writes one combat log per session (WoWCombatLog-121926\_202228.txt), which the old learner never found; Mob Stats now reads every WoWCombatLog\*.txt with its own position, and the size limit applies to all of them together, deleting fully read files oldest first.

**Migration for current users:** the first run finds the old state files beside the old scripts and imports them, so nothing learned is lost. The old scripts keep working for anyone who prefers them.

### Gear module (new)

Version 1 shows an upgrade % in item tooltips, computed from stat weights simmed on the player’s current gear, talents and spec.

**Pieces**

1. **Idiot Check - Gear addon** (new, small). Out of combat, it saves the character’s class, spec, talents, equipped gear and bag items to its SavedVariables. Stats are secret values in combat on Forever, so it snapshots only when out of combat, and on logout.
2. **Sim step in the companion.** Converts that snapshot into WoWSims Forever’s input format, runs the sim for stat weights, and caches the result per character and spec.
3. **Weights file.** The companion writes `GearWeights.lua` into the addon folder: weights per character and spec, plus a timestamp and the gear it was simmed on.
4. **Tooltip display.** Decided in Phase 3: Pawn does the tooltips. Idiot Check - Gear registers the simmed weights as a Pawn plugin scale (“Idiot Suite”) with PawnAddPluginScaleProvider and PawnAddPluginScale, so Pawn’s tooltip reading, upgrade arrows and comparisons use them after /reload. Built and tested December 20, 2026 (Gear v1): the snapshot reuses WowSimsExporter’s MIT-licensed Forever talent code, the companion sims each damage spec with WoWSims’ own defaults.siml setup (a level 22 Enhancement Shaman: 14 sims in 7 s, 295 DPS as geared), and weights for Pawn’s Forever stat keys, weapon DPS included. In the sim, hit had no effect below level 60, so leveling characters get no Hit weight.

**Sim engine**

- SimulationCraft and Raidbots do not support WoW Forever. WoWSims Forever is the open-source engine built for it (MIT license, Go).
- Its repository has a `wowsimcli` command and prebuilt Windows releases. From its docs (checked December 19, 2026): the release build makes the CLI for Windows alongside the GUI sim; the sim command runs one sim from a RaidSimRequest JSON file and prints the result (DPS and details). The docs don’t mention stat weights for the CLI, so v1 plans on the fallback below.
- **Feasibility check before any Gear code:** run `wowsimcli` headless with one character, confirm stat weights come out, and time one run.
- Feasibility test results (Ryzen 7 7445HS, Linux sandbox with 4 cores):

  | Test | Result |
  | --- | --- |
  | CLI download | wowsimcli.exe and wowsimcli, standalone, about 10 MB zipped each |
  | Input | RaidSimRequest JSON built by the companion; the CLI’s SIML route needs preset files it doesn’t ship |
  | Stat weights in the CLI | None exposed; the engine has them internally but the sim command takes only a RaidSimRequest |
  | Bonus stats | A player’s bonusStats field changes DPS, so weights can be derived from extra runs |
  | Speed | 1,000 fights in about 1.5 s; 5,000 fights in about 7 s, using about 80 MB of memory |
  | Estimate per spec | About 10 s at 1,000 fights per run, about 1 minute at 5,000, for a baseline plus 6 stat runs |

  Realistic test: a level 22 Enhancement Shaman from a WoWSims Exporter export (/wse) converted cleanly. A full weights run (baseline plus 8 stats, 5,000 fights each) took 37 s. The weights it produced (Intellect highest, Hit zero) mostly reflect the test rotation, which spams Earth Shock until out of mana: weights are only as good as the rotation, which makes the rotation decision the main open item for Gear.

  **Rotations:** the CLI does not include the spec rotations the site uses. The app needs a rotation per spec, downloaded from the WoWSims project (MIT) together with the CLI, pinned to the same release tag so the two always match. Decided in review: the app does not write its own rotations, since WoWSims updates them for Forever’s mechanics far faster than this project could. Rotations already in .siml are converted to JSON with the CLI’s own siml parse -json, so the format migration is no obstacle.

  **Updates:** the CLI has its own update command. The app never runs it on its own; it asks first, like every other download.
- Planned method (unless the CLI turns out to have stat weights after all): sim the character’s DPS, then again with a small amount of each stat added, and derive weights from the differences. This costs more sim runs.

Pawn export: the Gear tab also shows each character’s weights as a Pawn scale tag, ( Pawn: v1: “Name”: Key=Value, ... ), with a Copy button. Pawn supports WoW Forever. Stat keys are checked against Pawn’s own source before release (Pawn uses internal names such as Ap for attack power), and zero or negative weights are left out. **Speed vs. accuracy setting:** fewer iterations for weak PCs, more for strong ones. Default picked after the timing test.

**Re-sim only when needed:** when equipped gear, talents or spec changed since the cached result. Bag items alone don’t trigger a re-sim; they are scored with the current weights.

**Without the companion** the addon still works with a built-in default weight set per spec, clearly labeled as defaults. The defaults come from simming a reference character per spec with a script, re-run after balance patches; no guides involved.

**Later phases (not v1):** talent reminders from a build the player picks, a ranked list of upgrades available at their level, LLM explanations of why an item scores higher, and a local guide-notes library the LLM can search.

### Optional LLM layer

The LLM is a shared service the modules may call; it is off by default and no feature depends on it.

- **Runtime:** Ollama, already used by the trainer. The app checks that it answers on `127.0.0.1:11434` and warns if it is reachable from other machines. It checks both the OLLAMA\_HOST setting and the address port 11434 is actually listening on, flagging 0.0.0.0 or a network address; both checks stay on this PC.
- **Models:** the player's choice from the tested ones (`core/specs.py`), phi4-mini when nothing was chosen. The app never downloads one without asking.
- **Resources:** `keep_alive` stays short so the model unloads after a run, and LLM work runs after logout by default like everything else.
- **v1 uses:** Chat Filter labeling only.
- **Later uses:** plain-language reasons for Gear scores (“this ring wins because Haste is your top stat right now”), summaries in session reports, answers from the player’s own guide notes.
- **Rule for later uses:** the LLM explains numbers that code produced; it never invents stats, weights or item names.

### Packaging and distribution

Players download one Windows .exe and need nothing else installed, except Ollama if they want the LLM.

- **Language and GUI:** Python with PySide6 (Qt, LGPL). Native Windows look, reliable tray icon, modest memory use. Electron is ruled out as too heavy for low-end PCs.
- **Build:** PyInstaller, one-folder build zipped for release (one-file builds unpack to a temp folder at each start and trip antivirus more often).
- **WoWSims Forever:** the app downloads the official release on first use of the Gear tab, after asking. The base download stays small for players who skip Gear, and WoWSims updates don’t wait on an Idiot Suite release. Its license and link show on the About page.
- **Trust:** source on GitHub (RealMaeel); releases built by GitHub Actions from tagged commits so anyone can trace an .exe to its source; checksums published with each release. Unsigned builds will show a SmartScreen warning; the download page explains it. A code-signing certificate is a later option, since it costs money every year.
- **Updates:** the app checks GitHub for a newer release at most once a day and only tells the player; it never updates itself silently. The check can be turned off.
- **Addons** stay separate downloads from the app. The app works with whichever ones are installed.

### Phases and testing

Each phase ends with something players can install and use; nothing in a later phase starts before the earlier one works on a real install.

1. **Feasibility check (no app code).** Run WoWSims Forever’s CLI headless with one character; confirm stat weights and time a run. Decides the Gear design and the bundling question.
2. **App shell with the two existing modules.** Tray, first-run setup, Home, Chat Filter, Mob Stats, Settings, Activity, About. Import of old state files. The .exe build in GitHub Actions.
3. **Gear v1.** Idiot Check - Gear addon (snapshot + tooltips), sim step, weights file, Gear tab.
4. **Later.** Leveling help, LLM explanations, guide-notes library, session reports. First test for leveling: sim a low-level character with an endgame rotation and check that unlearned spells are skipped (the level 22 test already picked low spell ranks on its own).

**Testing**

- The engine code stays separate from the window, so it runs and is tested without a GUI. The existing Python tests and Lua mock-API tests keep passing.
- New tests: WoW running or not, a module skipping work when its input didn’t change, atomic file writes, import of old state, snapshot-to-sim conversion with sample characters.
- Each phase gets a test on a real install before release, as with the current addons.

### Review decisions

Settled before building:

| Question | Decision |
| --- | --- |
| GUI framework | PySide6: native tray, current Windows look, one language |
| WoWSims Forever | Download on first use of Gear, after asking |
| Default Gear weights | Sim a reference character per spec with a script; ship the table |
| No-LLM Chat Filter trainer | Skip; the addon already keeps its learning |
| Logout detection | Process check plus a 3-second settle delay; no marker file |
| Tooltip comparison | Equipped items only; weaker ring or trinket; 2H vs. MH+OH summed |
| Gear addon name | Idiot Check - Gear; leveling help later as Idiot Check - Leveling |
| Added from review | Single-instance lock, Ollama bind check, atomic writes for settings and state |

Settled by testing:

- The WoW Forever process is Wow.exe, the same name as retail, so the check also matches the \_forever\_ folder.
- With wowsimcli v1.0.104, the CLI ships as its own download for Windows and Linux; a RaidSimRequest JSON built by the companion sims fine; bonus stats on the player change the result, so the stat-weight method works. A real character exported with /wse also converts and sims (37 s for a full weights run). Rotations: download WoWSims’ own, pinned to the CLI release. Phase 1 is complete.
