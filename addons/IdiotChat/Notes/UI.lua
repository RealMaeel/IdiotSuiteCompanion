-- Idiot Chat - Player Notes: list window, note editor, share dialogs, settings, slash commands
local ns = select(2, ...).Notes
local UI = {}
ns.UI = UI

local win, editor, shareBox
local state = { filter = "all", search = "" }

local function Button(parent, text, w, h, primary)
  return IdiotSuiteStyle.Button(parent, text, w, h, primary)
end

local FONT = { GameFontNormal = { "normal", "white" }, GameFontHighlight = { "normal", "text" },
  GameFontDisableSmall = { "small", "dim" }, GameFontDisableLarge = { "large", "dim" }, GameFontNormalSmall = { "small", "dim" } }
local function Text(parent, font)
  local S, look = IdiotSuiteStyle, FONT[font] or { "small", "text" }
  return S.Text(parent, look[1], S.color[look[2]])
end

-- min: its size can be changed, down to this
local function Window(name, title, w, h, x, y, min)
  ns.db.windowSizes = ns.db.windowSizes or {}
  local f = IdiotSuiteStyle.Window({ name = name, title = title, w = w, h = h, footer = true, min = min, sizes = ns.db.windowSizes })
  f:ClearAllPoints()
  f:SetPoint("CENTER", x, y)
  return f
end

local function Saved(name, tag)
  ns.Print(format("%s saved as %s.", name, ns.TagText(tag)))
  if ns.FirstNameOnly(name) then ns.Print("notes need the player's first and last name to show up. Add the last name with Edit.") end
end

---------------------------------------------------------------- note editor
local function CreateEditor()
  local f = Window("IdiotFilterNotesEditor", "Add note", 430, 304, 0, 80)
  editor = f
  local body, foot, S = f.body, f.footer, IdiotSuiteStyle

  local nl = Text(body, "GameFontNormal"); nl:SetPoint("TOPLEFT", 16, -14); nl:SetText("Player")
  f.name = S.Input(body, 334)
  f.name:SetPoint("TOPLEFT", 80, -10); f.name:SetMaxLetters(48)

  local tl = Text(body, "GameFontNormal"); tl:SetPoint("TOPLEFT", 16, -47); tl:SetText("Category")
  f.tags = {}
  for i = 1, ns.MAX_CATEGORIES do -- 3 rows of 4; labels are filled in when the editor opens
    local b = Button(body, "", 96, 22)
    local col, line = (i - 1) % 4, math.floor((i - 1) / 4)
    b:SetPoint("TOPLEFT", 16 + col * 100, -70 - line * 26)
    b:SetScript("OnClick", function(self) f.tag = self.tag; UI.RefreshEditor() end)
    f.tags[i] = b
  end
  f.cats = Button(body, "Edit categories...", 130, 22)
  f.cats:SetPoint("TOPRIGHT", -16, -42)
  f.cats:SetScript("OnClick", function() UI.Categories() end)

  local ol = Text(body, "GameFontNormal"); ol:SetPoint("TOPLEFT", 16, -160); ol:SetText("Note")
  f.note = S.Input(body, 334)
  f.note:SetPoint("TOPLEFT", 80, -156); f.note:SetMaxLetters(200)
  f.hint = Text(body, "GameFontDisableSmall"); f.hint:SetPoint("TOPLEFT", 80, -184); f.hint:SetWidth(334)
  f.hint:SetText("Why: \"spams Trade every 30 seconds\", \"great healer, ran BRD with us\". " ..
    "Private unless you include notes when sharing.")

  f.save = Button(foot, "Save", 90, 24, true); f.save:SetPoint("RIGHT", -11, 0)
  f.save:SetScript("OnClick", function()
    local name = f.name:GetText():gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or not ns.Cat(f.tag) then ns.Print("enter a name and pick a category."); return end
    if f.editKey and ns.db.players[f.editKey] and ns.Key(name) ~= f.editKey and not ns.RenameEntry(f.editKey, name) then
      ns.Print(name .. " already has a note. Edit or remove that one first.")
      return
    end
    ns.SetEntry(name, f.tag, f.note:GetText())
    Saved(name, f.tag)
    f:Hide()
  end)
  f.remove = Button(foot, "Remove", 90, 24); f.remove:SetPoint("RIGHT", f.save, "LEFT", -8, 0)
  f.remove:SetScript("OnClick", function()
    local key = f.editKey or ns.Key(f.name:GetText())
    if key and ns.db.players[key] then ns.RemoveEntry(key); ns.Print("removed.") end
    f:Hide()
  end)
  f.name:SetScript("OnEscapePressed", function() f:Hide() end)
  f.note:SetScript("OnEscapePressed", function() f:Hide() end)
  f.note:SetScript("OnEnterPressed", function() f.save:Click() end)
  f:Hide()
end

function UI.RefreshEditor()
  if not editor then return end
  local cats = ns.SortedCats()
  for i, b in ipairs(editor.tags) do
    local entry = cats[i]
    if entry then
      b.tag = entry.id
      b:SetText(ns.IconString(entry.c.icon, 14) .. " " .. entry.c.name)
      b:Show()
      b:SetSelected(b.tag == editor.tag)
    else
      b.tag = nil
      b:Hide()
    end
  end
end

-- open the editor for a player (name may be nil for a new entry)
function UI.Edit(name)
  if not editor then CreateEditor() end
  local e, src = ns.Lookup(name)
  editor.name:SetText(name or "")
  editor.editKey = e and not src and ns.Key(name) or nil
  editor.tag = e and e.tag or "avoid"
  if not ns.Cat(editor.tag) then editor.tag = "caution" end
  editor.note:SetText(e and e.note or "")
  editor:SetTitle(e and not src and "Edit note" or (src and ("Add note (" .. src .. " tagged them)") or "Add note"))
  editor.remove:SetShown(e ~= nil and src == nil)
  UI.RefreshEditor()
  editor:Show()
  if not name then editor.name:SetFocus() else editor.note:SetFocus() end
end

---------------------------------------------------------------- share dialogs
local function CreateShareBox()
  local f = Window("IdiotFilterNotesShare", "Share your list", 460, 290, 0, 40, { 380, 220 })
  shareBox = f
  f.info = Text(f.body, "GameFontHighlightSmall"); f.info:SetPoint("TOPLEFT", 14, -10); f.info:SetPoint("RIGHT", -16, 0)

  local area = IdiotSuiteStyle.Area(f.body, 440)
  area:SetPoint("TOPLEFT", 10, -54); area:SetPoint("BOTTOMRIGHT", -10, 10)
  f.box = area.input
  f.box:SetMaxLetters(0)
  f.box:SetScript("OnEscapePressed", function() f:Hide() end)

  f.go = Button(f.footer, "Import", 100, 24, true); f.go:SetPoint("RIGHT", -9, 0)
  f.go:SetScript("OnClick", function()
    local src, n = ns.Share.Import(f.box:GetText())
    if src then
      ns.Print(format("imported %d player%s from %s's list. They're marked and warned about, never hidden.", n, n == 1 and "" or "s", src))
      f:Hide()
      UI.Refresh()
    else
      ns.Print(n)
    end
  end)
  f.notes = IdiotSuiteStyle.Check(f.footer, "Include my notes (first 80 characters)")
  f.notes:SetPoint("LEFT", 10, 0)
  f.notes:SetScript("OnClick", function() UI.Export() end)
  f:Hide()
end

function UI.Export()
  if not shareBox then CreateShareBox() end
  local f = shareBox
  local withNotes = f:IsShown() and f.mode == "export" and f.notes:GetChecked() or false
  f.mode = "export"
  local text, n = ns.Share.Export({ bad = true, caution = true }, withNotes)
  f:SetTitle("Share your list")
  f.info:SetText(format("Your players in Bad and Caution categories (%d), with those categories. Press Ctrl+C to copy, then paste it to a friend or your guild. " ..
    "They import it with /pnotes import.", n))
  f.box:SetText(text)
  f.go:Hide(); f.notes:Show()
  f.notes:SetChecked(withNotes)
  f:Show()
  f.box:SetFocus()
  f.box:HighlightText()
end

function UI.Import()
  if not shareBox then CreateShareBox() end
  local f = shareBox
  f.mode = "import"
  f:SetTitle("Import a shared list")
  f.info:SetText("Paste a list someone shared (Ctrl+V), then click Import. Imported players are marked with who " ..
    "shared them, and only warned about, never hidden.")
  f.box:SetText("")
  f.go:Show(); f.notes:Hide()
  f:Show()
  f.box:SetFocus()
end

---------------------------------------------------------------- categories dialog
local catWin
local KIND_CYCLE = { good = "caution", caution = "bad", bad = "neutral", neutral = "good" }

local function CatRow(parent, i)
  local r = CreateFrame("Frame", nil, parent)
  r:SetSize(520, 26)
  r:SetPoint("TOPLEFT", 8, -28 - (i - 1) * 27)
  r.name = IdiotSuiteStyle.Input(r, 146)
  r.name:SetPoint("LEFT", 2, 0); r.name:SetMaxLetters(24)
  local function saveName(self)
    local c = r.id and ns.Cat(r.id)
    local text = (self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if c and text ~= "" and text ~= c.name then c.name = text; ns.Changed() end
    self:ClearFocus()
  end
  r.name:SetScript("OnEnterPressed", saveName)
  r.name:HookScript("OnEditFocusLost", saveName)
  r.name:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  r.icon = Button(r, "", 44, 22); r.icon:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
  r.icon:SetScript("OnClick", function()
    local c = ns.Cat(r.id); if not c then return end
    local ic = ns.ICON_BY_ID[c.icon] or ns.ICONS[1]
    c.icon = ns.ICONS[ic.index % #ns.ICONS + 1].id
    ns.Changed()
  end)
  r.kind = Button(r, "", 74, 22); r.kind:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
  r.kind:SetScript("OnClick", function()
    local c = ns.Cat(r.id); if not c then return end
    c.kind = KIND_CYCLE[c.kind] or "bad"
    if c.kind ~= "bad" then c.hide = false end
    ns.Changed()
  end)
  r.hide = IdiotSuiteStyle.Check(r); r.hide:SetPoint("LEFT", r.kind, "RIGHT", 26, 0)
  r.hide:SetScript("OnClick", function(self)
    local c = ns.Cat(r.id); if not c then return end
    c.hide = self:GetChecked() and c.kind == "bad" or false
    ns.Changed()
  end)
  r.alert = IdiotSuiteStyle.Check(r); r.alert:SetPoint("LEFT", r.hide, "RIGHT", 42, 0)
  r.alert:SetScript("OnClick", function(self)
    local c = ns.Cat(r.id); if not c then return end
    c.alert = self:GetChecked() and true or false
    ns.Changed()
  end)
  r.del = Button(r, "Delete", 64, 22); r.del:SetPoint("LEFT", r.alert, "RIGHT", 34, 0)
  r.del:SetScript("OnClick", function()
    local c = ns.Cat(r.id); if not c then return end
    local ok, to = ns.DeleteCategory(r.id)
    if ok then ns.Print(format("deleted %s; its players moved to %s.", c.name, ns.TagText(to))) end
  end)
  return r
end

local function CreateCategories()
  local f = Window("IdiotFilterNotesCategories", "Categories", 560, 440, -60, 40)
  catWin = f
  local heads = { { "Name", 12 }, { "Icon", 166 }, { "Type", 216 }, { "Hide in chat", 290 }, { "Warn", 370 } }
  for _, h in ipairs(heads) do
    local fs = Text(f.body, "GameFontNormalSmall"); fs:SetPoint("TOPLEFT", h[2], -10); fs:SetText(h[1])
  end
  f.rows = {}
  for i = 1, ns.MAX_CATEGORIES do f.rows[i] = CatRow(f.body, i) end
  f.new = Button(f.footer, "+ New Category", 130, 24, true); f.new:SetPoint("LEFT", 9, 0)
  f.new:SetScript("OnClick", function() StaticPopup_Show("IDIOTFILTERNOTES_NEWCAT") end)
  f.hint = Text(f.footer, "GameFontDisableSmall"); f.hint:SetPoint("LEFT", f.new, "RIGHT", 12, 0); f.hint:SetWidth(396)
  f.hint:SetText("Click the icon or type to change it. Good = never filtered. Bad + Hide in chat = hidden there. " ..
    "Warn = alert when they join your group.")
  f:SetScript("OnShow", function() UI.RefreshCategories() end)
  f:Hide()
end

function UI.RefreshCategories()
  if not catWin or not catWin:IsShown() then return end
  local cats = ns.SortedCats()
  for i, r in ipairs(catWin.rows) do
    local entry = cats[i]
    if entry then
      local c = entry.c
      r.id = entry.id
      if not r.name:HasFocus() then r.name:SetText(c.name) end
      r.icon:SetText(ns.IconString(c.icon, 16))
      local k = ns.KINDS[c.kind] or ns.KINDS.neutral
      r.kind:SetText(format("|cff%s%s|r", k.color, k.label))
      r.hide:SetChecked(c.hide and true or false)
      r.hide:SetEnabled(c.kind == "bad")
      r.alert:SetChecked(c.alert and true or false)
      r.del:SetEnabled(not c.core)
      r:Show()
    else
      r.id = nil
      r:Hide()
    end
  end
  catWin.new:SetEnabled(#cats < ns.MAX_CATEGORIES)
end

function UI.Categories()
  if not catWin then
    local ok, err = pcall(CreateCategories)
    if not ok then catWin = nil; ns.Print("categories window unavailable (" .. tostring(err) .. ")"); return end
  end
  catWin:Show()
  UI.RefreshCategories()
end

StaticPopupDialogs["IDIOTFILTERNOTES_NEWCAT"] = {
  text = "Name for the new category (for example: Spammer, Good Person, Sucks):",
  button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
  hasEditBox = true, timeout = 0, whileDead = true, hideOnEscape = true,
  OnAccept = function(self)
    local eb = self.editBox or (self.GetEditBox and self:GetEditBox())
    local id = ns.AddCategory(eb and eb:GetText())
    if id then ns.Print("added " .. ns.TagText(id) .. ". Set its icon and type in the Categories window.")
    else ns.Print("that name is empty, already used, or you have " .. ns.MAX_CATEGORIES .. " categories already.") end
  end,
  EditBoxOnEnterPressed = function(self)
    local parent = self:GetParent()
    StaticPopupDialogs["IDIOTFILTERNOTES_NEWCAT"].OnAccept(parent)
    parent:Hide()
  end,
}

---------------------------------------------------------------- list window
local FILTERS = { { "all", "All" }, { "bad", "Bad" }, { "caution", "Caution" }, { "good", "Good" },
  { "imported", "Imported" } }

local function Rows()
  local rows, q = {}, state.search:lower()
  local function match(name, e)
    if q ~= "" and not ((name or ""):lower():find(q, 1, true) or (e.note or ""):lower():find(q, 1, true)) then return false end
    return true
  end
  if state.filter ~= "imported" then
    for key, e in pairs(ns.db.players) do
      local c = ns.Cat(e.tag)
      if c and (state.filter == "all" or state.filter == c.kind) and match(e.name or key, e) then
        rows[#rows + 1] = { key = key, e = e }
      end
    end
  end
  if state.filter == "all" or state.filter == "imported" then
    for src, data in pairs(ns.db.imported) do
      for key, e in pairs(data.entries or {}) do
        if not ns.db.players[key] and ns.Cat(e.tag) and match(e.name or key, e) then
          rows[#rows + 1] = { key = key, e = e, src = src }
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    local ca, cb = ns.Cat(a.e.tag), ns.Cat(b.e.tag)
    local oa, ob = ns.KINDS[ca.kind].order * 100 + (ca.order or 0), ns.KINDS[cb.kind].order * 100 + (cb.order or 0)
    if oa ~= ob then return oa < ob end
    return (a.e.name or a.key):lower() < (b.e.name or b.key):lower()
  end)
  for i, r in ipairs(rows) do r.i = i end
  return rows
end

local function RowInit(row, d)
  if not row.built then
    row.built = true
    IdiotSuiteStyle.Row(row)
    row.name = Text(row, "GameFontHighlight"); row.name:SetPoint("TOPLEFT", 10, -7); row.name:SetPoint("RIGHT", row, "TOPRIGHT", -326, -13); row.name:SetWordWrap(false)
    row.tag = Text(row, "GameFontNormalSmall"); row.tag:SetPoint("TOPLEFT", row, "TOPRIGHT", -320, -8); row.tag:SetWidth(104); row.tag:SetWordWrap(false)
    row.when = Text(row, "GameFontDisableSmall"); row.when:SetPoint("TOPRIGHT", -138, -8); row.when:SetJustifyH("RIGHT"); row.when:SetWidth(76); row.when:SetWordWrap(false)
    row.note = Text(row, "GameFontNormalSmall"); row.note:SetPoint("TOPLEFT", 10, -26); row.note:SetPoint("RIGHT", row, "TOPRIGHT", -138, -32); row.note:SetWordWrap(false)
    row.note:SetTextColor(0.714, 0.745, 0.776)
    row.edit = Button(row, "Edit", 56, 20); row.edit:SetPoint("RIGHT", -72, 0)
    row.edit:SetScript("OnClick", function() UI.Edit(row.d.e.name or row.d.key) end)
    row.del = Button(row, "Remove", 56, 20); row.del:SetPoint("RIGHT", -8, 0)
    row.del:SetScript("OnClick", function()
      if row.d.src then
        ns.db.imported[row.d.src].entries[row.d.key] = nil; ns.Changed()
      else
        ns.RemoveEntry(row.d.key)
      end
    end)
  end
  row.d = d
  row:Look(d.i)
  row.name:SetText((d.e.name or d.key) .. (ns.FirstNameOnly(d.key) and " |cff929ca6(no last name)|r" or ""))
  row.tag:SetText(ns.TagText(d.e.tag, d.src ~= nil))
  row.when:SetText(d.src and ("from " .. d.src) or date("%m/%d/%y", d.e.updated or d.e.added or time()))
  row.note:SetText(d.e.note or "")
  row.edit:SetText(d.src and "Keep" or "Edit")
end

local function CreateWindow()
  local S = IdiotSuiteStyle
  local f = Window("IdiotFilterNotesWindow", "Idiot Chat - Player notes", 540, 460, 200, 0, { 500, 260 })
  win = f
  local body = f.body

  f.search = S.Input(body, 190, "Search names and notes", true)
  f.search:SetPoint("TOPLEFT", 10, -10)
  f.search:HookScript("OnTextChanged", function(self) state.search = self:GetText() or ""; UI.Refresh() end)
  local add = Button(body, "+ Add", 70, 22, true); add:SetPoint("TOPRIGHT", -10, -10)
  add:SetScript("OnClick", function() UI.Edit(nil) end)
  local cats = Button(body, "Categories", 90, 22); cats:SetPoint("RIGHT", add, "LEFT", -6, 0)
  cats:SetScript("OnClick", function() UI.Categories() end)

  f.kinds = S.Picker(body, FILTERS, function(key) state.filter = key; UI.Refresh() end, "switch")
  f.kinds:SetPoint("TOPLEFT", 10, -42)
  f.pills = f.kinds.buttons

  local box = CreateFrame("Frame", nil, body, "WowScrollBoxList")
  local bar = CreateFrame("EventFrame", nil, body, "MinimalScrollBar")
  box:SetPoint("TOPLEFT", 10, -72); box:SetPoint("BOTTOMRIGHT", -24, 10)
  bar:SetPoint("TOPLEFT", box, "TOPRIGHT", 6, 0); bar:SetPoint("BOTTOMLEFT", box, "BOTTOMRIGHT", 6, 0)
  S.Around(box)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(46)
  view:SetElementInitializer("Button", RowInit)
  ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
  f.list = box

  f.empty = Text(body, "GameFontDisableLarge"); f.empty:SetPoint("CENTER", box, "CENTER"); f.empty:SetJustifyH("CENTER")
  f.empty:SetText("No notes yet.\nRight-click a player and choose Player Notes.")

  local export = Button(f.footer, "Share My List", 110, 24); export:SetPoint("LEFT", 9, 0)
  export:SetScript("OnClick", function() UI.Export() end)
  local import = Button(f.footer, "Import", 80, 24); import:SetPoint("LEFT", export, "RIGHT", 8, 0)
  import:SetScript("OnClick", function() UI.Import() end)
  f.sources = Button(f.footer, "Remove Imported...", 140, 24); f.sources:SetPoint("RIGHT", -9, 0)
  f.sources:SetScript("OnClick", function(self)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(self, function(_, root)
      root:CreateTitle("Remove a shared list")
      for _, s in ipairs(ns.Share.Sources()) do
        root:CreateButton(format("%s (%d)", s.source, s.count), function()
          ns.Share.RemoveSource(s.source); ns.Print("removed " .. s.source .. "'s list.")
        end)
      end
    end)
  end)
  f:SetScript("OnShow", function() UI.Refresh() end)
  f:Hide()
end

function UI.Refresh()
  if not win or not win:IsShown() then return end
  local rows = Rows()
  win.list:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
  win.empty:SetShown(#rows == 0)
  win.kinds:Select(state.filter)
  win.sources:SetShown(next(ns.db.imported) ~= nil)
end

function UI.TurnOn(on)
  ns.db.parts = { notes = on and true or false }
  if not on and win then win:Hide() end
  ns.Hooks.RefreshPlates()
end

function UI.Toggle()
  if not win then
    local ok, err = pcall(CreateWindow)
    if not ok then
      win = nil
      ns.Print("the list window isn't available on this client (" .. tostring(err) .. "). Use /pnotes list.")
      return
    end
  end
  win:SetShown(not win:IsShown())
  UI.Refresh()
end

---------------------------------------------------------------- settings
local function RegisterSettings()
  if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
  local s = ns.db.settings
  local BOOL = (Settings.VarType and Settings.VarType.Boolean) or "boolean"
  local category, layout = Settings.RegisterVerticalLayoutCategory("Idiot Chat - Player Notes")
  local function Check(key, name, tip)
    local setting = Settings.RegisterProxySetting(category, "IDIOTFILTERNOTES_" .. key:upper(), BOOL, name, true,
      function() return s[key] and true or false end,
      function(v) s[key] = v and true or false; if ns.Hooks.RefreshPlates then pcall(ns.Hooks.RefreshPlates) end end)
    Settings.CreateCheckbox(category, setting, tip)
  end
  Check("tooltip", "Show Notes in Player Tooltips", "Tag and note under the player's name when you mouse over them.")
  Check("chatTag", "Show Icons Next to Names in Chat", "Your category's icon appears right after a tagged player's name, in every chat.")
  Check("chatName", "Also Show the Category Name in Chat", "Icon plus the category name (for example: X Spammer). Off = icon only.")
  Check("nameplate", "Show Marks Above Nameplates", "Your category's icon floats above a tagged player's head (on their nameplate). Only you see it: it isn't a raid marker.")
  Check("plateBig", "Large Marks", "A big mark above the head. Off = a small icon.")
  Check("plateGlow", "Glow Behind Bad Players' Marks", "A pulsing glow behind the mark for players in categories set to Bad.")
  Check("plateLabel", "Show the Category Name Under Marks", "For example: Ninja, under the icon.")
  -- friendly players only have nameplates (and so marks) if WoW shows friendly nameplates
  if GetCVarBool and SetCVar then
    local setting = Settings.RegisterProxySetting(category, "IDIOTFILTERNOTES_FRIENDPLATES", BOOL,
      "Show Friendly Player Nameplates", false,
      function() return GetCVarBool("nameplateShowFriends") and true or false end,
      function(v)
        if InCombatLockdown and InCombatLockdown() then
          ns.Print("WoW doesn't allow changing nameplates in combat; try again after the fight.")
          return
        end
        SetCVar("nameplateShowFriends", v and "1" or "0")
      end)
    Settings.CreateCheckbox(category, setting, "WoW's own setting. Friendly players need nameplates for their marks to show. It turns on nameplates for all friendly players, not just tagged ones.")
  end
  Check("groupAlert", "Warn When They Join Your Group", "Raid-warning style alert when a player in a category set to Warn joins or applies.")
  Check("alertSound", "Play a Sound With Warnings", "Plays the raid warning sound with the alert.")
  if layout and CreateSettingsButtonInitializer then
    layout:AddInitializer(CreateSettingsButtonInitializer("Notes list", "Open", function()
      if SettingsPanel and SettingsPanel.Close then SettingsPanel:Close(true) end
      UI.Toggle()
    end, "Your notes and imported lists.", true))
  end
  Settings.RegisterAddOnCategory(category)
end

---------------------------------------------------------------- slash
local function Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if ns.IsOff() then return IdiotSuiteButton.SayOff("Player notes") end
  if cmd == "" then
    UI.Toggle()
  elseif cmd == "add" then
    -- /pnotes add Bob Stone spammer floods trade   (category word right after the name)
    local words, tag, nameParts, noteParts = {}, nil, {}, {}
    for w in rest:gmatch("%S+") do words[#words + 1] = w end
    for _, w in ipairs(words) do
      if not tag and ns.FindCat(w) then tag = ns.FindCat(w)
      elseif not tag then nameParts[#nameParts + 1] = w
      else noteParts[#noteParts + 1] = w end
    end
    if #nameParts == 0 then UI.Edit(nil); return end
    local name = table.concat(nameParts, " ")
    if not tag then UI.Edit(name); return end
    ns.SetEntry(name, tag, table.concat(noteParts, " "))
    Saved(name, tag)
  elseif cmd == "remove" then
    local key = ns.Key(rest)
    if key and ns.db.players[key] then ns.RemoveEntry(key); ns.Print(rest .. " removed.") else ns.Print("not in your notes.") end
  elseif cmd == "list" then
    local n = 0
    for _, entry in ipairs(ns.SortedCats()) do
      for key, e in pairs(ns.db.players) do
        if e.tag == entry.id then n = n + 1; ns.Print(format("%s  %s  %s", ns.TagText(entry.id), e.name or key, e.note or "")) end
      end
    end
    if n == 0 then ns.Print("no notes yet.") end
  elseif cmd == "categories" or cmd == "cats" then
    UI.Categories()
  elseif cmd == "export" or cmd == "share" then
    UI.Export()
  elseif cmd == "import" then
    UI.Import()
  else
    ns.Print("/pnotes - list window;  /pnotes add <name> [category] [note];  /pnotes categories")
    ns.Print("/pnotes remove <name>;  /pnotes list;  /pnotes share;  /pnotes import")
  end
end

function UI.Install()
  SLASH_IDIOTFILTERNOTES1 = "/pnotes"
  SLASH_IDIOTFILTERNOTES2 = "/ifn"
  SlashCmdList.IDIOTFILTERNOTES = Slash
  local ok, err = pcall(RegisterSettings)
  if not ok then ns.Print("settings panel unavailable (" .. tostring(err) .. ").") end
  ns.OnChange(function() UI.Refresh(); UI.RefreshCategories(); UI.RefreshEditor() end)
end
