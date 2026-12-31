-- Idiot Combat - Mob Stats: settings panel and slash commands
local ns = select(2, ...).MobStats
local O = {}
ns.Options = O

local function RegisterSettings()
  if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
  local s = ns.db.settings
  local VT = Settings.VarType or {}
  local BOOL, NUM = VT.Boolean or "boolean", VT.Number or "number"
  local category, layout = Settings.RegisterVerticalLayoutCategory("Idiot Combat - Mob Stats")
  local function Check(key, name, tip, after)
    local setting = Settings.RegisterProxySetting(category, "ICMOBSTATS_" .. key:upper(), BOOL, name, ns.DEFAULTS[key],
      function() return s[key] and true or false end,
      function(v) s[key] = v and true or false; if after then after(v) end; ns.Display.Update() end)
    Settings.CreateCheckbox(category, setting, tip)
  end
  local function Slider(key, name, tip, min, max, step)
    local setting = Settings.RegisterProxySetting(category, "ICMOBSTATS_" .. key:upper(), NUM, name, ns.DEFAULTS[key],
      function() return s[key] end, function(v) s[key] = math.floor(v + 0.5); ns.Display.Update() end)
    local opts = Settings.CreateSliderOptions(min, max, step)
    if opts.SetLabelFormatter and MinimalSliderWithSteppersMixin then
      opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return tostring(math.floor(v + 0.5)) end)
    end
    Settings.CreateSlider(category, setting, opts, tip)
  end
  Check("enabled", "Enable Mob Stats", "Turn Mob Stats on or off. Range bars have their own settings.")
  Check("barText", "HP and Mana Numbers on the Target Frame", "Current / max on the target's health and mana bars.")
  Check("replaceOthers", "Hide Other HP and Mana Numbers", "While Idiot Combat's numbers are on the target frame, hide the game's own Status Text and other addons' numbers on the same bars, so they don't overlap. No game setting is changed: they come back when you turn Idiot Combat's numbers off. With this off, Idiot Combat stays off a bar that already has numbers.")
  Check("infoLine", "Info Line Above the Target Frame", "Level, elite/rare, creature type and mob ID.")
  Check("icons", "Resist Icons Beside the Portrait", "School icons for what this mob resists, learned from your fights. Hover for numbers.")
  Check("abilities", "Ability Icons (Enrage, Fear, Stun...)", "A column beside the resist icons for the dangerous things this mob has been seen doing: enrage, fear, stun, sleep, charm, extra attacks, heals, runs away... Hover for every spell it used.")
  Check("dangerWarning", "Warn on Dangerous Mobs", "KILLED YOU or HITS HARD above the target frame for mobs that killed you or usually take a lot of your health. Counted by the companion from your last fights with them; updates at login or /reload. Not shown for mobs 8 or more levels below you.")
  Check("enragedNow", "Show ENRAGED While It Is", "A red ENRAGED above the target frame while your target has an enrage on it, or just after it says so.")
  Check("showGuesses", "Show Name-Based Guesses", "Faded icons guessed from a mob's name and type (like fire elementals) until real data exists.")
  Slider("minSamples", "Attempts Before Showing an Icon", "How many of your attacks of a school it needs to see before judging.", 2, 15, 1)
  Slider("iconSize", "Icon Size", "Size of the resist icons.", 14, 36, 1)
  Check("autoCombatLog", "Turn On Combat Logging at Login",
    "Writes Logs\\WoWCombatLog.txt so the companion can learn resists, including in dungeons. The file grows quickly; delete it now and then.",
    function(v) ns.SetCombatLog(v) end)
  Check("recordBags", "Remember Consumables in My Bags",
    "Saves which potions, bandages and other consumables you carry, so the companion's Play tab can show what was still in your bags when you died or ran out of mana. Stays on your computer. Turning it off deletes what was saved.",
    function(v) ns.Bags.Toggled(v) end)
  Settings.RegisterAddOnCategory(category)
end

local function Report()
  local id = ns.TargetNpcId()
  if not id then ns.Print("target a mob first."); return end
  ns.Print(format("%s (ID %d):", ns.Learn.MobName(id) or "?", id))
  local any = false
  for _, sc in ipairs(ns.SCHOOLS) do
    local state, t = ns.Learn.Verdict(id, sc.key)
    if t.n > 0 then
      any = true
      print(format("   %s: %s  (%d tries: %d resisted, %d partly, %d immune%s)", sc.label, state or "not enough data", t.n,
        t.r, t.p, t.i, sc.key == "physical" and format(", %d dodged, %d parried, %d blocked, %d missed", t.d, t.a, t.b, t.m) or ""))
    end
  end
  if not any then print("   no fights recorded against it yet.") end
end

local function Status()
  local L = ns.Learn
  local live
  if not L.liveRegistered then live = "|cffff7070not available on this client|r"
  elseif L.liveBlocked then live = "|cffff7070blocked by the client|r"
  elseif L.liveWorks and L.liveSecret then live = "|cffffcc00works in the open world, hidden in some places|r"
  elseif L.liveWorks then live = "|cff5fd878working|r"
  elseif L.liveSecret then live = "|cffffcc00hidden here|r (the companion covers it)"
  else live = "waiting for your first fight" end
  ns.Print("live learning: " .. live)
  local logging = ns.Read(LoggingCombat)
  ns.Print("combat log file: " .. (logging and "|cff5fd878on|r" or "|cffff7070off|r (type /combatlog, or turn on the setting)"))
  local f = IdiotCheckMobStats_Learned
  ns.Print("companion data: " .. (type(f) == "table" and (tostring(f.generated or "loaded") .. ", " .. tostring(f.count or "?") .. " mobs")
    or "none yet (run companion\\mobstats_learner.py)"))
  ns.Print("target frame numbers: " .. ns.Overlap.Describe())
  local n = 0
  for _ in pairs(ns.db.mobs) do n = n + 1 end
  ns.Print("mobs seen in game: " .. n)
end

SLASH_ICMOBSTATS1 = "/icmob"
SLASH_ICMOBSTATS2 = "/mobstats"
SlashCmdList.ICMOBSTATS = function(msg)
  if not ns.db then return end
  local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
  local s = ns.db.settings
  if cmd == "" or cmd == "info" then Report()
  elseif cmd == "on" or cmd == "off" then s.enabled = cmd == "on"; ns.Display.Update(); ns.Print(s.enabled and "on." or "off.")
  elseif cmd == "bars" then -- part of Idiot Leveling now; macros with /icmob bars keep working
    if SlashCmdList.IDIOTPREP then SlashCmdList.IDIOTPREP("bars " .. rest)
    else ns.Print("hiding nameplate bars is part of Idiot Leveling now, which isn't on.") end
  elseif cmd == "status" then Status()
  elseif cmd == "settings" or cmd == "options" then
    if Settings and Settings.OpenToCategory then pcall(Settings.OpenToCategory, "Idiot Combat - Mob Stats") end
  elseif cmd == "forget" then
    local id = ns.TargetNpcId()
    if id and ns.db.mobs[id] then ns.db.mobs[id].live = {}; ns.Display.Update(); ns.Print("forgot what it learned live about this mob.")
    else ns.Print("target a mob it has learned about.") end
  else
    ns.Print("/icmob - what it knows about your target;  /icmob status - is learning working?")
    ns.Print("/icmob on | off;  /icmob forget - clear live data for your target;  /icmob settings")
    ns.Print("Move the fallback panel (used when another addon replaces the target frame): Shift-drag it.")
  end
end

function O.Init()
  local ok, err = pcall(RegisterSettings)
  if not ok then ns.Print("settings panel unavailable (" .. tostring(err) .. "); use /icmob.") end
end
