-- What to craft for the next skill points, cheapest first. Everything you and your other characters already have counts
-- as free, so the order changes with what you own. The game itself says which recipes still give skill and how easily;
-- prices are Auctionator's. It looks only a few points ahead and is worked out again after every craft.
local _, ns = ...

local GREEN, AMBER, GRAY, TEAL = "|cff40d060", "|cffffb040", "|cff9a9a9a", "|cff33cc99"
local AHEAD, SHOWN, DEEP = 10, 5, 3
local CHANCE = { [0] = 1, [1] = 0.75, [2] = 0.25 }        -- orange, yellow, green: rough, the game doesn't tell
local known = {}                                          -- recipe -> its materials and schematic: they never change
local FRESH = 10                                          -- a recipe learned within this many points is orange

---------------------------------------------------------------------------------------------- what things cost

-- One calculation's view of the world: what there is, what it costs, who makes it
local function World(makers)
    local w = { stock = {}, mine = {}, price = {}, makers = makers }
    function w.Have(item)
        if not w.stock[item] then
            local bags, bank = ns.Mine(item)
            local n = bags + bank
            w.mine[item] = n
            for _, c in ipairs(ns.Others(item)) do n = n + c.total end
            w.stock[item] = n
        end
        return w.stock[item]
    end
    function w.Price(item)
        if w.price[item] == nil then w.price[item] = ns.Price(item) or false end
        return w.price[item] or nil
    end
    return w
end

local function Copy(t) local c = {}; for k, v in pairs(t) do c[k] = v end; return c end

-- Takes n of an item from what there is, then buys or makes the rest, whichever is cheaper. Fills used and buy;
-- returns the cost, and false if something in it has no known price.
local function Obtain(w, item, n, used, buy, depth)
    local take = math.min(math.max(w.Have(item) - (used[item] or 0), 0), n)
    if take > 0 then used[item] = (used[item] or 0) + take end
    n = n - take
    if n <= 0 then return 0, true end
    local price, maker = w.Price(item), w.makers[item]
    local cost, known = price and price * n or 0, price ~= nil
    if maker and depth < DEEP then
        local u, b, sum, all = Copy(used), Copy(buy), 0, true
        local crafts = math.ceil(n / maker.makes)
        for _, m in ipairs(maker.materials) do
            local c, k = Obtain(w, m.id, m.need * crafts, u, b, depth + 1)
            sum, all = sum + c, all and k
        end
        if all and (not known or sum < cost) then
            for k, v in pairs(u) do used[k] = v end
            for k, v in pairs(b) do buy[k] = v end
            return sum, true
        end
    end
    buy[item] = (buy[item] or 0) + n
    return cost, known
end

---------------------------------------------------------------------------------------------- the ranking

-- What learning it costs and how; nil if there is no telling (a drop nobody sells)
local function Learning(w, spell, rank)
    local _, skill, item, tradable, ways, fee = ns.RecipeFacts(spell)
    if not skill or skill > rank then return nil end
    if item then
        if tradable and w.Have(item) > 0 then return 0, "you have the recipe" end
        local price = w.Price(item)
        if price then return price, "buy the recipe, " .. ns.Money(price) end
    end
    if ways:find("t") and fee then return fee, "trainer, " .. ns.Money(fee) end
    return nil
end

-- { { name, id, crafts, cost, known, learn, used, buy }, ... } cheapest first, for up to `points` more skill
function ns.CheapestNext(rank, points)
    local infos, makers = {}, {}
    for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
        local info = C_TradeSkillUI.GetRecipeInfo(id)
        if info and info.name then
            local d = info.relativeDifficulty
            if not known[id] then
                local list, plan = ns.Materials(id)
                if #list > 0 then known[id] = { list, plan } end
            end
            local materials, schematic = unpack(known[id] or { {} })
            local wait, daily = 0, false
            if C_TradeSkillUI.GetRecipeCooldown then wait, daily = C_TradeSkillUI.GetRecipeCooldown(id) end
            if #materials > 0 and not daily and (wait or 0) == 0 then
                local r = { id = id, info = info, materials = materials, item = schematic.outputItemID,
                            makes = math.max(schematic.quantityMin or 1, 1) }
                if info.learned and r.item and not makers[r.item] then makers[r.item] = r end
                if not info.learned and d == nil then
                    local _, skill = ns.RecipeFacts(id)
                    d = skill and rank - skill < FRESH and 0 or nil
                end
                r.chance = CHANCE[d] and CHANCE[d] * math.max(info.numSkillUps or 1, 1)
                if r.chance then infos[#infos + 1] = r end
            end
        end
    end
    local w, out = World(makers), {}
    for _, r in ipairs(infos) do
        local fee, how = 0, nil
        if not r.info.learned then fee, how = Learning(w, r.id, rank) end
        if fee then
            local crafts = math.ceil(points / r.chance)
            local e = { name = r.info.name, id = r.item, crafts = crafts, cost = fee, known = true, learn = how, used = {}, buy = {} }
            for _, m in ipairs(r.materials) do
                local cost, known = Obtain(w, m.id, m.need * crafts, e.used, e.buy, 0)
                e.cost, e.known = e.cost + cost, e.known and known
            end
            e.mine = w.mine
            out[#out + 1] = e
        end
    end
    table.sort(out, function(a, b)
        if a.known ~= b.known then return a.known end
        if a.cost ~= b.cost then return a.cost < b.cost end
        if a.crafts ~= b.crafts then return a.crafts < b.crafts end
        return a.name < b.name
    end)
    return out
end

---------------------------------------------------------------------------------------------- in words

local function Items(list)
    local out = {}
    for item, n in pairs(list) do out[#out + 1] = ("%d %s"):format(n, ns.ItemName(item)) end
    table.sort(out)
    return table.concat(out, ", ")
end

-- "Pim Vale: 20 Linen Cloth" for what has to be mailed over
local function Mail(e)
    local by, out = {}, {}
    for item, n in pairs(e.used) do
        n = n - (e.mine[item] or 0)
        for _, c in ipairs(n > 0 and ns.Others(item) or {}) do
            local take = math.min(n, c.total)
            if take > 0 then
                by[c.name] = by[c.name] or {}
                by[c.name][item] = take
                n = n - take
            end
        end
    end
    for name, list in pairs(by) do out[#out + 1] = ("%s%s has:|r %s"):format(TEAL, name, Items(list)) end
    table.sort(out)
    return out
end

-- Rows for the panel beside the profession window
function ns.PathRows(recipeID)
    local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    local line = ns.RecipeFacts(recipeID) or base and base.professionID
    local name, rank, cap = ns.Skill(line)
    if not name then return { { text = GRAY .. "This profession's skill isn't known yet.|r", vendors = {} } } end
    local out = {}
    local tier = ns.NextTier(line)
    if tier and rank >= tier.skill then
        out[1] = { text = "|cffffd100Next tier|r\n" .. table.concat(ns.TierLines(line), "\n"), id = tier.item, vendors = {} }
    end
    if rank >= cap then
        if #out == 0 then out[1] = { text = ("%s is at %d of %d. Nothing left to level."):format(name, rank, cap), vendors = {} } end
        return out
    end
    local points = math.min(AHEAD, cap - rank)
    out[#out + 1] = { text = ("%s %d to %d|r"):format("|cffffd100" .. name, rank, rank + points), vendors = {} }
    local list = ns.CheapestNext(rank, points)
    for i = 1, math.min(#list, SHOWN) do
        local e = list[i]
        local lines = { ("%d. %s  %s"):format(i, e.name, not e.known and AMBER .. "price not known|r"
            or e.cost < 0.5 and GREEN .. "free|r" or ns.Money(e.cost)),
            ("%sabout %d crafts|r"):format(GRAY, e.crafts) }
        if e.learn then lines[#lines + 1] = AMBER .. "Learn first:|r " .. e.learn end
        for _, m in ipairs(Mail(e)) do lines[#lines + 1] = m end
        if next(e.buy) then lines[#lines + 1] = AMBER .. "Get:|r " .. Items(e.buy) end
        out[#out + 1] = { text = table.concat(lines, "\n"), id = e.id, vendors = {} }
    end
    if #list == 0 then out[#out + 1] = { text = "No recipe you know or can buy gives skill now.", vendors = {} } end
    if not (Auctionator and Auctionator.API) then
        out[#out + 1] = { text = GRAY .. "Prices need the Auctionator addon.|r", vendors = {} }
    end
    return out
end
