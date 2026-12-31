-- The Idiot Professions window: search everything your characters have, and the settings.
local _, ns = ...

local W, H, ROW, MOST = 480, 440, 20, 200
local GRAY = "|cff9a9a9a"
local win

-- Everything on this character and the ones it can trade mail with: { { id, name, total, who }, ... } by name.
-- Second return: how many there are, also those past the limit.
function ns.Search(text)
    text = text:lower():match("^%s*(.-)%s*$")
    local ids, out, mine = {}, {}, UnitGUID("player")
    local realm, faction = GetRealmName(), (UnitFactionGroup("player"))
    for _, c in pairs(IdiotStashDB.chars) do
        if c.realm == realm and c.faction == faction then
            for id in pairs(c.bags) do ids[id] = true end
            for id in pairs(c.bank or {}) do ids[id] = true end
            for id in pairs(c.mail or {}) do ids[id] = true end
        end
    end
    for id in pairs(ids) do
        local name = IdiotStashDB.names[id] or ns.ItemName(id)
        if name:lower():find(text, 1, true) then
            local who, me, total = {}, IdiotStashDB.chars[mine], 0
            local own = me and (me.bags[id] or 0) + (me.bank and me.bank[id] or 0)
                + (me.mail and me.mail[id] or 0) or 0
            if own > 0 then who[1], total = "You " .. own, own end
            for _, c in ipairs(ns.Others(id)) do
                who[#who + 1], total = c.name .. " " .. c.total, total + c.total
            end
            out[#out + 1] = { id = id, name = name, total = total, who = table.concat(who, ", ") }
        end
    end
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    local all = #out
    for i = all, MOST + 1, -1 do out[i] = nil end
    return out, all
end

-- The characters it knows, and whose bank it still has to see
function ns.CharacterText()
    local names, realm, faction = {}, GetRealmName(), (UnitFactionGroup("player"))
    for _, c in pairs(IdiotStashDB.chars) do
        if c.realm == realm and c.faction == faction then
            names[#names + 1] = (c.name or "?") .. (c.bank and "" or GRAY .. " (bank not seen yet)|r")
        end
    end
    table.sort(names)
    return "Knows: " .. table.concat(names, ", ") .. ".\n" .. GRAY
        .. "Log in to a character once for its bags, and open its bank once for the bank.|r"
end

local function Text(parent, font)
    local t = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    t:SetJustifyH("LEFT")
    return t
end

local function Check(label, key)
    local box = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
    box:SetSize(22, 22)
    local t = Text(box)
    t:SetPoint("LEFT", box, "RIGHT", 2, 0)
    t:SetText(label)
    box.key = key
    box:SetScript("OnClick", function(self)
        IdiotStashDB[key] = self:GetChecked() and true or false
        ns.NotifySoon()
    end)
    win.checks[#win.checks + 1] = box
    return box
end

local function Row(i)
    local r = win.rows[i]
    if not r then
        r = CreateFrame("Frame", nil, win.child)
        r:SetSize(W - 50, ROW)
        r:EnableMouse(true)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16)
        r.icon:SetPoint("LEFT", 2, 0)
        r.name = Text(r)
        r.name:SetPoint("LEFT", 24, 0)
        r.name:SetWidth(190)
        r.name:SetWordWrap(false)
        r.who = Text(r)
        r.who:SetPoint("LEFT", 220, 0)
        r.who:SetWidth(W - 275)
        r.who:SetWordWrap(false)
        r:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.item)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        win.rows[i] = r
    end
    r:Show()
    return r
end

local function Build()
    win = CreateFrame("Frame", "IdiotStashWindow", UIParent, "BasicFrameTemplateWithInset")
    ns.win = win
    win.rows, win.checks = {}, {}
    win:SetSize(W, H)
    win:SetPoint("CENTER")
    win:SetFrameStrata("HIGH")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    win:Hide()
    tinsert(UISpecialFrames, "IdiotStashWindow")
    local title = Text(win, "GameFontNormal")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Idiot Professions")
    win.search = CreateFrame("EditBox", nil, win, "SearchBoxTemplate")
    win.search:SetSize(170, 20)
    win.search:SetPoint("TOPLEFT", 18, -32)
    win.search:SetAutoFocus(false)
    win.search:HookScript("OnTextChanged", function() ns.RefreshWindow() end)
    win.status = Text(win)
    win.status:SetPoint("LEFT", win.search, "RIGHT", 10, 0)
    win.level = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.level:SetSize(110, 22)
    win.level:SetPoint("TOPRIGHT", -12, -31)
    win.level:SetText("Leveling guide")
    win.level:SetScript("OnClick", function() ns.ToggleGuide() end)
    win.level:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Leveling guide")
        GameTooltip:AddLine("The cheapest route to level your professions, step by step.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    win.level:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local scroll = CreateFrame("ScrollFrame", nil, win, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -60)
    scroll:SetPoint("BOTTOMRIGHT", -32, 84)
    win.child = CreateFrame("Frame", nil, scroll)
    win.child:SetSize(W - 50, 10)
    scroll:SetScrollChild(win.child)
    win.chars = Text(win)
    win.chars:SetPoint("BOTTOMLEFT", 14, 40)
    win.chars:SetWidth(W - 150)
    win.plan = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.plan:SetSize(110, 22)
    win.plan:SetPoint("BOTTOMRIGHT", -12, 44)
    win.plan:SetText("Shopping plan")
    win.plan:SetScript("OnClick", function() ns.TogglePlan() end)
    Check("Characters in item tooltips", "tooltip"):SetPoint("BOTTOMLEFT", 10, 10)
    Check("Vendors in tooltips", "vendors"):SetPoint("BOTTOMLEFT", 190, 10)
    Check("Panel at recipes", "panel"):SetPoint("BOTTOMLEFT", 335, 10)
    win:SetScript("OnShow", function() ns.RefreshWindow() end)
end

function ns.RefreshWindow()
    if not win or not win:IsShown() then return end
    win.level:SetShown(ns.GuideOn())
    local found, all = ns.Search(win.search:GetText() or "")
    for i, it in ipairs(found) do
        local r = Row(i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        r.item = it.id
        r.icon:SetTexture(C_Item.GetItemIconByID(it.id) or 134400)
        r.name:SetText(("%s  %sx%d|r"):format(it.name, GRAY, it.total))
        r.who:SetText(it.who)
    end
    for i = #found + 1, #win.rows do win.rows[i]:Hide() end
    win.child:SetHeight(math.max(#found * ROW, 10))
    win.status:SetText(all > #found and ("%d items, first %d shown"):format(all, #found)
        or all == 1 and "1 item" or all .. " items")
    win.chars:SetText(ns.CharacterText())
    win.plan:SetShown(IdiotStashDB.shopPlan ~= false)
    for _, box in ipairs(win.checks) do box:SetChecked(IdiotStashDB[box.key]) end
end
ns.OnUpdate(function()
    ns.RefreshWindow()
    if not IdiotStashDB.panel and ns.panel then ns.panel:Hide() end
end)

local function Forget(name)
    for guid, c in pairs(IdiotStashDB.chars) do
        if guid ~= UnitGUID("player") and (c.name or ""):lower() == name then
            IdiotStashDB.chars[guid] = nil
            ns.EndPlansOf(guid)
            ns.Print("forgot " .. c.name .. ".")
            ns.NotifySoon()
            return
        end
    end
    ns.Print("no other character called \"" .. name .. "\".")
end

SLASH_IDIOTSTASH1, SLASH_IDIOTSTASH2, SLASH_IDIOTSTASH3 = "/iprof", "/istash", "/idiotstash"
SlashCmdList.IDIOTSTASH = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    local name = msg:match("^forget%s+(.+)$")
    if name then return Forget(name) end
    if msg == "plan" then return ns.TogglePlan() end
    if msg == "level" then return ns.ToggleGuide() end
    if not win then Build() end
    if msg ~= "" then
        win:Show()
        win.search:SetText(msg)
    else
        win:SetShown(not win:IsShown())
    end
end
