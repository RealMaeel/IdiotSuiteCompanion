-- Idiot Chat - Player Notes: tooltip line, right-click menu, group/applicant alerts, chat icons
local ns = select(2, ...).Notes
local H = {}
ns.Hooks = H

local isSecret = ns.IsSecret

---------------------------------------------------------------- tooltip
local function TooltipLine(tooltip)
  if ns.IsOff() or not ns.db.settings.tooltip or not tooltip or not tooltip.GetUnit then return end
  local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
  if not ok or not unit or isSecret(unit) then return end
  local name = ns.UnitFullName(unit)
  local e, src = ns.Lookup(name)
  if not e then return end
  tooltip:AddLine(" ")
  tooltip:AddLine(ns.TagText(e.tag, src ~= nil, 16) .. (src and ("  |cff999999(from " .. src .. ")|r") or ""))
  if e.note and e.note ~= "" then tooltip:AddLine(e.note, 0.85, 0.85, 0.85, true) end
end

---------------------------------------------------------------- right-click menu
local function MenuHook(_, root, ctx)
  if ns.IsOff() or not ctx or type(ctx.name) ~= "string" or isSecret(ctx.name) then return end
  local name = ns.JoinName(ctx.name, ctx.surname) -- from chat, ctx.name is already the full name
  local me = ns.JoinName(UnitName("player"))
  if not name or ns.Key(name) == ns.Key(me) then return end
  local e, src = ns.Lookup(name)
  local old, oldKey
  if not e or src then old, oldKey = ns.OldFirstNameEntry(name) end
  root:CreateDivider()
  local sub = root:CreateButton("Player Notes" .. (e and ("  " .. ns.TagText(e.tag, src ~= nil)) or ""))
  sub:CreateButton(e and not src and "Edit Note..." or "Add Note...", function() ns.UI.Edit(name) end)
  if old then
    sub:CreateButton(format("Use Your Old \"%s\" Note", old.name or oldKey), function()
      if ns.RenameEntry(oldKey, name) then ns.Print(format("your old note is now for %s.", name)) end
    end)
  end
  for _, entry in ipairs(ns.SortedCats()) do
    sub:CreateButton(ns.TagText(entry.id), function()
      local cur = ns.db.players[ns.Key(name)]
      ns.SetEntry(name, entry.id, cur and cur.note or (src and e.note) or "")
      ns.Print(format("%s tagged %s.", name, ns.TagText(entry.id)))
    end)
  end
  if e and not src then
    sub:CreateButton("Remove Note", function() ns.RemoveEntry(ns.Key(name)); ns.Print(name .. " removed from your notes.") end)
  end
end

---------------------------------------------------------------- alerts
local function warns(e)
  local c = e and ns.Cat(e.tag)
  return c and c.alert
end

local function Alert(text)
  ns.Print(text)
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] then
    pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
  end
  if ns.db.settings.alertSound and PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then
    pcall(PlaySound, SOUNDKIT.RAID_WARNING)
  end
end

local function describe(name, e, src)
  return format("%s is on %s list: %s%s", name, src and (src .. "'s") or "your",
    ns.TagText(e.tag, src ~= nil), (e.note and e.note ~= "") and (" - " .. e.note) or "")
end

local inGroup = {} -- keys already announced this group
local function CheckGroup()
  if ns.IsOff() or not ns.db.settings.groupAlert then return end
  local units = {}
  if IsInRaid and IsInRaid() then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do units[#units + 1] = "raid" .. i end
  elseif IsInGroup and IsInGroup() then
    for i = 1, 4 do units[#units + 1] = "party" .. i end
  else
    wipe(inGroup)
    return
  end
  local present = {}
  for _, unit in ipairs(units) do
    local name = UnitExists and UnitExists(unit) and ns.UnitFullName(unit)
    local key = name and ns.Key(name)
    if key then
      present[key] = true
      if not inGroup[key] then
        inGroup[key] = true
        local e, src = ns.Lookup(key)
        if warns(e) then Alert(describe(name, e, src)) end
      end
    end
  end
  for key in pairs(inGroup) do if not present[key] then inGroup[key] = nil end end
end

local announcedApplicants = {}
local function CheckApplicants()
  if ns.IsOff() or not ns.db.settings.groupAlert or not (C_LFGList and C_LFGList.GetApplicants) then return end
  local ok, ids = pcall(C_LFGList.GetApplicants)
  if not ok or type(ids) ~= "table" then return end
  for _, id in ipairs(ids) do
    local okInfo, info = pcall(C_LFGList.GetApplicantInfo, id)
    local count = okInfo and type(info) == "table" and info.numMembers or 1
    for i = 1, count do
      local okM, name = pcall(C_LFGList.GetApplicantMemberInfo, id, i)
      local key = okM and ns.Key(name)
      if key and not announcedApplicants[key] then
        local e, src = ns.Lookup(key)
        if warns(e) then
          announcedApplicants[key] = true
          Alert("Applicant " .. describe(name, e, src))
        end
      end
    end
  end
end

---------------------------------------------------------------- chat icons
-- The icon goes with the player's name, inside the brackets; the message itself isn't touched:
--   [2. Trade] [Bob Stone (X)]: WTS ...
-- Clients without sender name filters get it at the start of the message instead.
local CHAT_EVENTS = {
  "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_WHISPER_INFORM",
  "CHAT_MSG_PARTY",
  "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_EMOTE",
}

local IS_CHAT_EVENT = {}
for _, ev in ipairs(CHAT_EVENTS) do IS_CHAT_EVENT[ev] = true end

local function BadgeFor(author)
  if not ns.db or ns.IsOff() or not ns.db.settings.chatTag or isSecret(author) or type(author) ~= "string" then return nil end
  local e, src = ns.Lookup(author)
  return e and ns.ChatBadge(e.tag, src ~= nil)
end

-- shown: the name as chat will show it (maybe class colored). Returning nil leaves it alone.
local function SenderTag(event, shown, _, author)
  if isSecret(event) or not IS_CHAT_EVENT[event] or isSecret(shown) or type(shown) ~= "string" then return nil end
  local badge = BadgeFor(author)
  return badge and (shown .. " " .. badge) or nil
end

local function ChatTag(_, _, msg, author, ...)
  if isSecret(msg) or type(msg) ~= "string" then return false end
  local badge = BadgeFor(author)
  if not badge then return false end
  return false, badge .. " " .. msg, author, ...
end

---------------------------------------------------------------- nameplate icons
-- The category icon floats above a tagged player's nameplate: only in your game, nobody else sees it (unlike
-- raid markers). "Bad" categories get a pulsing glow; the category name can show under it. Nameplates the
-- game protects (for example friendly ones inside instances) are skipped automatically.
local KIND_COLOR = { bad = { 1, 0.1, 0.1 }, caution = { 1, 0.6, 0.1 }, good = { 0.2, 1, 0.3 }, neutral = { 0.7, 0.7, 0.7 } }
local badges = setmetatable({}, { __mode = "k" }) -- plate -> our icon frame

local function PlateFor(unit)
  if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
  local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
  if ok and plate and not isSecret(plate) then return plate end
end

local function UpdatePlate(unit)
  local plate = PlateFor(unit)
  if not plate then return end
  local badge = badges[plate]
  local e, src
  if ns.db.settings.nameplate and not ns.IsOff() then
    e, src = ns.Lookup(ns.UnitFullName(unit))
  end
  local c = e and ns.Cat(e.tag)
  if not c then
    if badge then badge:Hide() end
    return
  end
  local s = ns.db.settings
  if not badge then
    badge = CreateFrame("Frame", nil, plate)
    badge:SetPoint("BOTTOM", plate, "TOP", 0, 2)
    badge:SetFrameStrata("HIGH")
    -- a round glow behind the icon, pulsing
    badge.glow = badge:CreateTexture(nil, "BACKGROUND")
    badge.glow:SetPoint("CENTER")
    badge.glow:SetColorTexture(1, 1, 1, 1)
    if badge.CreateMaskTexture then
      local mask = badge:CreateMaskTexture()
      mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
      mask:SetAllPoints(badge.glow)
      badge.glow:AddMaskTexture(mask)
    end
    if badge.glow.CreateAnimationGroup then
      local ag = badge.glow:CreateAnimationGroup()
      ag:SetLooping("BOUNCE")
      local a = ag:CreateAnimation("Alpha")
      a:SetFromAlpha(0.25); a:SetToAlpha(0.75); a:SetDuration(0.8)
      badge.pulse = ag
    end
    badge.tex = badge:CreateTexture(nil, "OVERLAY")
    badge.tex:SetAllPoints()
    badge.label = badge:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    badge.label:SetPoint("TOP", badge, "BOTTOM", 0, -1)
    badges[plate] = badge
  end
  local size = s.plateBig == false and 22 or 34
  badge:SetSize(size, size)
  badge.glow:SetSize(size + 14, size + 14)
  local ic = ns.ICON_BY_ID[c.icon] or ns.ICON_BY_ID.question
  badge.tex:SetTexture(ic.tex)
  local col = KIND_COLOR[c.kind] or KIND_COLOR.neutral
  if s.plateGlow ~= false and c.kind == "bad" then
    badge.glow:SetVertexColor(col[1], col[2], col[3])
    badge.glow:Show()
    if badge.pulse then badge.pulse:Play() end
  else
    if badge.pulse then badge.pulse:Stop() end
    badge.glow:Hide()
  end
  if s.plateLabel then
    badge.label:SetText(c.name or "")
    badge.label:SetTextColor(col[1], col[2], col[3])
    badge.label:Show()
  else
    badge.label:Hide()
  end
  badge:SetAlpha(src and 0.6 or 1) -- imported entries are a little faded
  badge:Show()
end

local function HidePlate(unit)
  local plate = PlateFor(unit)
  local badge = plate and badges[plate]
  if badge then badge:Hide() end
end

function H.RefreshPlates()
  if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
  local ok, plates = pcall(C_NamePlate.GetNamePlates)
  if not ok or type(plates) ~= "table" then return end
  for _, plate in ipairs(plates) do
    local unit = plate.namePlateUnitToken
    if unit and not isSecret(unit) then pcall(UpdatePlate, unit) end
  end
end

---------------------------------------------------------------- install
function H.Install()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Unit, function(tooltip) pcall(TooltipLine, tooltip) end)
  end
  if Menu and Menu.ModifyMenu then
    for _, tag in ipairs({ "MENU_UNIT_PLAYER", "MENU_UNIT_FRIEND", "MENU_CHAT_PLAYER", "MENU_UNIT_PARTY",
      "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_ENEMY_PLAYER", "MENU_UNIT_TARGET" }) do
      pcall(Menu.ModifyMenu, tag, function(...) pcall(MenuHook, ...) end)
    end
  end
  if ChatFrameUtil and ChatFrameUtil.AddSenderNameFilter then
    ChatFrameUtil.AddSenderNameFilter(SenderTag)
  else
    local add = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
    if add then for _, ev in ipairs(CHAT_EVENTS) do add(ev, ChatTag) end end
  end

  local f = CreateFrame("Frame")
  f:RegisterEvent("GROUP_ROSTER_UPDATE")
  f:RegisterEvent("LFG_LIST_APPLICANT_LIST_UPDATED")
  f:RegisterEvent("LFG_LIST_APPLICANT_UPDATED")
  f:RegisterEvent("NAME_PLATE_UNIT_ADDED")
  f:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
  f:SetScript("OnEvent", function(_, event, unit)
    if event == "GROUP_ROSTER_UPDATE" then pcall(CheckGroup)
    elseif event == "NAME_PLATE_UNIT_ADDED" then
      if unit and not isSecret(unit) then pcall(UpdatePlate, unit) end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
      if unit and not isSecret(unit) then pcall(HidePlate, unit) end
    else pcall(CheckApplicants) end
  end)
  ns.OnChange(function() pcall(H.RefreshPlates) end) -- new tags show up on visible nameplates right away
  H.CheckGroup, H.CheckApplicants = CheckGroup, CheckApplicants
end
