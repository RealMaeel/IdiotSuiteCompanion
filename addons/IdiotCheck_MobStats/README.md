# Idiot Check - Mob Stats 1.3.0 (WoW: Forever)

Mob HP and mana on your target frame, an info line, icons for what each mob resists, and icons for the
dangerous things it does (enrage, fear, stun, sleep, charm...), all learned from your own fights.

## What you see
- **HP and mana numbers** on the target frame's bars (current / max). Works in combat too: the game
  hides the raw numbers from addons there, but still lets them be shown. Max HP of mobs you've seen
  out of combat is remembered.
  - **No doubled numbers:** while they show, the game's own Status Text (also the mouse-over one) and other
    addons' numbers on the same bars are hidden. No game setting is changed, so they come back when you turn
    Idiot Check's numbers off. Prefer the others? Turn off **Hide Other HP and Mana Numbers** and Idiot Check
    stays off any bar that already has numbers.
  - Not covered: an addon that replaces the whole target frame with its own keeps its numbers, and so does text
    an addon draws over the target frame without attaching it. `/icmob status` says what's being hidden.
- **ENRAGED** in red above the target frame while your target has an enrage on it. This relies on the game marking
  the buff as an enrage; if it doesn't, it shows for a few seconds when the mob's emote says so (open world only).
- **KILLED YOU** (red) or **HITS HARD** (amber) above the target frame for mobs that killed this character, or usually
  take a lot of its health, in its last 20 fights with them. Hover it for the numbers. This one needs the companion,
  updates at login or `/reload`, and is left out for mobs 8 or more levels below you. Turn it off with **Warn on
  Dangerous Mobs**.
- **Info line** above the target frame: level, Elite/Rare/Boss, creature type, and the **mob ID**.
- **Resist icons** in a column beside the target portrait, one per school the mob resists:
  Fire, Frost, Nature, Shadow, Arcane, Holy, and **Physical** (lots of dodges/parries/blocks/misses, or immune).
  - Border colour: **amber** = resists sometimes (25%+), **orange** = resists a lot (50%+), **red** = **IMMUNE**.
  - The number under the icon is how often that school failed against this mob.
  - **Hover** an icon for the details, e.g. "Frost: 6 of 10 resisted, 2 partly".
  - **Faded icons with ?** are guesses from the mob's name and type (fire/water/shadow elementals and demons)
    until it has real data.
  - Nothing is judged until it has seen a few of your attacks of that school (default 3).
  - A mob it has learned that resists nothing gets **"no resists (24 hits)"** on the info line, so you can tell
    "doesn't resist" from "no data yet". Hover the info line for the details.
- **Ability icons** in a column beside the resist icons, for what the mob has been seen doing:
  **ENRAGE, CHARM, FEAR, SLEEP, POLY, STUN, SILENCE, ROOT, DISARM, KNOCK, EXPLODE, THRASH** (extra attacks),
  **THORNS** (hurts attackers), **SHIELD, DRAIN, HEALS, SUMMON, SUNDER, CLEAVE, POISON, DISEASE, CURSE**, plus
  **HELP** (calls for help) and **FLEES** (runs away at low health) from the mob's emotes. Each shows the spell's own icon.
  - The kind comes from the game's own description of the spell (so "Dream Venom" counts as a stun), or its name.
  - ENRAGE comes first, and covers any buff a mob puts on itself to hit harder or faster ("Battle Fury").
  - Hover for every spell the mob used: how often, how often it landed on you, and which ones it buffed itself with.
- If another addon replaces the standard target frame, everything shows in a small panel instead
  (Shift-drag to move it).

Resists also go up when a mob is higher level than you, so a "resists sometimes" on a +3 mob may just be level.

## How it learns
1. **Live**, from your own attacks, wherever this client still lets addons read combat events
   (`/icmob status` tells you whether that's working).
2. **The companion** (`companion\mobstats_learner.py`): reads WoW's combat log file, which works everywhere,
   dungeons included. The addon turns combat logging on at login (setting: **Turn On Combat Logging at Login**),
   so WoW writes `Logs\WoWCombatLog.txt`.

   ```
   python mobstats_learner.py --wow "C:\Program Files (x86)\World of Warcraft\_forever_"
   ```

   Add `--watch 300` to keep it running. It writes `MobStatsLearned.lua` into the addon folder; `/reload`
   to load it. When a new file loads, the addon drops its live counts for the mobs the file covers, so
   fights are never counted twice. Only your own and your pet's attacks are counted.

   The combat log file grows quickly (several MB per hour of fighting). Delete it now and then; the
   companion notices and keeps everything it already learned (in `mobstats_data.json` next to the script).

## What's in your bags
The combat log shows a potion you drink, but not one that stays in your bags. The addon keeps a list of the
consumables you carry (setting: **Remember Consumables in My Bags**, on), for the last 7 days, so the companion's Play
tab can show an unused potion in a death recap. It stays on your computer.

## Commands
`/icmob` what it knows about your target · `/icmob status` is learning working? ·
`/icmob on|off` · `/icmob forget` clear live data for your target · `/icmob settings`

Settings: Esc → Options → AddOns → Idiot Check - Mob Stats.
