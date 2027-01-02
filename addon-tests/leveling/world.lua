-- For the leveling guide's tests: a small made-up world with two zones, and the files of the addon loaded into it.
-- Frames know only the methods named here, so a misspelled call fails.
local DIR = "addons/IdiotLeveling/"
local T = { fails = 0, names = { [10] = "Darkwood", [40] = "Westhill" } }
function T.check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then T.fails = T.fails + 1 end
end

-- frames
local M = {}
for m in ([[SetPoint ClearAllPoints SetAllPoints SetAlpha SetJustifyH SetWordWrap SetSpacing SetTexCoord SetDesaturated SetVertexColor
  SetColorTexture SetFrameStrata EnableMouse EnableMouseWheel SetFrameLevel SetClampedToScreen SetMovable RegisterForDrag StartMoving
  StopMovingOrSizing SetHitRectInsets SetOrientation SetScrollChild SetVerticalScroll SetFontString SetToplevel SetResizable SetResizeBounds StartSizing SetClipsChildren]]):gmatch("%S+") do M[m] = function() end end
local function Obj() return setmetatable({ shown = true, scripts = {} }, { __index = M }) end
function M.SetSize(s, w, h) s.w, s.h = w, h end
function M.SetWidth(s, w) s.w = w end
function M.SetHeight(s, h) s.h = h end
function M.GetWidth(s) return s.w or 0 end
function M.SetFocus() end
function M.ClearFocus() end
function M.SetTextInsets() end
function M.SetFontObject() end
function M.SetAutoFocus() end
function M.GetText(s) return s.text end
function M.GetHeight(s) return s.h or 0 end
function M.SetChecked(s, v) s.checked = v and true or false end
function M.GetChecked(s) return s.checked end
function M.SetCheckedTexture() end
function M.GetCheckedTexture() end
function M.GetLeft() return 100 end
function M.GetTop() return 500 end
function M.GetFrameLevel() return 1 end
function M.GetStringWidth(s) return 6 * #(s.text or "") end
function M.GetStringHeight() return 12 end
function M.Raise(s) T.raised = s end
function M.SetText(s, t) s.text = t end
function M.SetTextColor() end
function M.SetTexture(s, t) s.texture = t end
function M.SetScript(s, k, f) s.scripts[k] = f end
function M.Show(s) local was = s.shown; s.shown = true; if not was and s.scripts.OnShow then s.scripts.OnShow(s) end end
function M.Hide(s) s.shown = false end
function M.SetShown(s, v) if v then s:Show() else s:Hide() end end
function M.IsShown(s) return s.shown end
function M.IsVisible(s) return s.shown end
function M.SetParent(s, p) s.parent = p end
function M.CreateTexture() return Obj() end
function M.CreateMaskTexture() return Obj() end
function M.AddMaskTexture(s, m) s.mask = m end
function M.GetZoom() return 0 end
function M.CreateFontString() return Obj() end
function M.SetThumbTexture(s) s.thumb = Obj() end
function M.GetThumbTexture(s) return s.thumb end
function M.SetMinMaxValues() end
function M.SetValue() end
function M.GetValue() return 0 end
function M.RegisterEvent() end
function M.SetOwner() end
function M.AddLine() end
function M.AddMessage(_, t) T.said = t end
function M.SetItemByID(_, id) T.tip = "item" .. id end
function M.SetSpellByID(_, id) T.tip = "spell" .. id end
CreateFrame = function(_, name) local f = Obj(); if name then _G[name] = f end; return f end
UIParent, GameTooltip, DEFAULT_CHAT_FRAME = Obj(), Obj(), Obj()
UISpecialFrames, SlashCmdList, tinsert = {}, {}, table.insert
time = os.time
InCombatLockdown = function() return false end

local later, clock = {}, 0
C_Timer = { After = function(_, fn) later[#later + 1] = fn end, NewTicker = function(_, fn) T.tick = fn end }
function T.Settle() local n = 0; while #later > 0 and n < 1e6 do n = n + 1; table.remove(later, 1)() end end
debugprofilestop = function() clock = clock + 0.5; return clock end

-- the character
T.me = { level = 14, class = "PALADIN", id = 2, xp = 0, map = 1, x = 0.5, y = 0.5 }
UnitLevel = function() return T.me.level end
UnitXP = function() return T.me.xp end
UnitXPMax = function() return nil end
UnitName = function() return "Testy" end
UnitGUID = function() return "Player-1-1" end
UnitClass = function() return T.me.class:sub(1, 1) .. T.me.class:sub(2):lower(), T.me.class, T.me.id end
UnitRace = function() return "Human", "Human", 1 end
UnitFactionGroup = function() return "Alliance" end
GetInventoryItemLink = function() return nil end
C_Reputation = { GetFactionDataByID = function() end }
C_SkillInfo = nil
C_Spell = { GetSpellName = function(id) return "Spell" .. id end, GetSpellTexture = function(id) return id end }
C_Item = {
  GetItemInfo = function(id) return "Blade " .. id, "item:" .. id, 2, 20, 10, "", "", 1, "INVTYPE_2HWEAPON" end,
  GetItemStats = function() return { ITEM_MOD_STRENGTH_SHORT = 9 } end, RequestLoadItemDataByID = function() end,
}

-- talents: T.ranks = { [definition ID] = rank }, or nil while the game doesn't say
C_ClassTalents = { GetActiveConfigID = function() return T.ranks and 1 end }
C_Traits = {
  GetConfigInfo = function() return { treeIDs = { 1 } } end, GetNodeInfo = function(_, id) return { currentRank = T.ranks[id] or 0, entryIDs = { id }, activeEntry = (T.ranks[id] or 0) > 0 and { entryID = id } or nil } end,
  GetTreeNodes = function() local out = {}; for id in pairs(T.nodes or T.ranks) do out[#out + 1] = id end; table.sort(out); return out end,
  GetTreeCurrencyInfo = function() return { { quantity = T.free or 0 } } end,
  GetEntryInfo = function(_, id) return { definitionID = id } end, GetDefinitionInfo = function(id) return { spellID = id } end,
}

-- the world: zone 10 is map 1, zone 40 is map 2, both 4000 by 3000 yards and next to each other
local function V(x, y) return { x = x, y = y, GetXY = function(s) return s.x, s.y end } end
CreateVector2D = V
C_Map = {
  GetAreaInfo = function(id) return T.names[id] end, GetBestMapForUnit = function() return T.me.map end,
  GetPlayerMapPosition = function() return V(T.me.x, T.me.y) end,
  GetWorldPosFromMapPos = function(map, p) return 0, V(-3000 * p.y, (map == 1 and 0 or -4000) - 4000 * p.x) end,
  SetUserWaypoint = function(p) T.pin = p end, ClearUserWaypoint = function() T.pin = nil end,
}
GetTime = GetTime or os.clock
UiMapPoint = { CreateFromCoordinates = function(map, x, y) return { map = map, x = x, y = y } end }

-- quests: T.Quest(id, zone, fields). Its giver is NPC id, its mob NPC id + 1000.
T.quests, T.npcs, T.done, T.log, T.progress = {}, {}, {}, {}, {}
function T.Quest(id, zone, o)
  o = o or {}
  local x, y = 20 + (id * 7) % 60, 20 + (id * 13) % 60
  T.npcs[id] = { name = "Giver " .. id, zone = zone, at = { x, y }, friend = "AH" }
  T.npcs[id + 1000] = { name = o.mob or "Beast " .. id, zone = zone, at = { x + 4, y + 4 }, rank = o.rank, inside = o.inside }
  T.quests[id] = { name = "Quest " .. id, questLevel = o.level or 14, requiredLevel = o.need or 10, zoneOrSort = zone,
    startedBy = { { id } }, finishedBy = { { id } }, objectives = { { { id + 1000 } } }, objectivesText = { "Kill 8 " .. (o.mob or "Beast " .. id) .. "." },
    preQuestSingle = o.after and { o.after }, xp = o.xp or 1200, reward = o.reward }
  for k, v in pairs(o.set or {}) do T.quests[id][k] = v end
end
C_QuestLog = {
  IsQuestFlaggedCompleted = function(id) return T.done[id] or false end, IsOnQuest = function(id) return T.log[id] or false end,
  GetTrivialRange = function() return 7 end, ReadyForTurnIn = function(id) return T.progress[id] == 1 end,
  GetQuestObjectives = function(id) return { { text = "Beast " .. id .. " slain", numRequired = 8, numFulfilled = 8 * (T.progress[id] or 0) } } end,
}
local TABLES = { startedBy = 1, finishedBy = 1, objectives = 1, objectivesText = 1, preQuestSingle = 1, preQuestGroup = 1, exclusiveTo = 1,
  triggerEnd = 1, requiredMinRep = 1, requiredMaxRep = 1, requiredSkill = 1, name = 1 }
local function Keys(t) local out = {}; for k in pairs(t) do out[#out + 1] = k end; table.sort(out); return out end
T.lib = {
  Quest = setmetatable({ GetAllIds = function() return Keys(T.quests) end }, { __index = function(_, k)
    return function(id) local q = T.quests[id]; if q[k] ~= nil and q[k] ~= false then return q[k] end; return not TABLES[k] and 0 or nil end end }),
  Npc = {
    spawns = function(id) local n = T.npcs[id]; return { [n.zone] = n.all or { n.inside and { -1, -1 } or n.at } } end, name = function(id) return T.npcs[id].name end,
    friendlyToFaction = function(id) return T.npcs[id].friend end, zoneID = function(id) return T.npcs[id].zone end,
    rank = function(id) return T.npcs[id].rank or 0 end, maxLevel = function() return 14 end,
  },
  Object = { spawns = function() return {} end, name = function() end },
  Item = {
    GetAllIds = function() local out = {}; for id, q in pairs(T.quests) do if q.reward then out[#out + 1] = q.reward end end; return out end,
    class = function() return 2 end, subClass = function() return 5 end,
    questRewards = function(item) for id, q in pairs(T.quests) do if q.reward == item then return { id } end end end,
  },
  Enum = { raceMaskById = { [1] = 1 }, sortKeys = { PALADIN = -141 } },
  Support = { Get = function(what)
    if what == "ZoneDB" then return { private = { areaIdToUiMapId = { [10] = 1, [40] = 2 }, dungeons = T.dungeons } } end
    if what == "QuestXP" then local db = {}; for id, q in pairs(T.quests) do db[id] = { q.questLevel, q.xp } end; return { db = db } end
  end },
}

-- loads the addon the way its .toc lists it, but only the guide's files, on top of a small Core
function T.Load()
  local ns, on = {}, {}
  ns.SIGNS = {}
  for _, k in ipairs({ "kill", "loot", "gather", "use", "go", "escort" }) do ns.SIGNS[k] = k end
  IdiotPrepDB = IdiotPrepDB or { ahead = 5, off = {}, instantOnly = true, chains = true, skipVendor = true }
  ns.listeners = {}
  ns.OnUpdate = function(fn) table.insert(ns.listeners, fn) end
  ns.Notify = function() for _, fn in ipairs(ns.listeners) do fn() end end
  ns.NotifySoon = ns.Notify
  ns.On = function(e, fn) on[e] = on[e] or {}; table.insert(on[e], fn) end
  ns.Print = function(t) T.said = t end
  ns.Read = function(fn, ...) return fn and fn(...) end
  ns.NpcIdFromGUID = function(guid) return tonumber(type(guid) == "string" and guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")) end
  ns.Library = function() if T.lib then ns.lib = T.lib end return T.lib, "missing" end
  T.ns = ns
  T.Fire = function(e, ...) for _, fn in ipairs(on[e] or {}) do fn(...) end end
  for _, f in ipairs({ "IdiotSuiteStyle", "Quests", "TalentTrees", "Talents", "Classes", "Rewards", "Route", "Goals", "Sources", "GuidePicks", "GuideFixes", "GuideTalents", "Guide", "Learn", "Window", "GuideWindow" }) do
    assert(loadfile(DIR .. f .. ".lua"))("IdiotLeveling", ns)
  end
  return ns
end
-- all the next-stop box says about a stop
function T.Box(stop, stay)
  local out = {}
  for i, l in ipairs(T.ns.Guide.BoxLines(stop, stay)) do out[i] = l[1] end
  return table.concat(out, "\n")
end
function T.End()
  io.write(T.fails == 0 and "ALL PASSED\n" or (T.fails .. " FAILED\n"))
  os.exit(T.fails == 0 and 0 or 1)
end
return T
