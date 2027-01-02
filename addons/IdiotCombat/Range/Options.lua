-- Idiot Combat - Range: settings window (/icrange)
-- Left: every display setting as checkboxes and sliders. Right: reach spell picker.
local ns = select(2, ...).Range
local O = {}
ns.RegisterModule("options", O)

local win
local controls = {}
local spellButtons = {}

local function RefreshAll()
    for _, mod in pairs(ns.modules) do
        if mod.Refresh and mod ~= O then
            local ok, err = pcall(mod.Refresh, mod)
            if not ok then ns.Error(err) end
        end
    end
end

------------------------------------------------------------------------
-- Widgets
------------------------------------------------------------------------
local function Checkbox(parent, label, get, set)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(260, 22)
    local cb = IdiotSuiteStyle.Check(f, label)
    cb:SetPoint("LEFT", 10, 0)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); RefreshAll() end)
    f.Load = function() cb:SetChecked(get() and true or false) end
    controls[#controls + 1] = f
    return f
end

local function Slider(parent, label, min, max, step, get, set, fmt)
    local S = IdiotSuiteStyle
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(260, 38)
    local text = S.Text(f)
    text:SetPoint("TOPLEFT", 10, -2)
    text:SetText(label)
    local value = S.Text(f, "small", S.color.tick)
    value:SetPoint("TOPRIGHT", -2, -2)
    local s = S.Slider(f, 248, min, max, step)
    s:SetPoint("TOPLEFT", 10, -18)
    local function Show(v) value:SetText(string.format(fmt or "%d", v)) end
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        Show(v)
        if f.loading then return end
        set(v)
        RefreshAll()
    end)
    s:SetScript("OnMouseWheel", function(self, d) self:SetValue(self:GetValue() + d * step) end)
    f.Load = function()
        f.loading = true
        s:SetValue(get())
        Show(get())
        f.loading = false
    end
    controls[#controls + 1] = f
    return f
end

local function ReminderEditor(parent, onResize)
    local Mo = ns.modules.reminders
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(260, 10)
    local classRows, customRows = {}, {}

    local S = IdiotSuiteStyle
    local intro = S.Text(f, "small", S.color.dim)
    intro:SetPoint("TOPLEFT", 10, -2); intro:SetWidth(245)
    intro:SetText("Your class's buffs (only ones you know are checked):")

    local addLabel = S.Text(f, "small", S.color.dim)
    addLabel:SetWidth(245)
    addLabel:SetText("Add your own (alternatives with commas, e.g. Arcane Intellect, Arcane Brilliance):")
    local eb = S.Input(f, 180)
    local add = S.Button(f, "Add", 60, 22)
    local function DoAdd()
        local txt = strtrim(eb:GetText() or "")
        if txt == "" then return end
        table.insert(ns.db.reminders.custom, txt)
        eb:SetText(""); eb:ClearFocus()
        Mo:Resolve(); f.Load()
    end
    add:SetScript("OnClick", DoAdd)
    eb:SetScript("OnEnterPressed", DoAdd)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

    function f.Load()
        local y = -16
        local cl = Mo:ClassList()
        for i, r in ipairs(cl) do
            local row = classRows[i]
            if not row then
                row = S.Check(f)
                classRows[i] = row
            end
            row:ClearAllPoints(); row:SetPoint("TOPLEFT", 10, y - 3)
            row:SetLabel(r.label)
            row:SetChecked(not ns.db.reminders.off[r.label])
            row:SetScript("OnClick", function(self)
                ns.db.reminders.off[r.label] = (not self:GetChecked()) or nil
                Mo:Resolve()
            end)
            row:Show()
            y = y - 22
        end
        for i = #cl + 1, #classRows do classRows[i]:Hide() end
        if #cl == 0 then y = y - 4 end
        addLabel:ClearAllPoints(); addLabel:SetPoint("TOPLEFT", 10, y - 6)
        eb:ClearAllPoints(); eb:SetPoint("TOPLEFT", 10, y - 36)
        add:ClearAllPoints(); add:SetPoint("LEFT", eb, "RIGHT", 6, 0)
        y = y - 62
        for i, txt in ipairs(ns.db.reminders.custom) do
            local row = customRows[i]
            if not row then
                row = CreateFrame("Frame", nil, f)
                row:SetSize(250, 22)
                row.text = S.Text(row)
                row.text:SetPoint("LEFT", 10, 0); row.text:SetWidth(210)
                row.del = S.Close(row)
                row.del:SetPoint("RIGHT")
                customRows[i] = row
            end
            row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, y)
            row.text:SetText(txt)
            row.del:SetScript("OnClick", function()
                table.remove(ns.db.reminders.custom, i)
                Mo:Resolve(); f.Load()
            end)
            row:Show()
            y = y - 22
        end
        for i = #ns.db.reminders.custom + 1, #customRows do customRows[i]:Hide() end
        f:SetHeight(-y + 4)
        onResize()
    end
    controls[#controls + 1] = f
    return f
end

-- Clickable icons of everything in your Cooldown Manager's Tracked buffs / bars
local function Header(parent, text)
    local S = IdiotSuiteStyle
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(270, 30)
    local fs = S.Text(f, "normal", S.color.white)
    fs:SetPoint("BOTTOMLEFT", 10, 6)
    fs:SetText(text)
    S.Line(f, "BOTTOM", S.color.accent):SetAlpha(0.5)
    return f
end

local function Button(parent, label, w, onClick, primary)
    local b = IdiotSuiteStyle.Button(parent, label, w, 24, primary)
    b:SetScript("OnClick", onClick)
    return b
end

-- a dark area that scrolls: returns the area and the frame its content goes in
local function ScrollArea(parent, w)
    local S = IdiotSuiteStyle
    local well = S.Well(parent)
    local scroll = S.Scroll(well)
    scroll:SetPoint("TOPLEFT", 1, -1)
    scroll:SetPoint("BOTTOMRIGHT", -13, 1)
    scroll.child:SetWidth(w - 14)
    well:SetWidth(w)
    return well, scroll.child
end

------------------------------------------------------------------------
-- Reach spell picker
------------------------------------------------------------------------
local function FillSpells(content)
    local R = ns.modules.range
    local list = {}
    local seen = {}
    for _, e in ipairs(R:Available()) do list[#list + 1] = e; seen[e.name] = true end
    for _, name in ipairs(ns.db.range.tracked) do
        if not seen[name] then
            local e = ns.RangeSpellEntry(ns.Spell(name), true)
            list[#list + 1] = e or { name = name, range = 0 }
        end
    end
    for i, e in ipairs(list) do
        local b = spellButtons[i]
        if not b then
            b = IdiotSuiteStyle.Check(content)
            b.icon = IdiotSuiteStyle.Icon(b, 18)
            b.icon:SetPoint("LEFT", b, "RIGHT", 8, 0)
            b.label:ClearAllPoints()
            b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
            b:SetScript("OnClick", function(self)
                R:SetTracked(self.spellName, self:GetChecked() and true or false)
            end)
            spellButtons[i] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", content, "TOPLEFT", 10, -6 - (i - 1) * 24)
        b.spellName = e.name
        b.icon:SetIcon(e.icon)
        local what = e.melee and "melee" or (e.range .. " yd")
        if e.kind == "help" then what = what .. ", friendly target" end
        b:SetLabel(string.format("%s  |cff929ca6%s|r", e.name, what), 34)
        b:SetChecked(R:IsTracked(e.name))
        b:Show()
    end
    for i = #list + 1, #spellButtons do spellButtons[i]:Hide() end
    content:SetHeight(math.max(24, #list * 24) + 8)
    if #list == 0 then
        content.empty = content.empty or IdiotSuiteStyle.Text(content, "small", IdiotSuiteStyle.color.dim)
        content.empty:SetPoint("TOPLEFT", 10, -8)
        content.empty:SetText("No spells with a range found yet.")
        content.empty:Show()
    elseif content.empty then
        content.empty:Hide()
    end
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------
-- where the sizes the player gave the windows are kept
function ns.WindowSizes()
    ns.db.windowSizes = ns.db.windowSizes or {}
    return ns.db.windowSizes
end

local function Build()
    local db = ns.db
    win = IdiotSuiteStyle.Window({ name = "IdiotCheckRangeSettings", w = 640, h = 580, footer = true,
        min = { 600, 400 }, sizes = ns.WindowSizes(),
        title = "Idiot Combat - Range |cff929ca6" .. ns.version .. "|r" })

    -- Bottom buttons
    local lockBtn
    local test = Button(win.footer, "Test", 80, function() SlashCmdList.IDIOTCHECKRANGE("test") end)
    test:SetPoint("LEFT", 9, 0)
    lockBtn = Button(win.footer, "Unlock frames", 120, function()
        ns.SetLocked(not ns.db.locked)
        lockBtn:SetText(ns.db.locked and "Unlock frames" or "Lock frames")
    end)
    lockBtn:SetPoint("LEFT", test, "RIGHT", 6, 0)
    local reset = Button(win.footer, "Reset positions", 120, function() SlashCmdList.IDIOTCHECKRANGE("reset") end)
    reset:SetPoint("LEFT", lockBtn, "RIGHT", 6, 0)
    local check = Button(win.footer, "Client check", 110, function() SlashCmdList.IDIOTCHECKRANGE("check") end)
    check:SetPoint("LEFT", reset, "RIGHT", 6, 0)
    win.lockBtn = lockBtn

    -- Left: settings
    local left, c = ScrollArea(win.body, 300)
    left:SetPoint("TOPLEFT", 10, -10)
    left:SetPoint("BOTTOM", 0, 10)
    local items = {
        Header(c, "Reach bars: placement"),
        Checkbox(c, "Attach to the target's nameplate", function() return db.plate.followNameplate end, function(v) db.plate.followNameplate = v end),
        Slider(c, "Width", 60, 240, 2, function() return db.plate.width end, function(v) db.plate.width = v end),
        Slider(c, "Gap below nameplate / target frame", -30, 40, 1, function() return db.plate.offset end, function(v) db.plate.offset = v end),

        Header(c, "Reach"),
        Checkbox(c, "Show reach", function() return db.range.enabled end, function(v) db.range.enabled = v end),
        Checkbox(c, "Compact: icons instead of bars", function() return db.range.style == "icons" end, function(v) db.range.style = v and "icons" or "bars" end),
        Slider(c, "Bar height", 6, 20, 1, function() return db.range.rowHeight end, function(v) db.range.rowHeight = v end),
        Slider(c, "Icon size (compact)", 10, 32, 1, function() return db.range.iconSize end, function(v) db.range.iconSize = v end),
        Checkbox(c, "Screen-edge range tint", function() return db.range.mode == "edges" end, function(v) db.range.mode = v and "edges" or "off" end),
        Slider(c, "Tint strength", 0.1, 1, 0.05, function() return db.range.alpha end, function(v) db.range.alpha = v end, "%.2f"),
        Slider(c, "Tint width", 20, 240, 5, function() return db.range.thickness end, function(v) db.range.thickness = v end),

        Header(c, "Crowd control"),
        Checkbox(c, "Show my crowd control; click to recast", function() return db.control.enabled end, function(v) db.control.enabled = v end),
        Slider(c, "Width", 140, 320, 10, function() return db.control.width end, function(v) db.control.width = v end),

        Header(c, "Buff reminders (out of combat)"),
        Checkbox(c, "Remind me about missing buffs", function() return db.reminders.enabled end, function(v) db.reminders.enabled = v end),
        Checkbox(c, "Hide while resting (inns, cities)", function() return db.reminders.hideResting end, function(v) db.reminders.hideResting = v end),
        Checkbox(c, "Play a sound when something is missing", function() return db.reminders.sound end, function(v) db.reminders.sound = v end),
        Slider(c, "Reminder size", 20, 64, 2, function() return db.reminders.size end, function(v) db.reminders.size = v end),
        Slider(c, "Warn this long before a buff runs out (s)", 0, 300, 10, function() return db.reminders.warnSeconds end, function(v) db.reminders.warnSeconds = v end),
        ReminderEditor(c, function() if win and win.Relayout then win.Relayout() end end),
        Checkbox(c, "Consumables: food buff", function() return db.reminders.consumables.food end, function(v) db.reminders.consumables.food = v end),
        Checkbox(c, "Consumables: flask", function() return db.reminders.consumables.flask end, function(v) db.reminders.consumables.flask = v end),
        Checkbox(c, "Consumables: elixir", function() return db.reminders.consumables.elixir end, function(v) db.reminders.consumables.elixir = v end),
        Checkbox(c, "Consumables: weapon oil or stone", function() return db.reminders.consumables.weapon end, function(v) db.reminders.consumables.weapon = v end),
        Checkbox(c, "Consumables only in dungeons and raids", function() return db.reminders.instanceOnly end, function(v) db.reminders.instanceOnly = v end),
        Checkbox(c, "From others: Mark of the Wild", function() return db.reminders.group.motw end, function(v) db.reminders.group.motw = v end),
        Checkbox(c, "From others: Arcane Intellect", function() return db.reminders.group.ai end, function(v) db.reminders.group.ai = v end),
        Checkbox(c, "From others: Power Word: Fortitude", function() return db.reminders.group.fort end, function(v) db.reminders.group.fort = v end),
        Checkbox(c, "From others: Divine Spirit", function() return db.reminders.group.spirit end, function(v) db.reminders.group.spirit = v end),
        Checkbox(c, "From others: a Paladin Blessing", function() return db.reminders.group.blessing end, function(v) db.reminders.group.blessing = v end),
        Checkbox(c, "From others: Battle Shout", function() return db.reminders.group.shout end, function(v) db.reminders.group.shout = v end),
        Checkbox(c, "From others: Thorns", function() return db.reminders.group.thorns end, function(v) db.reminders.group.thorns = v end),
        Checkbox(c, "Buffs from others only in dungeons and raids", function() return db.reminders.groupInstanceOnly end, function(v) db.reminders.groupInstanceOnly = v end),

    }
    win.Relayout = function()
        local y = 0
        for _, w in ipairs(items) do
            w:ClearAllPoints()
            w:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -y)
            y = y + w:GetHeight() + 2
        end
        c:SetHeight(y + 8)
    end
    win.Relayout()

    -- Right: reach spell picker
    local rh = Header(win.body, "Spells to track for reach")
    rh:SetPoint("TOPLEFT", 322, -4)
    rh:SetPoint("RIGHT", -10, 0)
    local note = IdiotSuiteStyle.Text(win.body, "small", IdiotSuiteStyle.color.dim)
    note:SetPoint("TOPLEFT", rh, "BOTTOMLEFT", 10, -8)
    note:SetPoint("RIGHT", -16, 0)
    note:SetSpacing(2)
    note:SetText("Ticked spells get a bar under your target, in the order you tick them. Green = in range, red = out. " ..
        "Attacks and melee abilities check hostile targets; heals and buffs (marked friendly) check friendly ones. " ..
        "Until you tick your own, it picks for your class and re-picks when your talents change.")
    local auto = Button(win.body, "Back to automatic picks", 180, function()
        ns.modules.range:ResetAuto()
        FillSpells(win.spellContent)
    end)
    auto:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -10)

    -- Add any spell by name (also ones not in the list, like heals)
    local addEB = IdiotSuiteStyle.Input(win.body, 190, "Any other spell")
    addEB:SetPoint("TOPLEFT", auto, "BOTTOMLEFT", 0, -8)
    local addErr = IdiotSuiteStyle.Text(win.body, "small", { 1, 0.44, 0.44, 1 })
    local function AddReach()
        local name = strtrim(addEB:GetText() or "")
        if name == "" then addErr:SetText("Type a spell name first.") return end
        local id = ns.Spell(name)
        if not id then addErr:SetText("You don't know a spell called that.") return end
        local e = ns.RangeSpellEntry(id, true)
        if not e then addErr:SetText("That spell has no range to check (self-only?).") return end
        addErr:SetText("")
        ns.modules.range:SetTracked(e.name, true)
        addEB:SetText("")
        addEB:ClearFocus()
        FillSpells(win.spellContent)
    end
    addEB:SetScript("OnEnterPressed", AddReach)
    addEB:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    addEB:HookScript("OnTextChanged", function() addErr:SetText("") end)
    local addB = Button(win.body, "Add spell", 90, AddReach)
    addB:SetPoint("LEFT", addEB, "RIGHT", 8, 0)
    addErr:SetPoint("TOPLEFT", addEB, "BOTTOMLEFT", 0, -4)

    local right, sContent = ScrollArea(win.body, 308)
    right:SetPoint("TOPLEFT", addEB, "BOTTOMLEFT", -10, -20)
    right:SetPoint("BOTTOMRIGHT", win.body, -10, 10)
    win.spellContent = sContent

    win:SetScript("OnShow", function()
        for _, ctl in ipairs(controls) do ctl.Load() end
        win.lockBtn:SetText(ns.db.locked and "Unlock frames" or "Lock frames")
        FillSpells(sContent)
    end)
end

-- Small page in Esc > Options > AddOns that opens the window
local function RegisterBlizzardPage()
    if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
    local page = CreateFrame("Frame")
    local t = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    t:SetPoint("TOPLEFT", 16, -16)
    t:SetText("Idiot Combat - Range")
    local b = Button(page, "Open settings", 160, function() O:Open() end)
    b:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -12)
    local hint = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -8)
    hint:SetText("Or type /icrange in chat.")
    pcall(function()
        local cat = Settings.RegisterCanvasLayoutCategory(page, "Idiot Combat - Range")
        Settings.RegisterAddOnCategory(cat)
    end)
end

function O:Init()
    Build()
    RegisterBlizzardPage()
    ns.OnTalentsChanged(function()
        if win and win:IsShown() then
            FillSpells(win.spellContent)
            for _, ctl in ipairs(controls) do ctl.Load() end
        end
    end)
end

function O:Open()
    if not win then return end
    if win:IsShown() then win:Hide() else win:Show() end
end
