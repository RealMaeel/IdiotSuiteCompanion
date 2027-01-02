-- Idiot Check - Range: run outside the game against a mocked spellbook (Lua 5.3 via texlua)
local DIR = "addons/IdiotCombat/Range"
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end
local methods
function Magic()
  return setmetatable({ _shown = false }, { __index = function(t, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:find("^%u") then return function() return Magic() end end
  end })
end
methods = {
  Show = function(s) s._shown = true end, Hide = function(s) s._shown = false end,
  IsShown = function(s) return s._shown end, SetShown = function(s, v) s._shown = v and true or false end,
  SetText = function(s, t) s._text = t end, GetText = function(s) return s._text or "" end,
  SetScript = function(s, k, f) s["_" .. k] = f end, SetAlpha = function(s, a) s._alpha = a end,
  GetStatusBarTexture = function(s) s._tex = s._tex or Magic(); return s._tex end,
  SetVertexColor = function(s, r, g, b) s._color = { r, g, b } end,
  RegisterEvent = function(s, e) s._events = s._events or {}; s._events[e] = true end,
  GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
  GetEffectiveScale = function() return 1 end, GetFrameLevel = function() return 1 end,
  GetStringWidth = function() return 50 end, GetHeight = function() return 20 end, GetWidth = function() return 100 end,
  IsPlaying = function() return false end,
}
frames = {}
CreateFrame = function(_, name) local f = Magic(); frames[#frames + 1] = f; if name then _G[name] = f end; return f end
UIParent, TargetFrame, GameTooltip = Magic(), Magic(), Magic()
UISpecialFrames, SlashCmdList = {}, {}
C_Timer = { After = function(_, fn) end, NewTimer = function() return { Cancel = function() end } end }
printed = {}
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end printed[#printed + 1] = table.concat(t, " ") end
local realprint = io.write
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
tinsert = table.insert
GetTime = function() return 100 end
InCombatLockdown = function() return false end
CreateColor = function() return {} end
UnitLevel = function() return 60 end
issecretvalue = nil
RegisterStateDriver, UnregisterStateDriver = function() end, function() end
Enum = { SpellBookSpellBank = { Player = 0 }, SpellBookItemType = { Spell = 1 } }

dofile("addon-shared/IdiotSuiteStyle.lua")
-- spellbook per class: { name, maxRange, harmful, helpful, hasRange }
local BOOKS = {
  WARRIOR = { { "Heroic Strike", 0, true, false, true }, { "Mortal Strike", 0, true, false, true },
              { "Charge", 25, true, false, true }, { "Shoot Bow", 30, true, false, true }, { "Battle Shout", 0, false, true, false } },
  ROGUE   = { { "Sinister Strike", 0, true, false, true }, { "Backstab", 0, true, false, true }, { "Throw", 30, true, false, true },
              { "Stealth", 0, false, true, false } },
  PRIEST  = { { "Smite", 30, true, false, true }, { "Shadow Word: Pain", 30, true, false, true }, { "Mind Blast", 30, true, false, true },
              { "Flash Heal", 40, false, true, true }, { "Renew", 40, false, true, true }, { "Power Word: Fortitude", 30, false, true, true } },
  MAGE    = { { "Frostbolt", 30, true, false, true }, { "Fire Blast", 20, true, false, true }, { "Arcane Explosion", 0, true, false, false },
              { "Frost Nova", 0, true, false, false }, { "Arcane Intellect", 30, false, true, true } },
  PALADIN = { { "Crusader Strike", 0, true, false, true }, { "Judgement", 10, true, false, true }, { "Holy Light", 40, false, true, true } },
}
local book, byName, CLASS
function SetClass(c)
  CLASS, book, byName = c, {}, {}
  for i, s in ipairs(BOOKS[c]) do
    local e = { id = 1000 + i, name = s[1], maxRange = s[2], harmful = s[3], helpful = s[4], hasRange = s[5] }
    book[#book + 1] = e; byName[e.name] = e; byName[e.id] = e
  end
end
UnitClass = function() return CLASS:sub(1, 1) .. CLASS:sub(2):lower(), CLASS end
C_SpellBook = {
  GetNumSpellBookSkillLines = function() return 1 end,
  GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #book } end,
  GetSpellBookItemInfo = function(i) local e = book[i]; return { spellID = e.id, itemType = 1, isPassive = false } end,
}
local TARGET = { kind = nil, inRange = {} }   -- kind: "hostile" | "friendly" | nil
C_Spell = {
  GetSpellInfo = function(x) local e = byName[x]; if e then return { spellID = e.id, name = e.name, maxRange = e.maxRange, iconID = 1 } end end,
  IsSpellHarmful = function(id) return byName[id].harmful end,
  IsSpellHelpful = function(id) return byName[id].helpful end,
  SpellHasRange = function(id) return byName[id].hasRange end,
  GetSpellName = function(id) return byName[id] and byName[id].name end,
  GetSpellTexture = function() return 1 end,
  IsSpellInRange = function(id) local e = byName[id]; return TARGET.inRange[e.name] end,
}
UnitExists = function() return TARGET.kind ~= nil end
UnitCanAttack = function() return TARGET.kind == "hostile" end
UnitIsFriend = function() return TARGET.kind == "friendly" end
UnitIsUnit = function() return false end
UnitIsDeadOrGhost = function() return false end
C_UnitAuras = { GetAuraDataByIndex = function() return nil end }

local ns
local function Load(class)
  SetClass(class)
  ns = {}
  IdiotCheckRangeDB = nil
  local n0 = #frames
  local suite = { Range = ns }
assert(loadfile("addon-shared/IdiotSuiteSynced.lua"))("IdiotCombat", suite)
for _, f in ipairs({ "Core.lua", "Range.lua", "Reminders.lua", "Control.lua", "Options.lua", "Commands.lua" }) do
    assert(loadfile(DIR .. "/" .. f))("IdiotCombat", suite)
  end
  local ev
  for i = n0 + 1, #frames do if frames[i]._OnEvent then ev = frames[i]; break end end
  ev._OnEvent(ev, "ADDON_LOADED", "IdiotCombat")
  ev._OnEvent(ev, "PLAYER_LOGIN")
  return ns
end
local function tracked() return table.concat(IdiotCheckRangeDB.range.tracked, ", ") end
local function tick() ns.modules.range:Tick(0.1) end

-- WARRIOR: melee gets a bar
Load("WARRIOR")
check("warrior: melee ability tracked", tracked():find("Heroic Strike") or tracked():find("Mortal Strike"), tracked())
check("warrior: ranged picks too (Charge/Shoot)", tracked():find("Charge") ~= nil, tracked())
local list = table.concat(ns.modules.range:List(), " | ")
check("warrior: melee shown as melee in the list", list:find("Heroic Strike %(melee%)") ~= nil, list)
check("warrior: self buff (Battle Shout) not a range bar", not list:find("Battle Shout"))
TARGET.kind = "hostile"; TARGET.inRange = { ["Heroic Strike"] = true, ["Mortal Strike"] = true, Charge = false, ["Shoot Bow"] = true }
tick()
check("warrior: bars shown on hostile target", ns.plate.byKey.reach._alpha == 1)

-- ROGUE
Load("ROGUE")
check("rogue: melee + throw", tracked():find("Throw") and (tracked():find("Sinister Strike") or tracked():find("Backstab")), tracked())

-- PRIEST: heal bar on friendly targets
Load("PRIEST")
check("priest: attack + heal picked", tracked():find("Smite") or tracked():find("Mind Blast"), tracked())
check("priest: heal auto-picked", tracked():find("Flash Heal") or tracked():find("Renew"), tracked())
TARGET.kind = "friendly"; TARGET.inRange = { ["Flash Heal"] = true, Renew = true, Smite = true }
tick()
check("priest: bars shown on a friendly target (heal tracked)", ns.plate.byKey.reach._alpha == 1)
local hp = list
list = table.concat(ns.modules.range:List(), " | ")
check("priest: heals marked friendly in list", list:find("Flash Heal %(40 yd, friendly%)") ~= nil, list)

-- MAGE: unchanged behaviour (3 attacks), no heal pick, no self-only AoE
Load("MAGE")
check("mage: no heal/buff auto-picked", not tracked():find("Arcane Intellect"), tracked())
check("mage: self-centered AoE excluded", not tracked():find("Arcane Explosion") and not tracked():find("Frost Nova"), tracked())
TARGET.kind = "friendly"; TARGET.inRange = {}
tick()
check("mage: nothing shown on friendly target (no heals tracked)", ns.plate.byKey.reach._alpha == 0)

-- PALADIN: melee + heal
Load("PALADIN")
check("paladin: melee + judgement + heal", tracked():find("Crusader Strike") and tracked():find("Holy Light"), tracked())

-- add by hand: melee works, self-only refused
Load("MAGE")
ns.modules.range:SetTracked("Fire Blast", true)
check("manual add still works", tracked():find("Fire Blast") ~= nil)
check("self-only spell can't be added", ns.RangeSpellEntry(byName["Frost Nova"].id, true) == nil)

-- slash commands under the new name
for _, cmd in ipairs({ "help", "reach list", "check", "test", "lock" }) do
  local ok, err = pcall(SlashCmdList.IDIOTCHECKRANGE, cmd)
  check("slash /icrange " .. cmd, ok, err)
end
check("old /fr command gone", SlashCmdList.FOREVERREACH == nil)
check("prints under the new name", table.concat(printed, "\n"):find("Idiot Combat %- Range") ~= nil)
-- upgrade: old auto picks are redone with the new spell kinds; custom picks kept
SetClass("PRIEST")
IdiotCheckRangeDB = { pos = {}, range = { tracked = { "Smite" }, custom = false } }
ns = {}
local n0 = #frames
local suite = { Range = ns }
assert(loadfile("addon-shared/IdiotSuiteSynced.lua"))("IdiotCombat", suite)
for _, f in ipairs({ "Core.lua", "Range.lua", "Reminders.lua", "Control.lua", "Options.lua", "Commands.lua" }) do assert(loadfile(DIR .. "/" .. f))("IdiotCombat", suite) end
local ev; for i = n0 + 1, #frames do if frames[i]._OnEvent then ev = frames[i]; break end end
ev._OnEvent(ev, "ADDON_LOADED", "IdiotCombat"); ev._OnEvent(ev, "PLAYER_LOGIN")
check("carried-over auto picks are redone (heal added)", tracked():find("Flash Heal") or tracked():find("Renew"), tracked())
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
