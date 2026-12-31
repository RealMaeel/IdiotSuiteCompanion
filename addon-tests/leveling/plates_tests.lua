-- Idiot Leveling's nameplates (quest icons, hiding bars): run outside the game against a mocked WoW API (Lua 5.3 via texlua)
local DIR = "addons/IdiotLeveling"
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
  CreateFontString = function() local f = Magic(); FONTS[#FONTS + 1] = f; return f end, CreateTexture = function() return Magic() end, SetTexCoord = function() end, SetColorTexture = function() end,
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

DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
C_Timer = { After = function() end }
UISpecialFrames, tinsert = {}, table.insert
UnitGUID, UnitName, UnitIsPlayer = function() return "Player-1-ME" end, function() end, function() end
local ns
local function Load()
  ns = {}
  local n0 = #frames
  for _, f in ipairs({ "IdiotSuiteSynced.lua", "Core.lua", "Quests.lua", "Window.lua", "Plates.lua", "Options.lua" }) do
    assert(loadfile(DIR .. "/" .. f))("IdiotLeveling", ns)
  end
  for i = n0 + 1, #frames do
    if frames[i]._events and frames[i]._events.ADDON_LOADED then frames[i]._OnEvent(frames[i], "ADDON_LOADED", "IdiotLeveling") end
  end
  ns.MarkEvents._OnEvent(ns.MarkEvents, "PLAYER_LOGIN")
end
local function Fire(e, unit) ns.MarkEvents._OnEvent(ns.MarkEvents, e, unit) end

-- NAMEPLATES: quest icons, and bars out of the way
PLATES, QUEST, THREAT = {}, {}, {}
local function Kids(p) return function() return table.unpack(p._kids) end end
local function Plate(unit, guid)
  local p, uf = Magic(), Magic()
  uf.HealthBarsContainer, uf.PlayerLevelDiffFrame, uf.LevelFrame, uf.RaidTargetFrame, uf.name = Magic(), Magic(), Magic(), Magic(), Magic()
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
UnitThreatSituation = function(who, u) if who == "pet" then return PETTHREAT[u] end return THREAT[u] end
PETTHREAT = {}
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
local function Sign(u)
  for _, c in ipairs(PLATES[u]._kids) do if c._plate and c.tex and c._shown then return c.tex._tex:match("[%w_]+$") end end
end
local function Obj(text) return { type = 8, leftText = text } end
local function Tick(n) CLOCK = CLOCK + (n or 0.5); ns.Plates.ticker._OnUpdate(ns.Plates.ticker, 0.5) end
UnitSelectionColor = function(u) local c = SELECT[u] or { 1, 0, 0 } return c[1], c[2], c[3] end
SELECT, TAPPED = {}, {}
UnitIsTapDenied = function(u) return TAPPED[u] or false end
methods.SetVertexColor = function(s, r, g, b) s._color = r .. "," .. g .. "," .. b end
CompactUnitFrame_UpdateName = function(uf) uf.name:SetVertexColor(1, 1, 1) end
hooksecurefunc = function(k, fn) local old = _G[k]; _G[k] = function(...) old(...); fn(...) end end
Load()
local st = IdiotPrepDB.marks
check("bars only in combat as it comes", st.hideBars == "combat" and st.questIcons)

Plate("nameplate1", MOB:format(11)); QUEST.nameplate1 = { { type = 17, leftText = "Boars" }, Obj("Boar slain: 3/8") }
Plate("nameplate2", MOB:format(12))
Fire("NAME_PLATE_UNIT_ADDED", "nameplate1"); Fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
check("icon on a needed mob, not on another", IconOn("nameplate1") and not IconOn("nameplate2"))
local function Bar(i) return PLATES["nameplate" .. i].UnitFrame.HealthBarsContainer._alpha end
local function Box(i) return PLATES["nameplate" .. i].UnitFrame.PlayerLevelDiffFrame._alpha end
check("not fighting: no health bar or level box, the rest stays", Bar(1) == 0 and Box(1) == 0 and PLATES.nameplate1.UnitFrame._alpha == 1)
local function Name(i) return PLATES["nameplate" .. i].UnitFrame.name._color end
SELECT.nameplate2 = { 1, 1, 0 }; TAPPED.nameplate1 = true; Tick()
check("names say how a mob feels about you: grey when tagged by others, yellow when neutral", Name(1) == "0.5,0.5,0.5" and Name(2) == "1,1,0")
TAPPED.nameplate1 = nil; Tick()
CompactUnitFrame_UpdateName(PLATES.nameplate1.UnitFrame)
check("hostile is red, also right after the game wrote it white", Name(1) == "1,0,0")
local other = { name = Magic() }
CompactUnitFrame_UpdateName(other)
check("a frame the game keeps secret does no harm", pcall(CompactUnitFrame_UpdateName, setmetatable(SECRET, { __index = { name = Magic() } })))
check("other frames' names are left alone", other.name._color == "1,1,1")
THREAT.nameplate1 = 1; Fire("PLAYER_REGEN_DISABLED")
check("and stays red in the fight", Name(1) == "1,0,0")
check("a fight starts: that mob's bar shows at once, others stay hidden", Bar(1) == 1 and Box(1) == 1 and Bar(2) == 0)
THREAT.nameplate1, PETTHREAT.nameplate2 = nil, 1; Tick()
check("fight over: hidden again; a mob on my pet shows", Bar(1) == 0 and Bar(2) == 1)
PETTHREAT.nameplate2, TARGET = nil, "nameplate2"; Fire("PLAYER_TARGET_CHANGED")
check("my target shows", Bar(2) == 1)
TARGET = nil
INSTANCE = true; Tick()
check("names keep their color where bars show", Name(1) == "1,0,0")
check("bars are back inside instances", Bar(1) == 1 and Bar(2) == 1)
INSTANCE = false; Tick()
SlashCmdList.IDIOTPREP("bars always")
check("changing to always: everything hidden once", PLATES.nameplate1.UnitFrame._alpha == 0 and Bar(1) == 1)
SlashCmdList.IDIOTPREP("bars combat")
check("and back: the name is there, the bar isn't", PLATES.nameplate1.UnitFrame._alpha == 1 and Bar(1) == 0)
SlashCmdList.IDIOTPREP("bars show")
check("also with all bars on", Name(1) == "1,0,0")
PROXIES["IDIOTLEVELING_QUESTICONS"].set(false); Tick()
check("icons off and bars on: nameplates are the game's own", Name(1) == "1,1,1")
PROXIES["IDIOTLEVELING_QUESTICONS"].set(true); Tick()
check("bars still visible", PLATES.nameplate1.UnitFrame._alpha == 1 and Bar(1) == 1)
check("crossed swords for a kill", Sign("nameplate1") == "Ability_DualWield")
QUEST.nameplate1[2] = Obj("Boar slain: 8/8")
Fire("QUEST_LOG_UPDATE"); Tick()
check("icon gone when that part is done", not IconOn("nameplate1"))
QUEST.nameplate1[3] = Obj("Tusk: 1/4")
Fire("QUEST_LOG_UPDATE"); Tick()
check("...but not while another part still needs it", IconOn("nameplate1"))
C_QuestLog = { GetNumQuestLogEntries = function() return 1 end, GetInfo = function() return { questID = 5 } end,
  GetQuestObjectives = function() return { { type = "monster", text = "8/8 Boar slain" }, { type = "item", text = "1/4 Tusk" } } end }
Fire("QUEST_LOG_UPDATE"); Tick()
check("a bag for something it drops", Sign("nameplate1") == "INV_Misc_Bag_10")
QUEST.nameplate1[2] = Obj("Boar slain: 3/8"); Fire("QUEST_LOG_UPDATE"); Tick()
check("needed for both: the bag", Sign("nameplate1") == "INV_Misc_Bag_10")
QUEST.nameplate1[2], C_QuestLog = Obj("Boar slain: 8/8"), nil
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
Questie = { API = { isReady = true, GetQuestObjectiveIconForUnit = function(g) return g == MOB:format(12) and "Interface\\Addons\\Questie\\Icons\\loot.blp" or nil end } }
local dot = Magic(); dot._shown, dot.Icon, dot.lastIcon = true, Magic(), "icon"
table.insert(PLATES.nameplate2._kids, dot)
Fire("QUEST_LOG_UPDATE"); Tick()
check("Questie is asked when the tooltip says nothing", IconOn("nameplate2") and not IconOn("nameplate1"))
check("...and says it is loot", Sign("nameplate2") == "INV_Misc_Bag_10")
check("Questie's own icon is invisible under ours", dot._alpha == 0)
PROXIES["IDIOTLEVELING_QUESTICONS"].set(false); Tick()
check("setting off: ours gone, Questie's back", not IconOn("nameplate2") and dot._alpha == 1)
PROXIES["IDIOTLEVELING_QUESTICONS"].set(true); Tick()

-- hiding bars
local function Alpha(i) return PLATES["nameplate" .. i].UnitFrame._alpha end
for i = 3, 7 do Plate("nameplate" .. i, MOB:format(10 + i)) end
PLATES.nameplate5._player, PLATES.nameplate6._friend = true, true
for i = 3, 7 do Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
TARGET, THREAT.nameplate4 = "nameplate3", 1
SlashCmdList.IDIOTPREP("bars always")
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
SlashCmdList.IDIOTPREP("bars")
check("/ilevel bars shows them again", st.hideBars == "show" and Alpha(1) == 1 and Alpha(2) == 1)
SlashCmdList.IDIOTPREP("bars")
check("...and back to the last way of hiding", st.hideBars == "always" and Alpha(1) == 0)
SlashCmdList.IDIOTPREP("bars crowd") -- 5 mobs in view: 1, 2, 3, 4, 7
check("5 mobs aren't a crowd", Alpha(1) == 1)
Plate("nameplate8", MOB:format(18)); Fire("NAME_PLATE_UNIT_ADDED", "nameplate8")
check("6 are", Alpha(1) == 0 and Alpha(8) == 0)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate8")
check("5 still are, so bars don't flicker", Alpha(1) == 0)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate7"); Fire("NAME_PLATE_UNIT_REMOVED", "nameplate4"); Tick()
check("3 aren't", Alpha(1) == 1)

-- a mob that is done as a kill but still drops something, where only Questie knows the drop
QUEST.nameplate2 = { Obj("Worg slain: 5/5") }
Fire("QUEST_LOG_UPDATE"); Tick()
check("kill part done, still drops a quest item: icon stays", IconOn("nameplate2"))

-- escorts
LOG = { { isHeader = true }, { questID = 74 }, { questID = 75 }, { questID = 76 } }
FAILED, READY = {}, {}
C_QuestLog = { GetNumQuestLogEntries = function() return #LOG end, GetInfo = function(i) return LOG[i] end,
  IsFailed = function(id) return FAILED[id] or false end, ReadyForTurnIn = function(id) return READY[id] or false end, IsComplete = function() return false end }
local QD = {
  [74] = { flags = 2, by = 501, text = "Escort Bobby through the wolves, to Jane Doe." },
  [75] = { flags = 2, by = 502, text = "Explore the mine, then return to Marshal Miner.", trigger = { "Scout through the mine" } },
  [76] = { flags = 0, by = 503, text = "Help Farmer Fred." },
}
ns.lib = { Quest = { specialFlags = function(id) return QD[id].flags end, triggerEnd = function(id) return QD[id].trigger end,
  objectivesText = function(id) return { QD[id].text } end, startedBy = function(id) return { { QD[id].by } } end },
  Npc = { name = function(n) return ({ [501] = "Deathstalker Bobby", [502] = "Marshal Miner", [503] = "Farmer Fred" })[n] end } }
CVARS, COMBAT = { nameplateShowFriendlyNpcs = "0" }, true
GetCVar, SetCVar = function(k) return CVARS[k] end, function(k, v) CVARS[k] = v end
InCombatLockdown = function() return COMBAT end
local function Friend(i, id) Plate("nameplate" .. i, MOB:format(id))._friend = true; Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
Fire("QUEST_LOG_UPDATE"); Tick()
check("escort: no game setting changed in combat", CVARS.nameplateShowFriendlyNpcs == "0")
COMBAT = false; Tick()
check("...friendly NPC nameplates on after it", CVARS.nameplateShowFriendlyNpcs == "1" and st.raised)
Friend(11, 501); Friend(12, 502); Friend(13, 503)
check("the escorted character is marked, other quest givers aren't", IconOn("nameplate11") and not IconOn("nameplate12") and not IconOn("nameplate13"))
check("with a shield", Sign("nameplate11") == "INV_Shield_06")
check("their bar shows, bars that are only there for the escort don't", Alpha(11) == 1 and Alpha(12) == 0 and Alpha(13) == 0)
FAILED[74] = true; Fire("QUEST_LOG_UPDATE"); Tick()
check("failed: icon gone, game setting put back", not IconOn("nameplate11") and CVARS.nameplateShowFriendlyNpcs == "0" and not st.raised)
FAILED[74] = nil; Fire("QUEST_LOG_UPDATE"); Tick()
check("taken again: marked again", IconOn("nameplate11") and CVARS.nameplateShowFriendlyNpcs == "1")
CVARS.nameplateShowFriendlyNpcs = "0"; Tick(); Tick()
check("turned off by the player meanwhile: stays off", CVARS.nameplateShowFriendlyNpcs == "0" and not st.raised)
READY[74] = true; Fire("QUEST_LOG_UPDATE"); Tick()
check("done: icon gone", not IconOn("nameplate11"))
READY[74] = nil; CVARS.nameplateShowFriendlyNpcs = "1"; Fire("QUEST_LOG_UPDATE"); Tick()
check("already on by choice: other friendly bars are left alone", IconOn("nameplate11") and Alpha(12) == 1 and not st.raised)
LOG = {}; Fire("QUEST_LOG_UPDATE"); Tick()
check("...and it stays on afterwards", CVARS.nameplateShowFriendlyNpcs == "1" and not IconOn("nameplate11"))
SlashCmdList.IDIOTPREP("options")
check("the options command doesn't open the shopping list", IdiotPrepWindow == nil)
check("no errors along the way", not ns.errShown, printed[#printed])

-- chosen in Mob Stats before the move
IdiotPrepDB, IdiotCheckMobStatsDB = nil, { settings = { enabled = true, questIcons = true, questIconSize = 20, hideBars = "crowd", crowdSize = 9 } }
Load()
check("Mob Stats' choices are taken over", IdiotPrepDB.marks.questIconSize == 20 and IdiotPrepDB.marks.crowdSize == 9)
IdiotCheckMobStatsDB.settings.questIconSize = 30
Load()
check("...once", IdiotPrepDB.marks.questIconSize == 20)
IdiotPrepDB, IdiotCheckMobStatsDB = nil, { settings = { enabled = false, questIcons = true, hideBars = "always" } }
Load()
check("Mob Stats was off: no icons, bars shown", IdiotPrepDB.marks.questIcons == false and IdiotPrepDB.marks.hideBars == "show")
IdiotPrepDB, IdiotCheckMobStatsDB = { marks = { questIcons = true, hideBars = "show", questIconSize = 14 } }, nil
Load()
check("never tried hiding bars: gets the new start", IdiotPrepDB.marks.hideBars == "combat" and IdiotPrepDB.marks.questIconSize == 20)
ns.Plates.SetBars("show"); IdiotPrepDB.marks.questIconSize = 14; Load()
check("a size of 14 chosen later sticks", IdiotPrepDB.marks.questIconSize == 14)
check("...but a choice for showing them sticks", IdiotPrepDB.marks.hideBars == "show")
IdiotPrepDB = { marks = { hideBars = "show", lastHide = "always" } }
Load()
check("tried it and went back: left alone", IdiotPrepDB.marks.hideBars == "show")
IdiotPrepDB = { marks = { questIcons = true, hideBars = "crowd", lastHide = "crowd", barsAsked = true } }
Load()
check("crowd from before moves to only in combat", IdiotPrepDB.marks.hideBars == "combat")
ns.Plates.SetBars("crowd"); Load()
check("...once: crowd chosen now sticks", IdiotPrepDB.marks.hideBars == "crowd")

-- farther away
do
  local cap, tries
  GetCVarDefault = function(k) return k == "nameplateMaxDistance" and "45.000000" or nil end
  SetCVar = function(k, v)
    if k == "nameplateMaxDistance" then tries = tries + 1; if tonumber(v) > cap then return false end end
    CVARS[k] = v
  end
  local function Login(yards, limit, marks)
    CVARS.nameplateMaxDistance, cap, tries = yards, limit, 0
    IdiotPrepDB = { marks = marks or {} }
    Load(); Tick(); Tick()
    return tonumber(CVARS.nameplateMaxDistance)
  end
  check("signs from farther away: as far as the game takes it", Login("45.000000", 60) == 60 and IdiotPrepDB.marks.reach == 60)
  local before = tries; for _ = 1, 5 do Tick() end
  check("...tried once per login", tries == before)
  PROXIES["IDIOTLEVELING_QUESTICONS"].set(false); Tick()
  check("signs off: the game's own distance is back", tonumber(CVARS.nameplateMaxDistance) == 45)
  check("the game allows no more: left as it was, no endless tries", Login("45.000000", 45) == 45 and tries == 3 and not ns.errShown)
  check("someone's own distance is left alone", Login("30", 100) == 30 and tries == 0)
  COMBAT = true
  check("not touched in a fight", Login("45.000000", 100) == 45 and tries == 0)
  COMBAT = false; Tick()
  check("...but after it", tonumber(CVARS.nameplateMaxDistance) == 100)
  GetCVarDefault = nil
end

-- nameplates off: one question, one click
dofile("addon-shared/IdiotSuiteStyle.lua")
CVARS = { nameplateShowFriendlyNpcs = "0", nameplateShowEnemies = "0", nameplateShowAll = "1" }
LOG = { { questID = 90 } }
local kind = { type = "object", finished = false }
C_QuestLog.GetQuestObjectives = function() return { kind } end
ns.lib = nil
local real = GetLibQuestieDB
IdiotPrepDB = { marks = {} }
IdiotLevelingNameplates = nil
Load()
local refreshed = 0
ns.GuideRefresh = function() refreshed = refreshed + 1 end
Fire("QUEST_LOG_UPDATE")
for _ = 1, 30 do Tick() end
check("nameplates off, but no quest needs mobs: not asked", ns.Plates.Off() and not IdiotLevelingNameplates and refreshed == 1)
kind.type = "monster"
COMBAT = true; Tick()
check("not asked in a fight", not IdiotLevelingNameplates)
COMBAT = false; Tick()
check("asked once a quest needs mobs", IdiotLevelingNameplates and IdiotLevelingNameplates._shown)
local w = IdiotLevelingNameplates
COMBAT = true; w.yes._OnClick(w.yes)
check("Turn on in a fight waits for its end", CVARS.nameplateShowEnemies == "0" and not w._shown)
COMBAT = false; Tick(); Tick()
check("...then they come on, and the guide window hears of it", CVARS.nameplateShowEnemies == "1" and not ns.Plates.Off() and refreshed == 2)
CVARS.nameplateShowEnemies = "0"
for _ = 1, 30 do Tick() end
check("off again: not asked twice in one login", not w._shown)
Load(); Fire("QUEST_LOG_UPDATE")
for _ = 1, 30 do Tick() end
w = IdiotLevelingNameplates
check("asked again at the next login", w._shown)
w.no._OnClick(w.no); Load(); Fire("QUEST_LOG_UPDATE")
for _ = 1, 30 do Tick() end
check("...unless told not to", IdiotLevelingNameplates == w and not w._shown and IdiotPrepDB.marks.dontAsk)
ns.Plates.TurnOn()
check("no errors along the way (2)", not ns.errShown, printed[#printed])
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
