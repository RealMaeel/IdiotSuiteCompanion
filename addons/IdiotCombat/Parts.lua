-- The parts of Idiot Combat, for the page Options > AddOns > Idiot Suite.
local _, suite = ...
local range, mobs = suite.Range, suite.MobStats

IdiotSuiteButton.AddPart({ addon = "IdiotCombat", key = "range", name = "Range Bars",
  tip = "Shows which of your spells reach your target.",
  get = function() return range.db.range.enabled end,
  set = function(on) range.db.range.enabled = on; range.modules.range:Refresh() end })
IdiotSuiteButton.AddPart({ addon = "IdiotCombat", key = "reminders", name = "Buff Reminders",
  tip = "Reminds you of missing buffs while you're out of combat.",
  get = function() return range.db.reminders.enabled end,
  set = function(on) range.db.reminders.enabled = on; range.modules.reminders:Refresh() end })
IdiotSuiteButton.AddPart({ addon = "IdiotCombat", key = "control", name = "Crowd Control",
  tip = "A bar for each crowd control spell you know, with the mob it's on and the time left. Click the bar to cast it on that mob again. Switched in a fight, it changes when the fight ends.",
  get = function() return range.db.control.enabled end,
  set = function(on) range.db.control.enabled = on; range.modules.control:Refresh() end })
IdiotSuiteButton.AddPart({ addon = "IdiotCombat", key = "mobstats", name = "Mob Stats",
  tip = "Health and mana numbers, resistances and warnings on your target. The combat log for the companion has its own switch in the Mob Stats options.",
  get = function() return mobs.db.settings.enabled end,
  set = function(on) mobs.db.settings.enabled = on; mobs.Display.Update() end })
