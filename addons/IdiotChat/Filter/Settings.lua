-- Idiot Chat: Settings panel (Esc > Options > AddOns), status pill, right-click submenu
local ns = select(2, ...).Filter
local O = {}
ns.Options = O

local function pct(v) return math.floor((v or 0) * 100 + 0.5) end

---------------------------------------------------------------- Settings panel
local category

local function RegisterSettings()
  if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
  local s = ns.db.settings
  local VT = Settings.VarType or {}
  local BOOL, NUM = VT.Boolean or "boolean", VT.Number or "number"
  local layout
  category, layout = Settings.RegisterVerticalLayoutCategory("Idiot Chat - Filter")

  local function Header(text)
    if layout and CreateSettingsListSectionHeaderInitializer then
      layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
    end
  end

  local function Check(var, name, tooltip, get, set, default)
    local setting = Settings.RegisterProxySetting(category, "IDIOTFILTER_" .. var, BOOL, name, default, get, set)
    Settings.CreateCheckbox(category, setting, tooltip)
  end

  local function Toggle(key, name, tooltip)
    Check(key:upper(), name, tooltip,
      function() return s[key] and true or false end,
      function(v) s[key] = v; ns.UI.Refresh() end,
      ns.DEFAULTS[key])
  end

  local function Button(name, text, tooltip, fn)
    if layout and CreateSettingsButtonInitializer then
      layout:AddInitializer(CreateSettingsButtonInitializer(name, text, fn, tooltip, true))
    end
  end

  Header("Watched channels")
  for _, ch in ipairs({ { "general", "General" }, { "trade", "Trade" }, { "localdefense", "LocalDefense" },
    { "lookingforgroup", "LookingForGroup" } }) do
    local key, label = ch[1], ch[2]
    Check("CH_" .. key:upper(), label, "Filter the " .. label .. " channel.",
      function() return s.channels[key] and true or false end,
      function(v) s.channels[key] = v and true or false end,
      ns.DEFAULTS.channels[key] and true or false)
  end
  Button("Other channels", "Add / Remove...", "Start or stop watching a custom channel by name.",
    function() StaticPopup_Show("IDIOTFILTER_CHANNEL") end)

  Header("Filtering")
  Toggle("probation", "Enable Probation Mode (Dark Gray)",
    "Borderline messages are shown in gray instead of being hidden. Links stay clickable.")
  Toggle("protectCategories", "Protect Useful Categories",
    "Links, LFG and boss/event calls, trade posts and questions can't be fully hidden without your own flag.")
  Toggle("blockRecruitWhispers", "Hide Guild Recruitment Whispers",
    "Hides whispers from strangers that pitch a guild (\"recruiting\", \"join our guild\", <Guild Name> invites). " ..
    "Friends, guildmates, whitelisted players and anyone you've whispered are never filtered. Hidden ones are listed in Review.")
  if _G.IdiotFilterNotes then
    Toggle("hideAvoid", "Hide Chat From My Bad Categories",
      "Players in your player notes categories marked Bad + Hide in chat (like Avoid or Spammer) are hidden in watched channels. " ..
      "Players in Good categories are never filtered. Lists imported from other people never hide anyone.")
  end
  Toggle("showPill", "Show Status Pill", "A small counter by the chat tab. Left-click: window. Right-click: pause.")

  Toggle("throttleRepeats", "Limit Repeated Ads",
    "Shows the same ad from the same player at most once per window, across all watched channels (prices may " ..
    "change). Repeats are only held back, never learned as junk; they're listed in Review under Repeats.")
  local tmin = Settings.RegisterProxySetting(category, "IDIOTFILTER_THROTTLEMIN", NUM, "Repeated Ad Window", 5,
    function() return tonumber(s.throttleMinutes) or 5 end,
    function(v) s.throttleMinutes = math.floor(v + 0.5); ns.UI.Refresh() end)
  local topts = Settings.CreateSliderOptions(1, 30, 1)
  if topts.SetLabelFormatter and MinimalSliderWithSteppersMixin then
    topts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return math.floor(v + 0.5) .. " min" end)
  end
  Settings.CreateSlider(category, tmin, topts, "How long after you see an ad before the same ad shows again.")

  local thr = Settings.RegisterProxySetting(category, "IDIOTFILTER_THRESHOLD", NUM, "Base Hide Threshold", 95,
    function() return pct(s.threshold) end,
    function(v) s.threshold = math.floor(v + 0.5) / 100; ns.UI.Refresh() end)
  local opts = Settings.CreateSliderOptions(85, 99, 1)
  if opts.SetLabelFormatter and MinimalSliderWithSteppersMixin then
    opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return math.floor(v + 0.5) .. "%" end)
  end
  Settings.CreateSlider(category, thr, opts,
    "How sure it must be before hiding. Dimming starts 10 points lower. Higher = fewer false positives.")

  Toggle("autoAdjust", "Auto-Adjust Threshold on False Positives",
    "If you rescue more than 10% of recent calls, the threshold goes up 2 points. It eases back when you rarely rescue.")
  Toggle("learnLive", "Learn From Chat Automatically",
    "Copycat waves, repeats, reactions, whispers, invites and /ignore teach the filter as you play.")

  Header("Companion trainer")
  Check("AUTOCHATLOG", "Turn On Chat Logging at Login",
    "Saves chat to Logs\\WoWChatLog.txt so the companion trainer can learn from it (same as typing /chatlog). " ..
    "The file holds all chat, including whispers and guild, stays on your PC, and keeps growing until you delete it.",
    function() return s.autoChatLog and true or false end,
    function(v) s.autoChatLog = v and true or false; ns.SetChatLog(s.autoChatLog) end,
    true)

  Header("Window")
  Button("Filter window", "Open", "Review decisions, topics, rules and backups.", function()
    if SettingsPanel and SettingsPanel.Close then SettingsPanel:Close(true) end
    ns.UI.Toggle(1)
  end)
  Button("Reset settings", "Reset to Defaults", "Resets these options only. What it has learned is kept.",
    function() StaticPopup_Show("IDIOTFILTER_RESETSETTINGS") end)

  Settings.RegisterAddOnCategory(category)
end

function O.Open()
  if category and Settings and Settings.OpenToCategory then
    Settings.OpenToCategory(category.GetID and category:GetID() or category.ID)
  else
    ns.Print("the settings panel isn't available on this client; use /idiot help.")
  end
end

---------------------------------------------------------------- status pill
local pill

local function needsReview()
  local n = ns.UnreviewedCount()
  return n >= 50 or n > 0 and (time() - (ns.db.lastReview or time())) > 7 * 86400
end

function O.UpdatePill()
  if not pill then return end
  local s = ns.db.settings
  local show = s.showPill and not ns.IsOff()
  pill:SetShown(show)
  if not show then return end
  if s.enabled then
    pill.text:SetText("IF: " .. (ns.session.hidden + ns.session.dimmed))
    pill.text:SetTextColor(0.88, 0.88, 0.88)
  else
    pill.text:SetText("IF: OFF")
    pill.text:SetTextColor(0.53, 0.53, 0.53)
  end
  pill.dot:SetShown(needsReview())
end

local function CreatePill()
  pill = CreateFrame("Button", "IdiotFilterPill", UIParent, "BackdropTemplate")
  pill:SetSize(64, 22)
  pill:SetFrameStrata("MEDIUM")
  if pill.SetBackdrop then
    pill:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    pill:SetBackdropColor(0, 0, 0, 0.72)
    pill:SetBackdropBorderColor(0.27, 0.27, 0.27, 1)
  end
  pill.text = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  pill.text:SetPoint("CENTER")
  pill.dot = pill:CreateTexture(nil, "OVERLAY")
  pill.dot:SetSize(8, 8)
  pill.dot:SetPoint("TOPRIGHT", -2, -2)
  pill.dot:SetColorTexture(1, 0.7, 0, 1)

  local pos = ns.db.pillPos
  if pos then
    pill:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  elseif ChatFrame1Tab then
    pill:SetPoint("BOTTOMLEFT", ChatFrame1Tab, "BOTTOMRIGHT", 4, 4)
  else
    pill:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 40, 220)
  end

  pill:SetMovable(true)
  pill:SetClampedToScreen(true)
  pill:RegisterForDrag("LeftButton")
  pill:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  pill:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
  pill:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    ns.db.pillPos = { point, rel, x, y }
  end)
  pill:SetScript("OnClick", function(_, button)
    if button == "RightButton" then ns.SetEnabled(not ns.db.settings.enabled) else ns.UI.Toggle(1, true) end
  end)
  pill:SetScript("OnEnter", function(self)
    local sess = ns.session
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Idiot Chat filter" .. (ns.db.settings.enabled and "" or " (paused)"))
    GameTooltip:AddLine(format("This session: %d hidden, %d dimmed, %d passed, %d repeats", sess.hidden, sess.dimmed,
      sess.passed, sess.throttled or 0), 1, 1, 1)
    local you, companion = ns.UnreviewedCount()
    GameTooltip:AddLine(format("Needs you: %d", you), 1, 0.82, 0)
    if companion > 0 then GameTooltip:AddLine(format("Waiting for the companion: %d", companion), 0.6, 0.6, 0.6) end
    if needsReview() then GameTooltip:AddLine("Time for a quick review.", 1, 0.7, 0) end
    GameTooltip:AddLine("Left-click: open window   Right-click: pause/resume", 0.6, 0.6, 0.6)
    GameTooltip:AddLine("Shift-drag: move", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  pill:SetScript("OnLeave", function() GameTooltip:Hide() end)
  O.UpdatePill()
end

---------------------------------------------------------------- right-click menu on player names
local function InstallMenu()
  if not (Menu and Menu.ModifyMenu) then return end
  local function add(_, root, ctx)
    if ns.IsOff() or not ctx or type(ctx.name) ~= "string" then return end
    if issecretvalue and issecretvalue(ctx.name) then return end
    -- a player in the world: first name and surname come apart. From chat, name is already the full name
    local name = ctx.name
    local surname = ctx.surname
    if issecretvalue and surname ~= nil and issecretvalue(surname) then return end
    if type(surname) == "string" and surname ~= "" and not name:find("[%s%-]") then
      name = name .. " " .. surname
    end
    local key = ns.FindSender(name)
    local lineID = ctx.lineID
    if issecretvalue and lineID and issecretvalue(lineID) then lineID = nil end
    local e = (lineID and ns.byLine[lineID]) or (key and ns.lastBySender[key])
    if e and e.key ~= key then e = nil end

    root:CreateDivider()
    local sub = root:CreateButton("Idiot Chat")
    local junk = sub:CreateButton("Flag Last Message as Junk", function() ns.FlagSender(key, "junk", lineID) end)
    local fine = sub:CreateButton("Not Junk", function() ns.FlagSender(key, "fine", lineID) end)
    local topic = sub:CreateButton("Assign Last Message to Topic")
    if e then
      for _, entry in ipairs(ns.Topics.Sorted(true)) do
        topic:CreateButton(entry.t.name, function()
          local n = ns.Topics.Assign(entry.id, e)
          ns.Print(format("added %d word%s from %s's message to %s.", n, n == 1 and "" or "s", e.sender, entry.t.name))
        end)
      end
    else
      junk:SetEnabled(false); fine:SetEnabled(false); topic:SetEnabled(false)
    end
    local listed = key and ns.db.rules.whitelist[key]
    sub:CreateButton(listed and "Remove from Whitelist" or "Whitelist Player", function()
      if listed then
        ns.RemoveRule("whitelist", key); ns.Print(name .. " removed from the whitelist.")
      elseif ns.AddRule("whitelist", name) then
        ns.Print(name .. " whitelisted: never filtered.")
      end
    end)
  end
  -- which tag fires can differ by client; unknown tags are harmless
  for _, tag in ipairs({ "MENU_UNIT_FRIEND", "MENU_CHAT_PLAYER", "MENU_UNIT_PLAYER" }) do
    Menu.ModifyMenu(tag, add)
  end
end

---------------------------------------------------------------- popups
StaticPopupDialogs["IDIOTFILTER_CHANNEL"] = {
  text = "Channel name to start or stop watching (for example: lookingforgroup or mychannel):",
  button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
  hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function(self)
    local eb = self.editBox or (self.GetEditBox and self:GetEditBox())
    local key = ns.ChannelKey(eb and eb:GetText() or "")
    if not key or key == "" then return end
    local c = ns.db.settings.channels
    c[key] = not c[key]
    ns.Print(format("%s %s.", c[key] and "now watching" or "stopped watching", key))
  end,
  EditBoxOnEnterPressed = function(self)
    local parent = self:GetParent()
    StaticPopupDialogs["IDIOTFILTER_CHANNEL"].OnAccept(parent)
    parent:Hide()
  end,
}
StaticPopupDialogs["IDIOTFILTER_RESETSETTINGS"] = {
  text = "Reset the chat filter's options to their defaults? What it has learned is kept.",
  button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function()
    local s = ns.db.settings
    for k, v in pairs(ns.DEFAULTS) do
      if type(v) == "table" then
        s[k] = {}
        for k2, v2 in pairs(v) do s[k][k2] = v2 end
      else
        s[k] = v
      end
    end
    ns.Print("options reset to defaults.")
    ns.UI.Refresh()
  end,
}

function O.Install()
  local ok, err = pcall(RegisterSettings)
  if not ok then ns.Print("settings panel unavailable on this client (" .. tostring(err) .. "); use /idiot help.") end
  ok, err = pcall(CreatePill)
  if not ok then ns.Print("status pill unavailable: " .. tostring(err)) end
  ok, err = pcall(InstallMenu)
  if not ok then ns.Print("right-click menu unavailable: " .. tostring(err)) end
end
