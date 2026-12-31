-- Idiot Check - Mob Stats: core, saved data, mob IDs, magic schools, secret-value helpers
local ADDON, ns = ...
IdiotCheckMobStats = ns
ns.version = "1.5.0"

local issecret = issecretvalue or function() return false end
ns.issecret = issecret

function ns.Plain(v)
  if v == nil or issecret(v) then return nil end
  return v
end

-- call fn(...) and return its first result only if it's readable
function ns.Read(fn, ...)
  if not fn then return nil end
  local ok, v = pcall(fn, ...)
  if not ok or issecret(v) then return nil end
  return v
end

function ns.Print(...)
  print("|cffff9933Idiot Check - Mob Stats|r:", ...)
end

---------------------------------------------------------------- magic schools
-- Combat-log school bits. Physical covers melee, ranged and physical abilities.
ns.SCHOOLS = {
  { bit = 1, key = "physical", label = "Physical", icon = "Interface\\Icons\\Ability_Warrior_DefensiveStance" },
  { bit = 2, key = "holy", label = "Holy", icon = "Interface\\Icons\\Spell_Holy_HolyBolt" },
  { bit = 4, key = "fire", label = "Fire", icon = "Interface\\Icons\\Spell_Fire_FireArmor" },
  { bit = 8, key = "nature", label = "Nature", icon = "Interface\\Icons\\Spell_Nature_ProtectionformNature" },
  { bit = 16, key = "frost", label = "Frost", icon = "Interface\\Icons\\Spell_Frost_FrostWard" },
  { bit = 32, key = "shadow", label = "Shadow", icon = "Interface\\Icons\\Spell_Shadow_AntiShadow" },
  { bit = 64, key = "arcane", label = "Arcane", icon = "Interface\\Icons\\Spell_Nature_StarFall" },
}
ns.SCHOOL_BY_KEY = {}
for _, s in ipairs(ns.SCHOOLS) do ns.SCHOOL_BY_KEY[s.key] = s end

-- every school a (possibly combined) school mask belongs to, e.g. 20 = fire + frost
function ns.SchoolsOf(mask)
  local out = {}
  mask = tonumber(mask) or 0
  for _, s in ipairs(ns.SCHOOLS) do
    if math.floor(mask / s.bit) % 2 == 1 then out[#out + 1] = s.key end
  end
  return out
end

---------------------------------------------------------------- mob IDs
-- "Creature-0-1234-48-567-3632-0000ABCDEF" -> 3632  (also Vehicle-)
function ns.NpcIdFromGUID(guid)
  if type(guid) ~= "string" or issecret(guid) then return nil end
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
  return nil
end

function ns.TargetNpcId()
  return ns.NpcIdFromGUID(ns.Read(UnitGUID, "target"))
end

-- big numbers with thousands separators, when readable
function ns.Commas(n)
  n = ns.Plain(n)
  if type(n) ~= "number" then return nil end
  if BreakUpLargeNumbers then
    local ok, s = pcall(BreakUpLargeNumbers, n)
    if ok and s then return s end
  end
  local s = tostring(math.floor(n + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

---------------------------------------------------------------- saved data
local DEFAULTS = {
  enabled = true,
  barText = true,        -- HP / mana numbers on the target frame's bars
  replaceOthers = true,  -- hide the game's and other addons' numbers on those bars while ours show
  infoLine = true,       -- level, type and mob ID under the target frame
  icons = true,          -- resist icons beside the portrait
  minSamples = 3,        -- attempts needed before an icon is shown
  showGuesses = true,    -- name-based guesses (faded) until real data exists
  abilities = true,      -- icons for what the mob does: fear, stun, sleep, charm, heals, flees...
  enragedNow = true,     -- "ENRAGED" above the target while it is
  dangerWarning = true,  -- a line above the target when this kind of mob killed you or costs you a lot of health
  autoCombatLog = true,  -- turn on /combatlog at login for the companion
  recordBags = true,     -- remember which consumables you carry, for the companion's Play tab
  questIcons = true,     -- a small icon on the nameplates of mobs your quests still need
  questIconSize = 14,    -- the game's own raid marks are 22
  hideBars = "show",     -- nameplate bars: "show", "crowd" (hide in a crowd) or "always" (hide)
  crowdSize = 6,         -- this many mobs in view is a crowd
  iconSize = 22,
  panelPos = nil,        -- only used when the standard target frame isn't there
}
ns.DEFAULTS = DEFAULTS

local function CopyDefaults(src, dst)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      CopyDefaults(v, dst[k])
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

---------------------------------------------------------------- events (pcall'd registration: unknown events are skipped)
local ev = CreateFrame("Frame")
local handlers = {}
function ns.On(event, fn)
  if not handlers[event] then
    local ok = pcall(ev.RegisterEvent, ev, event)
    if not ok then return false end
    handlers[event] = {}
  end
  table.insert(handlers[event], fn)
  return true
end
ev:SetScript("OnEvent", function(_, event, ...)
  for _, fn in ipairs(handlers[event] or {}) do
    local ok, err = pcall(fn, ...)
    if not ok and not ns.errShown then ns.errShown = true; ns.Print("error: " .. tostring(err)) end
  end
end)
ns.EventFrame = ev

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  IdiotCheckMobStatsDB = IdiotCheckMobStatsDB or {}
  local db = IdiotCheckMobStatsDB
  db.settings = db.settings or {}
  CopyDefaults(DEFAULTS, db.settings)
  db.mobs = db.mobs or {}        -- npcId -> { name, live tallies, maxHP by level }
  ns.db = db
  if ns.Learn and ns.Learn.Init then ns.Learn.Init() end
end)

ns.On("PLAYER_LOGIN", function()
  if ns.db.settings.autoCombatLog then ns.SetCombatLog(true) end
  if ns.Display and ns.Display.Init then ns.Display.Init() end
  if ns.Plates and ns.Plates.Init then ns.Plates.Init() end
  if ns.Options and ns.Options.Init then ns.Options.Init() end
end)

-- WoW writes the full combat log to Logs\WoWCombatLog.txt while this is on
function ns.SetCombatLog(on)
  if not LoggingCombat then return end
  local active = ns.Read(LoggingCombat)
  -- remembered in saved data, so it still knows after a /reload that it was the one who turned it on
  if on and not active then
    if pcall(LoggingCombat, true) then ns.db.startedCombatLog = true end
  elseif not on and active and ns.db.startedCombatLog then
    pcall(LoggingCombat, false)
    ns.db.startedCombatLog = nil
  end
end
