-- Leveling guide: the window with the route and the class page, and the small box with the next stop. What they show is
-- worked out in Guide.lua.
local _, ns = ...
local G = ns.Guide
local W, H, LEFT = 720, 500, 230
local win, box

local function Hours(secs)
    local m = math.floor(secs / 60 + 0.5)
    return m < 60 and m .. " min" or ("%.1f h"):format(m / 60)
end
local function Levels(stay) return stay.from == stay.to and tostring(stay.from) or stay.from .. "\226\128\147" .. stay.to end

---------------------------------------------------------------------------------------------- lists of lines

-- A line is { text, head = true, dim = true, icon = texture, item = id, spell = id, click = fn, selected = true, side = text,
-- button = { label, fn } }.
-- Rows are made once and reused; each is as high as its text needs.
local function LineRow(parent)
    local S = IdiotSuiteStyle
    local r = S.Row(CreateFrame("Button", nil, parent))
    r.icon = S.Icon(r, 20)
    r.icon:SetPoint("TOPLEFT", 8, -4)
    r.side = S.Text(r, "small", S.color.dim)
    r.side:SetPoint("TOPRIGHT", -8, -5)
    r.text = S.Text(r)
    r.text:SetWordWrap(true)
    r:SetScript("OnEnter", function(self)
        if self.line.click then self:Hover(true) end
        if not (self.line.item or self.line.spell) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.line.item then GameTooltip:SetItemByID(self.line.item) else GameTooltip:SetSpellByID(self.line.spell) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(self) self:Hover(false) GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self) if self.line.click then self.line.click() end end)
    return r
end

local function Fill(list, lines, guess)
    local S = IdiotSuiteStyle
    local width = S.Wide(list, guess)
    list.rows = list.rows or {}
    local y = 0
    for i, line in ipairs(lines) do
        local r = list.rows[i]
        if not r then
            r = LineRow(list.child)
            list.rows[i] = r
        end
        r.line = line
        local icon = line.icon or line.item or line.spell
        r.icon:SetShown(icon and true or false)
        if line.item then r.icon:SetItem(line.item) elseif icon then
            r.icon:SetIcon(line.icon or C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(line.spell))
        end
        r.side:SetText(line.side or "")
        local left = icon and 36 or 10
        r.text:ClearAllPoints()
        r.text:SetPoint("TOPLEFT", left, line.head and -7 or -5)
        r.text:SetWidth(width - left - (line.side and (r.side:GetStringWidth() or 40) + 16 or 10))
        local c = line.head and S.color.white or line.dim and S.color.dim or S.color.text
        r.text:SetTextColor(c[1], c[2], c[3], 1)
        r.text:SetText(line.text)
        local h = math.max((r.text:GetStringHeight() or 12) + (line.head and 14 or 11), icon and 28 or 22)
        r:SetSize(width, h)
        r:SetPoint("TOPLEFT", 0, -y)
        if line.button and not r.button then
            r.button = S.Button(r, "", 130, 22, true)
            r.button:SetPoint("BOTTOMLEFT", 10, 7)
            r.button:SetScript("OnClick", function() r.line.button[2]() end)
        end
        if r.button then r.button:SetShown(line.button and true or false) end
        if line.button then
            r.button:SetText(line.button[1])
            h = h + 30
            r:SetHeight(h)
        end
        if line.part and not r.bar then
            r.bar = r:CreateTexture(nil, "ARTWORK")
            r.bar:SetColorTexture(S.color.accent[1], S.color.accent[2], S.color.accent[3], 1)
            r.bar:SetPoint("BOTTOMLEFT", 10, 3)
        end
        if r.bar then
            r.bar:SetShown((line.part or 0) > 0)
            r.bar:SetSize(math.max((width - 20) * (line.part or 0), 1), 3)
        end
        if line.head then r:LookGroup() else r:Look(1, line.selected) end
        r:EnableMouse((line.click or line.item or line.spell) and true or false)
        r:Show()
        y = y + h
    end
    for i = #lines + 1, #list.rows do list.rows[i]:Hide() end
    list.child:SetSize(width, math.max(y, 1))
    list:Fit()
end

---------------------------------------------------------------------------------------------- the route

-- "3 items", or nil when there is nothing to buy for a zone
local function Count(buy)
    local n = buy and #buy.items or 0
    return n > 0 and n .. (n == 1 and " item" or " items") or nil
end
local function StayShop(stay) return stay and not stay.grind and not stay.goal and ns.ToBuy(stay.zone) or nil end

-- how much of a zone is done: 0 to 1, handed in, all; nil when there is nothing to count
local function Part(plan, stay)
    if stay.grind then return nil end
    if stay.goal then
        local done, all = ns.Goals.Count(stay.goal.dungeon and stay.goal.quests or {})
        if all > 0 then return done / all, done, all end
        return nil
    end
    local done, all = ns.Route.Progress(plan, stay.zone)
    if all > 0 then return done / all, done, all end
end
local function Percent(part) return math.floor(part * 100 + (part < 1 and 0 or 0.5)) .. "%" end

local STOP = { finish = "Hand in ", start = "Take ", work = "" }

local function StayLine(plan, stay, key)
    local part = Part(plan, stay)
    local name = stay.grind and "Kill mobs" or G.ZoneName(stay.zone)
    return { text = name .. "\n" .. IdiotSuiteStyle.text.dim .. (stay.grind and "on the way" or ("%d %s"):format(stay.quests, stay.quests == 1 and "quest" or "quests"))
                 .. ", about " .. Hours(stay.secs + stay.travel) .. (part and part > 0 and ", " .. Percent(part) .. " done" or "") .. "|r"
                 .. (Count(StayShop(stay)) and "\n" .. IdiotSuiteStyle.text.need .. "Buy first: " .. Count(StayShop(stay)) .. "|r" or ""),
             side = Levels(stay), selected = win.chosen == key,
             click = function() win.chosen = key; ns.GuideRefresh() end }
end

-- the zones on the left, and the one that is chosen
local function RouteList(plan)
    local lines, shown, by = { { text = "Your route", head = true } }, {}, {}
    if not win.chosen then win.chosen = "stay1" end
    for i, stay in ipairs(plan.stays) do
        lines[#lines + 1] = StayLine(plan, stay, "stay" .. i)
        by["stay" .. i] = stay
    end
    local n = 0
    for _, o in ipairs(plan.options or {}) do
        if not (plan.stays[1] and o.zone == plan.stays[1].zone) and n < 4 and o.score >= plan.options[1].score * 0.5 then
            if n == 0 then lines[#lines + 1] = { text = "Also good now", head = true } end
            n = n + 1
            lines[#lines + 1] = StayLine(plan, o, "zone" .. o.zone)
            by["zone" .. o.zone] = o
        end
    end
    if not by[win.chosen] then
        win.chosen = "stay1"
        for _, l in ipairs(lines) do if l.click then l.selected = true break end end
    end
    return lines, by[win.chosen]
end

-- what to buy before going to a zone, first of all, so that nobody has to know there is a list
local function ShopLines(plan, stay, Add)
    local T, buy = IdiotSuiteStyle.text, StayShop(stay)
    if not buy then return end
    if #buy.items == 0 then
        return Add(T.good .. "+|r  You have every item you can bring along for the quests here.")
    end
    local there = ns.Route.HereZone(plan) == stay.zone
    Add(there and "Still to buy for quests here" or "Buy before you go", { head = true, side = "auction house or vendor" })
    for i, m in ipairs(buy.items) do
        if i > 5 then break end
        Add(("%d %s%s"):format(m.missing, m.name, m.unsure and T.dim .. "  check how many|r" or ""), { item = m.id,
            side = m.vendor and "vendor" or m.price and "~" .. ns.Money(m.price * m.missing) or "no price" })
    end
    local more = #buy.items - 5
    Add(("%sFor %d %s you can hand in with them.|r"):format(more > 0 and "and " .. more .. " more. " or "", buy.quests,
        buy.quests == 1 and "quest" or "quests"), { dim = true, button = { "Open shopping list", function() ns.OpenShopping(stay.zone) end } })
end

-- the stops one after another. first: it's the route you're on, so they can be clicked
local function Stops(stay, first, Add)
    if first and G.Rival() then
        Add(IdiotSuiteStyle.text.need .. "!|r  " .. G.Rival() .. " moves the arrow too. Click here to turn it off for this character. |cffffffff/qaa on|r brings it back.",
            { click = G.StopRival })
    end
    Add(stay.goal and "The way there" or "Stops, in order", { head = true, side = first and "click one to point the arrow at it" or nil })
    local zone = not stay.goal and stay.zone or nil
    for i, stop in ipairs(stay.stops) do
        if i > 12 and win.more ~= stay.zone then
            Add(("and %d more after these, click to show them"):format(#stay.stops - 12), { dim = true,
                click = function() win.more = stay.zone; ns.GuideRefresh() end })
            break
        end
        local parts = {}
        for _, l in ipairs(G.StopLines(stop)) do
            parts[#parts + 1] = STOP[l.kind] .. (l.icon or "") .. l.text .. (l.count and " (" .. l.count .. ")" or "") .. G.Tag(l, stay)
        end
        local other = stop.inside and "Inside " .. stop.inside.name .. ": " or stop.zone ~= zone and G.ZoneName(stop.zone) .. ": " or ""
        if stay.goal then zone = not stop.inside and stop.zone or nil end   -- a zone is named where the way goes on to another one
        Add(("%s%d.|r %s"):format(IdiotSuiteStyle.text.accent, i, other .. table.concat(parts, "; ")), {
            side = ("%.0f, %.0f"):format(stop.mx, stop.my), selected = first and G.Mine().arrow and stop == G.Target(),
            click = first and function() G.PointTo(stop) end or nil })
    end
end

-- the items a quest asks for and where each comes from, as rows with the item's own tooltip
local function ItemLines(quest, Add)
    for _, l in ipairs(ns.Sources and ns.Sources.Lines(quest) or {}) do
        local T, text = IdiotSuiteStyle.text, l.text
        for _, m in ipairs(l.more) do text = text .. "\n" .. T.dim .. m .. "|r" end
        Add(text, { item = l.item })
    end
end

-- quests in the log that wait for items the route doesn't get
local function MissingItems(stay, Add)
    local routed, head = {}, false
    for _, stop in ipairs(stay.stops) do for _, a in ipairs(stop.work) do routed[a.q.id] = true end end
    for _, q in ipairs(ns.Sources and ns.Sources.Log() or {}) do
        if not routed[q.id] then
            if not head then head = true; Add("Items for quests in your log", { head = true }) end
            Add(q.name .. " needs:")
            ItemLines(q.id, Add)
        end
    end
end

local function StayDetail(plan, stay)
    local T, out = IdiotSuiteStyle.text, {}
    local function Add(text, more)
        more = more or {}
        more.text = text
        out[#out + 1] = more
    end
    local first = stay == plan.stays[1]
    Add(("%s, level %s"):format(stay.grind and "Kill mobs" or G.ZoneName(stay.zone), Levels(stay)), { head = true })
    local part, done, all = Part(plan, stay)
    if part then Add(("%s%s|r of this zone done"):format(T.accent, Percent(part)), { part = part, side = ("%d of %d quests"):format(done, all) }) end
    ShopLines(plan, stay, Add)
    if first or win.chosen:find("^zone") then
        local why, ai = G.Reasons(plan, stay), false
        if first then why, ai = G.Why(plan, stay) end
        if first and G.Mine().picked == stay.zone then Add("You chose this zone.", { dim = true })
        elseif ai then Add("Picked by your local AI from the best zones, because:", { dim = true }) end
        for _, r in ipairs(why) do Add((r.good and T.good .. "+|r  " or T.need .. "-|r  ") .. r.text) end
    end
    for _, text in ipairs(G.Warnings(plan, stay)) do Add(T.need .. "!|r  " .. text) end
    if #stay.rewards > 0 then
        Add("Quest rewards you'd wear", { head = true })
        for _, r in ipairs(stay.rewards) do
            Add(("%s\n%s%s, from \"%s\"|r"):format(r.name, T.dim, ns.Rewards.SLOT_NAMES[r.slot] or "?", r.quest.name), { item = r.item })
        end
    end
    if #stay.stops > 0 then
        Stops(stay, first, Add)
    end
    if first then MissingItems(stay, Add) end
    if (first or win.chosen:find("^zone")) and not stay.grind then
        local left = G.LeftOut(plan, stay)
        if #left > 0 then Add("Not in this route, and why", { head = true }) end
        for _, l in ipairs(left) do
            local names, all = l[2], win.more == stay.zone .. l[1]
            local more = not all and #names > 6 and #names - 5
            Add(("%s:%s %s%s|r"):format(l[1], T.dim, table.concat(names, ", ", 1, more and 5 or #names), more and (" and %d more"):format(more) or ""),
                { click = more and function() win.more = stay.zone .. l[1]; ns.GuideRefresh() end or nil })
        end
    end
    return out
end

---------------------------------------------------------------------------------------------- important quests and dungeons

local MODES = { { nil, "All quests, for leveling" }, { "important", "Important quests" }, { "dungeon", "Dungeon quests" } }
local function ModeName()
    local show = (G.Choice() or {}).show
    for i = 1, 3 do if MODES[i][1] == show then return MODES[i][2], i end end
end
local function SetMode(show)
    win.chosen, win.more = nil, nil
    G.Choose(show, show == "important" and "all" or nil)
end
local function ModeMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        local _, i = ModeName()
        return SetMode(MODES[i % 3 + 1][1])
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for i = 1, 3 do
            root:CreateRadio(MODES[i][2], function() return (G.Choice() or {}).show == MODES[i][1] end, function()
                SetMode(MODES[i][1])
                return MenuResponse and MenuResponse.CloseAll
            end)
        end
    end)
end

-- rows for the leveling route's list: class quests, mounts and keys that are open now
local function FirstLines(plan)
    local lines, T = {}, IdiotSuiteStyle.text
    for i, t in ipairs(ns.Goals and plan.goals and ns.Goals.First(plan) or {}) do
        if i == 1 then lines[1] = { text = "Do these first", head = true } end
        lines[#lines + 1] = { text = t.q.name .. "\n" .. T.accent .. ns.Goals.What(plan, t) .. "|r\n" .. T.dim .. ns.Goals.State(plan, nil, t.q) .. "|r",
                              side = t.q.level > 0 and tostring(t.q.level) or nil, click = function() G.Choose("important", t.q.id) end }
    end
    return lines
end

local function GoalList(plan, choice)
    local lines, T, O = {}, IdiotSuiteStyle.text, ns.Goals
    local function Pick(key) return function() win.more = nil; G.Choose(choice.show, key) end end
    if choice.show == "dungeon" then
        lines[1] = { text = "Pick a dungeon", head = true }
        for _, d in ipairs(plan.goals.dungeons) do
            local done, all = O.Count(d.quests)
            lines[#lines + 1] = { text = d.name .. "\n" .. (done == all and T.good .. "all " .. all .. " done" or T.dim .. ("%d of %d %s done"):format(done, all, all == 1 and "quest" or "quests")) .. "|r",
                                  side = d.from and (d.from == d.to and tostring(d.from) or d.from .. "\226\128\147" .. d.to) or nil,
                                  selected = choice.key == d.id, click = Pick(d.id) }
        end
        return lines
    end
    lines[1] = { text = "Everything you can do now", selected = choice.key == "all", click = Pick("all") }
    for _, kind in ipairs(O.KINDS) do
        local list, done = plan.goals[kind[1]], 0
        for _, t in ipairs(list) do if O.State(plan, nil, t.q) == "done" then done = done + 1 end end
        if #list > 0 then lines[#lines + 1] = { text = kind[2], head = true, side = ("%d of %d done"):format(done, #list) } end
        for _, t in ipairs(list) do
            local state, how = O.State(plan, nil, t.q)
            if how ~= "done" then
                local gives = O.Gives(plan, t).text
                lines[#lines + 1] = { text = t.q.name .. "\n" .. (gives and T.accent .. gives .. "|r\n" or T.dim .. "reward not known yet|r\n") .. T.dim .. state .. "|r",
                                      side = t.q.level > 0 and tostring(t.q.level) or nil, selected = choice.key == t.q.id, click = Pick(t.q.id) }
            end
        end
    end
    return lines
end

local function GoalDetail(plan, stay)
    local T, out, O, goal = IdiotSuiteStyle.text, {}, ns.Goals, stay.goal
    local function Add(text, more)
        more = more or {}
        more.text = text
        out[#out + 1] = more
    end
    Add(goal.name, { head = true })
    local part, done, all = Part(plan, stay)
    if part then Add(("%s%s|r of its quests done"):format(T.accent, Percent(part)), { part = part, side = ("%d of %d quests"):format(done, all) }) end
    local t = goal.target
    if t then
        local g = O.Gives(plan, t)
        Add("What you get", { head = true })
        if #g.spells > 0 then Add((g.leads and "Leads to: " or "Teaches: ") .. T.accent .. table.concat(g.spells, ", ") .. "|r") end
        if #g.items > 0 then Add((g.leads and "Leads to: " or #g.items == 1 and "Item: " or "Items, one or more of: ") .. T.accent .. table.concat(g.items, ", ") .. "|r") end
        if t.kind == "mount" then Add("Riding skill for " .. g.noun .. ".") end
        if not g.text then Add("Not known yet. The quest itself shows it when you talk to who gives it.", { dim = true }) end
    end
    if t and t.opens then Add(("Opens %s."):format(t.opens) .. (t.q.id < 90000 and " That's how it is in Classic; Forever may differ." or "")) end
    if t and t.new then Add("New in Forever, and little is known about it yet. Go by the quest text where it differs.", { dim = true }) end
    if goal.dungeon and #stay.stops > 0 then Add("Get these quests first, then go in. \"The way there\" below has every step in order, and the arrow follows it.", { dim = true }) end
    if #goal.quests == 0 then Add("Nothing to do here at your level. The list on the left says what comes later.") end
    if #goal.quests > 0 then Add(#goal.quests == 1 and "The quest" or "The quests, and where to get them", { head = true }) end
    for _, q in ipairs(goal.quests) do
        local state, how = O.State(plan, stay, q)
        local sign = how == "done" and T.good .. "+|r  " or how == "wait" and "" or T.accent .. ">|r  "
        local text, names, to = state, {}, nil
        if how == "ready" or how == "wait" then                         -- who gives it and where, and what has to be done before
            text = O.Where(q) or state
            for i, p in ipairs(O.Before(plan, q) or {}) do names[i] = p.name end
            if #names > 0 then text = text .. "|r\n" .. T.need .. "Do first:|r " .. T.dim .. table.concat(names, ", ") end
            if stay.blocked[q.id] or state:find("^from level") then text = text .. "|r\n" .. T.need .. (stay.blocked[q.id] or "From level " .. state:match("%d+")) end
        end
        for _, stop in ipairs(how == "ready" and stay.stops or {}) do
            for _, a in ipairs(stop.start) do if a.q == q then to = stop end end
        end
        Add(("%s%s\n%s%s|r"):format(sign, q.name, T.dim, text), { side = q.level > 0 and "level " .. q.level or nil, dim = how == "done",
            selected = to and G.Mine().arrow and to == G.Target(), click = to and function() G.PointTo(to) end or nil })
        if how ~= "done" then ItemLines(q.id, Add) end
    end
    if #stay.stops > 0 then Stops(stay, true, Add) end
    return out
end

---------------------------------------------------------------------------------------------- the class page

local function TalentLines(page)
    local out, last = { { text = "Your next talents", head = true } }, nil
    for _, p in ipairs(page.talents) do
        if last and last.talent == p.talent and last.to + 1 == p.level then
            last.to, last.rank = p.level, p.rank
        else
            last = { talent = p.talent, from = p.level, to = p.level, rank = p.rank }
            out[#out + 1] = last
        end
    end
    for i = 2, #out do
        local t = out[i]
        local info = C_Traits and C_Traits.GetDefinitionInfo and C_Traits.GetDefinitionInfo(t.talent[1])
        t.spell = info and (info.spellID or info.overriddenSpellID)
        t.text = ("%s %d/%d"):format(t.talent[6], t.rank, t.talent[2])
        t.side = t.to <= page.level and "now" or t.from == t.to and "level " .. t.from
            or ("level %d\226\128\147%d"):format(math.max(t.from, page.level), t.to)
    end
    if #out == 1 then out[2] = { text = page.from and "Every talent of this guide is taken." or "All points are spent.", dim = true } end
    if not page.ranks then out[#out + 1] = { text = "The game didn't say which talents you have, so this is the order from the start.", dim = true } end
    if page.from then
        out[#out + 1] = { text = "This order is from", head = true }
        out[#out + 1] = { text = page.from.title .. (page.from.url ~= "" and "\n" .. IdiotSuiteStyle.text.dim .. page.from.url .. "|r" or "") }
    end
    return out
end

local function SpellLines(page)
    local T, out = IdiotSuiteStyle.text, { { text = page.spec.about } }
    local function Group(title, list, most)
        if #list == 0 then return end
        out[#out + 1] = { text = title, head = true }
        for i, e in ipairs(list) do
            if i > (most or 99) then break end
            out[#out + 1] = { spell = e[1], text = ("%s%s|r%s\n%s"):format(T.white, G.SpellName(e), e.talent and T.dim .. "  talent|r" or "", e[3]),
                              side = most and "level " .. e[2] or nil }
        end
    end
    Group("Before a fight", page.before)
    Group("In a fight, first things first", page.now)
    Group("When you need it", page.always)
    for _, n in ipairs(page.notes) do out[#out + 1] = { text = n } end
    Group("Coming up", page.later, 5)
    return out
end

---------------------------------------------------------------------------------------------- the window

local function Message(text, button, fn)
    win.empty:SetText(text)
    win.emptyButton:SetShown(button and true or false)
    if button then win.emptyButton:SetText(button); win.emptyButton:SetScript("OnClick", fn) end
    for _, f in ipairs({ win.leftWell, win.rightWell, win.go, win.unskip, win.next, win.specs, win.arrow, win.shop, win.back, win.bars, win.plates }) do if f then f:Hide() end end
end

local function Build()
    local S = IdiotSuiteStyle
    win = S.Window({ name = "IdiotLevelingGuide", w = W, h = H, title = "Leveling guide", footer = true,
                     min = { 640, 320 }, sizes = ns.WindowSizes(), resized = function() ns.GuideRefresh() end })
    win.tabs = S.Picker(win.body, { { "route", "Route" }, { "class", "Talents and spells" } }, function(key)
        win.tab = key
        ns.GuideRefresh()
    end, "tabs")
    win.tabs:SetPoint("TOPLEFT", S.PAD, -4)
    win.leftWell, win.rightWell = S.Well(win.body), S.Well(win.body)
    win.leftWell:SetPoint("BOTTOMLEFT", S.PAD, S.PAD)
    win.leftWell:SetWidth(LEFT)
    win.rightWell:SetPoint("TOPLEFT", LEFT + 2 * S.PAD, -38)
    win.rightWell:SetPoint("BOTTOMRIGHT", -S.PAD, S.PAD)
    for _, well in ipairs({ win.leftWell, win.rightWell }) do
        well.list = S.Scroll(well)
        well.list:SetPoint("TOPLEFT", 1, -1)
        well.list:SetPoint("BOTTOMRIGHT", -10, 1)
    end
    -- what the route is for
    win.mode = S.Button(win.body, "", LEFT, 24)
    win.mode:SetPoint("TOPLEFT", S.PAD, -38)
    win.mode.arrow = win.mode:CreateTexture(nil, "OVERLAY")
    win.mode.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    win.mode.arrow:SetSize(12, 12)
    win.mode.arrow:SetPoint("RIGHT", -6, -3)
    win.mode:SetScript("OnClick", ModeMenu)
    S.Tip(win.mode, "What the route is for", "All quests for leveling, only the important ones (class quests, mounts, keys), or the quests of one dungeon with all that comes before them.")
    win.shop = S.Button(win.body, "", 150, 22)
    win.shop:SetPoint("TOPRIGHT", -S.PAD, -8)
    win.shop:SetScript("OnClick", function() ns.OpenShopping(win.shopZone) end)
    S.Tip(win.shop, "Shopping list", "Quest items you can buy or gather before you go to a zone.")
    -- nameplates: one tick, or a button when they are off
    win.bars = S.Check(win.body, "Health bars only in combat")
    win.bars:SetPoint("LEFT", win.tabs, "RIGHT", 16, 0)
    win.bars:SetScript("OnClick", function(self) ns.Plates.SetBars(self:GetChecked() and "combat" or "show") end)
    S.Tip(win.bars, "Nameplates", "Mobs show a health bar only when they fight you or you target them, so bars don't block your view. Names and quest icons stay.")
    win.plates = S.Button(win.body, "Turn on nameplates", 150, 22, true)
    win.plates:SetPoint("LEFT", win.tabs, "RIGHT", 16, 0)
    win.plates:SetScript("OnClick", function() ns.Plates.TurnOn() end)
    S.Tip(win.plates, "Nameplates are off", "The icon on mobs your quests need sits on their nameplates, so it can't show now.")
    win.empty = S.Text(win.body, "normal", S.color.dim)
    win.empty:SetPoint("CENTER", 0, 20)
    win.empty:SetWidth(460)
    win.empty:SetJustifyH("CENTER")
    win.emptyButton = S.Button(win.body, "", 160, 24, true)
    win.emptyButton:SetPoint("TOP", win.empty, "BOTTOM", 0, -14)

    win.next = S.Button(win.footer, "", 150, 24, true)
    win.next:SetPoint("RIGHT", -8, 0)
    win.next:SetScript("OnClick", function() G.SetTracker(not G.Mine().tracker) end)
    S.Tip(win.next, "Next stop", "A small box with what to do next.")
    win.go = S.Button(win.footer, "", 170, 24)
    win.go:SetPoint("RIGHT", win.next, "LEFT", -8, 0)
    win.back = S.Button(win.footer, "Back to leveling", 170, 24)
    win.back:SetPoint("RIGHT", win.next, "LEFT", -8, 0)
    win.back:SetScript("OnClick", function() SetMode(nil) end)
    win.unskip = S.Button(win.footer, "", 150, 24)
    win.unskip:SetPoint("RIGHT", win.go, "LEFT", -8, 0)
    win.unskip:SetScript("OnClick", G.Unskip)
    S.Tip(win.unskip, "Skipped quests", "Puts the quests you skipped back into the route, and takes back what you said was wrong with others.")
    win.arrow = S.Check(win.footer, "")
    win.arrow:SetPoint("LEFT", 12, 0)
    win.arrow:SetScript("OnClick", function(self) G.SetArrow(self:GetChecked()) end)
    S.Tip(win.arrow, "Arrow to the next stop", function()
        return G.HasTomTom() and "TomTom's arrow always points to your next stop and moves on by itself."
            or "The game's map pin always marks your next stop. With the TomTom addon you get its arrow instead."
    end)
    win.tab = "route"
    win:SetScript("OnShow", function()
        if not G.plan and not G.busy then G.Replan() end
        ns.GuideRefresh()
    end)
end

local function ShowPlates(on)
    local P, marks = ns.Plates, IdiotPrepDB.marks
    on = on and P and marks and true or false
    local off = on and P.Off()
    win.plates:SetShown(off)
    win.bars:SetShown(on and not off)
    if on then win.bars:SetChecked(marks.hideBars == "combat") end
end

-- the switches below the lists
local function Footer()
    local mine, n = G.Mine(), 0
    for _ in pairs(mine.skip or {}) do n = n + 1 end
    n = n + (ns.Learn and ns.Learn.HowMany() or 0)
    win.unskip:SetShown(n > 0)
    win.unskip:SetText(("Bring back %d skipped"):format(n))
    ShowPlates(true)
    win.arrow:Show()
    win.arrow:SetLabel(G.HasTomTom() and "TomTom arrow" or "Map pin")
    win.arrow:SetChecked(mine.arrow and true or false)
    win.next:Show()
    win.next:SetText(mine.tracker and "Hide next stop" or "Show next stop")
end

local function ShowRoute()
    local lib, why = ns.Library()
    if not lib then
        return Message(why == "old" and "Update QuestieDB, then restart the game. The route needs a newer version of it."
            or "The route is worked out from the free QuestieDB addon. Install and enable QuestieDB, then restart the game.")
    end
    local choice, plan = G.Choice(), G.plan
    win.mode:SetShown(ns.Goals ~= nil)
    win.mode:SetText(ModeName())
    if not choice and UnitLevel("player") >= ns.Route.MAX then
        return Message("You're at the highest level. Well done!" .. (ns.Goals and " The list at the top left also has important quests and dungeon quests." or ""))
    end
    if not plan then
        if G.busy or not G.err then return Message("Working out your route...") end
        return Message("The route couldn't be worked out.", "Try again", function() G.Replan() end)
    end
    if choice then
        if not plan.goals then return Message("Looking for these quests...") end
        local path = plan.stays[1]
        path = choice.key and path and path.choice == choice and path or nil
        Fill(win.leftWell.list, GoalList(plan, choice), LEFT - 12)
        Fill(win.rightWell.list, path and GoalDetail(plan, path) or { { dim = true, text = choice.key and "Working out the way..."
            or "Pick a dungeon on the left. You get its quests, and every quest that has to be done before them, in order, whatever your level. Until then your leveling route goes on." } },
            W - LEFT - 3 * IdiotSuiteStyle.PAD - 12)
        win.shop:Hide()
        win.go:Hide()
        win.back:Show()
        return Footer()
    end
    win.back:Hide()
    local lines, stay = RouteList(plan)
    local top = FirstLines(plan)
    for i, l in ipairs(top) do table.insert(lines, i, l) end
    Fill(win.leftWell.list, lines, LEFT - 12)
    Fill(win.rightWell.list, stay and StayDetail(plan, stay) or {}, W - LEFT - 3 * IdiotSuiteStyle.PAD - 12)
    local count = Count(StayShop(stay))
    win.shopZone = stay and stay.zone
    win.shop:SetShown(IdiotPrepDB.shopping ~= false)
    win.shop:SetText("Shopping list" .. (count and " (" .. count .. ")" or ""))
    win.shop:SetPrimary(count ~= nil)
    local mine = G.Mine()
    local zone = stay and not stay.grind and win.chosen ~= "stay1" and stay.zone
    local open = false
    for _, o in ipairs(plan.options or {}) do open = open or o.zone == zone end
    win.go:SetShown(open or mine.picked ~= nil)
    if open then
        win.go:SetText("Go here first")
        win.go:SetScript("OnClick", function() win.chosen = nil; G.Replan(zone) end)
    else
        win.go:SetText("Back to suggestion")
        win.go:SetScript("OnClick", function()
            mine.picked, mine.zone, mine.started, win.chosen = nil, nil, nil, nil
            G.Replan()
        end)
    end
    Footer()
end

local function ShowClass()
    win.go:Hide()
    win.back:Hide()
    win.unskip:Hide()
    win.shop:Hide()
    win.next:Hide()
    win.arrow:Hide()
    ShowPlates(false)
    local page, class = G.ClassPage()
    if not page then
        return Message(("There is no page for %ss yet."):format(
            (UnitClass("player") or class or "?"):lower()))
    end
    if not win.specs then
        local list = {}
        for i, key in ipairs(page.class.order) do list[i] = { key, page.class[key].name } end
        win.specs = IdiotSuiteStyle.Picker(win.body, list, function(key)
            G.Mine()[ns.Talents.PageKey()] = key
            ns.Talents.Mark()
            ns.GuideRefresh()
        end, "switch")
        win.specs:SetPoint("TOPRIGHT", -IdiotSuiteStyle.PAD, -8)
    end
    win.specs:Show()
    win.specs:Select(page.key)
    Fill(win.leftWell.list, TalentLines(page), LEFT - 12)
    Fill(win.rightWell.list, SpellLines(page), W - LEFT - 3 * IdiotSuiteStyle.PAD - 12)
end

---------------------------------------------------------------------------------------------- the next stop

-- "Something else...": a line to type in, for the local AI
local ask
local function AskNote(line)
    local S = IdiotSuiteStyle
    if not ask then
        ask = S.Window({ name = "IdiotLevelingNote", w = 340, h = 132, title = "What's wrong with this step?" })
        ask.step = S.Text(ask.body, "normal", S.color.white)
        ask.step:SetPoint("TOPLEFT", 12, -10)
        ask.step:SetWidth(316)
        ask.step:SetWordWrap(false)
        ask.input = S.Input(ask.body, 316, "such as: the mob is in the cave, not here")
        ask.input:SetPoint("TOPLEFT", 12, -32)
        ask.hint = S.Text(ask.body, "small", S.color.dim)
        ask.hint:SetPoint("BOTTOMLEFT", 12, 14)
        ask.hint:SetText("Read by the companion's local AI.")
        ask.save = S.Button(ask.body, "Save note", 84, 20, true)
        ask.save:SetPoint("BOTTOMRIGHT", -12, 9)
        local function Save()
            if ask.line and ns.Learn.Write(ask.input:GetText() or "", ns.Learn.About(ask.line), ask.line.text) then ask:Hide() end
        end
        ask.save:SetScript("OnClick", Save)
        ask.input:SetScript("OnEnterPressed", Save)
    end
    ask.line = line
    ask.step:SetText(line.text)
    ask.input:SetText("")
    ask:Show()
    ask.input:SetFocus()
end

-- what can be said about a step
local function StepMenu(owner, line)
    local L = ns.Learn
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return L.Reads() and AskNote(line) end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("What's wrong with this step?")
        for _, kind in ipairs(L.Choices(line)) do
            if kind == "hard" then
                local more = root:CreateButton("Too hard")
                for _, how in ipairs(L.HARD) do more:CreateButton(L.WORDS[how], function() L.Say(how, L.About(line)) end) end
            else
                root:CreateButton(L.WORDS[kind], function() L.Say(kind, L.About(line)) end)
            end
        end
        if L.Reads() then root:CreateButton("Something else...", function() AskNote(line) end) end
        if L.last then
            root:CreateDivider()
            root:CreateButton(("Undo: %s, %s"):format(L.last.name, L.WORDS[L.last.kind]:lower()), L.Undo)
        end
    end)
end

-- One row per line, so that each step has its own menu button. Drawn again twice a second: rows are kept, only their text changes.
local function BoxRow(i)
    local S, r = IdiotSuiteStyle, CreateFrame("Frame", nil, box.body)
    r:SetSize(240, 14)
    r:SetPoint("TOPLEFT", box.rows[i - 1] or box.head, "BOTTOMLEFT", 0, i == 1 and -5 or -3)
    r.text = S.Text(r)
    r.text:SetPoint("TOPLEFT")
    r.menu = S.Button(r, "...", 18, 14)
    r.menu:SetPoint("TOPRIGHT")
    r.menu:SetScript("OnClick", function() if r.step then StepMenu(r.menu, r.step) end end)
    S.Tip(r.menu, "Something wrong?", "Tell the guide, and it corrects this step.")
    box.rows[i] = r
    return r
end

local function BoxRows(lines)
    local high = 0
    for i, l in ipairs(lines) do
        local r = box.rows[i] or BoxRow(i)
        r.step = l.step
        r.text:SetWidth(l.step and 216 or 240)
        r.text:SetText(l[1])
        r.menu:SetShown(l.step and true or false)
        local h = math.max(r.text:GetStringHeight() or 12, l.step and 14 or 12)
        r:SetHeight(h)
        r:Show()
        high = high + h + 3
    end
    for i = #lines + 1, #box.rows do box.rows[i]:Hide() end
    box:SetHeight(IdiotSuiteStyle.TITLE + 48 + (box.head:GetStringHeight() or 14) + high)
end

local function BuildBox()
    local S = IdiotSuiteStyle
    box = S.Window({ w = 260, h = 120, title = "", strata = "MEDIUM", moved = function(f)
        local mine = G.Mine()
        mine.x, mine.y = f:GetLeft(), f:GetTop()
    end })
    box:ClearAllPoints()
    local mine = G.Mine()
    if mine.x and mine.y then box:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", mine.x, mine.y)
    else box:SetPoint("RIGHT", UIParent, "RIGHT", -260, 60) end
    box.close:SetScript("OnClick", function() G.SetTracker(false) end)
    box.part = S.Text(box.close, "normal", S.color.accent)               -- how much of the zone is done, in the title bar
    box.part:SetPoint("RIGHT", box.close, "LEFT", -4, 0)
    box.far = S.Text(box.body, "normal", S.color.accent)
    box.far:SetPoint("TOPRIGHT", -10, -8)
    box.head = S.Text(box.body, "normal", S.color.white)
    box.head:SetPoint("TOPLEFT", 10, -8)
    box.head:SetWidth(180)
    box.rows = {}
    box.skip = S.Button(box.body, "Skip", 60, 18)
    box.skip:SetPoint("BOTTOMRIGHT", -8, 7)
    box.skip:SetScript("OnClick", G.Skip)
    S.Tip(box.skip, "Skip", "Leaves the quests of this stop out of your route. The guide window can bring them back.")
    box.open = S.Button(box.body, "Whole route", 84, 18)
    box.open:SetPoint("RIGHT", box.skip, "LEFT", -6, 0)
    box.open:SetScript("OnClick", function() ns.GuideCommand("guide") end)
    box.shop = S.Button(box.body, "", 76, 18, true)
    box.shop:SetPoint("RIGHT", box.open, "LEFT", -6, 0)
    box.shop:SetScript("OnClick", function() local _, stay = G.NextStop() ns.OpenShopping(stay and stay.zone) end)
    S.Tip(box.shop, "Shopping list", "Quest items you can buy before you go to this zone.")
    local wait = 0
    box:SetScript("OnUpdate", function(self, elapsed)
        wait = wait - elapsed
        if wait > 0 then return end
        wait = 0.5
        local stop, stay = G.Target()
        local yards = stop and G.Yards(stop)
        if stop then BoxRows(G.BoxLines(stop, stay)) end
        self.far:SetText(yards and ("%.0f yd"):format(yards) or "")
    end)
end

local function ShowBox()
    local on = G.On() and G.Mine().tracker
    if not on then
        if box then box:Hide() end
        return
    end
    if not box then BuildBox() end
    local stop, stay = G.Target()
    box:SetTitle(stay and stay.goal and stay.goal.name or stay and ("%s, %s"):format(stay.grind and "Kill mobs" or G.ZoneName(stop and stop.zone or stay.zone), Levels(stay)) or "Leveling guide")
    local part = stay and not (not stay.goal and stop and stop.zone ~= stay.zone) and Part(G.plan, stay)
    box.part:SetText(part and Percent(part) or "")
    box.titleText:SetPoint("RIGHT", part and -70 or -30, 0)
    if stop then
        box.head:SetText(G.BoxHead(stop))
        BoxRows(G.BoxLines(stop, stay))
    else
        box.head:SetText(stay and stay.goal and "Nothing to do now" or stay and "Between quests" or G.busy and "Working..." or "No route")
        BoxRows({ { stay and stay.goal and "The whole route says what is still in the way. Pick \"All quests\" there to go on leveling." or stay and "Kill mobs near your level until new quests open." or not ns.Library() and "Needs the QuestieDB addon." or "" } })
    end
    box.skip:SetShown(stop and true or false)
    local buy = StayShop(stay)
    box.shop:SetShown(Count(buy) ~= nil)
    box.shop:SetText("To buy: " .. (buy and #buy.items or 0))
    box:Show()
end

function G.SetTracker(on)
    local mine = G.Mine()
    mine.tracker = on and true or nil
    if on and mine.arrow == nil then mine.arrow = true end      -- the first time, the arrow comes with the box
    if on and not G.plan and not G.busy then G.Replan() end
    G.Point()
    ns.GuideRefresh()
end

-- the shopping hints come from the list's own look through the quests
local function LookForItems()
    if IdiotPrepDB.shopping == false or ns.scanning or ns.scanned and not ns.stale then return end
    if win and win:IsShown() or box and box:IsShown() then ns.Scan() end
end

function ns.GuideRefresh()
    ShowBox()
    LookForItems()
    if not win or not win:IsShown() then return end
    win.tabs:Select(win.tab)
    if win.specs then win.specs:Hide() end
    win.empty:SetText("")
    win.emptyButton:Hide()
    win.leftWell:Show()
    win.rightWell:Show()
    win.leftWell:ClearAllPoints()
    win.leftWell:SetPoint("TOPLEFT", IdiotSuiteStyle.PAD, win.tab == "route" and ns.Goals and -68 or -38)
    win.leftWell:SetPoint("BOTTOMLEFT", IdiotSuiteStyle.PAD, IdiotSuiteStyle.PAD)
    win.mode:Hide()
    if win.tab == "class" then ShowClass() else ShowRoute() end
end

-- /ilevel guide, /ilevel class, /ilevel next, /ilevel arrow
function ns.GuideCommand(cmd)
    if not G.On() then return IdiotSuiteButton.SayOff("The leveling guide") end
    if cmd == "next" then
        return G.SetTracker(not G.Mine().tracker)
    end
    if cmd == "arrow" then return G.SetArrow(not G.Mine().arrow) end
    if not win then Build() end
    local tab = cmd == "class" and "class" or "route"
    if win:IsShown() and win.tab == tab then win:Hide() return end
    win.tab = tab
    if win:IsShown() then ns.GuideRefresh() else win:Show() end
end

ns.OnUpdate(function() if G.On() then ns.GuideRefresh() end end)

function ns.TurnOnGuide(on)
    IdiotPrepDB.guide = on
    if not on and win then win:Hide() end
    if on and (G.Mine().tracker or G.Mine().arrow) and not G.plan then G.Replan() end
    G.Point()
    ns.Talents.Mark()
    ns.GuideRefresh()
end
