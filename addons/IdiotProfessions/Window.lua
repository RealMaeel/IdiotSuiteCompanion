-- The Idiot Professions window: search everything your characters have, and the settings.
local _, ns = ...

local W, H, ROW, MOST = 500, 460, 26, 200
local WHO, WIDE = 262, W - 34     -- where the last column starts, and how wide a row is
local GRAY = "|cff929ca6"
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

local function Check(label, key, tip)
    local S = IdiotSuiteStyle
    local box = S.Check(win.footer, label)
    box.key = key
    box:SetScript("OnClick", function(self)
        IdiotStashDB[key] = self:GetChecked() and true or false
        ns.NotifySoon()
    end)
    S.Tip(box, label, tip)
    win.checks[#win.checks + 1] = box
    return box
end

local function Row(i)
    local r = win.rows[i]
    if not r then
        local S = IdiotSuiteStyle
        r = S.Row(CreateFrame("Frame", nil, win.child))
        r:SetHeight(ROW)
        r:EnableMouse(true)
        r.icon = S.Icon(r, 20)
        r.icon:SetPoint("LEFT", 8, 0)
        r.name = S.Text(r)
        r.name:SetPoint("LEFT", 36, 0)
        r.name:SetWidth(170)
        r.name:SetWordWrap(false)
        r.total = S.Text(r, "small", S.color.dim)
        r.total:SetPoint("RIGHT", r, "LEFT", WHO - 12, 0)
        r.total:SetJustifyH("RIGHT")
        r.who = S.Text(r)
        r.who:SetPoint("LEFT", WHO, 0)
        r.who:SetPoint("RIGHT", -6, 0)
        r.who:SetWordWrap(false)
        r:SetScript("OnEnter", function(self)
            self:Hover(true)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.item)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function(self) self:Hover(false); GameTooltip:Hide() end)
        win.rows[i] = r
    end
    r:Show()
    return r
end

-- where the sizes the player gave the windows are kept
function ns.WindowSizes()
    IdiotStashDB.windowSizes = IdiotStashDB.windowSizes or {}
    return IdiotStashDB.windowSizes
end

local function Build()
    local S = IdiotSuiteStyle
    win = S.Window({ name = "IdiotStashWindow", w = W, h = H, title = "Idiot Professions", footer = true,
                     min = { 480, 300 }, sizes = ns.WindowSizes() })
    ns.win = win
    win.rows, win.checks = {}, {}
    local body = win.body
    win.search = S.Input(body, 170, "Search all your characters", true)
    win.search:SetPoint("TOPLEFT", 10, -10)
    win.search:HookScript("OnTextChanged", function() ns.RefreshWindow() end)
    win.status = S.Text(body, "small", S.color.dim)
    win.status:SetPoint("LEFT", win.search, "RIGHT", 10, 0)
    win.level = S.Button(body, "Leveling guide", 110, 22)
    win.level:SetPoint("TOPRIGHT", -10, -10)
    win.level:SetScript("OnClick", function() ns.ToggleGuide() end)
    S.Tip(win.level, "Leveling guide", "The cheapest route to level your professions, step by step.")
    win.gear = S.Button(body, "Gear upgrades", 110, 22)
    win.gear:SetPoint("RIGHT", win.level, "LEFT", -6, 0)
    win.gear:SetScript("OnClick", function() ns.ToggleUpgrades() end)
    S.Tip(win.gear, "Gear upgrades you can craft", "What your professions can make that is better than what you wear, now and in your next levels.")
    for _, head in ipairs({ { "Item", 36, "LEFT" }, { "Total", WHO - 12, "RIGHT" }, { "Who has it", WHO, "LEFT" } }) do
        local t = S.Text(body, "small", S.color.dim)
        t:SetPoint("TOP" .. head[3], body, "TOPLEFT", 11 + head[2], -42)
        t:SetText(head[1])
    end
    local well = S.Well(body)
    well:SetPoint("TOPLEFT", 10, -58)
    well:SetPoint("BOTTOMRIGHT", -10, 40)
    local scroll = S.Scroll(well)
    scroll:SetPoint("TOPLEFT", 1, -1)
    scroll:SetPoint("BOTTOMRIGHT", -13, 1)
    win.child = scroll.child
    win.child:SetWidth(WIDE)
    win.chars = S.Text(body)
    win.chars:SetPoint("BOTTOMLEFT", 12, 8)
    win.chars:SetPoint("RIGHT", -12, 0)
    win.chars:SetSpacing(2)
    win.plan = S.Button(win.footer, "Shopping plan", 110, 24)
    win.plan:SetPoint("RIGHT", -9, 0)
    win.plan:SetScript("OnClick", function() ns.TogglePlan() end)
    Check("Item tooltips", "tooltip", "Which of your characters has an item, in its tooltip."):SetPoint("LEFT", 10, 0)
    Check("Vendors", "vendors", "Who sells an item, in its tooltip."):SetPoint("LEFT", 128, 0)
    Check("Recipe panel", "panel", "Where to get what a recipe needs, beside the profession window."):SetPoint("LEFT", 218, 0)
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
        r:SetPoint("RIGHT")
        r.item = it.id
        r:Look(i)
        r.icon:SetItem(it.id)
        r.name:SetText(it.name)
        r.total:SetText(it.total)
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
    if msg == "upgrades" or msg == "gear" then return ns.ToggleUpgrades() end
    if not win then Build() end
    if msg ~= "" then
        win:Show()
        win.search:SetText(msg)
    else
        win:SetShown(not win:IsShown())
    end
end
