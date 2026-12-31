-- The Idiot Leveling window: zones on the left, the chosen zone's quests and items on the right.
local _, ns = ...

local GREEN, AMBER, GRAY, WHITE = "|cff40d060", "|cffffb040", "|cff9a9a9a", "|cffffffff"
local W, H, LEFT = 720, 480, 210
local win

local function Money(copper)
    copper = math.floor(copper + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return s > 0 and ("%dg %ds"):format(g, s) or ("%dg"):format(g) end
    if s > 0 then return c > 0 and ("%ds %dc"):format(s, c) or ("%ds"):format(s) end
    return ("%dc"):format(c)
end
ns.Money = Money

-- What a zone's shopping would cost at the last scanned prices: text for the header
function ns.CostText(items)
    if #items == 0 then return "nothing left to buy" end
    local sum, unknown = 0, 0
    for _, m in ipairs(items) do
        if m.price then sum = sum + m.price * m.missing else unknown = unknown + 1 end
    end
    if unknown == #items then return "no prices yet" end
    return "about " .. Money(sum) .. (unknown > 0 and (" + %d without a price"):format(unknown) or "")
end

local function Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title)
        local body = type(text) == "function" and text() or text
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Text(parent, font)
    local t = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
    t:SetJustifyH("LEFT")
    return t
end

local function Check(parent, label, key, tip, rescan)
    local box = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    box:SetSize(22, 22)
    local t = Text(box)
    t:SetPoint("LEFT", box, "RIGHT", 2, 0)
    t:SetText(label)
    box:SetScript("OnShow", function(self) self:SetChecked(IdiotPrepDB[key]) end)
    box:SetScript("OnClick", function(self)
        IdiotPrepDB[key] = self:GetChecked() and true or false
        if rescan then ns.Scan() end
        ns.Refresh()
    end)
    Tip(box, label, tip)
    return box
end

local function Scroller(parent)
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(10, 10)
    sf:SetScrollChild(child)
    sf.child, sf.rows = child, {}
    return sf
end

-- rows are made once and reused
local function Row(sf, i, make)
    local r = sf.rows[i]
    if not r then
        r = make(sf.child)
        sf.rows[i] = r
    end
    r:Show()
    return r
end

local function HideFrom(sf, i)
    for n = i, #sf.rows do sf.rows[n]:Hide() end
end

local function ZoneRow(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(LEFT - 40, 20)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.name = Text(b)
    b.name:SetPoint("LEFT", 4, 0)
    b.name:SetWidth(LEFT - 100)
    b.name:SetWordWrap(false)
    b.count = Text(b)
    b.count:SetPoint("RIGHT", -2, 0)
    b:SetScript("OnClick", function(self)
        win.zone = self.zone
        ns.Refresh()
    end)
    return b
end

local function QuestRow(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetSize(W - LEFT - 60, 20)
    r:EnableMouse(true)
    r.box = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
    r.box:SetSize(20, 20)
    r.box:SetPoint("LEFT")
    r.box:SetScript("OnClick", function(self)
        IdiotPrepDB.off[r.quest] = not self:GetChecked() and true or nil
        ns.Refresh()
    end)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 26, 0)
    r.left = Text(r)
    r.left:SetWordWrap(false)
    r.right = Text(r)
    r.right:SetPoint("RIGHT", -2, 0)
    r.right:SetJustifyH("RIGHT")
    r:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.tip(GameTooltip)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
end

local function FillQuest(r, e)
    local q = e.quest
    r.quest = q.id
    r.box:Show()
    r.box:SetChecked(e.on)
    r.icon:Hide()
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 24, 0)
    r.left:SetWidth(330)
    r.left:SetText(("|cffffd100[%s] %s|r"):format(q.level > 0 and q.level or "?", q.name))
    local tags = {}
    if q.active then tags[#tags + 1] = WHITE .. "In your log|r" end
    if q.earlier then tags[#tags + 1] = AMBER .. "Chain|r" end
    if q.note == "profession" then tags[#tags + 1] = AMBER .. "Profession|r" end
    tags[#tags + 1] = e.complete and GREEN .. "Instant|r" or GRAY .. "Partial|r"
    r.right:SetText(table.concat(tags, "  "))
    r.tip = function(tip)
        tip:AddLine(q.name)
        for _, line in ipairs(q.text or {}) do tip:AddLine(line, 1, 1, 1, true) end
        tip:AddLine(e.complete and "Instant: bring the items and it's done."
            or "Partial: there is more to do than bringing these items.", 0.6, 0.8, 0.6, true)
        if q.earlier then
            tip:AddLine("Chain: first do \"" .. (ns.lib.Quest.name(q.earlier) or "an earlier quest") .. "\".", 1, 0.7, 0.25, true)
        end
        if q.note == "profession" then tip:AddLine("Needs a profession. Check that you have it.", 1, 0.7, 0.25, true) end
        if q.requiredLevel > UnitLevel("player") then tip:AddLine("From level " .. q.requiredLevel .. ".", 1, 0.7, 0.25) end
    end
end

local function FillItem(r, it)
    r.box:Hide()
    r.icon:Show()
    r.icon:SetTexture(C_Item.GetItemIconByID(it.id) or 134400)
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 48, 0)
    r.left:SetWidth(250)
    r.left:SetText(("%s  %s%d / %s|r"):format(it.name, it.enough and GREEN or WHITE, it.have, it.wanted or "?"))
    local source = it.vendor and (it.drop and "Vendor / Drop" or "Vendor") or it.drop and "Drop" or ""
    local left = math.max((it.wanted or 1) - it.have, 0)
    local cost = left == 0 and "" or it.price and "~" .. Money(it.price * left) or "No price"
    r.right:SetText(GRAY .. source .. "|r   " .. cost)
    r.tip = function(tip)
        tip:SetItemByID(it.id)
        tip:AddLine(" ")
        tip:AddLine(("Bags: %d   Bank: %d"):format(it.bags, it.have - it.bags), 1, 1, 1)
        if not it.wanted then tip:AddLine("How many the quest wants isn't known. Read its text above.", 1, 0.7, 0.25, true) end
        if it.price and left > 0 then
            tip:AddLine(("Last Auctionator price: %s each x %d"):format(Money(it.price), left), 1, 1, 1)
        end
        tip:AddLine(it.vendor and "A vendor sells it, see the line below it." or "No vendor for your faction is known.", 1, 1, 1)
    end
end

local function Place(v)
    return v.zoneName .. (v.x and (" (%.0f, %.0f)"):format(v.x, v.y) or "")
end

local VENDORS_SHOWN = 8

local function FillVendor(r, it)
    r.box:Hide()
    r.icon:Hide()
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 48, 0)
    r.left:SetWidth(W - LEFT - 112)
    local more = #it.vendors - 1
    r.left:SetText(("%sVendor:|r %s, %s%s"):format(GREEN, it.vendors[1].name, Place(it.vendors[1]),
        more > 0 and GRAY .. ("  +%d more|r"):format(more) or ""))
    r.right:SetText("")
    r.tip = function(tip)
        tip:AddLine(it.name .. ": sold by")
        for i = 1, math.min(#it.vendors, VENDORS_SHOWN) do
            tip:AddDoubleLine(it.vendors[i].name, Place(it.vendors[i]), 1, 1, 1, 0.8, 0.8, 0.8)
        end
        if #it.vendors > VENDORS_SHOWN then tip:AddLine(("and %d more"):format(#it.vendors - VENDORS_SHOWN), 0.6, 0.6, 0.6) end
        tip:AddLine("Some vendors only have a few in stock.", 1, 0.7, 0.25, true)
    end
end

local function Send(name, zones)
    local items, vendors = ns.Missing(zones)
    local n = ns.SendList(name, items)
    if not n then
        win.message = "Auctionator didn't take the list."
    else
        local unsure = 0
        for _, m in ipairs(items) do if m.unsure then unsure = unsure + 1 end end
        win.message = ("Saved \"%s\" (%d items). It's on Auctionator's Shopping tab.%s"):format(name, n,
            unsure > 0 and (" Check the amount of %d."):format(unsure) or "")
        if vendors > 0 then win.message = win.message .. (" Left out %d to buy from a vendor."):format(vendors) end
    end
    ns.Refresh()
end

local AHEAD = { 3, 5, 10 }

local function Build()
    win = CreateFrame("Frame", "IdiotPrepWindow", UIParent, "BasicFrameTemplateWithInset")
    ns.win = win
    win:SetSize(W, H)
    win:SetPoint("CENTER")
    win:SetFrameStrata("HIGH")
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", win.StopMovingOrSizing)
    win:Hide()
    tinsert(UISpecialFrames, "IdiotPrepWindow")
    local title = Text(win, "GameFontNormal")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Idiot Leveling")

    win.range = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.range:SetSize(150, 22)
    win.range:SetPoint("TOPLEFT", 14, -30)
    win.range:SetScript("OnClick", function()
        local at = 1
        for i, n in ipairs(AHEAD) do if n == IdiotPrepDB.ahead then at = i end end
        IdiotPrepDB.ahead = AHEAD[at % #AHEAD + 1]
        ns.Scan()
        ns.Refresh()
    end)
    Tip(win.range, "Level range", "Quests you can start now or within this many levels. Click to change.")
    local instant = Check(win, "Instant turn-ins only", "instantOnly",
        "Only quests that are done as soon as you bring the items. Untick to see quests that also ask for more.")
    instant:SetPoint("LEFT", win.range, "RIGHT", 10, 0)
    local chains = Check(win, "Include quest chains", "chains", "Also quests that open after an earlier one.")
    chains:SetPoint("LEFT", instant, "RIGHT", 130, 0)
    local hide = Check(win, "Hide collected", "hideCollected", "Leave out items you have enough of, in bags and bank.")
    hide:SetPoint("LEFT", chains, "RIGHT", 130, 0)

    win.zones = Scroller(win)
    win.zones:SetPoint("TOPLEFT", 14, -62)
    win.zones:SetPoint("BOTTOMLEFT", 14, 62)
    win.zones:SetWidth(LEFT - 34)
    win.head = Text(win, "GameFontNormal")
    win.head:SetPoint("TOPLEFT", LEFT + 10, -62)
    win.sub = Text(win)
    win.sub:SetPoint("TOPLEFT", win.head, "BOTTOMLEFT", 0, -3)
    win.list = Scroller(win)
    win.list:SetPoint("TOPLEFT", LEFT + 10, -98)
    win.list:SetPoint("BOTTOMRIGHT", -34, 62)
    win.empty = Text(win, "GameFontHighlight")
    win.empty:SetPoint("CENTER", 0, 10)
    win.empty:SetWidth(460)
    win.empty:SetJustifyH("CENTER")

    win.status = Text(win)
    win.status:SetPoint("BOTTOMLEFT", 16, 40)
    win.status:SetWidth(W - 32)
    win.vendor = Check(win, "Skip vendor items", "skipVendor",
        "Leave items a vendor sells off the shopping list, so you don't overpay. They still show above.")
    win.vendor:SetPoint("BOTTOMLEFT", 12, 11)
    win.all = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.all:SetSize(170, 24)
    win.all:SetPoint("BOTTOMRIGHT", -12, 10)
    win.all:SetScript("OnClick", function() Send("Idiot Leveling: All zones", win.data) end)
    Tip(win.all, "All zones", "One Auctionator list with what is missing for every zone on the left.")
    win.send = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.send:SetSize(170, 24)
    win.send:SetPoint("RIGHT", win.all, "LEFT", -8, 0)
    win.send:SetScript("OnClick", function()
        if win.current then Send("Idiot Leveling: " .. win.current.name, { win.current }) end
    end)
    Tip(win.send, "This zone", "Makes an Auctionator shopping list, or replaces the one with the same name. Never buys anything.")
    win:SetScript("OnShow", function()
        win.message = nil
        if not ns.scanned or ns.stale then ns.Scan() end
        ns.Refresh()
    end)
end

local function ShowEmpty(text)
    HideFrom(win.zones, 1)
    HideFrom(win.list, 1)
    win.head:SetText("")
    win.sub:SetText("")
    win.empty:SetText(text)
    win.current, win.data = nil, {}
    win.send:SetText("Send Zone")
    win.all:SetText("Send All Zones")
    win.send:Disable()
    win.all:Disable()
end

local function Button(b, label, zones, canSend)
    if not canSend then b:SetText("Auctionator Required") b:Disable() return end
    local items, vendors = ns.Missing(zones)
    b:SetText(#items > 0 and ("%s (%d)"):format(label, #items) or vendors > 0 and "Only Vendor Items Left"
        or "Nothing Left to Buy")
    b:SetEnabled(#items > 0)
end

function ns.Refresh()
    if not win or not win:IsShown() then return end
    win.range:SetText(("Show: up to +%d levels"):format(IdiotPrepDB.ahead))
    local canSend = Auctionator and Auctionator.API and Auctionator.API.v1 and true or false
    win.status:SetText(win.message or (not canSend and "Auctionator not found: no prices or shopping lists.") or "")
    local lib, why = ns.Library()
    if not lib then
        ShowEmpty(why == "old" and "Update QuestieDB, then restart the game. Idiot Leveling needs a newer version of it."
            or "Quest database required\n\nIdiot Leveling reads quests and items from the free QuestieDB addon. "
            .. "Install and enable QuestieDB, then restart the game.")
        return
    end
    if ns.stale and not ns.scanning then ns.Scan() end
    if ns.scanning and not ns.scanned then ShowEmpty("Looking through the quests...") return end

    local zones, waiting = ns.Zones()
    if #zones == 0 then
        ShowEmpty(waiting > 0 and "Checking which items can be traded..."
            or "No matching quests found. Try a wider level range or untick \"Instant turn-ins only\".")
        return
    end
    win.empty:SetText("")
    win.data, win.current = zones, zones[1]
    for i, z in ipairs(zones) do
        if z.id == win.zone then win.current = z end
        local b = Row(win.zones, i, ZoneRow)
        b.zone = z.id
        b:SetPoint("TOPLEFT", 0, -(i - 1) * 20)
        local items, vendors = ns.Missing({ z })
        local ready = #items + vendors == 0
        b.name:SetText(z.name)
        b.count:SetText(ready and GREEN .. "Ready|r" or GRAY .. #z.quests .. (#z.quests == 1 and " quest|r" or " quests|r"))
    end
    HideFrom(win.zones, #zones + 1)
    win.zones.child:SetSize(LEFT - 40, #zones * 20)
    local cur = win.current
    for i, z in ipairs(zones) do
        win.zones.rows[i].name:SetTextColor(1, z == cur and 0.82 or 1, z == cur and 0 or 1)
    end

    win.head:SetText(cur.name)
    win.sub:SetText(("%d %s, %s%s"):format(#cur.quests, #cur.quests == 1 and "quest" or "quests",
        canSend and ns.CostText((ns.Missing({ cur }))) or "no prices",
        waiting > 0 and ("  (still checking %d items)"):format(waiting) or ""))
    local n, y = 0, 0
    local hide = IdiotPrepDB.hideCollected
    for _, e in ipairs(cur.quests) do
        if not (hide and e.collected) then
            n = n + 1
            local r = Row(win.list, n, QuestRow)
            r:SetPoint("TOPLEFT", 0, -y)
            FillQuest(r, e)
            y = y + 20
            for _, it in ipairs(e.items) do
                if not (hide and it.enough) then
                    n = n + 1
                    r = Row(win.list, n, QuestRow)
                    r:SetPoint("TOPLEFT", 0, -y)
                    FillItem(r, it)
                    y = y + 18
                    if it.vendor then
                        n = n + 1
                        r = Row(win.list, n, QuestRow)
                        r:SetPoint("TOPLEFT", 0, -y)
                        FillVendor(r, it)
                        y = y + 16
                    end
                end
            end
            y = y + 6
        end
    end
    HideFrom(win.list, n + 1)
    win.list.child:SetSize(W - LEFT - 60, y)
    Button(win.send, "Send Zone", { cur }, canSend)
    Button(win.all, "Send All Zones", zones, canSend)
end
ns.OnUpdate(ns.Refresh)

SLASH_IDIOTPREP1, SLASH_IDIOTPREP2, SLASH_IDIOTPREP3 = "/ilevel", "/iprep", "/idiotprep"
SlashCmdList.IDIOTPREP = function(msg)
    local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if cmd == "bars" then return ns.Plates.Command(rest) end
    if cmd == "guide" or cmd == "class" or cmd == "next" then return ns.GuideCommand(cmd) end
    if cmd == "options" or cmd == "settings" then return ns.OpenOptions() end
    if IdiotPrepDB.shopping == false then return IdiotSuiteButton.SayOff("Shopping lists by zone") end
    if not win then Build() end
    win:SetShown(not win:IsShown())
end

function ns.TurnOnShopping(on)
    IdiotPrepDB.shopping = on
    if not on and win then win:Hide() end
end
