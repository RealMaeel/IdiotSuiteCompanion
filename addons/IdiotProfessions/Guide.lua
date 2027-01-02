-- The leveling guide: a profession's whole route to 300, step by step, beside the profession window or on its own.
-- Guide() works out what to show, the rest only draws it.
local _, ns = ...

local W, TALL, PAD, ICON = 300, 540, 12, 28
local ITEMS = 4          -- materials named in one line before "+2 more"
local SKILL = { [0] = "orange", "yellow", "green", "gray" }

local function Say(color, text) return IdiotSuiteStyle.text[color] .. text .. "|r" end

---------------------------------------------------------------------------------------------- what to show

-- Two units at most: "83g 15s", "5s", "50c"
local function Money(copper)
    copper = math.floor(copper + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local out = {}
    if g > 0 then out[1] = g .. "g" end
    if s > 0 then out[#out + 1] = s .. "s" end
    if c > 0 and g == 0 or #out == 0 then out[#out + 1] = c .. "c" end
    return table.concat(out, " ")
end

local function Time(secs)
    local m = math.max(math.floor(secs / 60 + 0.5), 1)
    return m < 60 and m .. " min" or ("%d h %d min"):format(math.floor(m / 60), m % 60)
end

local function Items(list, most)
    most = most or ITEMS
    local out = {}
    for item, n in pairs(list) do out[#out + 1] = { n = math.ceil(n - 0.001), name = ns.ItemName(item) } end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name < b.name
    end)
    local text = {}
    for i = 1, math.min(#out, most) do text[i] = out[i].n .. " " .. out[i].name end
    return table.concat(text, ", ") .. (#out > most and (" +%d more"):format(#out - most) or "")
end

local function LearnText(s)
    local l = s.learn
    local spots, kind = ns.WhereTo(s.id)
    local place = spots[1] and ns.VendorText(spots) or nil
    if l.how == "have" then return "read the recipe one of your characters has" end
    if l.how == "buy" then return "recipe from the auction house, " .. Money(l.fee)
        .. ((l.days or 0) > 1 and (", seen %d days ago"):format(l.days) or "") end
    if l.how == "trainer" then
        return (kind == "trainer" and place or "any trainer") .. ", " .. Money(l.fee)
    end
    return (place or "sold by a vendor") .. (l.fee and ", " .. Money(l.fee) or "")
end

ns.LearnText = LearnText

-- "~": part of it is a guess, as the auction house or vendor price isn't known yet
local function CostText(s, saved)
    local cost = s.cost - saved
    if cost < 1 then return Say("good", "free") end
    return s.guess > 0 and Say("dim", "~" .. Money(cost)) or Say("white", Money(cost))
end

-- What your characters still have beside what the route and the shopping plans use: a function, as Make.lua wants it
local function Spare(steps)
    local taken, world = {}, ns.NewWorld()
    local function Take(list) for item, n in pairs(list) do taken[item] = (taken[item] or 0) + n end end
    for _, s in ipairs(steps) do
        if s.id then
            Take(s.own)
            for _, items in pairs(s.mail) do Take(items) end
        end
    end
    for _, p in ipairs(IdiotStashDB.plans or {}) do
        for _, m in ipairs(p.mats) do Take({ [m.id] = ns.PlanNeed(p, m) }) end
    end
    return function(item) return world.Left(item) - (taken[item] or 0) end, Take
end

local function Wants(buy)
    local out = {}
    for item, n in pairs(buy) do out[#out + 1] = { id = item, n = math.ceil(n - 0.001) } end
    return out
end

-- made: what the step buys after what your characters make for it (Make.lua)
local function StepEntry(s, first, made)
    local r = s.recipe
    local e = { kind = "step", key = s.id .. ":" .. s.from, step = s, first = first, name = ns.RecipeName(s.id), item = r.item,
                cost = CostText(s, made.saved), buy = made.buy, made = made.steps, color = ns.SkillColor(r, s.from), crafts = math.ceil(s.crafts - 0.001), details = {} }
    e.range = ("%d to %d, about %d %s"):format(s.from, s.to, e.crafts, e.crafts == 1 and "craft" or "crafts")
    local function Line(color, label, text) e.details[#e.details + 1] = Say(color, label .. ":") .. " " .. Say("white", text) end
    if s.learn then Line("need", "Learn first", LearnText(s)) end
    table.sort(s.parts, function(a, b) return a.id < b.id end)
    for _, p in ipairs(s.parts) do
        Line("need", "Learn too", ns.RecipeName(p.id) .. ", " .. LearnText({ id = p.id, learn = { how = "trainer", fee = p.fee } }))
    end
    if s.station then
        local skill = ns.StationSkill(s.station)
        Line("need", "At a campfire", ns.ItemName(s.station) .. ", stands for 15 min"
            .. (s.from < skill and (". Placing one takes skill %d, so someone else has to"):format(skill) or ""))
    end
    local names = {}
    for name in pairs(s.mail) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do Line("accent", "Mail from " .. name, Items(s.mail[name])) end
    if next(s.own) then Line("good", "You have", Items(s.own)) end
    if next(e.buy) then Line("need", "Get", Items(e.buy)) end
    for _, m in ipairs(e.made) do
        local who, what = ns.MakeText(m)
        Line("accent", who, ("%d %s, %s"):format(m.n, ns.ItemName(m.id), what))
    end
    if next(s.make) then Line("dim", "Make", Items(s.make)) end
    if s.back >= 1 then Line("good", "A vendor pays", "about " .. Money(s.back) .. " for what you made") end
    if ns.KnowsTimes(ns.RecipeFacts(s.id)) then Line("dim", "Crafting time", "about " .. Time(s.secs)) end
    local made, points, color = ns.Results(r, s.from)
    if made then
        Line("dim", "Your results", ("%d %s from %d %s while %s"):format(points, points == 1 and "point" or "points",
            made, made == 1 and "craft" or "crafts", color))
    end
    return e
end

-- Everything the guide says about a profession; nil if you don't have it
function ns.Guide(line)
    local name, rank, cap = ns.Skill(line)
    if not name then return nil end
    local g = { line = line, name = name, rank = rank, cap = cap, entries = {} }
    local tier = ns.NextTier(line)
    local level = UnitLevel("player")
    if tier then
        g.tick = tier.skill < cap and tier.skill or nil
        if rank >= tier.skill then
            local lines = ns.TierLines(line)
            g.notice = { can = level >= tier.level, text = table.concat(lines, "\n", 2) }
            g.notice.title = g.notice.can and ("You can learn %s now"):format(tier.name)
                or ("%s needs level %d, you are %d"):format(tier.name, tier.level, level)
            if g.notice.can and tier.cost then g.notice.title = g.notice.title .. ", " .. Money(tier.cost) end
        end
    end
    if not ns.HasRoute(line) then
        g.summary = "Leveled by gathering, not crafting."
        return g
    end
    if rank >= 300 then
        g.summary = "Nothing left to level."
        return g
    end
    local steps, working = ns.RouteNow(line, rank, cap)
    if not steps then
        g.summary, g.working = "Comparing every recipe you can get...", true
        return g
    end
    local first, saved, left, Take = true, 0, Spare(steps)
    for _, s in ipairs(steps) do
        if s.id then
            local made = ns.MakeList(Wants(s.buy), left)
            Take(made.used)
            saved = saved + made.saved
            g.entries[#g.entries + 1] = StepEntry(s, first, made)
            first = false
        elseif s.tier then
            local t = s.tier
            local text = "skill " .. t.skill .. (t.level > 0 and ", level " .. t.level or "") .. (t.cost and ", " .. Money(t.cost) or "")
            g.entries[#g.entries + 1] = { kind = "tier", name = ("Learn %s by %d"):format(t.name, s.at), range = text,
                                          short = level < t.level }
        else
            g.entries[#g.entries + 1] = { kind = "gap", name = ("%d to %d: no recipe you can get"):format(s.from, s.to),
                                          range = "Drops can fill this. They aren't counted until you know them." }
        end
    end
    local cost, crafts, guess, gap, back, secs = ns.RouteTotal(steps)
    cost = math.max(cost - saved, 0)
    g.camp = ns.HasStations(line)
    g.steps, g.timed = steps, ns.KnowsTimes(line)
    g.summary = ("To 300: %s, about %d crafts%s."):format(cost < 1 and "free" or (guess > 0 and "~" or "") .. Money(cost), crafts,
        g.timed and ", " .. Time(secs) or "")
    if back >= 1 then g.summary = g.summary .. (" Vendors give back about %s."):format(Money(back)) end
    if guess > 0 then g.summary = g.summary .. " ~ is a guess: no price seen yet." end
    if gap > 0 then g.summary = g.summary .. (" %d points have no recipe."):format(gap)
        .. (g.camp and ns.AvoidsCamp() and " Allowing campfire items may help." or "") end
    local learned = ns.CraftsSeen()
    if learned > 0 then
        g.summary = g.summary .. (" Learned from %d of your crafts."):format(learned)
    end
    if rank > 1 and not ns.KnowsRecipes(line) then
        g.summary = Say("need", ("Open your %s window once: until then it can't tell which recipes you know."):format(name))
    end
    if working then g.summary = g.summary .. Say("dim", " Updating...") end
    if not (Auctionator and Auctionator.API) then g.summary = "Install Auctionator for prices. Without it every cost is a guess." end
    return g
end

-- Shows a recipe in the game's profession window, opening that first if it's closed. False while fighting
function ns.ShowRecipe(id)
    if InCombatLockdown and InCombatLockdown() or not C_TradeSkillUI.OpenRecipe then return false end
    C_TradeSkillUI.OpenRecipe(id)
    return true
end

-- The next thing to do for a profession in one line, the details for a tooltip, and the recipe to show for it if you know
-- it; nil if you don't have the profession
function ns.NextStep(line)
    local g = ns.Guide(line)
    if not g then return nil end
    local e = g.entries[1]
    if g.notice and g.rank >= g.cap then
        return Say("gold", g.name .. ": ") .. g.notice.title, g.notice.text
    elseif g.working then
        return Say("gold", g.name .. ": ") .. g.summary, g.summary
    elseif not e then
        local t = ns.NextTier(line)
        return Say("gold", g.name .. ": ") .. (t and ("next tier, %s, at skill %d"):format(t.name, t.skill) or g.summary), g.summary
    elseif e.kind ~= "step" then
        return Say("gold", g.name .. ": ") .. e.name, e.range
    end
    local s, todo = e.step, {}
    if s.learn then todo[1] = Say("need", "learn it first") end
    if next(e.buy) then todo[#todo + 1] = Say("need", "missing ") .. Items(e.buy, 2) end
    if e.made[1] then todo[#todo + 1] = Say("accent", (ns.MakeText(e.made[1])) .. " ") .. e.made[1].n .. " " .. ns.ItemName(e.made[1].id) end
    local names = {}
    for name in pairs(s.mail) do names[#names + 1] = name end
    table.sort(names)
    if #names > 0 then todo[#todo + 1] = Say("accent", "mail from ") .. table.concat(names, ", ") end
    if #todo == 0 then todo[1] = Say("good", "you have everything") end
    return Say("gold", "Next: ") .. ("%d x %s, %d to %d.  "):format(e.crafts, e.name, s.from, s.to) .. table.concat(todo, ", "),
        ("%s\n%s\n%s\n\n%s"):format(e.name, e.range, table.concat(e.details, "\n"),
            s.learn and "Click for where to learn it." or "Click to show this recipe."), not s.learn and s.id or nil
end

-- Your professions that can be shown, by name: { { line, name }, ... }
function ns.MyProfessions()
    local out = {}
    for line in pairs(ns.Tiers) do
        local name = ns.Skill(line)
        if name then out[#out + 1] = { line = line, name = name } end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

-- What to buy for a step: "20 Linen", "10 Fine Thread (vendor)", and what the auction house is needed for
local function Shop(e)
    local lines, auction = {}, {}
    for item, n in pairs(e.buy) do
        n = math.ceil(n - 0.001)
        local vendor = #ns.Sellers(item) > 0
        lines[#lines + 1] = { n = n, name = ns.ItemName(item), vendor = vendor }
        if not vendor then auction[#auction + 1] = { name = ns.ItemName(item), n = n } end
    end
    local function ByName(a, b) return a.name < b.name end
    table.sort(lines, ByName)
    table.sort(auction, ByName)
    return lines, auction
end

-- Makes (or replaces) an Auctionator shopping list; false if Auctionator can't
local function SendList(name, items)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.CreateShoppingList or not api.ConvertToSearchString or #items == 0 then return false end
    return (pcall(function()
        local terms = {}
        for i, m in ipairs(items) do
            terms[i] = api.ConvertToSearchString("IdiotStash", { searchString = m.name, isExact = true, categoryKey = "", quantity = m.n })
        end
        api.CreateShoppingList("IdiotStash", name, terms)
    end))
end

ns.SendList = SendList

-- The whole shopping list as rows, with what your characters can make to choose from, and what to say above it. whole: to 300, else to what you can reach now
local function ShopEntries(g, whole)
    local to = whole and 300 or g.cap
    local list, fees = ns.RouteList(g.steps, to)
    local out, auction, sum, unknown = {}, {}, 0, false
    -- what one of your characters can make is made or bought, as chosen
    local wants, had, rows = {}, {}, {}
    for _, b in ipairs(list) do
        if b.recipe then rows[#rows + 1] = b else wants[#wants + 1], had[b.id] = b, b end
    end
    local made = ns.MakeList(wants, (Spare(g.steps)))
    for id, n in pairs(made.buy) do
        local price, sellers = ns.Price(id), ns.Sellers(id)
        rows[#rows + 1] = { id = id, n = n, name = ns.ItemName(id), price = price and price * n, days = had[id] and had[id].days,
                            vendor = #sellers > 0 and (ns.VendorText(sellers) or "a vendor") or nil }
    end
    table.sort(rows, function(a, b)
        if (a.vendor == nil) ~= (b.vendor == nil) then return a.vendor == nil end
        if a.recipe ~= b.recipe then return a.recipe == true end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    local function Head(name, range) out[#out + 1] = { kind = "head", name = Say("gold", name), range = range } end
    if #made.choices > 0 then
        Head("Buy it or make it", "Click what you want. Left alone, the cheapest.")
        for _, c in ipairs(made.choices) do
            out[#out + 1] = { kind = "choice", item = c.id, name = c.n .. " " .. ns.ItemName(c.id), choice = c, range = "", to = ns.MakerOf(c) }
        end
        if #made.steps > 0 then
            Head("Your characters make", "In this order.")
            for _, m in ipairs(made.steps) do
                local who, what = ns.MakeText(m)
                out[#out + 1] = { kind = "make", item = m.id, name = m.n .. " " .. ns.ItemName(m.id), range = who .. " " .. what, to = m }
            end
        end
        if #rows > 0 then Head("Buy", "For all of it.") end
    end
    for _, b in ipairs(rows) do
        sum, unknown = sum + (b.price or 0), unknown or not b.price
        out[#out + 1] = { kind = "item", item = b.id, name = (b.n > 1 and b.n .. " " or "") .. b.name,
                          cost = b.price and Say("white", Money(b.price)) or Say("dim", "no price"),
                          range = b.vendor and "Vendor: " .. b.vendor
                              or "Auction house" .. ((b.days or 0) > 1 and (", seen %d days ago"):format(b.days) or "") }
        if not b.vendor then auction[#auction + 1] = { name = b.name, n = b.n } end
    end
    local text
    if #list == 0 then
        text = "Nothing: you and your characters have it all."
    else
        text = ("%s %s%s. You need a bit more or less, as skill-ups are partly luck."):format(unknown and "At least" or "About", Money(sum),
            fees > 0 and (", and %s for trainers"):format(Money(fees)) or "")
    end
    return out, auction, ("To buy for %d to %d"):format(g.rank, to), text, to
end

---------------------------------------------------------------------------------------------- drawing

local docked, free       -- the panel beside the profession window, and the guide as a window of its own
local open = {}          -- steps the player opened or closed: [key] = true or false
local Draw

-- The tooltip next to the guide's window, level with a row, on the side that has more room
local function Beside(win, row)
    GameTooltip:SetOwner(row, "ANCHOR_NONE")
    GameTooltip:ClearAllPoints()
    local left, right = win:GetLeft(), win:GetRight()
    local scale = win:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if left and right and left * scale > UIParent:GetWidth() - right * scale then
        GameTooltip:SetPoint("TOPRIGHT", row, "TOPLEFT", -8, 0)
    else
        GameTooltip:SetPoint("TOPLEFT", row, "TOPRIGHT", 22, 0)   -- past the scroll bar
    end
end

local function Row(win, i)
    local r = win.rows[i]
    if r then r:Show(); return r end
    local S = IdiotSuiteStyle
    r = S.Row(CreateFrame("Button", nil, win.scroll.child))
    S.Line(r, "BOTTOM")
    r.icon = S.Icon(r, ICON)
    r.icon:SetPoint("TOPLEFT", PAD, -8)
    r.cost = S.Text(r)
    r.cost:SetPoint("TOPRIGHT", -8, -8)
    r.cost:SetJustifyH("RIGHT")
    r.name = S.Text(r, "normal", S.color.white)
    r.name:SetWordWrap(false)
    r.mark = S.Diamond(r, 10)
    r.range = S.Text(r, "small", S.color.dim)
    r.detail = S.Text(r)
    r.detail:SetSpacing(3)
    r.options = ns.OptionList(r)
    r:SetScript("OnClick", function(self)
        local e = self.entry
        if e.kind ~= "step" then return ns.GoTo(e.to, e.to and ns.ItemName(e.item)) end
        -- a recipe you know: to that recipe, and the step opens. Clicked again, or one to learn: opens or closes the step
        local there = ns.recipe == e.step.id and ProfessionsFrame and ProfessionsFrame:IsVisible()
        if not e.step.learn and not there and ns.ShowRecipe(e.step.id) then open[e.key] = true else open[e.key] = not self.isOpen end
        Draw(win)
    end)
    r.go = S.Text(r, "small", S.color.accent)
    r.go:SetPoint("TOPRIGHT", -8, -25)
    function r:Over(on)
        local step = self.entry.kind == "step"
        self:Hover(on and (step or self.entry.to ~= nil))
        self.go:SetShown(step and (on or self.entry.first) or false)
    end
    r:SetScript("OnEnter", function(self) self:Over(true) end)
    r:SetScript("OnLeave", function(self) self:Over(false) end)
    -- the tooltip only comes up at the icon, and beside the window, so it never covers the steps
    r.icon:EnableMouse(true)
    r.icon:SetScript("OnMouseUp", function() r:GetScript("OnClick")(r) end)
    r.icon:SetScript("OnEnter", function()
        local self, e = r, r.entry
        self:Over(true)
        Beside(win, self)
        if e.item then GameTooltip:SetItemByID(e.item) else GameTooltip:SetSpellByID(e.step.id) end
        if e.kind == "step" then GameTooltip:AddLine(e.step.learn and "Click for where to learn it" or "Click to show this recipe", 0.6, 0.6, 0.6)
        elseif e.to then GameTooltip:AddLine(ns.IsMine(e.to) and "Click to show this recipe" or e.to.name .. " makes it", 0.6, 0.6, 0.6) end
        GameTooltip:Show()
    end)
    r.icon:SetScript("OnLeave", function() r:Over(false); GameTooltip:Hide() end)
    win.rows[i] = r
    return r
end

-- Draws one entry; returns its height
local function DrawRow(r, e, i, full)
    local step = e.kind == "step"
    local icon = step or e.item ~= nil
    local left = icon and PAD + ICON + 10 or PAD
    local wide = full - left - 8
    r.entry = e
    r.isOpen = step and (open[e.key] == nil and e.first or open[e.key]) or false
    if icon then r:Look(i, e.first) else r:LookGroup() end
    r.icon:SetShown(icon)
    r.mark:SetShown(step)
    r.cost:SetText(e.cost or ns.IsMine(e.to) and Say("accent", "Show recipe") or "")
    r.name:ClearAllPoints()
    r.name:SetPoint("TOPLEFT", left, -8)
    r.name:SetPoint("TOPRIGHT", r.cost, "TOPLEFT", -6, 0)
    r.name:SetText(e.short and Say("need", e.name) or e.name)
    r.range:ClearAllPoints()
    r.range:SetPoint("TOPLEFT", left + (step and 16 or 0), -25)
    r.go:SetText(step and (e.step.learn and "Where to learn" or "Show recipe") or "")
    r.go:SetShown(step and e.first or false)
    r.range:SetWidth(wide - (step and 16 + 76 or 0))
    r.range:SetText(e.range)
    if icon then
        if e.item then r.icon:SetItem(e.item)
        else r.icon:SetIcon(C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(e.step.id)) end
    end
    if step then
        r.mark:ClearAllPoints()
        r.mark:SetPoint("LEFT", r.range, "LEFT", -15, 0)
        r.mark:SetSkill(SKILL[e.color])
    end
    -- closed, a step still says that there's something to learn first
    local lines = r.isOpen and e.details or step and e.step.learn and { e.details[1] } or {}
    r.detail:ClearAllPoints()
    r.detail:SetPoint("TOPLEFT", r.range, "BOTTOMLEFT", step and -16 or 0, -5)
    r.detail:SetWidth(wide)
    r.detail:SetText(table.concat(lines, "\n"))
    local h = 25 + r.range:GetStringHeight() + (#lines > 0 and r.detail:GetStringHeight() + 5 or 0) + 8
    local options = r.options:Set(e.choice, left - 3, 24, wide + 3)
    if e.choice then h = 24 + options + 6 end
    h = math.max(h, icon and ICON + 16 or 0)
    r:SetHeight(h)
    return h
end

function Draw(win)
    local g = win.data
    local wide = IdiotSuiteStyle.Wide(win.body, W)
    local full = wide - 14
    win.bar:SetWidth(wide - 2 * PAD)
    win.summary:SetWidth(wide - 2 * PAD)
    win.notice:SetWidth(wide - 2 * PAD)
    win.shop:SetWidth(wide - 2 * PAD)
    win.name:SetText(g and g.name or "No profession yet")
    win.rank:SetText(g and ("%d / %d"):format(g.rank, g.cap) or "")
    win.icon:SetIcon(g and C_TradeSkillUI.GetTradeSkillTexture and C_TradeSkillUI.GetTradeSkillTexture(g.line))
    win.bar:Set(g and g.rank or 0, g and g.cap or 1, g and g.tick)
    win.summary:SetText(g and g.summary or "Learn a profession from a trainer and its route shows here.")
    local top = 66 + win.summary:GetStringHeight() + 8
    win.notice:SetShown(g and g.notice ~= nil or false)
    if g and g.notice then
        win.notice.title:SetText(g.notice.can and g.notice.title or Say("need", g.notice.title))
        win.notice.body:SetText(g.notice.text)
        win.notice:ClearAllPoints()
        win.notice:SetPoint("TOPLEFT", PAD, -top)
        local h = win.notice.title:GetStringHeight() + win.notice.body:GetStringHeight() + 18
        win.notice:SetHeight(h)
        top = top + h + 8
    end
    -- the steps or the shopping list, and what the route should save
    local listing = g and g.steps and win.view == "list" or false
    win.tabs:SetShown(g and g.steps ~= nil or false)
    win.tabs:Select(listing and "list" or "steps")
    win.camp:SetShown(g and g.steps and g.camp or false)
    win.goal:SetShown(g and g.timed or false)
    win.goal:SetText(ns.LevelFor() == "fast" and "Fastest" or "Cheapest")
    if g and g.steps then
        win.tabs:ClearAllPoints()
        win.tabs:SetPoint("TOPLEFT", PAD - 8, -top)
        win.goal:ClearAllPoints()
        win.goal:SetPoint("TOPRIGHT", -PAD, -top - 3)
        top = top + 28 + 6
        if g.camp then
            win.camp:ClearAllPoints()
            win.camp:SetPoint("TOPLEFT", PAD, -top)
            win.camp:SetChecked(ns.AvoidsCamp())
            top = top + 16 + 8
        end
    end
    local entries, y = g and g.entries or {}, 0
    win.now = nil
    for _, e in ipairs(entries) do if e.kind == "step" and e.first then win.now = e end end
    -- what to buy for the first step, before anything else
    local buy = not listing and win.now and next(win.now.buy) and win.now or nil
    win.shop:SetShown(buy ~= nil or listing)
    win.reach:SetShown(listing and g.cap < 300)
    if listing then
        local auction, title, text, to
        entries, auction, title, text, to = ShopEntries(g, win.whole or g.cap >= 300 or g.rank >= g.cap)
        win.shop.title:SetText(title)
        win.shop.body:SetText(text)
        win.shop.items, win.shop.key = auction, ("%s to %d"):format(g.name, to)
        win.reach:Select(to == 300 and "all" or "cap")
        win.reach.buttons[1].label:SetText("To " .. g.cap)
    elseif buy then
        local lines, auction = Shop(buy)
        local text = {}
        for i, m in ipairs(lines) do
            if i > 5 then text[i] = ("and %d more"):format(#lines - 5) break end
            text[i] = m.n .. " " .. m.name .. (m.vendor and Say("dim", "  vendor") or "")
        end
        for _, m in ipairs(buy.made) do
            text[#text + 1] = Say("accent", ("then %s %d %s"):format((ns.MakeText(m):gsub("^You", "you")), m.n, ns.ItemName(m.id)))
        end
        win.shop.title:SetText(("Buy first, for %s"):format(win.now.name))
        win.shop.body:SetText(table.concat(text, "\n"))
        win.shop.items, win.shop.key = auction, win.now.key
    end
    if buy or listing then
        local can = #win.shop.items > 0 and Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.CreateShoppingList
        win.shop.send:SetShown(can and true or false)
        win.shop.send:SetText(win.shop.sent == win.shop.key and "List made" or "Auctionator list")
        win.shop:ClearAllPoints()
        win.shop:SetPoint("TOPLEFT", PAD, -top)
        local h = win.shop.title:GetStringHeight() + win.shop.body:GetStringHeight() + ((can or win.reach:IsShown()) and 46 or 18)
        win.shop:SetHeight(h)
        top = top + h + 8
    end
    win.scroll:SetPoint("TOPLEFT", 1, -top)
    for i, e in ipairs(entries) do
        local r = Row(win, i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("RIGHT")
        y = y + DrawRow(r, e, i, full)
    end
    for i = #entries + 1, #win.rows do win.rows[i]:Hide() end
    win.scroll.child:SetHeight(math.max(y, 10))
    win.scroll:Fit()
    win.swap:SetShown(win == docked or #ns.MyProfessions() > 1)
    win.plan:SetShown(win.now ~= nil and IdiotStashDB.shopPlan ~= false)
end

local GOALS = { { "cheap", "Cheapest" }, { "fast", "Fastest" } }
local function GoalMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return ns.SetLevelFor(ns.LevelFor() == "fast" and "cheap" or "fast") end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        for _, goal in ipairs(GOALS) do
            root:CreateRadio(goal[2], function() return ns.LevelFor() == goal[1] end, function()
                ns.SetLevelFor(goal[1])
                return MenuResponse and MenuResponse.CloseAll
            end)
        end
    end)
end

-- The next of your professions, in the guide's own window
local function NextProfession()
    local list, at = ns.MyProfessions(), 0
    if #list == 0 then return end
    for i, p in ipairs(list) do if p.line == free.line then at = i end end
    free.chosen = list[at % #list + 1].line
    ns.RefreshGuide()
end

local function Build(parent)
    local S = IdiotSuiteStyle
    local win = S.Window({ name = parent and "IdiotStashGuidePanel" or "IdiotStashGuide", parent = parent, w = W, h = TALL,
                           title = "Leveling guide", footer = true, fixed = parent ~= nil,
                           min = not parent and { 290, 320 } or nil, sizes = ns.WindowSizes(), resized = function(f) Draw(f) end })
    win.rows = {}
    win.icon = S.Icon(win.body, ICON)
    win.icon:SetPoint("TOPLEFT", PAD, -8)
    win.name = S.Text(win.body, "large", S.color.white)
    win.name:SetPoint("LEFT", win.icon, "RIGHT", 10, 0)
    win.rank = S.Text(win.body, "normal", S.color.white)
    win.rank:SetPoint("RIGHT", win.body, "TOPRIGHT", -PAD, -22)
    win.bar = S.Progress(win.body, W - 2 * PAD, 10)
    win.bar:SetPoint("TOPLEFT", PAD, -46)
    win.summary = S.Text(win.body, "small", S.color.dim)
    win.summary:SetPoint("TOPLEFT", PAD, -66)
    win.summary:SetWidth(W - 2 * PAD)
    win.notice = S.Notice(win.body)
    win.notice:SetWidth(W - 2 * PAD)
    win.tabs = S.Picker(win.body, { { "steps", "Steps" }, { "list", "Shopping list" } }, function(key)
        win.view = key
        win.scroll.bar:SetValue(0)
        Draw(win)
    end, "tabs")
    win.goal = S.Button(win.body, "", 96, 22)
    win.goal.arrow = win.goal:CreateTexture(nil, "OVERLAY")
    win.goal.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
    win.goal.arrow:SetSize(12, 12)
    win.goal.arrow:SetPoint("RIGHT", -6, -3)
    win.goal:SetScript("OnClick", GoalMenu)
    S.Tip(win.goal, "What the route saves", "Cheapest: the least gold.\nFastest: the least time at the crafting bar, as long as a minute saved costs no more than about 10 gold (less at low skill). The shopping list follows.")
    win.camp = S.Check(win.body, "Avoid campfire items like looms")
    win.camp:SetScript("OnClick", function(self) ns.SetAvoidCamp(self:GetChecked() and true or false) end)
    S.Tip(win.camp, "Avoid campfire items", "Some recipes need a loom, a tanning rack or the like beside a campfire.\nTicked: the route leaves those recipes out.\nUnticked: it may use them, and the shopping list has the item if you don't own one.")
    win.shop = S.Notice(win.body)
    win.shop:SetBox(S.color.group, S.color.tick)
    win.shop.body:SetSpacing(2)
    win.shop.send = S.Button(win.shop, "Auctionator list", 120, 20)
    win.shop.send:SetPoint("BOTTOMLEFT", 10, 8)
    S.Tip(win.shop.send, "Auctionator list", "Makes a shopping list on Auctionator's Shopping tab. What a vendor sells isn't on it. Never buys anything.")
    win.shop.send:SetScript("OnClick", function()
        local name = "Idiot Professions: " .. (win.view == "list" and win.shop.key or win.data and win.data.name or "")
        if SendList(name, win.shop.items) then
            win.shop.sent = win.shop.key
            ns.Print(("saved \"%s\" on Auctionator's Shopping tab."):format(name))
        else
            ns.Print("Auctionator didn't take the list.")
        end
        Draw(win)
    end)
    win.reach = S.Picker(win.shop, { { "cap", "To 300" }, { "all", "To 300" } }, function(key)
        win.whole = key == "all"
        Draw(win)
    end, "switch")
    win.reach:SetPoint("BOTTOMRIGHT", -10, 8)
    win.scroll = S.Scroll(win.body)
    win.scroll:SetPoint("BOTTOMRIGHT", -13, 0)
    win.scroll.child:SetWidth(W - 14)

    win.swap = S.Button(win.footer, parent and "This recipe" or "Next profession", 110, 24)
    win.swap:SetPoint("LEFT", PAD, 0)
    win.plan = S.Button(win.footer, "Shopping plan", 120, 24, true)
    win.plan:SetPoint("RIGHT", -PAD, 0)
    S.Tip(win.plan, "Shopping plan", "What the first step needs, and what each of your characters should send.")
    win.plan:SetScript("OnClick", function()
        local e = win.now
        if not e then return end
        if not ns.PlanFor(e.step.id) then ns.StartPlan(e.step.id, e.crafts, e.name) end
        if ns.PlanFor(e.step.id) then
            ns.TogglePlan(true)
        else
            ns.Print("the game doesn't say what " .. e.name .. " needs yet. Open the profession once and try again.")
        end
        Draw(win)
    end)
    if parent then
        S.Tip(win.swap, "This recipe", "Back to the recipe chosen in the profession window.")
        win.swap:SetScript("OnClick", ns.CloseGuidePanel)
        win.close:SetScript("OnClick", ns.CloseGuidePanel)
        -- the profession window can be dragged while this is open
        win:SetScript("OnUpdate", function(self, elapsed)
            self.wait = (self.wait or 0) + elapsed
            if self.wait < 0.2 then return end
            self.wait = 0
            if not ns.Dock(self, W) then self:Hide() end
        end)
    else
        win.swap:SetScript("OnClick", NextProfession)
    end
    return win
end

local function Refresh(win, line)
    if not line or not ns.Skill(line) then
        line = nil
        for _, p in ipairs(ns.MyProfessions()) do
            if not line or ns.HasRoute(p.line) and not ns.HasRoute(line) then line = p.line end
        end
    end
    if line ~= win.line then win.scroll.bar:SetValue(0) end
    win.line, win.data = line, line and ns.Guide(line) or nil
    Draw(win)
end

-- The guide can be switched off as a part of the addon; what is saved stays
function ns.GuideOn() return IdiotStashDB.guide ~= false end

-- Works the route out again; in a fight it waits
function ns.RefreshGuide()
    if not ns.GuideOn() then
        ns.planning = false
        if docked then docked:Hide() end
        if free then free:Hide() end
        return
    end
    if InCombatLockdown and InCombatLockdown() then return end
    if docked and docked:IsVisible() then Refresh(docked, ns.OpenLine()) end
    if free and free:IsShown() then Refresh(free, free.chosen or free.line) end
end
ns.OnUpdate(function() ns.RefreshGuide() end)

-- Beside the profession window, in place of the recipe panel. False if there's no room
function ns.DockGuide(parent)
    docked = docked or Build(parent)
    ns.guidePanel = docked
    if not ns.Dock(docked, W) then
        docked:Hide()
        return false
    end
    docked:Show()
    Refresh(docked, ns.OpenLine())
    return true
end

function ns.CloseGuidePanel()
    ns.planning = false
    if docked then docked:Hide() end
    ns.RefreshRecipe()
    ns.RefreshStrip()
end

function ns.GuideShown() return (docked and docked:IsVisible() or free and free:IsShown()) and true or false end

-- From the profession window: beside it if there's room, else as a window of its own. Again closes it
function ns.OpenGuide(line)
    if docked and docked:IsVisible() then
        ns.CloseGuidePanel()
    elseif free and free:IsShown() then
        free:Hide()
    else
        local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
        if page and page:IsVisible() and ns.DockGuide(page) then
            ns.planning, ns.upgrading = true, false
            ns.RefreshRecipe()
        else
            ns.ToggleGuide()
            free.chosen = line
            Refresh(free, line)
        end
    end
    ns.RefreshStrip()
end

function ns.ToggleGuide()
    if not ns.GuideOn() then
        return IdiotSuiteButton.SayOff("The profession leveling guide")
    end
    free = free or Build()
    ns.guide = free
    free:SetShown(not free:IsShown())
    if free:IsShown() then Refresh(free, free.chosen or free.line) end
end
