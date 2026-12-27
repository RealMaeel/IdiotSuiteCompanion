-- Idiot Check - Mob Stats: run outside the game against a mocked WoW API (Lua 5.3 via texlua)
local DIR = "addons/IdiotCheck_MobStats"
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end
local methods
function Magic()
  return setmetatable({ _shown = false, _alpha = 1 }, { __index = function(t, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:find("^%u") then return function() return Magic() end end
  end })
end
SECRET = setmetatable({}, { __tostring = function() return "SECRET" end })
issecretvalue = function(v) return v == SECRET end
methods = {
  Show = function(s) s._shown = true end, Hide = function(s) s._shown = false end,
  IsShown = function(s) return s._shown end, IsVisible = function(s) return s._shown end,
  SetShown = function(s, v) s._shown = v and true or false end,
  SetText = function(s, t) if t == SECRET then s._text = "<secret>" else s._text = t end end,
  GetText = function(s) return s._text end,
  SetScript = function(s, k, f) s["_" .. k] = f end, SetAlpha = function(s, a) s._alpha = a end,
  SetTexture = function(s, t) s._tex = t end,
  RegisterEvent = function(s, e) s._events = s._events or {}; s._events[e] = true end,
  GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end, GetFrameLevel = function() return 1 end,
  CreateFontString = function() return Magic() end, CreateTexture = function() return Magic() end,
}
frames = {}
CreateFrame = function(_, name) local f = Magic(); frames[#frames + 1] = f; if name then _G[name] = f end; return f end
UIParent, GameTooltip = Magic(), Magic()
GameTooltip.AddLine = function(_, t) TIP = (TIP or "") .. tostring(t) .. "\n" end
GameTooltip.AddDoubleLine = function(_, a, b) TIP = (TIP or "") .. tostring(a) .. " | " .. tostring(b) .. "\n" end
TargetFrame = Magic(); TargetFrame._shown = true
TargetFrame.healthbar = Magic(); TargetFrame.manabar = Magic()
SlashCmdList = {}
printed = {}
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end printed[#printed + 1] = table.concat(t, " ") end
format = string.format
time = os.time
BreakUpLargeNumbers = function(n) local s = tostring(math.floor(n)); return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
IsShiftKeyDown = function() return false end
COMBATLOG = false
LoggingCombat = function(v) if v ~= nil then COMBATLOG = v end return COMBATLOG end
PROXIES = {}
Settings = { VarType = { Boolean = "boolean", Number = "number" },
  RegisterVerticalLayoutCategory = function() return Magic(), Magic() end,
  RegisterProxySetting = function(_, var, _, _, _, get, set) PROXIES[var] = { get = get, set = set }; return {} end,
  CreateCheckbox = function() end, CreateSlider = function() end, CreateSliderOptions = function() return Magic() end,
  RegisterAddOnCategory = function() end, OpenToCategory = function() end }

-- the target
T = { exists = true, guid = "Creature-0-6923-43-1234-3632-0000ABCDEF", name = "Deviate Lurker", type = "Beast",
      level = 18, class = "elite", hp = 950, hpMax = 1850, power = 0, mana = 0, manaMax = 0, player = false }
UnitExists = function() return T.exists end
UnitGUID = function(u) if u == "player" then return "Player-1-ME" end return T.guid end
UnitName = function() return T.name end
UnitCreatureType = function() return T.type end
UnitLevel = function() return T.level end
UnitClassification = function() return T.class end
UnitIsPlayer = function() return T.player end
UnitHealth = function() return T.hp end
UnitHealthMax = function() return T.hpMax end
UnitPowerType = function() return T.power end
UnitPower = function() return T.mana end
UnitPowerMax = function() return T.manaMax end
CLEU = {}
CombatLogGetCurrentEventInfo = function() return table.unpack(CLEU) end

local ns = {}
local function Load(withLearned)
  ns = {}
  IdiotCheckMobStats_Learned = nil
  local n0 = #frames
  if withLearned then dofile(withLearned) end
  for _, f in ipairs({ "Core.lua", "Learn.lua", "Abilities.lua", "Display.lua", "Options.lua" }) do
    assert(loadfile(DIR .. "/" .. f))("IdiotCheck_MobStats", ns)
  end
  local ev = ns.EventFrame
  ev._OnEvent(ev, "ADDON_LOADED", "IdiotCheck_MobStats")
  ev._OnEvent(ev, "PLAYER_LOGIN")
  for i = n0 + 1, #frames do if frames[i]._events and frames[i]._events.COMBAT_LOG_EVENT_UNFILTERED then LIVE = frames[i] end end
  return ns
end
local function Fire(e, unit) ns.EventFrame._OnEvent(ns.EventFrame, e, unit) end

-- BASICS
IdiotCheckMobStatsDB = nil
Load("addon-tests/mobstats/learned_sample.lua")
check("mob ID from GUID", ns.TargetNpcId() == 3632)
check("players have no mob ID", ns.NpcIdFromGUID("Player-6923-004F885C") == nil)
check("combat logging turned on at login", COMBATLOG == true)
check("companion data loaded", ns.Learn.Tally(3632, "frost").n == 10)

-- HP/MANA TEXT
Fire("PLAYER_TARGET_CHANGED")
local hp = nil
for _, f in ipairs(frames) do end
local D = ns.Display
-- find the HP overlay text: it's the readable single string
local function findText(pattern)
  for _, f in ipairs(frames) do end
  return nil
end
check("info line shows level, elite, type and ID", IdiotCheckMobStatsInfo.text._text:find("Lv 18") and IdiotCheckMobStatsInfo.text._text:find("Elite")
  and IdiotCheckMobStatsInfo.text._text:find("Beast") and IdiotCheckMobStatsInfo.text._text:find("ID 3632"), IdiotCheckMobStatsInfo.text._text)

-- secret values in combat: still displayed, no errors
T.hp, T.hpMax = SECRET, SECRET
local okS, errS = pcall(Fire, "UNIT_HEALTH", "target")
check("secret HP in combat doesn't error", okS and not ns.errShown, errS)
T.hp, T.hpMax = 900, 1850
check("max HP remembered for later", IdiotCheckMobStatsDB.mobs[3632].hp[18] == 1850)

-- ICONS beside the portrait
Fire("PLAYER_TARGET_CHANGED")
local icons = {}
for _, f in ipairs(frames) do if f.tex and f.edge and f._shown then icons[#icons + 1] = f end end
local frostIcon, physIcon
for _, b in ipairs(icons) do
  if b.tex._tex:find("FrostWard") then frostIcon = b end
  if b.tex._tex:find("DefensiveStance") then physIcon = b end
end
check("frost icon shown for the Lurker", frostIcon ~= nil and frostIcon.txt._text == "70%", frostIcon and frostIcon.txt._text)
check("nature not shown (always hit)", (function() for _, b in ipairs(icons) do if b.tex._tex:find("ProtectionformNature") then return false end end return true end)())
check("physical icon for lots of dodges/parries (4 of 8)", physIcon ~= nil, physIcon and physIcon.txt._text)
TIP = ""
D.ShowTooltip(frostIcon)
check("tooltip explains the numbers", TIP:find("Frost: resists a lot") and TIP:find("6 of 10 resisted, 2 partly"), TIP)

-- immune mob
T.guid, T.name, T.type = "Creature-0-6923-1-1-5850-000000AAAA", "Blazing Elemental", "Elemental"
Fire("PLAYER_TARGET_CHANGED")
local imm
for _, f in ipairs(frames) do if f.tex and f.edge and f._shown and f.tex._tex:find("FireArmor") then imm = f end end
check("fire elemental: IMMUNE (from data, not a guess)", imm ~= nil and imm.txt._text:find("IMM") and imm._alpha == 1, imm and imm.txt._text)

-- name-based guess on an unknown mob
T.guid, T.name, T.type = "Creature-0-6923-1-1-9999-000000BBBB", "Frostmaw Water Elemental", "Elemental"
Fire("PLAYER_TARGET_CHANGED")
local guess
for _, f in ipairs(frames) do if f.tex and f.edge and f._shown and f.tex._tex:find("FrostWard") then guess = f end end
check("unknown frost elemental: faded guess icon", guess ~= nil and guess._alpha == 0.5 and guess.txt._text == "?", guess and guess._alpha)
check("beasts named 'Fire...' aren't guessed (type rule)", next(ns.Learn.Guesses("Firetail Lizard", "Beast")) == nil)

-- LIVE LEARNING from combat events
T.guid, T.name, T.type = "Creature-0-6923-43-1234-3632-0000ABCDEF", "Deviate Lurker", "Beast"
local before = ns.Learn.Tally(3632, "frost").n
CLEU = { 1.0, "SPELL_MISSED", false, "Player-1-ME", "Maeel", 0x511, 0, T.guid, "Deviate Lurker", 0xa48, 0, 8056, "Frost Shock", 16, "RESIST" }
LIVE._OnEvent(LIVE)
CLEU = { 2.0, "SPELL_DAMAGE", false, "Player-1-ME", "Maeel", 0x511, 0, T.guid, "Deviate Lurker", 0xa48, 0, 8056, "Frost Shock", 16, 100, -1, 16, 30, 0, 0 }
LIVE._OnEvent(LIVE)
CLEU = { 2.1, "SPELL_AURA_APPLIED", false, "Player-1-ME", "Maeel", 0x511, 0, T.guid, "Deviate Lurker", 0xa48, 0, 8056, "Frost Shock", 16, "DEBUFF" }
LIVE._OnEvent(LIVE)
local t = ns.Learn.Tally(3632, "frost")
check("live: resist + partial counted, debuff not double-counted", t.n == before + 2 and t.r == 7 and t.p == 3, t.n .. " " .. t.r .. " " .. t.p)
CLEU = { 3.0, "SPELL_MISSED", false, "Player-2", "Other", 0x512, 0, T.guid, "Deviate Lurker", 0xa48, 0, 8056, "Frost Shock", 16, "RESIST" }
LIVE._OnEvent(LIVE)
check("other players' attacks ignored", ns.Learn.Tally(3632, "frost").n == before + 2)
CLEU = { 4.0, SECRET, false, SECRET, SECRET, SECRET, 0, SECRET, SECRET, 0, 0 }
LIVE._OnEvent(LIVE)
check("hidden (secret) combat events skipped, learning not shut off", ns.Learn.liveSecret and not ns.Learn.liveBlocked)

-- ABILITIES: kinds from spell names (and descriptions), icons beside the resists, tooltip list
local A = ns.Abilities
check("Terrify is a fear", A.Classify(7399, "Terrify").key == "fear")
check("Druid's Slumber is a sleep", A.Classify(8040, "Druid's Slumber").key == "sleep")
check("Infected Wound is a disease", A.Classify(3427, "Infected Wound").key == "disease")
check("Lightning Bolt is plain damage", A.Classify(9532, "Lightning Bolt") == nil)
check("'net' matches Net, not Magnetic", A.Classify(1, "Magnetic Pulse") == nil and A.Classify(2, "Net").key == "root")
check("'rot' doesn't catch Protection", A.Classify(3, "Shadow Protection") == nil)
C_Spell = { GetSpellDescription = function(id) if id == 99 then return "Stuns the target for 4 sec." end return "" end,
  GetSpellTexture = function(id) return "spellicon" .. id end }
check("description decides when the name doesn't", A.Classify(99, "Dream Venom").key == "stun")
local list = A.List(3654)
check("abilities listed, dangerous ones first", #list == 4 and list[1].kind.key == "charm" or list[1].kind.key == "fear", list[1] and list[1].name)
T.guid, T.name, T.type = "Creature-0-6923-43-1234-3654-0000ABCDEF", "Mutanus the Devourer", "Humanoid"
Fire("PLAYER_TARGET_CHANGED")
local abil = {}
for _, f in ipairs(frames) do if f.tex and f.edge and f._shown and f.txt and f.txt._text and f.txt._text:match("^%u%u%u+$") then abil[f.txt._text] = f end end
check("FEAR and SLEEP icons shown with the spell's own icon", abil.FEAR and abil.SLEEP and abil.FEAR.tex._tex == "spellicon7399",
  abil.FEAR and abil.FEAR.tex._tex)
check("plain damage spells get no icon", abil.BOLT == nil)
check("info line says no resists for a mob that has none", IdiotCheckMobStatsInfo.text._text:find("no resists") ~= nil,
  IdiotCheckMobStatsInfo.text._text)
TIP = ""
ns.Display.ShowTooltip(IdiotCheckMobStatsInfo)
check("tooltip lists every ability seen", TIP:find("Abilities seen") and TIP:find("Terrify") and TIP:find("Lightning Bolt")
  and TIP:find("on you 3"), TIP)
-- live: a mob casts Fear on me (start + success + debuff = one use), and buffs itself
local MOBG = "Creature-0-6923-43-1234-4444-0000ABCDEF"
CLEU = { 10.0, "SPELL_CAST_START", false, MOBG, "Fearful Thing", 0xa48, 0, "", nil, 0x80000000, 0, 5782, "Fear", 32 }
LIVE._OnEvent(LIVE)
CLEU = { 11.5, "SPELL_AURA_APPLIED", false, MOBG, "Fearful Thing", 0xa48, 0, "Player-1-ME", "Maeel", 0x511, 0, 5782, "Fear", 32, "DEBUFF" }
LIVE._OnEvent(LIVE)
CLEU = { 13.0, "SPELL_AURA_APPLIED", false, MOBG, "Fearful Thing", 0xa48, 0, MOBG, "Fearful Thing", 0xa48, 0, 8599, "Enrage", 1, "BUFF" }
LIVE._OnEvent(LIVE)
-- my Searing Totem is a friendly "Creature": its hits count toward resists, not as a mob ability
local tb = ns.Learn.Tally(4444, "fire").n
CLEU = { 14.0, "SPELL_DAMAGE", false, "Creature-0-6923-43-1234-2523-0000EEEE", "Searing Totem", 0x2111, 0, MOBG, "Fearful Thing", 0xa48, 0, 3606, "Attack", 4, 20, -1, 4, 0, 0, 0 }
LIVE._OnEvent(LIVE)
local fl = A.List(4444)
local byName = {}
for _, e in ipairs(fl) do byName[e.name] = e end
check("live: one Fear use that landed on me", byName.Fear and byName.Fear.n == 1 and byName.Fear.d == 1, byName.Fear and (byName.Fear.n .. "/" .. byName.Fear.d))
check("live: self buff noted", byName.Enrage and byName.Enrage.b == 1 and byName.Enrage.kind.key == "enrage")
check("totem isn't a mob ability, and its hit counts for resists", byName.Attack == nil and ns.Learn.Tally(4444, "fire").n == tb + 1)
-- flees
Fire("CHAT_MSG_MONSTER_EMOTE", "%s attempts to run away in fear!")
ns.EventFrame._OnEvent(ns.EventFrame, "CHAT_MSG_MONSTER_EMOTE", "%s attempts to run away in fear!", "Fearful Thing")
local kinds = {}
for _, k in ipairs(A.Kinds(4444)) do kinds[k.kind.key] = true end
check("runs away at low health learned from the emote", kinds.flee and kinds.fear and kinds.enrage)
T.guid, T.name, T.type = "Creature-0-6923-43-1234-3632-0000ABCDEF", "Deviate Lurker", "Beast"
Fire("PLAYER_TARGET_CHANGED")

-- NEW COMPANION FILE: live counts for covered mobs are dropped (no double counting)
local f = io.open("/tmp/learned_sample2.lua", "w")
f:write((io.open("addon-tests/mobstats/learned_sample.lua"):read("a"):gsub('generated = "[^"]*"', 'generated = "2026-12-19 23:59:59"')))
f:close()
Load("/tmp/learned_sample2.lua")
check("after a new import, live counts for that mob are cleared", ns.Learn.Tally(3632, "frost").n == 10, ns.Learn.Tally(3632, "frost").n)

-- REPLACED TARGET FRAME (another unit-frame addon): fallback panel
TargetFrame._shown = false
Fire("PLAYER_TARGET_CHANGED")
check("fallback panel used when the target frame is hidden", IdiotCheckMobStatsPanel._shown and IdiotCheckMobStatsPanel.name._text == "Deviate Lurker")
TargetFrame._shown = true
Fire("PLAYER_TARGET_CHANGED")
check("panel hidden again with the standard frame", not IdiotCheckMobStatsPanel._shown)

-- NO TARGET
T.exists = false
Fire("PLAYER_TARGET_CHANGED")
check("everything hidden without a target", not IdiotCheckMobStatsIcons._shown and not IdiotCheckMobStatsInfo._shown)
T.exists = true

-- SETTINGS + SLASH
check("settings registered", PROXIES["ICMOBSTATS_ICONS"] and PROXIES["ICMOBSTATS_MINSAMPLES"] and PROXIES["ICMOBSTATS_AUTOCOMBATLOG"])
PROXIES["ICMOBSTATS_AUTOCOMBATLOG"].set(false)
check("turning off the combat log setting stops the log we started", COMBATLOG == false)
PROXIES["ICMOBSTATS_MINSAMPLES"].set(20)
check("min samples hides weak data", ns.Learn.Verdict(3632, "frost") == nil)
PROXIES["ICMOBSTATS_MINSAMPLES"].set(3)
for _, c in ipairs({ "", "status", "forget", "help", "off", "on" }) do
  local ok, err = pcall(SlashCmdList.ICMOBSTATS, c)
  check("slash /icmob " .. c, ok, err)
end
check("report lists the schools", table.concat(printed, "\n"):find("Frost: high"), nil)
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
