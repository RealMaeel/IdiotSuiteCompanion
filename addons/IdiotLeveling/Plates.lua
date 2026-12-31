-- Idiot Leveling: nameplates
--   * a small sign on mobs your quests still need: swords to kill, a bag to loot; gone once that part is done
--   * the same icon on a friendly character you escort, until that quest is done or failed
--   * show health bars only on mobs you fight (as it comes; names stay), or hide bars and names in a crowd or always, so they don't block the view
-- Bars are made invisible (alpha 0), nothing else about them changes, so they come straight back. The game settings it
-- touches: how far away nameplates show, while signs are on; and friendly NPC nameplates, on during an escort and back
-- off after it, with the other friendly bars hidden.
-- The icon sits on the nameplate itself, not on the bars, so it stays when they go. Kept visible: your
-- target, mobs fighting you, players, friendly nameplates, raid marks, and everything inside instances.
local _, ns = ...
local P = {}
ns.Plates = P

local units = {}  -- nameplate unit -> { plate, uf = its bars, need = "kill", "loot", "escort" or false, hidden, muted = Questie icon }
local icons = setmetatable({}, { __mode = "k" }) -- plate -> our icon
local crowded = false
local pending, lateScan = false, nil
local escorts = {} -- npc ID -> true: characters my quests want brought somewhere safely

local function InInstance() return ns.Read(IsInInstance) and true or false end

---------------------------------------------------------------- does one of my quests still need it?
local function Unfinished(text)
  local have, want = text:match("(%d+)%s*/%s*(%d+)")
  if have then return tonumber(have) < tonumber(want) end
  local pct = text:match("(%d+)%%")
  return not pct or tonumber(pct) < 100
end

-- "Boar slain: 3/8" and "3/8 Boar slain" are the same part
local function Bare(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%d+%s*/%s*%d+", ""):gsub("^[%s%-:]+", ""):gsub("[%s:]+$", ""))
end

-- quest part -> "loot", for the parts that are about an item; the tooltip only gives the text
local loot = {}
local function ReadLoot()
  loot = {}
  local L = C_QuestLog
  if not (L and L.GetNumQuestLogEntries and L.GetInfo and L.GetQuestObjectives) then return end
  for i = 1, ns.Read(L.GetNumQuestLogEntries) or 0 do
    local info = ns.Read(L.GetInfo, i)
    if info and not info.isHeader and info.questID then
      for _, o in ipairs(ns.Read(L.GetQuestObjectives, info.questID) or {}) do
        if o.type == "item" and type(o.text) == "string" then loot[Bare(o.text)] = true end
      end
    end
  end
end

-- the game's own tooltip lists the quest parts a mob counts for: "kill" or "loot" (loot says more: it takes a kill too),
-- false when all are done. nil: no quest lines, or the game won't say
local function FromTooltip(unit)
  local T = Enum and Enum.TooltipDataLineType
  if not (T and C_TooltipInfo and C_TooltipInfo.GetUnit) then return nil end
  local data = ns.Read(C_TooltipInfo.GetUnit, unit)
  local lines = type(data) == "table" and ns.Plain(data.lines)
  if type(lines) ~= "table" then return nil end
  local first, last = UnitName("player")
  first, last = ns.Plain(first), ns.Plain(last)
  local full = first and last and last ~= "" and (first .. " " .. last) or first
  local mine, found = true, nil
  for _, line in ipairs(lines) do
    local kind, text = ns.Plain(line.type), ns.Plain(line.leftText)
    if kind == T.QuestTitle then mine = true
    elseif kind == T.QuestPlayer then mine = text == first or text == full -- in a group: whose progress follows
    elseif kind == T.QuestObjective and mine and type(text) == "string" then
      if not Unfinished(text) then found = found or false
      elseif loot[Bare(text)] then return "loot"
      else found = "kill" end
    end
  end
  return found
end

-- Questie knows it too, where the tooltip says nothing
local function FromQuestie(guid)
  local api = type(Questie) == "table" and Questie.API
  if type(api) ~= "table" or not api.isReady or not api.GetQuestObjectiveIconForUnit then return false end
  local icon = ns.Read(api.GetQuestObjectiveIconForUnit, guid)
  return icon ~= nil and (tostring(icon):lower():find("loot", 1, true) and "loot" or "kill")
end

local function Scan(unit, st)
  local guid = ns.Read(UnitGUID, unit)
  if not ns.NpcIdFromGUID(guid) then return end -- hidden from addons right now: keep what we knew
  local need = FromTooltip(unit)
  -- also when the tooltip says "done": a mob can be done as a kill and still drop something
  st.need = need or FromQuestie(guid)
end

---------------------------------------------------------------- who am I escorting?
-- An escort is a quest where "something has to happen" (specialFlags 2), and whose text wants its giver kept safe.
-- That is also how a place to explore, or a story to listen to, looks, so the giver has to be named in such a sentence.
local CARE = { "escort", "protect", "defend", "ensure", "help", "lead", "follow", "safe", "go with", "show", "survive" }

local function Names(sentence, name)
  if sentence:find(name, 1, true) then return true end
  for word in name:gsub("'s", ""):gmatch("[%w']+") do
    if (#word >= 4 or word:find("^%u%u%u$")) and (" " .. sentence .. " "):find("%W" .. word .. "%W") then return true end
  end
  return false
end

function P.IsEscort(name, texts)
  for _, text in ipairs(texts) do
    for sentence in text:gmatch("[^.!?]+") do
      if Names(sentence, name) then
        local s = " " .. sentence:lower()
        for _, w in ipairs(CARE) do if s:find("%W" .. w) then return true end end
      end
    end
  end
  return false
end

local function Over(id)
  local L = C_QuestLog
  return ns.Read(L.IsFailed, id) or ns.Read(L.ReadyForTurnIn, id) or ns.Read(L.IsComplete, id)
end

local function ReadEscorts()
  escorts = {}
  local lib = ns.Library()
  if not (lib and C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return end
  local Q = lib.Quest
  for i = 1, ns.Read(C_QuestLog.GetNumQuestLogEntries) or 0 do
    local info = ns.Read(C_QuestLog.GetInfo, i)
    local id = info and not info.isHeader and info.questID
    if id and (Q.specialFlags(id) or 0) % 4 >= 2 and not Over(id) then
      local texts, trigger = {}, Q.triggerEnd(id)
      for _, t in ipairs(Q.objectivesText(id) or {}) do texts[#texts + 1] = t end
      if trigger and trigger[1] then texts[#texts + 1] = trigger[1] end
      for _, npc in ipairs((Q.startedBy(id) or {})[1] or {}) do
        local name = lib.Npc.name(npc)
        if name and P.IsEscort(name, texts) then escorts[npc] = true end
      end
    end
  end
end

-- Friendly NPCs have no nameplate unless a game setting says so. It goes on for the escort and back off after it.
-- marks.raised is saved, so it is also put back when the escort ended with a logout.
local FRIENDLY = "nameplateShowFriendlyNpcs"
local declined = false -- the player turned them off during this escort: leave them off
local function FriendlyPlates(s)
  if not (GetCVar and SetCVar) or ns.Read(InCombatLockdown) then return end -- not allowed in combat: next pass
  local on = ns.Read(GetCVar, FRIENDLY)
  if on == nil then return end
  local want = s.questIcons and next(escorts) ~= nil and not InInstance()
  if s.raised and on == "0" then s.raised, declined = nil, want end
  if not want then
    declined = false
    if s.raised then pcall(SetCVar, FRIENDLY, "0"); s.raised = nil end
  elseif on == "0" and not declined then
    if pcall(SetCVar, FRIENDLY, "1") then s.raised = true end
  end
end

---------------------------------------------------------------- the icon
local function Icon(plate)
  local f = icons[plate]
  if not f then
    f = CreateFrame("Frame", nil, plate)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    local edge = f:CreateTexture(nil, "BACKGROUND")
    edge:SetPoint("TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", 1, -1)
    edge:SetColorTexture(0, 0, 0, 1)
    f.tex = f:CreateTexture(nil, "OVERLAY")
    f.tex:SetAllPoints()
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icons[plate] = f
  end
  return f
end

-- Questie puts an icon of its own on the nameplate: invisible while ours is there
local function Unmute(st)
  if st.muted then pcall(st.muted.SetAlpha, st.muted, 1); st.muted = nil end
end
local function MuteQuestie(st)
  if type(Questie) ~= "table" or not st.plate.GetChildren then return end
  for _, c in ipairs({ st.plate:GetChildren() }) do
    if c ~= icons[st.plate] and c.lastIcon and c.Icon and ns.Read(c.IsShown, c) then
      if st.muted ~= c then Unmute(st); st.muted = c end
      pcall(c.SetAlpha, c, 0)
      return
    end
  end
end

local function ShowIcon(st)
  local s = IdiotPrepDB.marks
  if not (s.questIcons and st.need) then
    if icons[st.plate] then icons[st.plate]:Hide() end
    Unmute(st)
    return
  end
  local f = Icon(st.plate)
  local size = s.questIconSize * (st.escort and 1.5 or 1) -- one to keep in sight, not one of many
  f:SetSize(size, size)
  f.tex:SetTexture(ns.SIGNS[st.need])
  f:ClearAllPoints()
  local bar = st.hidden ~= "all" and st.uf and st.uf.HealthBarsContainer
  -- above the name: beside the bar are the level box, raid marks and the elite dragon
  if bar then f:SetPoint("BOTTOM", st.uf.name or bar, "TOP", 0, 2) else f:SetPoint("CENTER", st.plate, "CENTER") end
  f:Show()
  MuteQuestie(st)
end

---------------------------------------------------------------- the bars
-- hide: false, "bar" (health bar and level box, the name stays) or "all"
local BAR = { "HealthBarsContainer", "PlayerLevelDiffFrame", "LevelFrame" }
local function SetHidden(st, hide)
  local uf = st.uf
  if not uf or not (hide or st.hidden) then return end
  -- again on every pass: the game sets it back now and then
  pcall(uf.SetAlpha, uf, hide == "all" and 0 or 1)
  for _, key in ipairs(BAR) do
    local part = uf[key]
    if part then pcall(part.SetAlpha, part, hide == "bar" and 0 or 1) end
  end
  if st.hidden == hide then return end
  st.hidden = hide
  local mark = uf.RaidTargetFrame
  if mark and mark.SetIgnoreParentAlpha then pcall(mark.SetIgnoreParentAlpha, mark, hide == "all") end
end

local function IsMob(unit)
  return ns.Read(UnitCanAttack, "player", unit) and not ns.Read(UnitIsPlayer, unit)
end

-- The game's floating names say red, yellow or grey; on a nameplate it writes them white and leaves that to the bar.
-- Here it keeps the floating name's color, with or without a bar, so names don't change color back and forth.
local plateOf = setmetatable({}, { __mode = "k" }) -- the bars' frame -> unit, while we color that name
local function Paint(unit, name)
  if ns.Read(UnitIsTapDenied, unit) or ns.Read(UnitIsDead, unit) then return pcall(name.SetVertexColor, name, 0.5, 0.5, 0.5) end
  pcall(function() name:SetVertexColor(UnitSelectionColor(unit)) end) -- may be secret: only handed on
end
local function ColorName(unit, st, on)
  local uf = st.uf
  if not (uf and uf.name and UnitSelectionColor) then return end
  if on then
    plateOf[uf] = unit
    Paint(unit, uf.name)
  elseif plateOf[uf] then
    plateOf[uf] = nil
    pcall(uf.name.SetVertexColor, uf.name, 1, 1, 1)
  end
end

local function IsTarget(unit, st)
  local same = ns.Read(UnitIsUnit, unit, "target")
  if same ~= nil then return same end
  return ns.Read(C_NamePlate.GetNamePlateForUnit, "target") == st.plate
end

local function FightsMe(unit)
  local known = true
  for _, who in ipairs({ "player", "pet" }) do
    local ok, threat = pcall(UnitThreatSituation, who, unit)
    if not ok or ns.issecret(threat) then known = false elseif threat ~= nil then return true end
  end
  if known then return false end
  return ns.Read(UnitAffectingCombat, unit) and true or false -- can't tell who it fights: keep its bar
end

---------------------------------------------------------------- nameplates are off: no icon can show, so say so
local SHOW = { "nameplateShowEnemies", "nameplateShowAll" } -- without the second one only mobs in a fight have one
local offSince, turnOn, asked, askWindow

function P.Off()
  if not (IdiotPrepDB.marks and IdiotPrepDB.marks.questIcons and GetCVar) then return false end
  for _, cvar in ipairs(SHOW) do if ns.Read(GetCVar, cvar) == "0" then return true end end
  return false
end

function P.TurnOn()
  if ns.Read(InCombatLockdown) then -- the game doesn't allow it in a fight
    if not turnOn then ns.Print("nameplates come on after this fight.") end
    turnOn = true
    return
  end
  turnOn = nil
  for _, cvar in ipairs(SHOW) do if ns.Read(GetCVar, cvar) == "0" then pcall(SetCVar, cvar, "1") end end
  P.Refresh()
end

local function NeedsMobs()
  local L = C_QuestLog
  if not (L and L.GetNumQuestLogEntries and L.GetInfo and L.GetQuestObjectives) then return false end
  for i = 1, ns.Read(L.GetNumQuestLogEntries) or 0 do
    local info = ns.Read(L.GetInfo, i)
    if info and not info.isHeader and info.questID then
      for _, o in ipairs(ns.Read(L.GetQuestObjectives, info.questID) or {}) do
        if (o.type == "monster" or o.type == "item") and not o.finished then return true end
      end
    end
  end
  return false
end

local function Ask()
  local S = IdiotSuiteStyle
  if not S then return end
  if not askWindow then
    local w = S.Window({ name = "IdiotLevelingNameplates", w = 330, h = 112, title = "Quest icons" })
    askWindow = w
    w:ClearAllPoints()
    w:SetPoint("TOP", UIParent, "TOP", 0, -140)
    local text = S.Text(w.body)
    text:SetPoint("TOPLEFT", 12, -12)
    text:SetWidth(306)
    text:SetWordWrap(true)
    text:SetText("Nameplates are off, so the icon on mobs your quests need can't show. Turn them on?")
    local yes = S.Button(w.body, "Turn on", 110, 22, true)
    yes:SetPoint("BOTTOMRIGHT", -10, 9)
    yes:SetScript("OnClick", function() w:Hide(); P.TurnOn() end)
    local no = S.Button(w.body, "Don't ask again", 120, 22)
    no:SetPoint("RIGHT", yes, "LEFT", -8, 0)
    no:SetScript("OnClick", function() IdiotPrepDB.marks.dontAsk = true; w:Hide() end)
    w.yes, w.no = yes, no
  end
  askWindow:Show()
end

-- asked once per login, and only when nameplates have been off for a while and a quest needs mobs
local function CheckOff(s, now)
  if turnOn and not ns.Read(InCombatLockdown) then P.TurnOn() end
  local off = P.Off()
  if off ~= (offSince ~= nil) then
    offSince = off and now or nil
    if not off and askWindow then askWindow:Hide() end
    if ns.GuideRefresh then ns.GuideRefresh() end
  end
  if off and not asked and not s.dontAsk and P.ready and now - offSince >= 10
      and not ns.Read(InCombatLockdown) and not InInstance() and NeedsMobs() then
    asked = true
    Ask()
  end
end

---------------------------------------------------------------- see the signs from farther away
-- A sign sits on a nameplate, and the game only makes those up to 45 yards; its floating names reach much farther.
-- How far the client lets it go isn't documented, so try and look what it took. Someone's own distance is left alone.
local FAR = "nameplateMaxDistance"
local reached -- what was tried this login: true to see far, false to put it back
local function Reach(s)
  local want = s.questIcons and true or false
  if reached == want or not (GetCVar and SetCVar and GetCVarDefault) or ns.Read(InCombatLockdown) then return end
  local now, normal = tonumber(ns.Read(GetCVar, FAR)), tonumber(ns.Read(GetCVarDefault, FAR))
  if not (now and normal) then return end
  reached = want
  if want and now == normal then
    for _, yards in ipairs({ 100, 80, 60 }) do
      if yards > normal then pcall(SetCVar, FAR, tostring(yards)) end
      now = tonumber(ns.Read(GetCVar, FAR)) or normal
      if now > normal then break end
    end
    s.reach = now -- also says that this distance is ours
  elseif not want and s.reach and now == s.reach then
    pcall(SetCVar, FAR, tostring(normal))
  end
end

---------------------------------------------------------------- the update
function P.Refresh()
  local s = IdiotPrepDB and IdiotPrepDB.marks
  if not s then return end
  local now = GetTime and GetTime() or 0
  local scan = pending or (lateScan and now >= lateScan)
  if pending then lateScan = now + 2 elseif scan then lateScan = nil end -- once more: tooltips can lag behind the quest log
  pending = false
  if scan then ReadEscorts(); ReadLoot(); P.ready = true end
  Reach(s)
  if P.ready then FriendlyPlates(s) end -- not before the quest log is there

  local mobs = 0
  for unit in pairs(units) do if IsMob(unit) then mobs = mobs + 1 end end
  -- leaves the crowd 2 mobs lower than it enters it, so bars don't flicker at the edge
  crowded = mobs >= (crowded and math.max(1, s.crowdSize - 2) or s.crowdSize)
  local mode = not InInstance() and s.hideBars
  local hiding = mode == "combat" and "bar" or (mode == "always" or (mode == "crowd" and crowded)) and "all"

  for unit, st in pairs(units) do
    local mob = IsMob(unit)
    if not mob then
      local npc = not ns.Read(UnitIsPlayer, unit) and ns.NpcIdFromGUID(ns.Read(UnitGUID, unit))
      st.escort = npc and escorts[npc] or false
      st.need = st.escort and "escort" or false
      st.extra = npc and s.raised and not st.escort -- only there because of the escort
    elseif s.questIcons and (scan or st.need == nil) then Scan(unit, st) end
    if mob then st.escort, st.extra = false, false end
    local hide = st.extra and "all" or (mob and hiding and not FightsMe(unit) and hiding)
    SetHidden(st, hide and not IsTarget(unit, st) and hide or false)
    ColorName(unit, st, mob and (s.questIcons or s.hideBars ~= "show"))
    ShowIcon(st)
  end
end

local function Removed(unit)
  local st = units[unit]
  if not st then return end
  units[unit] = nil
  SetHidden(st, false) -- the game hands these bars to another mob next
  ColorName(unit, st, false)
  Unmute(st)
  if icons[st.plate] then icons[st.plate]:Hide() end
end

local function Added(unit)
  Removed(unit)
  local plate = ns.Read(C_NamePlate.GetNamePlateForUnit, unit)
  if type(plate) ~= "table" or ns.Read(plate.IsForbidden, plate) then return end
  local uf = plate.UnitFrame
  if type(uf) ~= "table" or ns.Read(uf.IsForbidden, uf) then uf = nil end
  units[unit] = { plate = plate, uf = uf }
  P.Refresh()
end

-- /ilevel bars [combat|crowd|always|show]; without a word it switches between showing them and the last way of hiding them
function P.Command(word)
  local s = IdiotPrepDB.marks
  if word == "hide" then word = "always" elseif word == "off" then word = "show" end
  if word == "" then word = s.hideBars == "show" and (s.lastHide or "combat") or "show" end
  if word ~= "show" and word ~= "combat" and word ~= "crowd" and word ~= "always" then
    ns.Print("/ilevel bars - switch;  /ilevel bars combat | crowd | always | show")
    return
  end
  P.SetBars(word)
  ns.Print(word == "show" and "nameplate bars: shown." or word == "always" and "nameplate bars: hidden."
    or word == "combat" and "nameplate bars: only on your target and mobs fighting you."
    or format("nameplate bars: hidden when %d or more mobs are in view.", s.crowdSize))
end

function P.SetBars(mode)
  local s = IdiotPrepDB.marks
  s.hideBars = mode
  if mode ~= "show" then s.lastHide = mode end
  P.Refresh()
  if ns.GuideRefresh then ns.GuideRefresh() end
end

function P.Init()
  if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
  if hooksecurefunc and CompactUnitFrame_UpdateName then
    -- the game has just written the name white again: put the color back before it is drawn
    hooksecurefunc("CompactUnitFrame_UpdateName", function(uf)
      local unit = uf and not ns.issecret(uf) and plateOf[uf]
      if unit then Paint(unit, uf.name) end
    end)
  end
  ns.On("NAME_PLATE_UNIT_ADDED", Added)
  ns.On("NAME_PLATE_UNIT_REMOVED", Removed)
  ns.On("PLAYER_TARGET_CHANGED", P.Refresh)
  ns.On("PLAYER_REGEN_DISABLED", P.Refresh) -- a fight starts: show that bar at once
  for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do
    ns.On(e, function() pending = true end)
  end
  local acc = 0
  local ticker = CreateFrame("Frame")
  ticker:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc >= 0.5 then
      acc = 0
      P.Refresh()
      CheckOff(IdiotPrepDB.marks, GetTime and GetTime() or 0)
    end
  end)
  P.ticker = ticker
end
