-- The Idiot Leveling window: zones on the left, the chosen zone's quests and items on the right.
local _, ns = ...

local GREEN, AMBER, GRAY, WHITE = "|cff5fd878", "|cffffb84d", "|cff929ca6", "|cffffffff"
local W, H, LEFT = 720, 500, 200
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

local function Check(parent, label, key, tip, rescan)
    local S = IdiotSuiteStyle
    local box = S.Check(parent, label)
    box:SetScript("OnShow", function(self) self:SetChecked(IdiotPrepDB[key]) end)
    box:SetScript("OnClick", function(self)
        IdiotPrepDB[key] = self:GetChecked() and true or false
        if rescan then ns.Scan() end
        ns.Notify()
    end)
    S.Tip(box, label, tip)
    return box
end

local function Scroller(parent)
    local sf = IdiotSuiteStyle.Scroll(parent)
    sf.rows = {}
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
    local S = IdiotSuiteStyle
    local b = S.Row(CreateFrame("Button", nil, parent))
    b:SetHeight(S.ROW)
    b.name = S.Text(b)
    b.name:SetPoint("LEFT", 10, 0)
    b.name:SetWordWrap(false)
    b.count = S.Text(b)
    b.count:SetPoint("RIGHT", -8, 0)
    b.name:SetPoint("RIGHT", b.count, "LEFT", -6, 0)
    b:SetScript("OnClick", function(self)
        win.zone = self.zone
        ns.Refresh()
    end)
    return b
end

-- Idiot Professions' part that says who can make what, and for how much (Make.lua there)
local function Maker() return IdiotSuiteButton and IdiotSuiteButton.buyOrMake end

local function QuestRow(parent)
    local S = IdiotSuiteStyle
    local r = S.Row(CreateFrame("Frame", nil, parent))
    r:SetHeight(S.ROW)
    r:EnableMouse(true)
    r.box = S.Check(r)
    r.box:SetPoint("LEFT", 8, 0)
    r.box:SetScript("OnClick", function(self)
        IdiotPrepDB.off[r.quest] = not self:GetChecked() and true or nil
        ns.Notify()
    end)
    r.icon = S.Icon(r, 20)
    r.icon:SetPoint("LEFT", 32, 0)
    r.left = S.Text(r)
    r.left:SetWordWrap(false)
    -- an item's columns: how many you have, where it comes from, what it costs
    r.count = S.Text(r)
    r.count:SetPoint("RIGHT", -170, 0)
    r.source = S.Text(r, "small", S.color.dim)
    r.source:SetPoint("RIGHT", -78, 0)
    r.right = S.Text(r)
    r.right:SetPoint("RIGHT", -8, 0)
    for _, t in ipairs({ r.count, r.source, r.right }) do t:SetJustifyH("RIGHT") end
    r:SetScript("OnEnter", function(self)
        self:Hover(true)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.tip(GameTooltip)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(self) self:Hover(false); GameTooltip:Hide() end)
    r:SetScript("OnMouseUp", function(self) if self.to then Maker().GoTo(self.to, self.what) end end)
    return r
end

local function Clear(r)
    r.box:Hide()
    r.icon:Hide()
    r.tip, r.to = nil, nil
    for _, t in ipairs({ r.left, r.count, r.source, r.right }) do t:SetText("") end
    if r.options then r.options:Set() end
end

-- Buy it or make it, below the item; what is needed to make something else has its own line, further in
local function FillChoice(r, c, wide)
    Clear(r)
    r.options = r.options or Maker().OptionList(r)
    local x, top = 57 + 14 * c.depth, 0
    if c.depth > 0 then
        r.left:ClearAllPoints()
        r.left:SetPoint("TOPLEFT", x + 3, -5)
        r.left:SetText(("%d %s"):format(c.n, Maker().Name(c.id)))
        top = 20
    end
    r.to, r.what = Maker().MakerOf(c), Maker().Name(c.id)
    return top + r.options:Set(c, x, top, wide - x - 8) + 4
end

-- What one of your characters makes, in order. A click goes to the recipe, or says who makes it
local function FillMake(r, m)
    Clear(r)
    local who, what = Maker().MakeText(m)
    r.icon:Show()
    r.icon:SetItem(m.id)
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 60, 0)
    r.left:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
    r.to, r.what = m, Maker().Name(m.id)
    r.left:SetText(("%s %d %s, %s"):format(who, m.n, r.what, what))
    r.right:SetText(Maker().IsMine(m) and IdiotSuiteStyle.text.accent .. "Show recipe|r" or "")
end

local function FillGroup(r, text)
    Clear(r)
    r:LookGroup()
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 10, 0)
    r.left:SetText("|cffffd100" .. text .. "|r")
end

local function FillQuest(r, e)
    Clear(r)
    local q = e.quest
    r.quest = q.id
    r.box:Show()
    r.box:SetChecked(e.on)
    r.icon:Hide()
    r:LookGroup()
    r.count:SetText("")
    r.source:SetText("")
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 32, 0)
    r.left:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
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
    Clear(r)
    r.box:Hide()
    r.icon:Show()
    r.icon:SetItem(it.id)
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 60, 0)
    r.left:SetPoint("RIGHT", r.count, "LEFT", -8, 0)
    r.left:SetText(it.name)
    r.count:SetText(("%s%d / %s|r"):format(it.enough and GREEN or AMBER, it.have, it.wanted or "?"))
    local source = it.vendor and (it.drop and "Vendor / Drop" or "Vendor") or it.drop and "Drop" or ""
    local left = math.max((it.wanted or 1) - it.have, 0)
    local cost = left == 0 and "" or it.price and "~" .. Money(it.price * left) or "No price"
    r.source:SetText(source)
    r.right:SetText(cost)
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
    Clear(r)
    r.box:Hide()
    r.icon:Hide()
    r.left:ClearAllPoints()
    r.left:SetPoint("LEFT", 60, 0)
    r.left:SetPoint("RIGHT", -8, 0)
    local more = #it.vendors - 1
    r.left:SetText(("%sVendor:|r %s, %s%s"):format(GREEN, it.vendors[1].name, Place(it.vendors[1]),
        more > 0 and GRAY .. ("  +%d more|r"):format(more) or ""))
    r.count:SetText("")
    r.source:SetText("")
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
    local items, vendors = ns.Shopping(zones)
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

-- where the sizes the player gave the windows are kept
function ns.WindowSizes()
    IdiotPrepDB.windowSizes = IdiotPrepDB.windowSizes or {}
    return IdiotPrepDB.windowSizes
end

-- What the quests of a zone still need that you can buy or gather before you go, or nil when nothing is known for it:
-- { items = { { id, name, missing, vendor, price, unsure }, ... }, quests = how many need them }
local shop
function ns.ToBuy(zone)
    if IdiotPrepDB.shopping == false or not ns.scanned then return nil end
    if not shop then
        shop = {}
        for _, z in ipairs((ns.Zones())) do
            local n = 0
            for _, e in ipairs(z.quests) do if e.on and not e.collected then n = n + 1 end end
            shop[z.id] = { items = ns.Missing({ z }, true), quests = n }
        end
    end
    return shop[zone]
end
ns.OnUpdate(function() shop = nil end)

local function Build()
    local S = IdiotSuiteStyle
    win = S.Window({ name = "IdiotPrepWindow", w = W, h = H, title = "Shopping list by zone", footer = true,
                     min = { 670, 320 }, sizes = ns.WindowSizes() })
    ns.win = win
    local body, foot = win.body, win.footer

    win.range = S.Button(body, "", 150, 22)
    win.range:SetPoint("TOPLEFT", 10, -10)
    win.range:SetScript("OnClick", function()
        local at = 1
        for i, n in ipairs(AHEAD) do if n == IdiotPrepDB.ahead then at = i end end
        IdiotPrepDB.ahead = AHEAD[at % #AHEAD + 1]
        ns.Scan()
        ns.Refresh()
    end)
    S.Tip(win.range, "Level range", "Quests you can start now or within this many levels. Click to change.")
    local instant = Check(body, "Instant turn-ins only", "instantOnly",
        "Only quests that are done as soon as you bring the items. Untick to see quests that also ask for more.")
    instant:SetPoint("LEFT", win.range, "RIGHT", 16, 0)
    local chains = Check(body, "Include quest chains", "chains", "Also quests that open after an earlier one.")
    chains:SetPoint("LEFT", instant, "RIGHT", 146, 0)
    local hide = Check(body, "Hide collected", "hideCollected", "Leave out items you have enough of, in bags and bank.")
    hide:SetPoint("LEFT", chains, "RIGHT", 146, 0)

    local side = S.Well(body)
    side:SetPoint("TOPLEFT", 10, -42)
    side:SetPoint("BOTTOMLEFT", 10, 26)
    side:SetWidth(LEFT - 10)
    win.zones = Scroller(side)
    win.zones:SetPoint("TOPLEFT", 1, -1)
    win.zones:SetPoint("BOTTOMRIGHT", -13, 1)
    local main = S.Well(body)
    main:SetPoint("TOPLEFT", LEFT + 10, -42)
    main:SetPoint("BOTTOMRIGHT", -10, 26)
    win.head = S.Text(main, "large", S.color.white)
    win.head:SetPoint("TOPLEFT", 10, -10)
    win.sub = S.Text(main, "small", S.color.dim)
    win.sub:SetPoint("TOPLEFT", win.head, "BOTTOMLEFT", 0, -4)
    win.list = Scroller(main)
    win.list:SetPoint("TOPLEFT", 1, -50)
    win.list:SetPoint("BOTTOMRIGHT", -13, 1)
    win.empty = S.Text(main, "normal", S.color.dim)
    win.empty:SetPoint("CENTER")
    win.empty:SetWidth(380)
    win.empty:SetJustifyH("CENTER")
    win.empty:SetSpacing(3)

    win.status = S.Text(body)
    win.status:SetPoint("BOTTOMLEFT", 12, 8)
    win.status:SetPoint("RIGHT", -12, 0)
    win.status:SetWordWrap(false)
    win.vendor = Check(foot, "Skip vendor items", "skipVendor",
        "Leave items a vendor sells off the shopping list, so you don't overpay. They still show above.")
    win.vendor:SetPoint("LEFT", 10, 0)
    win.all = S.Button(foot, "", 170, 24)
    win.all:SetPoint("RIGHT", -9, 0)
    win.all:SetScript("OnClick", function() Send("Idiot Leveling: All zones", win.data) end)
    S.Tip(win.all, "All zones", "One Auctionator list with what is missing for every zone on the left.")
    win.send = S.Button(foot, "", 170, 24, true)
    win.send:SetPoint("RIGHT", win.all, "LEFT", -8, 0)
    win.send:SetScript("OnClick", function()
        if win.current then Send("Idiot Leveling: " .. win.current.name, { win.current }) end
    end)
    S.Tip(win.send, "This zone", "Makes an Auctionator shopping list, or replaces the one with the same name. Never buys anything.")
    win:SetScript("OnShow", function()
        win.message = nil
        if Maker() and not win.heard then
            win.heard = true
            table.insert(Maker().listeners, ns.Refresh)
        end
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
    local items, vendors = ns.Shopping(zones)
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
        b:SetPoint("TOPLEFT", 0, -(i - 1) * IdiotSuiteStyle.ROW)
        b:SetPoint("RIGHT")
        local items, vendors = ns.Missing({ z })
        local ready = #items + vendors == 0
        b.name:SetText(z.name)
        b.count:SetText(ready and GREEN .. "Ready|r" or GRAY .. #z.quests .. (#z.quests == 1 and " quest|r" or " quests|r"))
    end
    HideFrom(win.zones, #zones + 1)
    win.zones.child:SetHeight(math.max(#zones * IdiotSuiteStyle.ROW, 1))
    local cur = win.current
    for i, z in ipairs(zones) do
        win.zones.rows[i]:Look(i, z == cur)
    end

    local buy, _, made = ns.Shopping({ cur })
    win.head:SetText(cur.name)
    win.sub:SetText(("%d %s, %s%s"):format(#cur.quests, #cur.quests == 1 and "quest" or "quests",
        canSend and ns.CostText(buy) or "no prices",
        waiting > 0 and ("  (still checking %d items)"):format(waiting) or ""))
    local n, y = 0, 0
    -- the options of an item go below the first quest that wants it, and those for its parts below that
    local options, parts = {}, {}
    for _, c in ipairs(made and made.choices or {}) do
        if c.parent then
            parts[c.parent] = parts[c.parent] or {}
            table.insert(parts[c.parent], c)
        else
            options[c.id] = c
        end
    end
    local wide = IdiotSuiteStyle.Wide(win.list, W - LEFT - 34)
    local function Options(c, look)
        if not c then return end
        options[c.id] = nil
        n = n + 1
        local r = Row(win.list, n, QuestRow)
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("RIGHT")
        r:Look(look)
        local h = FillChoice(r, c, wide)
        r:SetHeight(h)
        y = y + h
        for _, p in ipairs(parts[c.id] or {}) do Options(p, look) end
    end
    local hide = IdiotPrepDB.hideCollected
    for _, e in ipairs(cur.quests) do
        if not (hide and e.collected) then
            n = n + 1
            local r = Row(win.list, n, QuestRow)
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("RIGHT")
            r:SetHeight(28)
            FillQuest(r, e)
            y = y + 28
            local n0 = 0
            for _, it in ipairs(e.items) do
                if not (hide and it.enough) then
                    n = n + 1
                    r = Row(win.list, n, QuestRow)
                    r:SetPoint("TOPLEFT", 0, -y)
                    r:SetPoint("RIGHT")
                    n0 = n0 + 1
                    r:SetHeight(26)
                    r:Look(n0)
                    FillItem(r, it)
                    y = y + 26
                    if it.vendor then
                        n = n + 1
                        r = Row(win.list, n, QuestRow)
                        r:SetPoint("TOPLEFT", 0, -y)
                        r:SetPoint("RIGHT")
                    r:SetPoint("RIGHT")
                        r:SetHeight(18)
                        r:Look(n0)
                        FillVendor(r, it)
                        y = y + 18
                    end
                    if e.on and not it.enough then Options(options[it.id], n0) end
                end
            end
        end
    end
    if made and #made.steps > 0 then
        for i = 0, #made.steps do
            n = n + 1
            local r = Row(win.list, n, QuestRow)
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("RIGHT")
            r:SetHeight(26)
            r:Look(i)
            if i == 0 then FillGroup(r, "Your characters make, in this order") else FillMake(r, made.steps[i]) end
            y = y + 26
        end
    end
    HideFrom(win.list, n + 1)
    win.list.child:SetHeight(math.max(y, 1))
    Button(win.send, "Send Zone", { cur }, canSend)
    Button(win.all, "Send All Zones", zones, canSend)
end
ns.OnUpdate(ns.Refresh)

SLASH_IDIOTPREP1, SLASH_IDIOTPREP2, SLASH_IDIOTPREP3 = "/ilevel", "/iprep", "/idiotprep"
SlashCmdList.IDIOTPREP = function(msg)
    local cmd, rest = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
    if cmd == "bars" then return ns.Plates.Command(rest) end
    if cmd == "guide" or cmd == "class" or cmd == "next" or cmd == "arrow" then return ns.GuideCommand(cmd) end
    if cmd == "options" or cmd == "settings" then return ns.OpenOptions() end
    if IdiotPrepDB.shopping == false then return IdiotSuiteButton.SayOff("Shopping lists by zone") end
    if not win then Build() end
    win:SetShown(not win:IsShown())
end

-- The list, open at a zone if one is given
function ns.OpenShopping(zone)
    if IdiotPrepDB.shopping == false then return IdiotSuiteButton.SayOff("Shopping lists by zone") end
    if not win then Build() end
    win.zone = zone or win.zone
    if win:IsShown() then win:Raise(); ns.Refresh() else win:Show() end
end

function ns.TurnOnShopping(on)
    IdiotPrepDB.shopping = on
    if not on and win then win:Hide() end
end
