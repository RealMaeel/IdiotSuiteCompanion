-- Idiot Chat: actions, the main window (Review / Topics / Rules / Stats & Undo) and slash commands.
-- If this client's UI API is different, a simple review window is used instead.
local ns = select(2, ...).Filter
local UI = {}
ns.UI = UI

local win          -- main window
local simple       -- fallback window
local useSimple = false
local state = { tab = 1, reviewFilter = "needs", rulesMode = "always", topic = nil }

---------------------------------------------------------------- small helpers
local function ago(t)
  local d = time() - (t or time())
  if d < 60 then return "just now" end
  if d < 3600 then return math.floor(d / 60) .. "m ago" end
  if d < 86400 then return math.floor(d / 3600) .. "h ago" end
  return math.floor(d / 86400) .. "d ago"
end
UI.Ago = ago

local function pct(v) return math.floor((v or 0) * 100 + 0.5) end

local feedbackToken = 0
local TIP = "Tip: hover any message to read the full text."
function UI.Feedback(text)
  if not win or not win.feedback then
    ns.Print(text)
    return
  end
  feedbackToken = feedbackToken + 1
  local mine = feedbackToken
  win.feedback:SetText(text)
  if C_Timer and C_Timer.After then
    C_Timer.After(6, function()
      if mine == feedbackToken and win and win.feedback then win.feedback:SetText(TIP) end
    end)
  end
end

local function fpText()
  local fp = ns.FPRate()
  return fp and format("%.1f%%", fp * 100) or "n/a"
end

---------------------------------------------------------------- actions (used by the window, menu and slash)
-- bring back a hidden or dimmed message and teach it
function ns.Rescue(item)
  if item.ch == "whisper" then
    -- a recruitment whisper you wanted: show it and let this person's whispers through this session
    local k = ns.Key(item.sender)
    if k then ns.talkedTo[k] = time() end
    item.action = "rescued"
    ns.MarkReviewed()
    DEFAULT_CHAT_FRAME:AddMessage(format("|cff9d9d9d[Rescued whisper]|r |Hplayer:%s|h[%s]|h: %s",
      item.sender or "?", item.sender or "?", item.msg or ""))
    UI.Feedback("Whisper shown in chat. Use [Whitelist] to always let this player through.")
    return
  end
  local e = ns.EntryFromHistory(item)
  ns.Model.Label(e, "fine", nil, "manual")
  if item.topic then ns.Topics.Unassign(item.topic, e) end
  local wasCall = item.action == "hide" or item.action == "dim"
  if wasCall then ns.RecordReview(true) end
  local was = item.action
  item.action = "rescued"
  ns.Remember(item.msg, "fine")
  ns.SettleCopies(item)
  ns.MarkReviewed()
  if was == "hide" then
    local who = item.sender or "?"
    DEFAULT_CHAT_FRAME:AddMessage(format("|cff9d9d9d[Rescued]|r [%s] |Hplayer:%s|h[%s]|h: %s",
      item.ch or "?", who, who, item.msg))
  end
  local top = item.reasons and item.reasons[1] and item.reasons[1][1]
  if type(top) == "string" and top:find("^known:") then top = nil end
  UI.Feedback(format("Rescued%s. Its words now lean toward normal chat. FP rate: %s",
    top and (": " .. ns.Model.Explain({ item.reasons[1] }) .. " weakened") or "", fpText()))
end

-- show a throttled repeat after all (no learning: it wasn't a judgment)
function ns.ShowThrottled(item)
  item.action = "shown"
  local who = item.sender or "?"
  DEFAULT_CHAT_FRAME:AddMessage(format("|cff9d9d9d[Repeat]|r [%s] |Hplayer:%s|h[%s]|h: %s",
    item.ch or "?", who, who, item.msg or ""))
  UI.Feedback("Shown in chat. Repeats are only throttled, never learned as junk. Change the window in Settings.")
end

-- agree it was junk (or flag a passed one)
function ns.ConfirmJunk(item)
  if item.ch == "whisper" then
    item.action = "confirmed"; ns.MarkReviewed(); UI.Feedback("Confirmed.")
    return
  end
  local e = ns.EntryFromHistory(item)
  ns.Model.Label(e, "junk", nil, "manual")
  if item.action == "hide" or item.action == "dim" then ns.RecordReview(false) end
  local was = item.action
  item.action = "confirmed"
  ns.Remember(item.msg, "junk")
  ns.SettleCopies(item)
  ns.MarkReviewed()
  UI.Feedback(was == "pass" and "Flagged as junk. This message will be hidden from now on; similar ones are dimmed first."
    or format("Confirmed. FP rate: %s", fpText()))
end

function ns.AssignTopic(item, id)
  local e = ns.EntryFromHistory(item)
  local n = ns.Topics.Assign(id, e)
  item.topic, item.settled, item.ai = id, true, nil
  ns.MarkReviewed()
  local t = ns.db.topics[id]
  UI.Feedback(format("Added %d word%s to %s%s.", n, n == 1 and "" or "s", t and t.name or id,
    t and not t.enabled and " (that topic is off; turn it on in the Topics tab)" or ""))
end

function ns.NotTopic(item, id)
  local e = ns.EntryFromHistory(item)
  local n = ns.Topics.Unassign(id, e)
  if item.topic == id then item.topic = nil end
  item.settled, item.ai = true, nil
  ns.MarkReviewed()
  local t = ns.db.topics[id]
  UI.Feedback(format("%d word%s now count against %s.", n, n == 1 and "" or "s", t and t.name or id))
end

function ns.WhitelistSender(name)
  if ns.AddRule("whitelist", name) then
    UI.Feedback(format("%s is whitelisted and will never be filtered.", name))
  end
end

-- right-click a name, or /idiot junk|fine <name>  (key = normalized name)
function ns.FlagSender(key, cls, lineID)
  if not key then return end
  local e = (lineID and ns.byLine[lineID]) or ns.lastBySender[key]
  local matched = e and e.key == key
  if matched then
    ns.Model.Label(e, cls, nil, "manual")
  else
    ns.Signals.AdjustSender(key, cls, 1)
  end
  ns.Print(format("%s marked as %s%s.", matched and e.sender or key, cls == "junk" and "junk" or "not junk",
    matched and "" or " (no recent message seen, reputation only)"))
end

---------------------------------------------------------------- list helper (modern ScrollBox)
local function MakeList(parent, extent, init)
  local box = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
  local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0)
  bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
  IdiotSuiteStyle.Around(box)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(extent)
  view:SetElementInitializer("Button", init)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
  return box
end

local function SetListData(box, list)
  box:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
end

local function Button(parent, text, w, h, primary)
  return IdiotSuiteStyle.Button(parent, text, w, h, primary)
end

local FONT = { GameFontNormalLarge = { "large", "white" }, GameFontNormal = { "normal", "white" }, GameFontHighlight = { "normal", "text" },
  GameFontDisableSmall = { "small", "dim" }, GameFontDisableLarge = { "large", "dim" } }
local function Text(parent, font, r, g, b)
  local S, look = IdiotSuiteStyle, FONT[font] or { "small", "text" }
  return S.Text(parent, look[1], r and { r, g, b } or S.color[look[2]])
end

local function hex(h)
  return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end

---------------------------------------------------------------- Review tab
local BADGE = {
  hide = { "HIDDEN", "ff7070" }, dim = { "DIMMED", "b6bec6" }, pass = { "PASSED", "5fd878" },
  rescued = { "RESCUED", "5fd878" }, confirmed = { "CONFIRMED", "ff7070" },
  throttled = { "REPEAT", "c8a2ff" }, shown = { "SHOWN", "5fd878" },
}

-- what the companion's LLM said about a listed message
local AI = { junk = "|cffff7070LLM: junk|r", fine = "|cff5fd878LLM: fine|r", unsure = "|cffffd100LLM: not sure|r" }
local function aiText(item)
  if (item.action == "hide" or item.action == "dim") and AI[item.ai] then return "  " .. AI[item.ai] end
  return ""
end

local function TopicMenu(owner, item)
  if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    root:CreateTitle("Assign to topic")
    for _, entry in ipairs(ns.Topics.Sorted(false)) do
      local id, t = entry.id, entry.t
      root:CreateButton(t.name .. (t.enabled and "" or " (off)"), function()
        ns.AssignTopic(item, id); UI.Refresh()
      end)
    end
    if item.topic and ns.db.topics[item.topic] then
      root:CreateDivider()
      root:CreateButton("Not " .. ns.db.topics[item.topic].name, function()
        ns.NotTopic(item, item.topic); UI.Refresh()
      end)
    end
  end)
end

local function ReviewRowInit(row, item)
  if not row.built then
    row.built = true
    IdiotSuiteStyle.Row(row)
    row.head = Text(row, "GameFontNormalSmall")
    row.tag = IdiotSuiteStyle.Tag(row)
    row.tag:SetPoint("TOPLEFT", 10, -7)
    row.head:SetPoint("LEFT", row.tag, "RIGHT", 8, 0)
    row.head:SetPoint("RIGHT", row, "TOPRIGHT", -170, -15)
    row.head:SetWordWrap(false)
    row.msg = Text(row, "GameFontHighlight")
    row.msg:SetPoint("TOPLEFT", 10, -28)
    row.msg:SetPoint("RIGHT", -170, 0)
    row.msg:SetWordWrap(false)
    row.why = Text(row, "GameFontNormalSmall", hex("929ca6"))
    row.why:SetPoint("TOPLEFT", 10, -49)
    row.why:SetPoint("RIGHT", -170, 0)
    row.why:SetWordWrap(false)
    row.btn = {}
    for i = 1, 4 do
      local b = Button(row, "", 76, 22)
      local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
      b:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8 - (1 - col) * 80, -10 - line * 26)
      b:SetScript("OnClick", function(self) if self.fn then self.fn(self, row.item) end end)
      row.btn[i] = b
    end
    row:SetScript("OnEnter", function(self)
      self:Hover(true)
      if not self.item then return end
      GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
      GameTooltip:AddLine((self.item.sender or "?") .. "  [" .. (self.item.ch or "?") .. "]", 1, 0.82, 0)
      GameTooltip:AddLine(self.item.msg or "", 1, 1, 1, true)
      local why = ns.Model.Explain(self.item.reasons)
      if why ~= "" then GameTooltip:AddLine("Why: " .. why, 0.6, 0.6, 0.6, true) end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self) self:Hover(false); GameTooltip:Hide() end)
  end
  row.item = item

  row:Look(item.n)

  local badge = BADGE[item.action] or { item.action, "ffffff" }
  local r, g, b = hex(badge[2])
  row.tag:Set(format("%s %d%%", badge[1], item.score or 0), { r, g, b }, { r * 0.22, g * 0.22, b * 0.22, 1 })
  row.head:SetText(format("|cffffffff%s|r  |cff929ca6%s   %s|r%s", item.sender or "?", item.ch or "?", ago(item.t), aiText(item)))
  row.msg:SetText(item.msg or "")
  local why = ns.Model.Explain(item.reasons)
  row.why:SetText(why ~= "" and ("Why: " .. why) or "")

  local specs
  if item.action == "hide" or item.action == "dim" then
    specs = {
      { "Confirm", function(_, it) ns.ConfirmJunk(it); UI.Refresh() end, true },
      { "Rescue", function(_, it) ns.Rescue(it); UI.Refresh() end },
      { "Topic", function(b, it) TopicMenu(b, it) end },
      { "Whitelist", function(_, it) ns.WhitelistSender(it.sender); UI.Refresh() end },
    }
  elseif item.action == "pass" then
    specs = {
      { "Flag Junk", function(_, it) ns.ConfirmJunk(it); UI.Refresh() end },
      { "Topic", function(b, it) TopicMenu(b, it) end },
    }
  elseif item.action == "throttled" then
    specs = {
      { "Show", function(_, it) ns.ShowThrottled(it); UI.Refresh() end },
      { "Whitelist", function(_, it) ns.WhitelistSender(it.sender); UI.Refresh() end },
    }
  else
    specs = { { "Topic", function(b, it) TopicMenu(b, it) end } }
  end
  for i = 1, 4 do
    local b, spec = row.btn[i], specs[i]
    if spec then
      b:SetText(spec[1]); b:SetPrimary(spec[3]); b.fn = spec[2]; b:Show()
    else
      b.fn = nil; b:Hide()
    end
  end
end

local function BuildReview(page)
  page.filter = IdiotSuiteStyle.Picker(page, { { "needs", "Needs you" }, { "all", "All" }, { "hide", "Hidden" }, { "dim", "Dimmed" },
    { "pass", "Passed" }, { "throttled", "Repeats" } }, function(key) state.reviewFilter = key; UI.Refresh() end, "switch")
  page.filter:SetPoint("TOPLEFT", 10, -10)
  page.pills = page.filter.buttons
  page.unreviewed = Text(page, "GameFontNormalSmall", hex("ffd100"))
  page.unreviewed:SetPoint("TOPRIGHT", -12, -15)
  page.unreviewed:SetJustifyH("RIGHT")

  page.list = MakeList(page, 70, ReviewRowInit)
  page.list:SetPoint("TOPLEFT", 10, -40)
  page.list:SetPoint("BOTTOMRIGHT", -24, 10)

  page.empty = Text(page, "GameFontDisableLarge")
  page.empty:SetPoint("CENTER", page.list, "CENTER")
  page.empty:SetJustifyH("CENTER")
  page.empty:SetText("No messages to review yet.\nChat activity will appear here.")
end

local function RefreshReview(page)
  local data = {}
  local list = ns.db.history
  for i = #list, 1, -1 do
    local item = list[i]
    local f = state.reviewFilter
    if f == "all" or item.action == f or (f == "needs" and ns.Needs(item) == "you") then data[#data + 1] = item end
  end
  SetListData(page.list, data)
  if #data == 0 then page.empty:Show() else page.empty:Hide() end
  local you, companion = ns.UnreviewedCount()
  page.empty:SetText(state.reviewFilter == "needs" and #list > 0
    and "Nothing needs you.\nEverything it decided is under All." or "No messages to review yet.\nChat activity will appear here.")
  page.unreviewed:SetText("Needs you: " .. you .. (companion > 0 and " (+" .. companion .. " waiting)" or ""))
  page.filter:Select(state.reviewFilter)
end

---------------------------------------------------------------- Topics tab
local function TopicRowInit(row, entry)
  if not row.built then
    row.built = true
    IdiotSuiteStyle.Row(row)
    row.name = Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", 8, 0)
    row.name:SetWidth(120)
    row.name:SetWordWrap(false)
    row.status = Text(row, "GameFontNormalSmall")
    row.status:SetPoint("RIGHT", -6, 0)
    row:SetScript("OnClick", function(self) state.topic = self.id; UI.Refresh() end)
  end
  row.id = entry.id
  row.name:SetText(entry.t.name)
  row.status:SetText(entry.t.enabled and "|cff5fd878On|r" or "|cff929ca6Off|r")
  row:Look(1, entry.id == state.topic)
end

local function BuildTopics(page)
  local newBtn = Button(page, "+ New Topic", 168, 22)
  newBtn:SetPoint("TOPLEFT", 10, -10)
  newBtn:SetScript("OnClick", function() StaticPopup_Show("IDIOTFILTER_NEWTOPIC") end)

  page.list = MakeList(page, 28, TopicRowInit)
  page.list:SetPoint("TOPLEFT", 10, -40)
  page.list:SetPoint("BOTTOM", 0, 10)
  page.list:SetWidth(168)

  local pane = CreateFrame("Frame", nil, page)
  pane:SetPoint("TOPLEFT", 200, -8)
  pane:SetPoint("BOTTOMRIGHT", -8, 8)
  page.pane = pane

  pane.title = Text(pane, "GameFontNormalLarge")
  pane.title:SetPoint("TOPLEFT", 12, -4)

  pane.enabled = IdiotSuiteStyle.Check(pane, "Enabled")
  pane.enabled:SetPoint("TOPLEFT", 12, -32)
  pane.enabled:SetScript("OnClick", function(self)
    local t = state.topic and ns.db.topics[state.topic]
    if t then t.enabled = self:GetChecked() and true or false; ns.db.manualDirty = true; UI.Refresh() end
  end)

  pane.delete = Button(pane, "Delete", 72, 22)
  pane.delete:SetPoint("TOPRIGHT", -8, -30)
  pane.delete:SetScript("OnClick", function()
    if state.topic then StaticPopup_Show("IDIOTFILTER_DELTOPIC", ns.db.topics[state.topic].name) end
  end)

  local actLabel = Text(pane, "GameFontNormal")
  actLabel:SetPoint("TOPLEFT", 12, -60)
  actLabel:SetText("Action")
  pane.action = CreateFrame("DropdownButton", nil, pane, "WowStyle1DropdownTemplate")
  local art = pane.action.Background
  if type(art) == "table" then art:SetAlpha(0) end   -- keeps the game's arrow
  IdiotSuiteStyle.Box(pane.action, IdiotSuiteStyle.color.button, IdiotSuiteStyle.color.buttonEdge)
  pane.action:SetPoint("TOPLEFT", 12, -78)
  pane.action:SetSize(150, 24)
  pane.action:SetupMenu(function(_, root)
    local function isSel(v) return pane.pending and pane.pending.action == v end
    local function setSel(v) if pane.pending then pane.pending.action = v end end
    root:CreateRadio("Dim (Gray)", isSel, setSel, "dim")
    root:CreateRadio("Hide", isSel, setSel, "hide")
  end)

  local sensLabel = Text(pane, "GameFontNormal")
  sensLabel:SetPoint("TOPLEFT", 190, -60)
  sensLabel:SetText("Sensitivity (higher = needs more evidence)")
  pane.slider = IdiotSuiteStyle.Slider(pane, 170, 80, 99, 1)
  pane.slider:SetPoint("TOPLEFT", 190, -82)
  pane.percent = Text(pane, "GameFontHighlightSmall", hex("ffd100"))
  pane.percent:SetPoint("LEFT", pane.slider, "RIGHT", 10, 0)
  pane.slider:SetScript("OnValueChanged", function(_, v)
    v = math.floor(v + 0.5)
    pane.percent:SetText(v .. "%")
    if pane.pending then pane.pending.threshold = v / 100 end
  end)

  -- multi-line, word-wrapped keyword box with its own scroll bar
  local function Box(label, y, tip)
    local l = Text(pane, "GameFontNormal")
    l:SetPoint("TOPLEFT", 12, y)
    l:SetText(label)
    local hint = Text(pane, "GameFontDisableSmall")
    hint:SetPoint("LEFT", l, "RIGHT", 8, 0)
    hint:SetText(tip)
    local area = IdiotSuiteStyle.Area(pane, 408)
    area:SetPoint("TOPLEFT", 12, y - 18)
    area:SetPoint("RIGHT", -12, 0)
    area:SetHeight(72)
    area.input:SetMaxLetters(4000)
    return area.input, area, l
  end
  local strong, context, label
  pane.strong, strong = Box("Strong Keywords", -114, "one is enough, comma-separated")
  pane.context, context, label = Box("Context-Only Words", -212, "count only next to another topic word")
  -- a higher window gives both boxes more room
  label:ClearAllPoints()
  label:SetPoint("TOPLEFT", strong, "BOTTOMLEFT", 0, -8)
  context:ClearAllPoints()
  context:SetPoint("TOPLEFT", strong, "BOTTOMLEFT", 0, -26)
  context:SetPoint("RIGHT", -12, 0)
  pane:SetScript("OnSizeChanged", function(_, _, h)
    if type(h) ~= "number" then return end
    local each = math.max((h - 236) / 2, 36)
    strong:SetHeight(each)
    context:SetHeight(each)
  end)

  pane.learned = Text(pane, "GameFontDisableSmall")
  pane.learned:SetPoint("TOPLEFT", context, "BOTTOMLEFT", 0, -8)
  pane.learned:SetPoint("RIGHT", -12, 0)

  pane.save = Button(pane, "Save Changes", 110, 24, true)
  pane.save:SetPoint("BOTTOMRIGHT", -8, 2)
  pane.saved = Text(pane, "GameFontHighlightSmall", hex("5fd878"))
  pane.saved:SetPoint("RIGHT", pane.save, "LEFT", -8, 0)
  pane.save:SetScript("OnClick", function()
    local id = state.topic
    local t = id and ns.db.topics[id]
    if not t then return end
    t.strong = ns.Topics.ParseList(pane.strong:GetText())
    t.context = ns.Topics.ParseList(pane.context:GetText())
    t.action = pane.pending.action
    t.threshold = pane.pending.threshold
    ns.Topics.Rebuild()
    ns.db.manualDirty = true
    pane.saved:SetText("Saved.")
    if C_Timer and C_Timer.After then C_Timer.After(3, function() pane.saved:SetText("") end) end
    UI.Refresh()
  end)
end

local function RefreshTopics(page)
  local list = ns.Topics.Sorted(false)
  if not state.topic or not ns.db.topics[state.topic] then state.topic = list[1] and list[1].id end
  SetListData(page.list, list)
  local pane, id = page.pane, state.topic
  local t = id and ns.db.topics[id]
  if not t then pane:Hide(); return end
  pane:Show()
  if pane.loaded ~= id then -- only reload the edit fields when the selection changes
    pane.loaded = id
    pane.pending = { action = t.action, threshold = t.threshold }
    pane.strong:SetText(ns.Topics.ListText(t.strong))
    pane.context:SetText(ns.Topics.ListText(t.context))
    pane.slider:SetValue(pct(t.threshold))
    if pane.action.GenerateMenu then pane.action:GenerateMenu() end
  end
  pane.title:SetText(t.name)
  pane.enabled:SetChecked(t.enabled)
  pane.delete:SetText(t.seeded and "Reset" or "Delete")
  local n = 0
  for _, tok in pairs(t.tokens) do if (tok[1] or 0) - (tok[2] or 0) >= 0.5 then n = n + 1 end end
  pane.learned:SetText(format("Learned from your assignments: %d word%s. Use [Topic] on any message in Review to teach it more.",
    n, n == 1 and "" or "s"))
end

---------------------------------------------------------------- Rules tab
local RULE_MODES = {
  { "always", "Always Hide" }, { "never", "Never Hide" }, { "whitelist", "Whitelist" }, { "clues", "Top Learned Clues" },
}
local RULE_HINT = {
  always = "Messages containing this phrase are always hidden.",
  never = "Messages containing this phrase are never filtered.",
  whitelist = "Type a player's name. Their messages are never filtered.",
}

local function RuleRowInit(row, d)
  if not row.built then
    row.built = true
    IdiotSuiteStyle.Row(row)
    row.text = Text(row, "GameFontHighlight")
    row.text:SetPoint("LEFT", 8, 0)
    row.info = Text(row, "GameFontNormalSmall")
    row.info:SetPoint("RIGHT", -86, 0)
    row.info:SetWidth(160)
    row.text:SetPoint("RIGHT", row.info, "LEFT", -8, 0)
    row.text:SetWordWrap(false)
    row.act = Button(row, "Remove", 64, 20)
    row.act:SetPoint("RIGHT", -6, 0)
    row.act:SetScript("OnClick", function() if row.d and row.d.fn then row.d.fn(); UI.Refresh() end end)
  end
  row.d = d
  row:Look(d.i)
  row.text:SetText(d.text)
  row.info:SetText(d.info or "")
  row.act:SetText(d.button or "Remove")
end

local function BuildRules(page)
  page.mode = IdiotSuiteStyle.Picker(page, RULE_MODES, function(key) state.rulesMode = key; UI.Refresh() end, "switch")
  page.mode:SetPoint("TOPLEFT", 10, -10)
  page.modes = page.mode.buttons
  page.input = IdiotSuiteStyle.Input(page, 420)
  page.input:SetPoint("TOPLEFT", 10, -40)
  page.input:SetPoint("RIGHT", -104, 0)
  page.input:SetMaxLetters(200)
  local function add()
    local text = page.input:GetText()
    if ns.AddRule(state.rulesMode, text) then
      page.input:SetText("")
      UI.Feedback(format("Added to %s.", state.rulesMode == "always" and "Always Hide"
        or state.rulesMode == "never" and "Never Hide" or "the whitelist"))
    end
    page.input:ClearFocus()
    UI.Refresh()
  end
  page.input:SetScript("OnEnterPressed", add)
  page.input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  page.add = Button(page, "+ Add", 72, 22, true)
  page.add:SetPoint("LEFT", page.input, "RIGHT", 8, 0)
  page.add:SetScript("OnClick", add)
  page.hint = Text(page, "GameFontDisableSmall")
  page.hint:SetPoint("TOPLEFT", 12, -70)

  page.list = MakeList(page, 28, RuleRowInit)
  page.list:SetPoint("TOPLEFT", 10, -88)
  page.list:SetPoint("BOTTOMRIGHT", -24, 10)
end

local function RefreshRules(page)
  local mode, data = state.rulesMode, {}
  local r = ns.db.rules
  if mode == "always" or mode == "never" then
    for i, phrase in ipairs(r[mode]) do
      data[#data + 1] = { i = i, text = phrase, fn = function() ns.RemoveRule(mode, phrase) end }
    end
  elseif mode == "whitelist" then
    local keys = {}
    for k in pairs(r.whitelist) do keys[#keys + 1] = k end
    table.sort(keys)
    for i, k in ipairs(keys) do
      data[#data + 1] = { i = i, text = r.whitelist[k], fn = function() ns.RemoveRule("whitelist", k) end }
    end
  else
    for i, c in ipairs(ns.Model.TopClues(50)) do
      data[#data + 1] = {
        i = i, text = ns.Model.ClueLabel(c.f), button = "Reset",
        info = format("|cffff7070%.1f|r  |cff929ca6junk %.1f / fine %.1f|r", c.j - c.fine, c.j, c.fine),
        fn = function()
          ns.Model.ResetClue(c.f)
          UI.Feedback(format("Reset %s. It no longer counts as junk.", ns.Model.ClueLabel(c.f)))
        end,
      }
    end
  end
  SetListData(page.list, data)
  local typing = mode ~= "clues"
  page.input:SetShown(typing)
  page.add:SetShown(typing)
  page.hint:SetText(typing and RULE_HINT[mode] or "The strongest junk words and phrases it has learned. Reset any that are wrong.")
  page.mode:Select(mode)
end

---------------------------------------------------------------- Stats & Undo tab
local function Card(parent, title, x)
  local c = IdiotSuiteStyle.Well(parent)
  c:SetSize(199, 86)
  c:SetPoint("TOPLEFT", x, -10)
  local t = Text(c, "GameFontNormalSmall", hex("45d6a6"))
  t:SetPoint("TOPLEFT", 10, -8)
  t:SetText(title)
  c.body = Text(c, "GameFontHighlightSmall")
  c.body:SetPoint("TOPLEFT", 10, -25)
  c.body:SetWidth(180)
  c.body:SetSpacing(2)
  return c
end

local function SnapRowInit(row, d)
  if not row.built then
    row.built = true
    IdiotSuiteStyle.Row(row)
    row.text = Text(row, "GameFontHighlight")
    row.text:SetPoint("LEFT", 8, 0)
    row.restore = Button(row, "Restore", 72, 22)
    row.restore:SetPoint("RIGHT", -6, 0)
    row.restore:SetScript("OnClick", function()
      if row.d then StaticPopup_Show("IDIOTFILTER_RESTORE", date("%m/%d %H:%M", row.d.snap.t), nil, row.d.index) end
    end)
  end
  row.d = d
  row:Look(d.index)
  row.text:SetText(format("%s   |cffffd100%s|r   |cff929ca6%d flagged clues|r",
    date("%m/%d %H:%M", d.snap.t), d.snap.trigger or "Backup", d.snap.count or 0))
end

local function BuildStats(page)
  page.c1 = Card(page, "SESSION", 10)
  page.c2 = Card(page, "ACCURACY", 217)
  page.c3 = Card(page, "MODEL", 424)
  local h = Text(page, "GameFontNormal")
  h:SetPoint("TOPLEFT", 10, -110)
  h:SetText("Backups of your flags, topics and rules (last 5)")
  local now = Button(page, "Back up now", 100, 22)
  now:SetPoint("TOPRIGHT", -10, -105)
  now:SetScript("OnClick", function()
    ns.Snapshot("Manual Backup"); UI.Feedback("Backed up."); UI.Refresh()
  end)
  page.list = MakeList(page, 40, SnapRowInit)
  page.list:SetPoint("TOPLEFT", 10, -134)
  page.list:SetPoint("BOTTOMRIGHT", -24, 10)
end

local function countKeys(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

local function RefreshStats(page)
  local sess, db, s = ns.session, ns.db, ns.db.settings
  page.c1.body:SetText(format("Hidden: %d\nDimmed: %d\nPassed: %d\nRepeats throttled: %d",
    sess.hidden, sess.dimmed, sess.passed, sess.throttled or 0))
  local fp = ns.FPRate()
  local col = not fp and "ffffff" or fp < 0.05 and "5fd878" or fp <= 0.10 and "ffb84d" or "ff7070"
  page.c2.body:SetText(format("FP rate: |cff%s%s|r\nThreshold: %d%%\nAuto-adjust: %s%s", col, fpText(),
    pct(ns.Model.Threshold()), s.autoAdjust and "on" or "off",
    (db.fp.adj or 0) > 0 and format(" (+%d)", pct(db.fp.adj)) or ""))
  page.c3.body:SetText(format("Learned clues: %d\nYour overrides: %d\nLast import: %s",
    countKeys(db.autoDelta.seen) + (ns.learned and (countKeys(ns.learned.junk) + countKeys(ns.learned.fine)) or 0),
    countKeys(db.manualDelta.junk) + countKeys(db.manualDelta.fine),
    db.lastImportTime and ago(db.lastImportTime) or "never"))
  local data = {}
  for i = #db.snapshots, 1, -1 do data[#data + 1] = { index = i, snap = db.snapshots[i] } end
  SetListData(page.list, data)
end

---------------------------------------------------------------- the window
-- where the sizes the player gave the windows are kept
function ns.WindowSizes()
  ns.db.windowSizes = ns.db.windowSizes or {}
  return ns.db.windowSizes
end

local TABS = { "Review", "Topics", "Rules", "Stats & Undo" }
local builders = { BuildReview, BuildTopics, BuildRules, BuildStats }
local refreshers = { RefreshReview, RefreshTopics, RefreshRules, RefreshStats }

local function SelectTab(i)
  state.tab = i
  for j, page in ipairs(win.pages) do page:SetShown(j == i) end
  win.tabBar:Select(i)
  if i == 1 then ns.MarkReviewed() end
  UI.Refresh()
end

local function CreateMainWindow()
  local S = IdiotSuiteStyle
  local f = S.Window({ name = "IdiotFilterMain", w = 640, h = 500, title = "Idiot Chat - Filter", footer = true, min = { 600, 420 },
    sizes = ns.WindowSizes(),
    moved = function(self)
      local point, _, rel, x, y = self:GetPoint()
      ns.db.windowPos = { point, rel, x, y }
    end })
  win = f
  local pos = ns.db.windowPos
  if pos then
    f:ClearAllPoints()
    f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
  end

  f.pause = Button(f.footer, "Pause", 80, 24)
  f.pause:SetPoint("RIGHT", -9, 0)
  f.pause:SetScript("OnClick", function() ns.SetEnabled(not ns.db.settings.enabled) end)
  f.options = Button(f.footer, "Settings", 80, 24)
  f.options:SetPoint("RIGHT", f.pause, "LEFT", -8, 0)
  f.options:SetScript("OnClick", function() if ns.Options and ns.Options.Open then ns.Options.Open() end end)
  f.feedback = Text(f.footer, "GameFontHighlightSmall", hex("5fd878"))
  f.feedback:SetPoint("LEFT", 12, 0)
  f.feedback:SetPoint("RIGHT", f.options, "LEFT", -12, 0)
  f.feedback:SetText(TIP)

  local names = {}
  for i, name in ipairs(TABS) do names[i] = { i, name } end
  f.tabBar = S.Picker(f.body, names, SelectTab, "tabs")
  f.tabBar:SetPoint("TOPLEFT", 10, -4)
  f.Tabs = f.tabBar.buttons
  f.pages = {}
  for i in ipairs(TABS) do
    local page = CreateFrame("Frame", nil, f.body)
    page:SetPoint("TOPLEFT", 0, -32)
    page:SetPoint("BOTTOMRIGHT")
    S.Line(page, "TOP")
    page:Hide()
    f.pages[i] = page
  end
  for i, build in ipairs(builders) do build(f.pages[i]) end

  f:SetScript("OnShow", function() SelectTab(state.tab) end)
end

---------------------------------------------------------------- fallback window (older or different UI API)
local function CreateSimpleWindow()
  simple = CreateFrame("Frame", "IdiotFilterWindow", UIParent, "BasicFrameTemplateWithInset")
  simple:SetSize(680, 420)
  simple:SetPoint("CENTER")
  simple:SetFrameStrata("DIALOG")
  simple:SetMovable(true)
  simple:EnableMouse(true)
  simple:RegisterForDrag("LeftButton")
  simple:SetScript("OnDragStart", simple.StartMoving)
  simple:SetScript("OnDragStop", simple.StopMovingOrSizing)
  tinsert(UISpecialFrames, "IdiotFilterWindow")
  local title = simple:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOP", 0, -5)
  title:SetText("Idiot Chat - Review")
  local smf = CreateFrame("ScrollingMessageFrame", nil, simple)
  smf:SetPoint("TOPLEFT", 14, -32)
  smf:SetPoint("BOTTOMRIGHT", -14, 20)
  smf:SetFontObject(ChatFontNormal)
  smf:SetJustifyH("LEFT")
  smf:SetFading(false)
  smf:SetMaxLines(600)
  smf:SetHyperlinksEnabled(true)
  smf:EnableMouseWheel(true)
  smf:SetScript("OnMouseWheel", function(self, d) if d > 0 then self:ScrollUp() else self:ScrollDown() end end)
  smf:SetScript("OnHyperlinkClick", function(self, link, text, button)
    local action, n = link:match("^addon:IdiotFilter:(%a+):(%d+)")
    if not action then if SetItemRef then SetItemRef(link, text, button, self) end return end
    local item = ns.FindHistory(tonumber(n))
    if not item then return end
    if action == "fine" then ns.Rescue(item) else ns.ConfirmJunk(item) end
    UI.Refresh()
  end)
  simple.smf = smf
  simple:SetScript("OnShow", function() UI.Refresh() end)
  simple:Hide()
end

local function SimpleLine(item)
  local badge = BADGE[item.action] or { item.action, "ffffff" }
  local acts = ""
  if item.action == "hide" or item.action == "dim" then
    acts = format("  |cff5fd878|Haddon:IdiotFilter:fine:%d|h[Rescue]|h|r  |cffff7070|Haddon:IdiotFilter:junk:%d|h[Confirm]|h|r", item.n, item.n)
  elseif item.action == "pass" then
    acts = format("  |cffff7070|Haddon:IdiotFilter:junk:%d|h[Flag junk]|h|r", item.n)
  end
  local why = ns.Model.Explain(item.reasons)
  return format("|cff%s[%s %d%%]|r [%s] %s: %s%s%s%s", badge[2], badge[1], item.score or 0, item.ch or "?",
    item.sender or "?", item.msg or "", aiText(item), acts, why ~= "" and ("\n      |cff929ca6Why: " .. why .. "|r") or "")
end

---------------------------------------------------------------- public
function UI.Refresh()
  if useSimple then
    if simple and simple:IsShown() then
      simple.smf:Clear()
      for _, item in ipairs(ns.db.history) do simple.smf:AddMessage(SimpleLine(item)) end
    end
  elseif win and win:IsShown() then
    local ok, err = pcall(refreshers[state.tab], win.pages[state.tab])
    if not ok then ns.Print("window error: " .. tostring(err)) end
    win.pause:SetText(ns.db.settings.enabled and "Pause" or "Resume")
  end
  if ns.Options and ns.Options.UpdatePill then ns.Options.UpdatePill() end
end

function UI.Close()
  if win then win:Hide() end
  if simple then simple:Hide() end
end

-- tab: open on that tab (1 = Review). toggle: also close it if it's already open.
function UI.Toggle(tab, toggle)
  if not win and not useSimple then
    local ok, err = pcall(CreateMainWindow)
    if not ok then
      useSimple = true
      ns.Print("using the simple window on this client (" .. tostring(err) .. ")")
    end
  end
  if useSimple then
    if not simple then CreateSimpleWindow() end
    simple:SetShown(not simple:IsShown())
    return
  end
  if tab then state.tab = tab end
  if win:IsShown() and (not tab or toggle) then win:Hide() else win:Show(); SelectTab(state.tab) end
end

function UI.OnHistory()
  -- refresh at most twice a second while the window is open on Review
  if win and win:IsShown() and state.tab == 1 and not UI.pending then
    UI.pending = true
    if C_Timer and C_Timer.After then
      C_Timer.After(0.5, function() UI.pending = false; UI.Refresh() end)
    else
      UI.pending = false; UI.Refresh()
    end
  elseif useSimple and simple and simple:IsShown() then
    UI.Refresh()
  end
end

function UI.OnDecision()
  if ns.Options and ns.Options.UpdatePill then ns.Options.UpdatePill() end
end

function ns.SetEnabled(on)
  ns.db.settings.enabled = on and true or false
  ns.Print(on and "filtering resumed." or "filtering paused.")
  UI.Refresh()
end

---------------------------------------------------------------- popups
local function editBoxOf(self) return self.editBox or (self.GetEditBox and self:GetEditBox()) end

StaticPopupDialogs["IDIOTFILTER_NEWTOPIC"] = {
  text = "Name for the new topic:", button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
  hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function(self)
    local eb = editBoxOf(self)
    local id = ns.Topics.Create(eb and eb:GetText())
    if id then state.topic = id; UI.Feedback("Topic created. Add keywords, then Save Changes.")
    else ns.Print("that topic name is empty or already used.") end
    UI.Refresh()
  end,
  EditBoxOnEnterPressed = function(self)
    local parent = self:GetParent()
    StaticPopupDialogs["IDIOTFILTER_NEWTOPIC"].OnAccept(parent)
    parent:Hide()
  end,
}
StaticPopupDialogs["IDIOTFILTER_DELTOPIC"] = {
  text = "Delete or reset the topic \"%s\"? (Starter topics are reset to their original keywords.)",
  button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function()
    if state.topic then ns.Topics.Delete(state.topic) end
    if not ns.db.topics[state.topic or ""] then state.topic = nil end
    local p = win and win.pages and win.pages[2] and win.pages[2].pane
    if p then p.loaded = nil end
    UI.Refresh()
  end,
}
StaticPopupDialogs["IDIOTFILTER_RESTORE"] = {
  text = "Restore your flags, topics and rules from the backup of %s? (The current state is backed up first.)",
  button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function(self, index)
    if ns.RestoreSnapshot(index) then UI.Feedback("Restored.") end
    local p = win and win.pages and win.pages[2] and win.pages[2].pane
    if p then p.loaded = nil end
    UI.Refresh()
  end,
}

---------------------------------------------------------------- slash commands
local HELP = {
  "/if or /idiot - open the filter window",
  "/idiot settings - open the settings panel",
  "/idiot on | off - turn filtering on or off",
  "/idiot threshold 95 - base hide threshold (50-99)",
  "/idiot channel <name> - start or stop watching a channel;  /idiot channels - list them",
  "/idiot junk <name> | fine <name> - teach it about a player's last message",
  "/idiot rescue <#> - bring back a message by its history number",
  "/idiot learn on | off - live learning on or off",
  "/idiot stats - summary in chat",
  "/idiot resetmodel confirm - forget live and manual learning (backed up first)",
}

local function onOff(rest) return rest:lower() ~= "off" end

local function Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  local s = ns.db.settings
  if ns.IsOff() then return IdiotSuiteButton.SayOff("The chat filter") end
  if cmd == "" then
    UI.Toggle()
  elseif cmd == "settings" or cmd == "options" then
    if ns.Options and ns.Options.Open then ns.Options.Open() end
  elseif cmd == "on" or cmd == "off" then
    ns.SetEnabled(cmd == "on")
  elseif cmd == "threshold" then
    local v = tonumber(rest)
    if v then
      if v > 1 then v = v / 100 end
      s.threshold = math.max(0.5, math.min(0.99, v))
    end
    ns.Print(format("base threshold %d%%, effective %d%%.", pct(s.threshold), pct(ns.Model.Threshold())))
  elseif cmd == "channel" then
    local key = rest:lower():gsub("%s+", "")
    if key == "" then ns.Print("usage: /idiot channel <name>"); return end
    s.channels[key] = not s.channels[key]
    ns.Print(format("%s %s.", s.channels[key] and "now watching" or "stopped watching", key))
  elseif cmd == "channels" then
    local watched = {}
    for k, v in pairs(s.channels) do if v then watched[#watched + 1] = k end end
    table.sort(watched)
    ns.Print("watching: " .. (#watched > 0 and table.concat(watched, ", ") or "nothing"))
    local joined, list = {}, { GetChannelList() }
    for i = 2, #list, 3 do
      local key = ns.ChannelKey(list[i])
      if key then joined[#joined + 1] = key end
    end
    ns.Print("joined: " .. (#joined > 0 and table.concat(joined, ", ") or "none"))
  elseif cmd == "junk" or cmd == "fine" then
    if rest == "" then ns.Print("usage: /idiot " .. cmd .. " <name>"); return end
    ns.FlagSender(ns.FindSender(rest), cmd)
  elseif cmd == "rescue" then
    local item = ns.FindHistory(tonumber(rest) or -1)
    if item then ns.Rescue(item); UI.Refresh() else ns.Print("no message with that number.") end
  elseif cmd == "learn" then
    s.learnLive = onOff(rest)
    ns.Print("live learning " .. (s.learnLive and "on." or "off."))
  elseif cmd == "stats" then
    local sess = ns.session
    ns.Print(format("this session: %d hidden, %d dimmed, %d passed. Threshold %d%%. FP rate %s.",
      sess.hidden, sess.dimmed, sess.passed, pct(ns.Model.Threshold()), fpText()))
    ns.Print(ns.learned and ("trainer model: " .. tostring(ns.learned.generated or "loaded")) or "no trainer model loaded yet.")
  elseif cmd == "resetmodel" then
    if rest:lower() ~= "confirm" then ns.Print("type /idiot resetmodel confirm to forget live and manual learning."); return end
    ns.Model.ResetLearning()
    ns.Print("learning reset. Your flags were backed up first (Stats & Undo tab).")
  else
    for _, line in ipairs(HELP) do ns.Print(line) end
  end
end

function UI.Install()
  SLASH_IDIOTFILTER1 = "/if"
  SLASH_IDIOTFILTER2 = "/idiot"
  SLASH_IDIOTFILTER3 = "/ifilter"
  SlashCmdList.IDIOTFILTER = Slash
end
