-- Idiot Check - Mob Stats: nameplates
--   * a small icon on mobs your quests still need, gone once that part of the quest is done
--   * optional: hide the bars of the other mobs, always or only in a crowd, so they don't block the view
-- Bars are made invisible (alpha 0), nothing else about them changes and no game setting is touched, so they come
-- straight back. The icon sits on the nameplate itself, not on the bars, so it stays when they go. Kept visible: your
-- target, mobs fighting you, players, friendly nameplates, raid marks, and everything inside instances.
local _, ns = ...
local P = {}
ns.Plates = P

local units = {}  -- nameplate unit -> { plate, uf = its bars, need = a quest needs it, hidden, muted = Questie icon }
local icons = setmetatable({}, { __mode = "k" }) -- plate -> our icon
local crowded = false
local pending, lateScan = false, nil

local function InInstance() return ns.Read(IsInInstance) and true or false end

---------------------------------------------------------------- does one of my quests still need it?
local function Unfinished(text)
  local have, want = text:match("(%d+)%s*/%s*(%d+)")
  if have then return tonumber(have) < tonumber(want) end
  local pct = text:match("(%d+)%%")
  return not pct or tonumber(pct) < 100
end

-- the game's own tooltip lists the quest parts a mob counts for. nil: no quest lines, or the game won't say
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
      if Unfinished(text) then return true end
      found = false
    end
  end
  return found
end

-- Questie knows it too, where the tooltip says nothing
local function FromQuestie(guid)
  local api = type(Questie) == "table" and Questie.API
  if type(api) ~= "table" or not api.isReady or not api.GetQuestObjectiveIconForUnit then return false end
  return ns.Read(api.GetQuestObjectiveIconForUnit, guid) ~= nil
end

local function Scan(unit, st)
  local guid = ns.Read(UnitGUID, unit)
  if not ns.NpcIdFromGUID(guid) then return end -- hidden from addons right now: keep what we knew
  local need = FromTooltip(unit)
  if need == nil then need = FromQuestie(guid) end
  st.need = need
end

---------------------------------------------------------------- the icon
local function Icon(plate)
  local f = icons[plate]
  if not f then
    f = CreateFrame("Frame", nil, plate)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    f.tex = f:CreateTexture(nil, "OVERLAY")
    f.tex:SetAllPoints()
    if not pcall(f.tex.SetAtlas, f.tex, "QuestNormal") then f.tex:SetTexture("Interface\\GossipFrame\\AvailableQuestIcon") end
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
  local s = ns.db.settings
  if not (s.enabled and s.questIcons and st.need) then
    if icons[st.plate] then icons[st.plate]:Hide() end
    Unmute(st)
    return
  end
  local f = Icon(st.plate)
  f:SetSize(s.questIconSize, s.questIconSize)
  f:ClearAllPoints()
  local bar = not st.hidden and st.uf and st.uf.HealthBarsContainer
  if bar then f:SetPoint("LEFT", bar, "RIGHT", 3, 0) else f:SetPoint("CENTER", st.plate, "CENTER") end
  f:Show()
  MuteQuestie(st)
end

---------------------------------------------------------------- the bars
local function SetHidden(st, hide)
  local uf = st.uf
  if not uf or not (hide or st.hidden) then return end
  pcall(uf.SetAlpha, uf, hide and 0 or 1) -- again on every pass: the game sets it back now and then
  if st.hidden == hide then return end
  st.hidden = hide
  local mark = uf.RaidTargetFrame
  if mark and mark.SetIgnoreParentAlpha then pcall(mark.SetIgnoreParentAlpha, mark, hide) end
end

local function IsMob(unit)
  return ns.Read(UnitCanAttack, "player", unit) and not ns.Read(UnitIsPlayer, unit)
end

local function IsTarget(unit, st)
  local same = ns.Read(UnitIsUnit, unit, "target")
  if same ~= nil then return same end
  return ns.Read(C_NamePlate.GetNamePlateForUnit, "target") == st.plate
end

local function FightsMe(unit)
  local ok, threat = pcall(UnitThreatSituation, "player", unit)
  if ok and not ns.issecret(threat) then return threat ~= nil end
  return ns.Read(UnitAffectingCombat, unit) and true or false -- can't tell who it fights: keep its bar
end

---------------------------------------------------------------- the update
function P.Refresh()
  local s = ns.db and ns.db.settings
  if not s then return end
  local now = GetTime and GetTime() or 0
  local scan = pending or (lateScan and now >= lateScan)
  if pending then lateScan = now + 2 elseif scan then lateScan = nil end -- once more: tooltips can lag behind the quest log
  pending = false

  local mobs = 0
  for unit in pairs(units) do if IsMob(unit) then mobs = mobs + 1 end end
  -- leaves the crowd 2 mobs lower than it enters it, so bars don't flicker at the edge
  crowded = mobs >= (crowded and math.max(1, s.crowdSize - 2) or s.crowdSize)
  local hiding = s.enabled and not InInstance() and (s.hideBars == "always" or (s.hideBars == "crowd" and crowded))

  for unit, st in pairs(units) do
    local mob = IsMob(unit)
    if not mob then st.need = false
    elseif s.enabled and s.questIcons and (scan or st.need == nil) then Scan(unit, st) end
    SetHidden(st, (hiding and mob and not IsTarget(unit, st) and not FightsMe(unit)) and true or false)
    ShowIcon(st)
  end
end

local function Removed(unit)
  local st = units[unit]
  if not st then return end
  units[unit] = nil
  SetHidden(st, false) -- the game hands these bars to another mob next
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

-- /icmob bars [show|crowd|always]; without a word it switches between showing them and the last way of hiding them
function P.Command(word)
  local s = ns.db.settings
  if word == "hide" then word = "always" elseif word == "off" then word = "show" end
  if word == "" then word = s.hideBars == "show" and (s.lastHide or "crowd") or "show" end
  if word ~= "show" and word ~= "crowd" and word ~= "always" then
    ns.Print("/icmob bars - switch;  /icmob bars crowd | always | show")
    return
  end
  P.SetBars(word)
  ns.Print(word == "show" and "nameplate bars: shown." or word == "always" and "nameplate bars: hidden."
    or format("nameplate bars: hidden when %d or more mobs are in view.", s.crowdSize))
end

function P.SetBars(mode)
  local s = ns.db.settings
  s.hideBars = mode
  if mode ~= "show" then s.lastHide = mode end
  P.Refresh()
end

function P.Init()
  if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return end
  ns.On("NAME_PLATE_UNIT_ADDED", Added)
  ns.On("NAME_PLATE_UNIT_REMOVED", Removed)
  ns.On("PLAYER_TARGET_CHANGED", P.Refresh)
  for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do
    ns.On(e, function() pending = true end)
  end
  local acc = 0
  local ticker = CreateFrame("Frame")
  ticker:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc >= 0.5 then acc = 0; P.Refresh() end
  end)
  P.ticker = ticker
end
