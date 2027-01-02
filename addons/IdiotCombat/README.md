# Idiot Combat (WoW: Forever)

Range bars for your spells, crowd control bars and missing-buff reminders (`/icrange`), and Mob Stats, which the rest of this page is about.

# Crowd control bars

One bar per crowd control spell you know: Polymorph, Shackle Undead, Hibernate, Entangling Roots, Fear, Banish, Turn Undead,
Repentance, Sap, Blind, Scare Beast and Wyvern Sting. A bar shows the mob and the time left, and appears when you target an enemy or fight.

- **Click** a bar to cast the spell on that mob again. Your target stays as it is, and it works in combat.
- **Right-click** or **Shift-click** moves it to your current target.
- The first click makes the mob your **focus**, because that is the only mob besides your target the game lets a click aim at.
  You have one focus, so one mob at a time can be recast by clicking; other mobs under Fear or Roots get a bar with the time only.
- Cast from your action bar before the fight, the bar still finds the mob by name. If another mob nearby has the same name, or the
  game hides names (dungeons), it says **not your focus**: target the mob and right-click the bar once. The same goes for a mob
  you first control during a fight from your action bar.
- **Not controlled** means it broke, ended or was resisted. The game doesn't tell addons which.
- A key for it: Options > Keybindings > AddOns. Move it: drag the strip above the bars (out of combat). Turn it off: Options > AddOns > Idiot Suite.

# Mob Stats

Mob HP and mana on your target frame, an info line, icons for what each mob resists, and icons for the
dangerous things it does (enrage, fear, stun, sleep, charm...), all learned from your own fights.

## What you see
- **HP and mana numbers** on the target frame's bars (current / max). Works in combat too: the game
  hides the raw numbers from addons there, but still lets them be shown. Max HP of mobs you've seen
  out of combat is remembered.
  - **No doubled numbers:** while they show, the game's own Status Text (also the mouse-over one) and other
    addons' numbers on the same bars are hidden. No game setting is changed, so they come back when you turn
    Idiot Combat's numbers off. Prefer the others? Turn off **Hide Other HP and Mana Numbers** and Idiot Combat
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
2. **Idiot Suite Companion**: reads WoW's combat log files, which works everywhere, dungeons included. The addon
   turns combat logging on at login (setting: **Turn On Combat Logging at Login**), so WoW writes
   `Logs\WoWCombatLog-....txt`. After you play, the companion writes `MobStatsLearned.lua` into the addon's `MobStats` folder; it
   loads at your next login or `/reload`. The addon then drops its live counts for the mobs the file covers, so fights
   are never counted twice. Only your own and your pet's attacks are counted.

   The logs grow quickly (several MB per hour of fighting). Once they're read and WoW is closed, the companion deletes
   them when they reach a limit (50 MB, on its Mob Stats tab) and keeps everything it learned.

## What's in your bags
The combat log shows a potion you drink, but not one that stays in your bags. The addon keeps a list of the
consumables you carry (setting: **Remember Consumables in My Bags**, on), for the last 7 days, so the companion's Play
tab can show an unused potion in a death recap. It stays on your computer.

## Commands
`/icmob` what it knows about your target · `/icmob status` is learning working? ·
`/icmob on|off` · `/icmob forget` clear live data for your target · `/icmob settings`

Settings: Esc → Options → AddOns → Idiot Combat - Mob Stats.
