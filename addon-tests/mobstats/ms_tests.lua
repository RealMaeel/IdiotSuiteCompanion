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
  SetScript = function(s, k, f) s["_" .. k] = f end, SetAlpha = function(s, a) s._alpha = a end, GetAlpha = function(s) return s._alpha end,
  IsForbidden = function() return false end, GetEffectiveScale = function() return 1 end,
  SetTextColor = function(s, r, g, b, a) s._ca = a end,
  SetTexture = function(s, t) s._tex = t end,
  RegisterEvent = function(s, e) s._events = s._events or {}; s._events[e] = true end,
  GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end, GetFrameLevel = function() return 1 end,
  CreateFontString = function() local f = Magic(); FONTS[#FONTS + 1] = f; return f end, CreateTexture = function() return Magic() end,
}
frames = {}
FONTS = {}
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
  for _, f in ipairs({ "Core.lua", "Learn.lua", "Abilities.lua", "Bags.lua", "Overlap.lua", "Display.lua", "Plates.lua", "Options.lua" }) do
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

-- ENRAGE and friends
C_Spell.GetSpellDescription = function(id) return ({
  [201] = "Increases attack speed by 30%. Immune to fear effects.", [202] = "Physical damage increased by 50% for 1 min.",
  [203] = "Increases damage taken by 10% and damage dealt by 10%.", [204] = "Gives the caster an extra attack.",
  [205] = "Damages attackers for 10.", [206] = "Critical hit chance increased by 3%." })[id] or "" end
local function kind(id, name, buff) local k = A.Classify(id, name, buff); return k and k.key end
A = ns.Abilities
check("Enrage stays an enrage when its text mentions fear", kind(201, "Enrage") == "enrage")
check("a self-buff that hits harder is an enrage under any name", kind(202, "Dark Vigor", true) == "enrage")
check("...but not when it's put on others, or raises damage taken", kind(202, "Dark Vigor") == nil and kind(203, "Odd Stance", true) == nil)
check("'immune to fear' isn't a fear", kind(201, "Stout Heart") == nil)
check("Berserker Stance isn't an enrage, Berserker Rage is", kind(206, "Berserker Stance", true) == nil and kind(206, "Berserker Rage") == "enrage")
check("extra attacks and thorns", kind(204, "Thrash") == "thrash" and kind(205, "Fire Shield") == "thorns")

T.guid, T.name, T.type = "Creature-0-6923-1-1-7777-000000CCCC", "Angry Boar", "Beast"
Fire("PLAYER_TARGET_CHANGED")
NOW = 100; GetTime = function() return NOW end
ns.EventFrame._OnEvent(ns.EventFrame, "CHAT_MSG_MONSTER_EMOTE", "%s becomes enraged!", "Angry Boar")
check("enrage learned from the emote, first in line", A.Kinds(7777)[1] and A.Kinds(7777)[1].kind.key == "enrage")
local function RageTexts()
  local out = {}
  for _, f in ipairs(FONTS) do if f._text == "ENRAGED" and f._shown then out[#out + 1] = f end end
  return out
end
check("ENRAGED shown right after the emote", IdiotCheckMobStatsEnraged._shown and #RageTexts() == 1 and RageTexts()[1]._ca == 1)
NOW = 200; Fire("UNIT_AURA", "target")
check("...and gone a little later", #RageTexts() == 0)
check("an emote the game hides doesn't error", pcall(A.OnEmote, SECRET, SECRET) and not ns.errShown)
-- in combat: the game answers with a hidden colour, which is passed straight to the text
Enum = { LuaCurveType = { Step = 1 } }
CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a } end
C_CurveUtil = { CreateColorCurve = function() local c = { p = {} }; c.SetType = function() end; c.AddPoint = function(s, x, y) s.p[x] = y end; return c end }
C_UnitAuras = { GetUnitAuraInstanceIDs = function() return { 11, 12 } end,
  GetAuraDispelTypeColor = function(_, id, curve) CURVE = curve; return id == 12 and { r = 1, g = 0, b = 0, a = SECRET } or curve.p[0] end }
FONTS = {}
Load() -- the curve is made once, so start over now that the game has curves
A = ns.Abilities
Fire("PLAYER_TARGET_CHANGED")
check("only the enrage type is visible in the curve", CURVE and CURVE.p[0].a == 0 and CURVE.p[9].a == 1 and CURVE.p[10].a == 0)
check("a hidden answer goes to the text untouched", #RageTexts() == 2 and RageTexts()[1]._ca == 0 and RageTexts()[2]._ca == SECRET and not ns.errShown)
C_UnitAuras = nil

-- SWITCHING MOBS: no icon of the last mob stays behind (it showed POISON and FLEES twice)
local n0 = #frames
Load()
local function Labels(guid)
  T.guid, T.name = "Creature-0-6923-1-1-" .. guid .. "-000000DDDD", "Mob " .. guid
  Fire("PLAYER_TARGET_CHANGED")
  local out = {}
  for i = n0 + 1, #frames do local f = frames[i]; if f.tex and f.edge and f._shown then out[#out + 1] = f.txt._text end end
  table.sort(out)
  return table.concat(out, " ")
end
local function Mob(frost) return { live = { frost = frost and { n = 10, r = 8 } }, liveAb = { [301] = { name = "Poison", n = 2 } }, flee = 1 } end
ns.db.mobs[8001], ns.db.mobs[8002], ns.db.mobs[8003] = Mob(true), Mob(false), { live = {} }
check("a mob with a resist, a poison and flees", Labels(8001) == "80% FLEES POISON", Labels(8001))
check("the next mob shows each tag once", Labels(8002) == "FLEES POISON", Labels(8002))
check("a mob with nothing learned shows none", Labels(8003) == "", Labels(8003))
check("and back again", Labels(8001) == "80% FLEES POISON", Labels(8001))

-- DANGER WARNING: from the companion, for this character only
T.guid, T.name, T.level = "Creature-0-6923-43-1234-3632-0000ABCDEF", "Deviate Lurker", 18
local MYLEVEL = 20
local oldLevel = UnitLevel
UnitLevel = function(u) if u == "player" then return MYLEVEL end return T.level end
Load("addon-tests/mobstats/learned_sample.lua")
local function Danger() Fire("PLAYER_TARGET_CHANGED"); return IdiotCheckMobStatsDanger._shown and IdiotCheckMobStatsDanger.text._text or nil end
check("no warning without danger data", Danger() == nil)
IdiotCheckMobStats_Learned.danger = {
  ["Player-1-ME"] = { [3632] = { n = 6, k = 2, avg = 48, worst = 96, by = "Melee" }, [3654] = { n = 3, k = 0, avg = 55, worst = 60, by = "" } },
  ["Player-1-ALT"] = { [5850] = { n = 1, k = 1, avg = 90, worst = 90, by = "Fire Nova" } } }
check("a mob that killed you", Danger() == "KILLED YOU (2x)", Danger())
TIP = ""; D = ns.Display; D.ShowTooltip(IdiotCheckMobStatsInfo)
check("tooltip has the reasons", TIP:find("Killed you twice %(6 fights%)") and TIP:find("48%% of your health on average, 96%% at worst")
  and TIP:find("Most damage from: Melee"), TIP)
T.guid, T.name = "Creature-0-6923-43-1234-3654-0000ABCDEF", "Mutanus the Devourer"
check("a mob that costs a lot of health", Danger() == "HITS HARD", Danger())
T.guid, T.name = "Creature-0-6923-43-1234-5850-0000ABCDEF", "Blazing Elemental"
check("what killed another of your characters doesn't count", Danger() == nil)
T.guid, T.name = "Creature-0-6923-43-1234-3632-0000ABCDEF", "Deviate Lurker"
MYLEVEL = 28; check("no warning for mobs 8 levels below you", Danger() == nil)
MYLEVEL = 20; T.level = -1; check("...but one for a skull", Danger() ~= nil); T.level = 18
UnitIsDeadOrGhost = function() return true end
Fire("UNIT_HEALTH", "target"); check("the warning goes when the target dies", not IdiotCheckMobStatsDanger._shown)
check("no warning on a corpse", Danger() == nil); UnitIsDeadOrGhost = nil
PROXIES["ICMOBSTATS_DANGERWARNING"].set(false); check("can be turned off", Danger() == nil)
PROXIES["ICMOBSTATS_DANGERWARNING"].set(true)
T.guid = SECRET; check("a hidden mob ID in combat: no warning, no error", Danger() == nil and not ns.errShown)
T.guid = "Creature-0-6923-43-1234-3632-0000ABCDEF"
UnitLevel = oldLevel

-- ONE SET OF NUMBERS: the game's Status Text and other addons' numbers on the same bars
CVARS = { statusText = "1" }
GetCVar = function(k) return CVARS[k] end
SetCVar = function() error("must not change game settings") end
local function Text(t, x, y, a)
  local f = Magic(); f._text, f._shown, f._alpha = t, true, a or 1
  f.GetObjectType = function() return "FontString" end
  f.GetCenter = function() return x, y end
  return f
end
local function Rect(f, l, b, w, h) f.GetRect = function() return l, b, w, h end; f._shown = true end
local hpb, mpb = TargetFrame.healthbar, TargetFrame.manabar
Rect(hpb, 0, 10, 100, 10); Rect(mpb, 0, 0, 100, 10)
hpb.TextString, hpb.LeftText, hpb.RightText = Text("950 / 1850", 50, 15), Text("51%", 10, 15), Text("950", 90, 15, 0.7)
mpb.TextString = Text("20 / 100", 50, 5)
hpb.lockShow = 0; mpb.lockShow = 0
local other, name, buff, absorb = Text("51%", 60, 14), Text("Angry Boar", 50, 15), Text("3", 50, -30), Text("950", 50, 15)
local child = Magic(); child._shown = true
child.GetRegions = function() return other, name, buff end
child.GetChildren = function() end
local forbidden = Magic(); forbidden.IsForbidden = function() return true end
forbidden.GetRegions = function() error("forbidden") end
TargetFrame.GetRegions = function() end
TargetFrame.GetChildren = function() return forbidden, child end
T.power = 1 -- a rage user: we show no mana
FONTS = {}
local function OurHP() for _, f in ipairs(FONTS) do if f._shown and f._text == "950 / 1,850" then return true end end return false end
T.hp, T.hpMax = 950, 1850
Load(); Fire("PLAYER_TARGET_CHANGED")
check("the game's HP numbers hidden under ours", OurHP() and hpb.TextString._alpha == 0 and hpb.LeftText._alpha == 0 and hpb.RightText._alpha == 0)
check("another addon's number on the bar hidden too", other._alpha == 0)
check("names and numbers off the bar left alone", name._alpha == 1 and buff._alpha == 1)
check("rage numbers stay: we show nothing there", mpb.TextString._alpha == 1)
other._alpha = 1; Fire("UNIT_HEALTH", "target")
check("an addon that shows its text again is hidden again", other._alpha == 0)
T.power, T.mana, T.manaMax = 0, 20, 100
Fire("PLAYER_TARGET_CHANGED")
check("mana numbers hidden when ours show", mpb.TextString._alpha == 0)
UnitIsDeadOrGhost = function() return true end
Fire("PLAYER_TARGET_CHANGED")
check("no HP numbers over the word Dead", not OurHP())
UnitIsDeadOrGhost = nil
PROXIES["ICMOBSTATS_BARTEXT"].set(false)
check("our numbers off: everything back as it was", hpb.TextString._alpha == 1 and hpb.RightText._alpha == 0.7 and other._alpha == 1 and mpb.TextString._alpha == 1 and not OurHP())
PROXIES["ICMOBSTATS_BARTEXT"].set(true)
check("on again: hidden again", hpb.TextString._alpha == 0 and OurHP())
SlashCmdList.ICMOBSTATS("off")
check("/icmob off gives them back", hpb.TextString._alpha == 1 and other._alpha == 1)
SlashCmdList.ICMOBSTATS("on")
PROXIES["ICMOBSTATS_REPLACEOTHERS"].set(false)
check("setting off: we stay off a bar with numbers", hpb.TextString._alpha == 1 and other._alpha == 1 and not OurHP())
Fire("UNIT_HEALTH", "target")
check("...also as HP changes", hpb.TextString._alpha == 1 and not OurHP())
CVARS.statusText = "0"; other._shown = false
for _, f in ipairs({ hpb.TextString, hpb.LeftText, hpb.RightText }) do f._shown = false end
Fire("PLAYER_TARGET_CHANGED")
check("...but show ours when nothing else does", OurHP())
-- WHAT'S IN YOUR BAGS, for the companion
NOW = 1798550000
time = function() return NOW end
date = function(f, t) return os.date("!" .. f, t) end
C_Timer = { After = function(_, fn) fn() end }
BAGS = { [0] = { { itemID = 118, stackCount = 5 }, false, { itemID = 118, stackCount = 2 } }, [1] = { { itemID = 1251, stackCount = 12 }, { itemID = 2589, stackCount = 20 } } }
C_Container = { GetContainerNumSlots = function(b) return BAGS[b] and #BAGS[b] or 0 end, GetContainerItemInfo = function(b, s) return BAGS[b][s] or nil end }
C_Item = { GetItemInfoInstant = function(id) return id, "", "", "", 1, id == 2589 and 7 or 0 end }
local function Lines() return (IdiotCheckMobStatsDB.bags or {})["Player-1-ME"] or {} end
local old = os.date("!%Y-%m-%d %H:%M:%S", NOW - 8 * 86400) .. "=118:1"
IdiotCheckMobStatsDB.bags = { ["Player-1-ME"] = { old }, ["Player-1-ALT"] = { old } }
Fire("BAG_UPDATE_DELAYED")
check("nothing recorded before the bags are loaded", #Lines() == 1)
Fire("PLAYER_ENTERING_WORLD")
local day = os.date("!%Y-%m-%d %H:%M:%S", NOW)
check("consumables in all bags recorded, old lines dropped", #Lines() == 1 and Lines()[1] == day .. "=0:18 118:7 1251:12", Lines()[1])
Fire("BAG_UPDATE_DELAYED")
check("a character not played for a week is dropped", IdiotCheckMobStatsDB.bags["Player-1-ALT"] == nil)
check("no change, no line", #Lines() == 1)
T.level = 19; Fire("PLAYER_LEVEL_UP"); T.level = 18
check("a new level is noted", Lines()[2] == day .. " 0:19", Lines()[2])
table.remove(Lines()); Fire("BAG_UPDATE_DELAYED"); table.remove(Lines())
BAGS[0][1].stackCount = 4; BAGS[1][1] = false
Fire("BAG_UPDATE_DELAYED")
check("only the change is added", Lines()[2] == day .. " 118:6 1251:0", Lines()[2])
BAGS[0][1].stackCount = SECRET
Fire("BAG_UPDATE_DELAYED")
check("secret counts: what we knew ends here", #Lines() == 3 and Lines()[3] == day .. ".", Lines()[3])
Fire("BAG_UPDATE_DELAYED")
check("...once", #Lines() == 3)
BAGS[0][1].stackCount = 3
Fire("PLAYER_REGEN_ENABLED")
check("...and are read after the fight", Lines()[4] == day .. "=0:18 118:5", Lines()[4])
Fire("PLAYER_LOGOUT")
check("logout is marked", Lines()[5] == day .. ".", Lines()[5])
PROXIES["ICMOBSTATS_RECORDBAGS"].set(false)
Fire("BAG_UPDATE_DELAYED")
check("setting off: forgotten, and nothing new", IdiotCheckMobStatsDB.bags == nil)
PROXIES["ICMOBSTATS_RECORDBAGS"].set(true)
check("on again: a full line", #Lines() == 1 and Lines()[1]:find("=", 1, true) ~= nil)

-- NAMEPLATES: quest icons, and bars out of the way
PLATES, QUEST, THREAT = {}, {}, {}
local function Kids(p) return function() return table.unpack(p._kids) end end
local function Plate(unit, guid)
  local p, uf = Magic(), Magic()
  uf.HealthBarsContainer, uf.RaidTargetFrame = Magic(), Magic()
  uf.RaidTargetFrame.SetIgnoreParentAlpha = function(f, v) f._ignore = v end
  p.UnitFrame, p._guid, p._kids = uf, guid, {}
  p.GetChildren = Kids(p)
  PLATES[unit] = p
  return p
end
local MOB = "Creature-0-6923-43-1234-%d-0000ABCDEF"
local realGUID, realName, realPlayer, realCreate = UnitGUID, UnitName, UnitIsPlayer, CreateFrame
UnitGUID = function(u) if PLATES[u] then return PLATES[u]._guid end return realGUID(u) end
UnitName = function(u) if u == "player" then return "Some", "Body" end return realName(u) end
UnitIsPlayer = function(u) if PLATES[u] then return PLATES[u]._player or false end return realPlayer(u) end
UnitCanAttack = function(_, u) return not PLATES[u]._friend end
UnitIsUnit = function(u) return u == TARGET end
UnitThreatSituation = function(_, u) return THREAT[u] end
UnitAffectingCombat = function() return true end
INSTANCE = false
IsInInstance = function() return INSTANCE end
CLOCK = 100
GetTime = function() return CLOCK end
Enum = Enum or {}
Enum.TooltipDataLineType = { QuestObjective = 8, QuestTitle = 17, QuestPlayer = 18 }
C_TooltipInfo = { GetUnit = function(u) return QUEST[u] and { lines = QUEST[u] } or nil end }
C_NamePlate = { GetNamePlateForUnit = function(u) return PLATES[u == "target" and TARGET or u] end }
CreateFrame = function(kind, name, parent)
  local f = realCreate(kind, name, parent)
  if parent and parent._kids then f._plate = parent; table.insert(parent._kids, f) end
  return f
end
local function IconOn(u)
  for _, c in ipairs(PLATES[u]._kids) do if c._plate and c.tex then return c._shown end end
  return false
end
local function Obj(text) return { type = 8, leftText = text } end
local function Tick(n) CLOCK = CLOCK + (n or 0.5); ns.Plates.ticker._OnUpdate(ns.Plates.ticker, 0.5) end
Load()
local st = ns.db.settings
check("bars are left alone unless asked", st.hideBars == "show" and st.questIcons)

Plate("nameplate1", MOB:format(11)); QUEST.nameplate1 = { { type = 17, leftText = "Boars" }, Obj("Boar slain: 3/8") }
Plate("nameplate2", MOB:format(12))
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
check("icon on a needed mob, not on another", IconOn("nameplate1") and not IconOn("nameplate2"))
check("bars still visible", PLATES.nameplate1.UnitFrame._alpha == 1)
QUEST.nameplate1[2] = Obj("Boar slain: 8/8")
Fire("QUEST_LOG_UPDATE"); Tick()
check("icon gone when that part is done", not IconOn("nameplate1"))
QUEST.nameplate1[3] = Obj("Tusk: 1/4")
Fire("QUEST_LOG_UPDATE"); Tick()
check("...but not while another part still needs it", IconOn("nameplate1"))
QUEST.nameplate1[3] = nil
Fire("QUEST_LOG_UPDATE"); QUEST.nameplate1[3] = Obj("Tusk: 1/4"); Tick(); QUEST.nameplate1[3] = nil; Tick(2.5)
check("a tooltip that lags behind the quest log is read again", not IconOn("nameplate1"))
QUEST.nameplate1 = { { type = 17, leftText = "Boars" }, { type = 18, leftText = "Some Body" }, Obj("Boar slain: 8/8"),
  { type = 18, leftText = "Friend" }, Obj("Boar slain: 2/8") }
Fire("QUEST_LOG_UPDATE"); Tick()
check("a group member's progress doesn't count as mine", not IconOn("nameplate1"))
QUEST.nameplate1 = { Obj("Boar slain: 3/8") }
Fire("QUEST_LOG_UPDATE"); Tick()
PLATES.nameplate1._guid = SECRET; QUEST.nameplate1 = nil
Fire("QUEST_LOG_UPDATE"); Tick()
check("mob hidden from addons: keeps what it knew", IconOn("nameplate1"))
PLATES.nameplate1._guid = MOB:format(11)

-- Questie: its knowledge as a fallback, its icon out of the way
Questie = { API = { isReady = true, GetQuestObjectiveIconForUnit = function(g) return g == MOB:format(12) and "icon" or nil end } }
local dot = Magic(); dot._shown, dot.Icon, dot.lastIcon = true, Magic(), "icon"
table.insert(PLATES.nameplate2._kids, dot)
Fire("QUEST_LOG_UPDATE"); Tick()
check("Questie is asked when the tooltip says nothing", IconOn("nameplate2") and not IconOn("nameplate1"))
check("Questie's own icon is invisible under ours", dot._alpha == 0)
PROXIES["ICMOBSTATS_QUESTICONS"].set(false); Tick()
check("setting off: ours gone, Questie's back", not IconOn("nameplate2") and dot._alpha == 1)
PROXIES["ICMOBSTATS_QUESTICONS"].set(true); Tick()

-- hiding bars
local function Alpha(i) return PLATES["nameplate" .. i].UnitFrame._alpha end
for i = 3, 7 do Plate("nameplate" .. i, MOB:format(10 + i)) end
PLATES.nameplate5._player, PLATES.nameplate6._friend = true, true
for i = 3, 7 do Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
TARGET, THREAT.nameplate4 = "nameplate3", 1
SlashCmdList.ICMOBSTATS("bars always")
check("bars hidden, quest icon stays", Alpha(1) == 0 and Alpha(2) == 0 and IconOn("nameplate2"))
check("target, attacker, player and friend keep theirs", Alpha(3) == 1 and Alpha(4) == 1 and Alpha(5) == 1 and Alpha(6) == 1)
check("raid marks stay visible", PLATES.nameplate1.UnitFrame.RaidTargetFrame._ignore == true)
THREAT.nameplate1 = SECRET; Tick()
check("threat hidden in combat: a fighting mob keeps its bar", Alpha(1) == 1)
THREAT.nameplate1 = nil; Tick()
PLATES.nameplate1.UnitFrame._alpha = 1; Tick()
check("hidden again when the game shows it", Alpha(1) == 0)
INSTANCE = true; Tick()
check("nothing hidden inside instances", Alpha(1) == 1 and Alpha(7) == 1)
INSTANCE = false; Tick()
local old1 = PLATES.nameplate1.UnitFrame
PLATES.nameplate1.UnitFrame = nil -- the game may take the bars back before we hear of it
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1")
check("bars are visible again when handed to another mob", old1._alpha == 1 and old1.RaidTargetFrame._ignore == false)
PLATES.nameplate1.UnitFrame = old1; Fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
SlashCmdList.ICMOBSTATS("bars")
check("/icmob bars shows them again", st.hideBars == "show" and Alpha(1) == 1 and Alpha(2) == 1)
SlashCmdList.ICMOBSTATS("bars")
check("...and back to the last way of hiding", st.hideBars == "always" and Alpha(1) == 0)
SlashCmdList.ICMOBSTATS("bars crowd") -- 5 mobs in view: 1, 2, 3, 4, 7
check("5 mobs aren't a crowd", Alpha(1) == 1)
Plate("nameplate8", MOB:format(18)); Fire("NAME_PLATE_UNIT_ADDED", "nameplate8")
check("6 are", Alpha(1) == 0 and Alpha(8) == 0)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate8")
check("5 still are, so bars don't flicker", Alpha(1) == 0)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7"); Fire("NAME_PLATE_UNIT_REMOVED", "nameplate4"); Tick()
check("3 aren't", Alpha(1) == 1)
SlashCmdList.ICMOBSTATS("bars always"); SlashCmdList.ICMOBSTATS("off"); Tick()
check("addon off: everything back", Alpha(1) == 1 and not IconOn("nameplate2") and dot._alpha == 1)
SlashCmdList.ICMOBSTATS("on")
check("no errors along the way", not ns.errShown)
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
