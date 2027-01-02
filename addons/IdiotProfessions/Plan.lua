-- A shopping plan: "make 5 of this", started at the profession window and kept for every character. It shares out what
-- is needed once, so each character is told exactly what to send and nothing is asked for twice.
--
-- IdiotStashDB.plans = { { guid = who crafts, recipe, name, want, made, mats = { { id, need = for one } },
--   learn = the item that teaches it, while it still has to be learned }, ... }
-- IdiotStashDB.chars[GUID].own = { [itemID] = count }: what a crafter has of the plan's materials, soulbound included
local _, ns = ...

local GREEN, AMBER, GRAY, TEAL, GOLD = "|cff5fd878", "|cffffb84d", "|cff929ca6", "|cff45d6a6", "|cffffd100"
local W, H, PAD = 340, 430, 12
local win

---------------------------------------------------------------------------------------------- plans

local function Find(guid, recipe)
    for i, p in ipairs(IdiotStashDB.plans) do
        if p.guid == guid and p.recipe == recipe then return p, i end
    end
end

function ns.PlanFor(recipe) return Find(UnitGUID("player"), recipe) end
function ns.PlanLeft(p) return math.max(p.want - p.made, 0) end

-- How many of this material the plan still takes in all; the item that teaches the recipe only once
function ns.PlanNeed(p, m) return m.need * (m.once and math.min(ns.PlanLeft(p), 1) or ns.PlanLeft(p)) end

-- Plans `times` more of a recipe on this character; an existing plan for it is changed.
-- learn: the item that teaches it, if that has to be bought first
function ns.StartPlan(recipe, times, name, learn)
    local mats = ns.Materials(recipe)
    if #mats == 0 then                                    -- the game may not say while the profession is closed
        for i, m in ipairs((ns.FindRecipe(recipe) or { mats = {} }).mats) do mats[i] = { id = m.id, need = m.need } end
    end
    if #mats == 0 then return end
    local p = ns.PlanFor(recipe)
    if not p then
        p = { guid = UnitGUID("player"), recipe = recipe, made = 0 }
        table.insert(IdiotStashDB.plans, p)
    end
    p.name, p.mats, p.want, p.learn = name or p.name or "?", mats, p.made + times, learn or p.learn
    if p.learn then table.insert(mats, 1, { id = p.learn, need = 1, once = true }) end
    ns.RecordBags()
    ns.RecordOwn()
    ns.NotifySoon()
end

function ns.EndPlan(p)
    for i, q in ipairs(IdiotStashDB.plans) do
        if q == p then table.remove(IdiotStashDB.plans, i); break end
    end
    ns.NotifySoon()
end

function ns.EndPlansOf(guid)
    for i = #IdiotStashDB.plans, 1, -1 do
        if IdiotStashDB.plans[i].guid == guid then table.remove(IdiotStashDB.plans, i) end
    end
end

-- What this character holds for its own plans, straight from the game
function ns.RecordOwn()
    local guid = UnitGUID("player")
    local me = IdiotStashDB.chars[guid]
    if not me then return end
    local own
    local function Count(mats, depth)                     -- and what they can be made from
        for _, m in ipairs(mats) do
            if not own[m.id] then
                local bags, bank = ns.Mine(m.id)
                own[m.id] = bags + bank
                if depth < 5 and not m.once then for _, r in ipairs(ns.RecipesFor(m.id)) do Count(r.mats, depth + 1) end end
            end
        end
    end
    for _, p in ipairs(IdiotStashDB.plans) do
        if p.guid == guid then
            own = own or {}
            if p.learn and ns.NewWorld().Known(p.recipe) then
                p.learn = nil                             -- learned: the recipe isn't needed any more
                for i = #p.mats, 1, -1 do if p.mats[i].once then table.remove(p.mats, i) end end
            end
            p.parts = nil                                 -- saved here before 2.8.0
            Count(p.mats, 0)
        end
    end
    me.own = own
end

---------------------------------------------------------------------------------------------- sharing out

local PLACES = { "bound", "bags", "bank", "mail" }

-- Takes up to n from what a character has left. bound is what only they can use themselves.
local function Take(pool, n, self)
    local got = { n = 0 }
    for _, place in ipairs(PLACES) do
        if place ~= "bound" or self then
            local t = math.min(pool[place], n - got.n)
            pool[place], got[place], got.n = pool[place] - t, t, got.n + t
        end
    end
    return got
end

-- Every plan you can do something for here, with who gives what:
-- { { plan, char, left, items = { { id, name, need, owner, own, mail, from = { { guid, name, n, bags, bank, mail } }, get, make, maker, depth } } } }
-- owner: the GUID of who needs it. get: to be bought. make: to be made by maker (a GUID) from the items that follow, which
-- are one deeper. Second, what there is to choose between buying and making (Make.lua), in that order.
function ns.ShareOut()
    local realm, faction = GetRealmName(), (UnitFactionGroup("player"))
    local pools, out = {}, {}
    local function Pool(guid, item)
        local key = guid .. ":" .. item
        if not pools[key] then
            local c = IdiotStashDB.chars[guid]
            local p = { bound = 0, bags = c.bags[item] or 0, bank = c.bank and c.bank[item] or 0,
                        mail = c.mail and c.mail[item] or 0 }
            local own = c.own and c.own[item]
            if own then
                -- the game's own count beats the bank as last seen
                p.bound = math.max(own - p.bags - p.bank, 0)
                p.bank = math.min(p.bank, math.max(own - p.bags, 0))
            end
            pools[key] = p
        end
        return pools[key]
    end
    local function Item(owner, id, need, depth)
        local got = Take(Pool(owner, id), need, true)
        return { id = id, name = ns.ItemName(id), need = need, owner = owner, own = got.n - got.mail, mail = got.mail, from = {},
                 get = need - got.n, make = 0, depth = depth }
    end
    -- first everyone keeps what they need themselves, so two crafters don't mail the same thing back and forth
    for _, plan in ipairs(IdiotStashDB.plans) do
        local c = IdiotStashDB.chars[plan.guid]
        if c and c.realm == realm and c.faction == faction then
            local e = { plan = plan, char = c, left = ns.PlanLeft(plan), items = {} }
            for _, m in ipairs(plan.mats) do
                e.items[#e.items + 1] = Item(plan.guid, m.id, ns.PlanNeed(plan, m), 0)
                e.items[#e.items].once = m.once
            end
            out[#out + 1] = e
        end
    end
    local function Ask(e, depth)
        for _, it in ipairs(e.items) do
            local givers = {}
            for guid, c in pairs(it.depth == depth and it.get > 0 and IdiotStashDB.chars or {}) do
                if guid ~= it.owner and c.realm == realm and c.faction == faction then
                    local p = Pool(guid, it.id)
                    local n = p.bags + p.bank + p.mail
                    if n > 0 then givers[#givers + 1] = { guid = guid, name = c.name or "?", pool = p, total = n } end
                end
            end
            table.sort(givers, function(a, b)               -- fewest mails: whoever has most goes first
                if a.total ~= b.total then return a.total > b.total end
                return a.name < b.name
            end)
            for _, g in ipairs(givers) do
                if it.get > 0 then
                    local got = Take(g.pool, it.get, false)
                    it.get = it.get - got.n
                    got.guid, got.name = g.guid, g.name
                    it.from[#it.from + 1] = got
                end
            end
        end
    end
    for _, e in ipairs(out) do Ask(e, 0) end
    -- then what nobody has is made or bought, as chosen, down to the ore
    local ctx = ns.MakeContext(function(id)
        local n = 0
        for guid, c in pairs(IdiotStashDB.chars) do
            if c.realm == realm and c.faction == faction then
                local p = Pool(guid, id)
                n = n + p.bags + p.bank + p.mail
            end
        end
        return n
    end, out[1] and out[1].plan.guid)
    local choices, chosen = {}, {}
    for depth = 1, 5 do
        local short, order = {}, {}
        for _, e in ipairs(out) do
            for _, it in ipairs(e.items) do
                if it.depth == depth - 1 and it.get > 0 and not it.once then
                    if not short[it.id] then order[#order + 1] = it.id end
                    short[it.id] = (short[it.id] or 0) + it.get
                end
            end
        end
        for _, id in ipairs(order) do                     -- once for all plans, so they don't go different ways
            local c, was = ns.MakeOrBuy(ctx, id, short[id] + (chosen[id] and chosen[id].n or 0)), chosen[id]
            for _, o in ipairs(was and c.options or {}) do
                if o.buy == was.pick.buy and o.guid == was.pick.guid then c.pick = o end
            end
            if was then for k, v in pairs(c) do was[k] = v end
            else
                chosen[id], c.depth = c, depth - 1
                if #c.options > 1 then choices[#choices + 1] = c end
            end
        end
        for _, e in ipairs(out) do
            for i = #e.items, 1, -1 do
                local it = e.items[i]
                local m = it.depth == depth - 1 and it.get > 0 and chosen[it.id] and chosen[it.id].pick
                if m and m.r and not (it.above and it.above[it.id]) then
                    it.make, it.get, it.maker, it.recipe = it.get, 0, m.guid, m.r
                    local above = { [it.id] = true }
                    for id in pairs(it.above or {}) do above[id] = true end
                    for k, x in ipairs(m.r.mats) do
                        local part = Item(m.guid, x.id, x.need * math.ceil(it.make / m.r.makes), depth)
                        part.above = above
                        table.insert(e.items, i + k, part)
                    end
                end
            end
        end
        for _, e in ipairs(out) do Ask(e, depth) end
    end
    return out, choices
end

local function Name(guid) return IdiotStashDB.chars[guid] and IdiotStashDB.chars[guid].name or "?" end

-- What the character you're on has to send: { { guid, name, items = { { id, name, n, bags, bank, mail } } }, ... }
function ns.ToSend(shares)
    local me, out, by = UnitGUID("player"), {}, {}
    for _, e in ipairs(shares or ns.ShareOut()) do
        for _, it in ipairs(e.items) do
            for _, g in ipairs(it.from) do
                if g.guid == me then
                    local to = by[it.owner]
                    if not to then
                        to = { guid = it.owner, name = Name(it.owner), items = {}, byItem = {} }
                        by[it.owner], out[#out + 1] = to, to
                    end
                    local s = to.byItem[it.id]
                    if not s then
                        s = { id = it.id, name = it.name, n = 0, bags = 0, bank = 0, mail = 0 }
                        to.byItem[it.id], to.items[#to.items + 1] = s, s
                    end
                    for _, k in ipairs({ "n", "bags", "bank", "mail" }) do s[k] = s[k] + g[k] end
                end
            end
        end
    end
    return out
end

-- What the character you're on has to make for plans, the first thing first: { { id, name, n, whose = name or nil if it's for
-- your own plan, mats = { { name, n } }, ready }, ... }
function ns.ToMake(shares)
    local me, out, by = UnitGUID("player"), {}, {}
    for _, e in ipairs(shares or ns.ShareOut()) do
        for i, it in ipairs(e.items) do
            if it.make > 0 and it.maker == me then
                local key = it.id .. ":" .. it.owner
                local t = by[key]
                if not t then
                    t = { id = it.id, r = it.recipe, guid = me, name = it.name, n = 0, whose = it.owner ~= me and Name(it.owner) or nil, mats = {}, ready = true, depth = 0 }
                    by[key], out[#out + 1] = t, t
                end
                t.n, t.depth = t.n + it.make, math.max(t.depth, it.depth)
                for k = i + 1, #e.items do
                    local x = e.items[k]
                    if x.depth <= it.depth then break end
                    if x.depth == it.depth + 1 then
                        t.ready = t.ready and x.own >= x.need
                        local m = t.mats[x.id]
                        if not m then
                            m = { name = x.name, n = 0 }
                            t.mats[x.id], t.mats[#t.mats + 1] = m, m
                        end
                        m.n = m.n + x.need
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.depth ~= b.depth then return a.depth > b.depth end
        if a.name ~= b.name then return a.name < b.name end
        return (a.whose or "") < (b.whose or "")
    end)
    return out
end

-- What is left to buy for the plans of the character you're on, and for what it makes for others: { { id, name, n, price = for all, vendor = text }, ... },
-- what the auction house is needed for first
function ns.ToBuy(shares)
    local me, out, by = UnitGUID("player"), {}, {}
    for _, e in ipairs(shares or ns.ShareOut()) do
        for _, it in ipairs(e.items) do
            if it.get > 0 and (e.plan.guid == me or it.owner == me) then
                local b = by[it.id]
                if not b then
                    b = { id = it.id, name = it.name, n = 0, vendor = ns.VendorText(ns.Sellers(it.id)) }
                    by[it.id], out[#out + 1] = b, b
                end
                b.n = b.n + it.get
            end
        end
    end
    for _, b in ipairs(out) do
        local price = ns.Price(b.id)
        b.price = price and price * b.n
    end
    table.sort(out, function(a, b)
        if (a.vendor == nil) ~= (b.vendor == nil) then return a.vendor == nil end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------------------------------------- in words

local function List(items)
    local out = {}
    for _, it in ipairs(items) do out[#out + 1] = ("%d %s"):format(it.n, it.name) end
    return table.concat(out, ", ")
end

-- " (2 in your bank, 1 in your mailbox)" for what has to be fetched before it can be sent
local function Fetch(s)
    local out = {}
    if s.bank > 0 then out[1] = s.bank .. " in your bank" end
    if s.mail > 0 then out[#out + 1] = s.mail .. " in your mailbox" end
    return #out > 0 and (" %s(%s)|r"):format(AMBER, table.concat(out, ", ")) or ""
end

-- The rows of the plan window: { { text, plan = for the End button, choice = to click, to = who makes it (ns.GoTo), what }, ... }
function ns.PlanRows()
    local shares, choices = ns.ShareOut()
    local me, out = UnitGUID("player"), {}
    local function Add(text, plan) out[#out + 1] = { text = text, plan = plan } end
    local writing = ns.mailOpen and SendMailFrame and SendMailFrame:IsShown()
    local attached = writing and ns.Attached() or {}
    for i, to in ipairs(ns.ToSend(shares)) do
        local lines = { ("%sSend to %s|r"):format(GOLD, to.name) }
        for _, s in ipairs(to.items) do
            local line = ("%d  %s%s"):format(s.n, s.name, Fetch(s))
            local n = i == 1 and attached[s.id]
            if n then
                line = line .. "  " .. (n == s.n and GREEN .. n .. " attached|r"
                    or n < s.n and AMBER .. n .. " attached|r" or ("|cffff5050%d attached, %d too many|r"):format(n, n - s.n))
            end
            lines[#lines + 1] = line
        end
        Add(table.concat(lines, "\n"))
    end
    local make = ns.ToMake(shares)
    if #make > 0 then
        for i, t in ipairs(make) do
            local lines = i == 1 and { GOLD .. "You make|r" } or {}
            lines[#lines + 1] = ("%d  %s%s\n    %s"):format(t.n, t.name, t.whose and " for " .. t.whose or "",
                t.ready and GREEN .. "ready to make|r" or AMBER .. "not everything here yet|r")
            lines[#lines + 1] = ("    %sfrom %s|r"):format(GRAY, List(t.mats))
            Add(table.concat(lines, "\n"))
            out[#out].to, out[#out].what = t, t.name
        end
    end
    for i, c in ipairs(choices) do
        out[#out + 1] = { text = ("%s%s%d  %s"):format(i == 1 and GOLD .. "Buy it or make it|r\n" or "", ("    "):rep(c.depth), c.n, ns.ItemName(c.id)),
                          choice = c, to = ns.MakerOf(c), what = ns.ItemName(c.id) }
    end
    local buy = ns.ToBuy(shares)
    if #buy > 0 then
        local lines, sum, unknown = {}, 0, false
        for i, b in ipairs(buy) do
            sum, unknown = sum + (b.price or 0), unknown or not b.price
            lines[i] = ("%d  %s  %s"):format(b.n, b.name, b.price and ns.Money(b.price) or GRAY .. "no price seen yet|r")
                .. (b.vendor and ("\n    %sVendor: %s|r"):format(GRAY, b.vendor) or "")
        end
        table.insert(lines, 1, GOLD .. "Still to buy|r" .. (sum > 0 and (unknown and ", at least " or ", about ") .. ns.Money(sum) or ""))
        Add(table.concat(lines, "\n"))
    end
    for _, e in ipairs(shares) do
        local mine = e.plan.guid == me
        local who = mine and "You" or e.char.name or "?"
        local lines = { ("%s%d x %s|r"):format(GOLD, e.plan.want, e.plan.name),
            ("%s%s, %d made|r"):format(GRAY, mine and "You craft it" or who .. " crafts it", e.plan.made) }
        for _, it in ipairs(e.items) do
            local there, under = it.own + it.mail, ("    "):rep(it.depth + 1)
            lines[#lines + 1] = ("    "):rep(it.depth) .. ("%s  %s%d / %d|r"):format(it.name, there >= it.need and GREEN or AMBER, there, it.need)
            if it.mail > 0 then
                lines[#lines + 1] = under .. ("%s%d of them in %s mailbox|r"):format(TEAL, it.mail,
                    it.owner == me and "your" or it.depth > 0 and Name(it.owner) .. "'s" or "their")
            end
            for _, g in ipairs(it.from) do
                lines[#lines + 1] = under .. ("%s%s|r"):format(TEAL, g.guid == me and "You send " .. g.n
                    or ("%s sends %d (%s)"):format(g.name, g.n, ns.Split(g)))
            end
            if it.make > 0 then
                lines[#lines + 1] = under .. ("%s%s %d, from:|r"):format(TEAL,
                    it.maker == e.plan.guid and "Make" or it.maker == me and "You make" or Name(it.maker) .. " makes", it.make)
            end
            if it.get > 0 then
                local vendor = ns.VendorText(ns.Sellers(it.id))
                lines[#lines + 1] = under .. ("%sStill to get: %d|r%s"):format(AMBER, it.get, vendor and ". Vendor: " .. vendor or "")
            end
        end
        Add(table.concat(lines, "\n"), e.plan)
        out[#out].to, out[#out].what = { guid = e.plan.guid, name = e.char.name or "?", r = { id = e.plan.recipe } }, e.plan.name
    end
    if #shares == 0 then
        Add("No plan yet. Open a profession, pick a recipe, set how many you want and press Start plan. Or press Plan at a gear upgrade.")
        return out
    end
    local unseen, realm, faction = {}, GetRealmName(), (UnitFactionGroup("player"))
    for _, c in pairs(IdiotStashDB.chars) do
        if c.realm == realm and c.faction == faction and not c.bank then unseen[#unseen + 1] = c.name or "?" end
    end
    if #unseen > 0 then
        table.sort(unseen)
        Add(("%sBanks not counted yet, open them once: %s|r"):format(GRAY, table.concat(unseen, ", ")))
    end
    return out
end

-- One chat line after logging in, or nil
function ns.Reminder()
    local shares, me, out = ns.ShareOut(), UnitGUID("player"), {}
    for _, to in ipairs(ns.ToSend(shares)) do
        out[#out + 1] = ("send %s to %s"):format(List(to.items), to.name)
    end
    for _, t in ipairs(ns.ToMake(shares)) do
        if t.whose and t.ready then out[#out + 1] = ("you can make %d %s for %s"):format(t.n, t.name, t.whose) end
    end
    for _, e in ipairs(shares) do
        local short, mail = false, 0
        for _, it in ipairs(e.items) do
            short = short or it.own + it.mail + (it.maker == me and it.make or 0) < it.need
            if it.owner == me then mail = mail + it.mail end
        end
        if mail > 0 then out[#out + 1] = ("materials for %s are in your mailbox"):format(e.plan.name) end
        if e.plan.guid == me and not short then out[#out + 1] = ("you have everything for %d x %s"):format(e.left, e.plan.name) end
    end
    return #out > 0 and "shopping plan: " .. table.concat(out, "; ") .. ". Details: /iprof plan" or nil
end

---------------------------------------------------------------------------------------------- the window

local WIDE = W - 34

local function Row(i)
    local r = win.rows[i]
    if not r then
        local S = IdiotSuiteStyle
        r = S.Row(CreateFrame("Button", nil, win.child))
        S.Line(r, "BOTTOM")
        r.text = S.Text(r)
        r.text:SetPoint("TOPLEFT", PAD, -10)
        r.text:SetSpacing(4)
        r.done = S.Button(r, "End", 48, 20)
        r.done:SetPoint("TOPRIGHT", -8, -8)
        r.done:SetScript("OnClick", function() ns.EndPlan(r.plan) end)
        S.Tip(r.done, "End this plan", "Only the plan goes away. Mail you already sent stays sent.")
        r.options = ns.OptionList(r)
        -- a click goes to the recipe, or says who makes it
        r.go = S.Text(r, "small", S.color.accent)
        r.go:SetText("Show recipe")
        r.go:Hide()
        r:SetScript("OnClick", function(self) ns.GoTo(self.to, self.what) end)
        r:SetScript("OnEnter", function(self)
            self:Hover(self.to ~= nil)
            self.go:SetShown(ns.IsMine(self.to))
        end)
        r:SetScript("OnLeave", function(self) self:Hover(false); self.go:Hide() end)
        win.rows[i] = r
    end
    r:Show()
    return r
end

local function Build()
    local S = IdiotSuiteStyle
    win = S.Window({ name = "IdiotStashPlan", w = W, h = H, title = "Shopping plan", footer = true,
                     min = { 300, 220 }, sizes = ns.WindowSizes(), resized = function() ns.RefreshPlan() end, moved = function(self)
        local p, _, rel, x, y = self:GetPoint()
        IdiotStashDB.planAt = { p, rel, x, y }
    end })
    ns.planWin = win
    win.rows = {}
    win:ClearAllPoints()
    local at = IdiotStashDB.planAt
    if at then win:SetPoint(at[1], UIParent, at[2], at[3], at[4]) else win:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 420, -110) end
    local well = S.Well(win.body)
    well:SetPoint("TOPLEFT", 10, -10)
    well:SetPoint("BOTTOMRIGHT", -10, 10)
    local scroll = S.Scroll(well)
    scroll:SetPoint("TOPLEFT", 1, -1)
    scroll:SetPoint("BOTTOMRIGHT", -13, 1)
    win.scroll, win.child = scroll, scroll.child
    win.child:SetWidth(WIDE)
    win.list = S.Button(win.footer, "Auctionator list", 120, 24)
    win.list:SetPoint("LEFT", PAD - 3, 0)
    win.list:SetScript("OnClick", function()
        local name = "Idiot Professions: shopping plan"
        if ns.SendList(name, win.auction) then
            ns.Print(("saved \"%s\" on Auctionator's Shopping tab."):format(name))
        else
            ns.Print("Auctionator didn't take the list.")
        end
    end)
    S.Tip(win.list, "Auctionator list", "Puts what is still to buy on Auctionator's Shopping tab. What a vendor sells isn't on it. Never buys anything.")
    win.hint = S.Text(win.footer, "small", S.color.dim)
    win.fill = S.Button(win.footer, "Fill in the mail", 130, 24, true)
    win.fill:SetPoint("RIGHT", -9, 0)
    win.fill:SetScript("OnClick", function() ns.FillNext() end)
    S.Tip(win.fill, "Fill in the mail", "Writes the name and attaches exactly what is asked for from your bags, splitting a stack if it has to. "
        .. "You check it and press Send.")
    win:SetScript("OnShow", function() ns.RefreshPlan() end)
end

-- The first character that something in your bags is meant for
local function Next()
    for _, to in ipairs(ns.ToSend()) do
        local items = {}
        for _, s in ipairs(to.items) do
            if s.bags > 0 then items[#items + 1] = { id = s.id, n = s.bags } end
        end
        if #items > 0 then return to, items end
    end
end

function ns.FillNext()
    local to, items = Next()
    if to then ns.FillMail(to.name, items) end
end

function ns.RefreshPlan()
    if not win or not win:IsShown() then return end
    local rows, y, wide = ns.PlanRows(), 0, IdiotSuiteStyle.Wide(win.scroll, WIDE)
    for i, d in ipairs(rows) do
        local r = Row(i)
        r.plan, r.to, r.what = d.plan, d.to, d.what
        r.go:ClearAllPoints()
        r.go:SetPoint("TOPRIGHT", -8, d.plan and -32 or -10)   -- below the End button
        r.text:SetText(d.text)
        r.text:SetWidth(wide - 2 * PAD - (d.plan and 58 or 0))     -- room for the End button
        r.done:SetShown(d.plan ~= nil)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("RIGHT")
        r:Look(i)
        local h = r.text:GetStringHeight() + 20
        local x = PAD + (d.choice and d.choice.depth or 0) * 12
        h = h + r.options:Set(d.choice, x, h - 6, wide - x - PAD)
        r:SetHeight(h)
        y = y + h
    end
    for i = #rows + 1, #win.rows do win.rows[i]:Hide() end
    win.child:SetHeight(math.max(y, 1))
    win.auction = {}
    for _, b in ipairs(ns.ToBuy()) do if not b.vendor then win.auction[#win.auction + 1] = b end end
    local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
    local listing = #win.auction > 0 and v1 and v1.CreateShoppingList and true or false
    win.list:SetShown(listing)
    win.hint:ClearAllPoints()
    if listing then win.hint:SetPoint("LEFT", win.list, "RIGHT", 10, 0) else win.hint:SetPoint("LEFT", PAD, 0) end
    local sending = #ns.ToSend() > 0
    win.fill:SetShown(sending and ns.mailOpen or false)
    win.fill:SetEnabled(Next() ~= nil)
    win.hint:SetText(sending and not ns.mailOpen and "Go to a mailbox to send." or "")
end

function ns.TurnOnPlan(on)
    IdiotStashDB.shopPlan = on
    if not on and win then win:Hide() end
    ns.NotifySoon()
end

function ns.TogglePlan(show)
    if IdiotStashDB.shopPlan == false then return IdiotSuiteButton.SayOff("The shopping plan") end
    if not win then Build() end
    if show == nil then show = not win:IsShown() end
    win:SetShown(show)
end

function ns.MailOpened()
    if IdiotStashDB.shopPlan == false then return end
    local wanted = #ns.ToSend() > 0
    for _, e in ipairs(ns.ShareOut()) do
        for _, it in ipairs(e.items) do wanted = wanted or it.owner == UnitGUID("player") and it.mail > 0 end
    end
    if wanted and not (win and win:IsShown()) then
        ns.TogglePlan(true)
        ns.planByMail = true
    end
end

function ns.MailClosed()
    if ns.planByMail and win then win:Hide() end
    ns.planByMail = false
end

ns.OnUpdate(function()
    if ns.ready then ns.RecordOwn() end
    ns.RefreshPlan()
end)

---------------------------------------------------------------------------------------------- progress

local f, lastCast = CreateFrame("Frame"), nil
ns.planEvents = f
f:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
f:SetScript("OnEvent", function(_, event, a, b, c)
    if not (IdiotStashDB and IdiotStashDB.plans) then return end
    if event == "PLAYER_ENTERING_WORLD" then
        if b or #IdiotStashDB.plans == 0 then return end  -- a /reload
        C_Timer.After(5, function()
            if ns.reminded then return end
            if IdiotStashDB.shopPlan == false then return end
            ns.reminded = true
            ns.RecordOwn()
            local text = ns.Reminder()
            if text then ns.Print(text) end
        end)
    elseif a == "player" and not ns.issecret(c) and not ns.issecret(b) and b ~= lastCast then
        local p = ns.PlanFor(c)                           -- a recipe's id is the spell that crafts it
        if not p then return end
        lastCast = b
        p.made = p.made + 1
        if p.made >= p.want then
            if IdiotStashDB.shopPlan ~= false then ns.Print(("plan finished: %d x %s."):format(p.want, p.name)) end
            ns.EndPlan(p)
        end
        ns.NotifySoon()
    end
end)
