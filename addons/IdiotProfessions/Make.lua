-- Buy it, or have one of your characters make it: one answer for every shopping list (Plan.lua, Guide.lua, Recipe.lua).
-- For a material it lists buying it, and each of your characters here who can make it, with what that costs all the way
-- down: the bars from the ore, the ore bought or already owned. The cheapest is taken until the player clicks another:
-- IdiotStashDB.makeOrBuy = { [itemID] = "buy" or the GUID of who makes it }
--
-- Who can make what is what the game told when that character's profession window was last open (chars[GUID].known,
-- Route.lua). Until then only skill is known: shown as an option, but never taken by itself.
local _, ns = ...

local DEEP = 5
local WORTH = 0.95       -- making it is mail and time: it has to cost this much of buying it, or less
local SHOWN = 3          -- characters listed for one material
local by                 -- by[itemID] = { { r = recipe, line }, ... }

---------------------------------------------------------------------------------------------- who can make it

local function Recipes(item)
    if not by then
        by = {}
        for line in pairs(ns.SkillData) do
            for _, r in ipairs(ns.RecipesOf(line)) do
                if r.item then
                    by[r.item] = by[r.item] or {}
                    table.insert(by[r.item], { r = r, line = line })
                end
            end
        end
    end
    return by[item] or {}
end

-- Every recipe that makes an item, in whatever profession
function ns.RecipesFor(item)
    local out = {}
    for i, x in ipairs(Recipes(item)) do out[i] = x.r end
    return out
end

-- true: knows it, "maybe": has the skill for what a trainer teaches, but its window wasn't opened yet
local function Can(ctx, guid, c, line, r)
    local rank
    if guid == ctx.me then
        if ctx.world.Known(r.id) then return true end
        if ns.KnowsRecipes(line) then return false end
        rank = select(2, ns.Skill(line))
    else
        local l = c.leveling and c.leveling[line]
        if c.leveling and not l then return false end      -- gave the profession up
        local known = c.known and c.known[line]
        if known then return known[r.id] or false end
        rank = l and l.rank
    end
    local _, skill, book, _, ways = ns.RecipeFacts(r.id)
    if not rank or not ways or rank < (skill or 1) then return false end
    if ways == "" and not book then return true end        -- comes with the profession
    return ways:find("t") and "maybe" or false
end

local function Bound(item)
    local bind = C_Item.GetItemInfo and select(14, C_Item.GetItemInfo(item))
    return bind == 1 or bind == 4
end

-- { { guid, name, r, line, sure }, ... }; not what can only be made once in a few days
local function Makers(ctx, item)
    if ctx.makers[item] then return ctx.makers[item] end
    local out, realm, faction = {}, GetRealmName(), (UnitFactionGroup("player"))
    for _, x in ipairs(Recipes(item)) do
        if not ctx.world.Waits(x.r.id) and not (ns.AvoidsCamp() and ns.StationOf(x.r.id)) then
            for guid, c in pairs(IdiotStashDB.chars) do
                local can = c.realm == realm and c.faction == faction and (guid == ctx.owner or not Bound(item))
                    and Can(ctx, guid, c, x.line, x.r)
                if can then out[#out + 1] = { guid = guid, name = c.name or "?", r = x.r, line = x.line, sure = can == true } end
            end
        end
    end
    ctx.makers[item] = out
    return out
end

-- For Idiot Leveling, which says where a quest's items come from: who of your characters can make it and with what.
-- { mine, names = {...}, maybe = {...}, line = the profession, skill }, or nil if no profession makes it
local LINES = { [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [185] = "Cooking",
                [186] = "Mining", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting" }
function ns.WhoMakes(item)
    local recipes, me = Recipes(item), UnitGUID("player")
    if #recipes == 0 or not IdiotStashDB then return nil end
    local out, had, ctx = { names = {}, maybe = {} }, {}, { me = me, world = ns.NewWorld() }
    local realm, faction = GetRealmName(), (UnitFactionGroup("player"))
    for _, x in ipairs(recipes) do
        local skill = select(2, ns.RecipeFacts(x.r.id))
        local better = not out.line or skill and out.skill and skill < out.skill
        for guid, c in pairs(IdiotStashDB.chars) do
            local can = c.realm == realm and c.faction == faction and (guid == me or not Bound(item)) and Can(ctx, guid, c, x.line, x.r)
            if can then
                if can == true and guid == me then out.mine = true end
                local key = tostring(can) .. guid
                if not had[key] then had[key] = true; table.insert(can == true and out.names or out.maybe, c.name or "?") end
            end
        end
        if better then out.line, out.skill = LINES[x.line], skill end
    end
    table.sort(out.names)
    table.sort(out.maybe)
    return out
end
if IdiotSuiteButton then IdiotSuiteButton.makers = ns.WhoMakes end

---------------------------------------------------------------------------------------------- what it costs

-- One calculation. left(item): how many all your characters still have to spare; owner: who it's for, and makes it
-- rather than another if it costs the same
function ns.MakeContext(left, owner)
    return { left = left, owner = owner, me = UnitGUID("player"), world = ns.NewWorld(), makers = {} }
end

-- Works on a copy of st = { used = what you have, raw = what is bought }, so that one option doesn't use up another's
local function Copy(st)
    local c = { used = {}, raw = {} }
    for k, t in pairs(st) do for i, n in pairs(t) do c[k][i] = n end end
    return c
end

local Ways
-- What n of an item cost with everything you have; nil if something has no price. And st with what that takes
local function Cost(ctx, item, n, st, depth, seen)
    local use = math.min(math.max(ctx.left(item) - (st.used[item] or 0), 0), n)
    if use > 0 then
        st = Copy(st)
        st.used[item] = (st.used[item] or 0) + use
        n = n - use
    end
    if n <= 0 then return 0, st end
    local pick = Ways(ctx, item, n, st, depth, seen).pick
    return pick.cost, pick.st
end

-- { options = { { buy = true, cost, vendor }, { guid, name, r, crafts, sure, cost, raw, used }, ... }, pick, auto }
function Ways(ctx, item, n, st, depth, seen)
    local price, buy = ns.Price(item), { buy = true, st = Copy(st) }
    buy.cost = price and price * n
    buy.st.raw[item] = (buy.st.raw[item] or 0) + n
    local out, tried, makers = { options = { buy } }, {}, {}
    for _, m in ipairs(depth < DEEP and not seen[item] and Makers(ctx, item) or {}) do
        local t = tried[m.r]
        if t == nil then
            t = { crafts = math.ceil(n / m.r.makes), cost = 0, st = st }
            seen[item] = true
            for _, x in ipairs(m.r.mats) do
                if seen[x.id] then t = false break end      -- would be made from itself
                local cost
                cost, t.st = Cost(ctx, x.id, x.need * t.crafts, t.st, depth + 1, seen)
                t.cost = t.cost and cost and t.cost + cost
            end
            seen[item] = nil
            tried[m.r] = t
        end
        if t then
            makers[#makers + 1] = { guid = m.guid, name = m.name, r = m.r, line = m.line, sure = m.sure,
                                    crafts = t.crafts, cost = t.cost, st = t.st }
        end
    end
    table.sort(makers, function(a, b)
        if a.sure ~= b.sure then return a.sure end
        if a.cost ~= b.cost then return a.cost ~= nil and (b.cost == nil or a.cost < b.cost) end
        if (a.guid == ctx.owner) ~= (b.guid == ctx.owner) then return a.guid == ctx.owner end
        if a.name ~= b.name then return a.name < b.name end
        return a.r.id < b.r.id
    end)
    local first, had = makers[1], {}
    out.auto = first and first.sure and (not buy.cost or first.cost and first.cost <= buy.cost * WORTH) and first or buy
    local want = IdiotStashDB.makeOrBuy and IdiotStashDB.makeOrBuy[item]
    out.pick = want == "buy" and buy or nil
    for _, m in ipairs(makers) do
        if not had[m.guid] then                             -- a character's cheapest way
            had[m.guid] = true
            if m.guid == want then out.pick = m end
            if #out.options <= SHOWN or m.guid == want then out.options[#out.options + 1] = m end
        end
    end
    out.pick = out.pick or out.auto                         -- who was chosen may not be able to any more
    return out
end

-- The choice for n of an item that nobody has: as Ways, with the item's id and n
function ns.MakeOrBuy(ctx, item, n)
    local w = Ways(ctx, item, n, { used = {}, raw = {} }, 0, {})
    w.id, w.n = item, n
    return w
end

-- From now on, this is how an item is come by, on every list. The cheapest one again: nothing is kept.
function ns.Choose(item, option, auto)
    IdiotStashDB.makeOrBuy = IdiotStashDB.makeOrBuy or {}
    IdiotStashDB.makeOrBuy[item] = option ~= auto and (option.buy and "buy" or option.guid) or nil
    ns.RefreshPlan()
    ns.RefreshGuide()
    ns.RefreshRecipe()
    for _, fn in ipairs(ns.choiceListeners) do pcall(fn) end
end
ns.choiceListeners = {}

-- A whole list, { { id, n }, ... } that nobody has, down to what is really bought:
-- { buy = { [itemID] = n }, used = { [itemID] = n } of what you have, saved = copper less than buying it all, choices = { what MakeOrBuy gives, with depth and parent = the item it is for, ... }, steps = { { id, n, guid, name, mats = { { id, n } } }, ... } }
-- The steps are in the order to do them.
function ns.MakeList(wants, left)
    local used, chosen, steps = {}, {}, {}
    local out = { buy = {}, used = used, choices = {}, steps = {}, saved = 0 }
    local ctx = ns.MakeContext(function(item) return left(item) - (used[item] or 0) end, UnitGUID("player"))
    local need, path, parent = {}, {}, {}
    for _, w in ipairs(wants) do need[w.id] = (need[w.id] or 0) + w.n end
    for depth = 0, DEEP do
        local ids, after = {}, {}
        for id in pairs(need) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local n = math.ceil(need[id] - 0.001)
            if depth > 0 then
                local use = math.min(math.max(ctx.left(id), 0), n)
                used[id], n = (used[id] or 0) + use, n - use
            end
            local c = n > 0 and ns.MakeOrBuy(ctx, id, n + (chosen[id] and chosen[id].n or 0))
            if c and chosen[id] then                       -- needed once more further down: one choice for all of it
                for _, o in ipairs(c.options) do
                    if o.buy == chosen[id].pick.buy and o.guid == chosen[id].pick.guid then c.pick = o end
                end
                for k, v in pairs(c) do chosen[id][k] = v end
            elseif c then
                chosen[id] = c
                c.depth, c.parent = depth, depth > 0 and parent[id] or nil
                if #c.options > 1 then out.choices[#out.choices + 1] = c end
                local buy = depth == 0 and c.options[1].cost
                if buy and c.pick.cost then out.saved = out.saved + buy - c.pick.cost end
            end
            local m = c and depth < DEEP and not (path[id] and path[id][id]) and not c.pick.buy and c.pick
            if m then
                local s = steps[id] or { id = id, n = 0, guid = m.guid, name = m.name, r = m.r, by = {}, mats = {} }
                steps[id] = s
                s.n, s.depth = s.n + n, depth
                for _, x in ipairs(m.r.mats) do
                    local take = x.need * math.ceil(n / m.r.makes)
                    after[x.id] = (after[x.id] or 0) + take
                    path[x.id], parent[x.id] = path[x.id] or {}, parent[x.id] or id
                    path[x.id][id] = true
                    for above in pairs(path[id] or {}) do path[x.id][above] = true end
                    if not s.by[x.id] then
                        s.by[x.id] = { id = x.id, n = 0 }
                        s.mats[#s.mats + 1] = s.by[x.id]
                    end
                    s.by[x.id].n = s.by[x.id].n + take
                end
            elseif n > 0 then
                out.buy[id] = (out.buy[id] or 0) + n
            end
        end
        need = after
    end
    for _, s in pairs(steps) do out.steps[#out.steps + 1] = s end
    table.sort(out.steps, function(a, b)
        if a.depth ~= b.depth then return a.depth > b.depth end
        return a.id < b.id
    end)
    return out
end

---------------------------------------------------------------------------------------------- in words

local function Names(list)
    local out = {}
    for id, n in pairs(list) do out[#out + 1] = { n = n, name = ns.ItemName(id) } end
    table.sort(out, function(a, b) return a.name < b.name end)
    for i, x in ipairs(out) do out[i] = x.n .. " " .. x.name end
    return #out > 0 and table.concat(out, ", ") or nil
end

-- A step of MakeList: "Dorn makes", "from 10 Copper Bar, 10 Tin Bar"
function ns.MakeText(m)
    local mats = {}
    for _, x in ipairs(m.mats) do mats[x.id] = x.n end
    return m.guid == UnitGUID("player") and "You make" or m.name .. " makes", "from " .. (Names(mats) or "?")
end

-- Who makes the item of a choice, { guid, name, r }: the one in use, else you, else the first who can; nil if nobody
function ns.MakerOf(c)
    if c.pick.r then return c.pick end
    for _, o in ipairs(c.options) do if o.guid == UnitGUID("player") then return o end end
    return c.options[2]
end

function ns.IsMine(to) return to ~= nil and to.guid == UnitGUID("player") end

-- A click on something that is made: to the recipe, or who makes it if that's another character
function ns.GoTo(to, item)
    if not to then return end
    if ns.IsMine(to) then return ns.ShowRecipe(to.r.id) end
    ns.Print(("%s makes %s. Log in to that character for the recipe."):format(to.name, item))
end

-- "Dorn makes it", and what that takes: "Buy 25 Copper Ore. You have 10 Tin Ore."
function ns.WayText(o)
    if o.buy then
        local vendor = ns.VendorText(ns.Sellers(o.item))
        return "Buy it", vendor and "Vendor: " .. vendor or nil
    end
    local raw, used, lines = Names(o.st.raw), Names(o.st.used), {}
    if raw then lines[1] = "Buy " .. raw .. "." end
    if used then lines[#lines + 1] = "You have " .. used .. "." end
    if not o.sure then lines[#lines + 1] = "Not sure they learned it: open that profession there once." end
    return o.guid == UnitGUID("player") and "Make it yourself" or o.name .. " makes it", table.concat(lines, " ")
end

---------------------------------------------------------------------------------------------- to click

local LINE = 15
-- The options of one choice below each other on a row; the one in use is filled in. options:Set(choice, x, y, width)
-- returns how high they are, Set() hides them.
function ns.OptionList(parent)
    local S, list = IdiotSuiteStyle, { lines = {} }
    local function Line(i)
        local b = list.lines[i]
        if b then return b end
        b = CreateFrame("Button", nil, parent)
        b.over = S.Fill(b, S.color.hover)
        b.over:SetAllPoints()
        b.over:Hide()
        b.box = S.Box(CreateFrame("Frame", nil, b), S.color.well, S.color.box)
        b.box:SetSize(11, 11)
        b.box:SetPoint("TOPLEFT", 3, -4)
        b.dot = S.Fill(b.box, S.color.accent, "ARTWORK")
        b.dot:SetPoint("TOPLEFT", 3, -3)
        b.dot:SetPoint("BOTTOMRIGHT", -3, 3)
        b.cost = S.Text(b, "small", S.color.white)
        b.cost:SetPoint("TOPRIGHT", -3, -3)
        b.name = S.Text(b)
        b.name:SetPoint("TOPLEFT", 20, -3)
        b.name:SetPoint("TOPRIGHT", b.cost, "TOPLEFT", -6, 0)
        b.name:SetWordWrap(false)
        b.more = S.Text(b, "small", S.color.dim)
        b.more:SetPoint("TOPLEFT", 20, -3 - LINE)
        function b:Hover(on) self.over:SetShown(on) end
        S.Tip(b, "Buy it or make it", "Click to come by it this way. Every shopping list follows, for all your characters.\n"
            .. "Left alone, the cheapest is taken. What you already have counts as free.")
        b:SetScript("OnClick", function(self)
            ns.Choose(list.choice.id, self.option, list.choice.auto)
        end)
        list.lines[i] = b
        return b
    end
    function list:Set(c, x, y, wide)
        self.choice = c
        local top = y or 0
        for i, o in ipairs(c and c.options or {}) do
            local b = Line(i)
            o.item, b.option = c.id, o
            local name, more = ns.WayText(o)
            b.name:SetText((o == c.pick and S.text.white or S.text.dim) .. name .. "|r")
            b.cost:SetText(o.cost == 0 and S.text.good .. "free|r" or o.cost and ns.Money(o.cost) or S.text.dim .. "no price|r")
            b.more:SetWidth(wide - 24)
            b.more:SetText(more or "")
            b.more:SetShown(more ~= nil)
            b.dot:SetShown(o == c.pick)
            local h = LINE + 4 + (more and b.more:GetStringHeight() + 3 or 0)
            b:SetSize(wide, h)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -top)
            b:Show()
            top = top + h
        end
        for i = #(c and c.options or {}) + 1, #self.lines do self.lines[i]:Hide() end
        return top - (y or 0)
    end
    return list
end

---------------------------------------------------------------------------------------------- for Idiot Leveling's lists

-- List(wants, keep): as MakeList, keep = { [itemID] = n } of what you have that is spoken for; nil while it can't say
if IdiotSuiteButton then
    IdiotSuiteButton.buyOrMake = {
        List = function(wants, keep)
            if not ns.ready or not IdiotStashDB.chars[UnitGUID("player")] then return nil end
            local world, taken = ns.NewWorld(), {}
            for id, n in pairs(keep) do taken[id] = n end
            for _, p in ipairs(IdiotStashDB.plans) do
                for _, m in ipairs(p.mats) do taken[m.id] = (taken[m.id] or 0) + ns.PlanNeed(p, m) end
            end
            return ns.MakeList(wants, function(id) return world.Left(id) - (taken[id] or 0) end)
        end,
        IsVendor = function(id) return #ns.Sellers(id) > 0 end,
        Price = ns.Price, Name = ns.ItemName, OptionList = ns.OptionList, MakerOf = ns.MakerOf, IsMine = ns.IsMine,
        GoTo = ns.GoTo, MakeText = ns.MakeText, listeners = ns.choiceListeners,
    }
end
