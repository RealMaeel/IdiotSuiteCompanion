-- The cheapest way to level a profession, from where you are to 300. Everything you and your other characters already
-- have counts as free and is used up along the way, so the route changes with what you own. Prices are Auctionator's.
-- It decides five points at a time and is an estimate: the game doesn't tell the exact chance of a skill-up. Your own
-- crafts correct it (Skillups.lua).
local _, ns = ...

local TOP, BLOCK, DEEP = 300, 5, 3
local STAY = 1.15        -- keep crafting the same thing unless another is this much cheaper
local SPREAD = 30        -- the price of learning a recipe is weighed over at most this many points
local GUESS = 1000       -- copper, for something the game hasn't told anything about yet
local parsed, asked = {}, {}

---------------------------------------------------------------------------------------------- recipes

-- A profession's recipes: { { id, item, makes, yellow, green, gray, mats = { { id, need } }, skill }, ... } and who
-- makes an item: { [itemID] = { recipe, ... } }
local function Recipes(line)
    if parsed[line] then return parsed[line].list, parsed[line].makers end
    local list, makers = {}, {}
    for id, text in pairs(ns.SkillData[line] or {}) do
        local item, makes, yellow, green, gray, mats = text:match("^(%d+) (%d+) (%d+) (%d+) (%d+) (.+)$")
        local _, skill = ns.RecipeFacts(id)
        local r = { id = id, item = item ~= "0" and tonumber(item) or nil, makes = math.max(tonumber(makes), 1),
                    yellow = tonumber(yellow), green = tonumber(green), gray = tonumber(gray), skill = skill or 1, mats = {} }
        for m, n in mats:gmatch("(%d+):(%d+)") do r.mats[#r.mats + 1] = { id = tonumber(m), need = tonumber(n) } end
        list[#list + 1] = r
        if r.item then
            makers[r.item] = makers[r.item] or {}
            table.insert(makers[r.item], r)
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    parsed[line] = { list = list, makers = makers }
    return list, makers
end

-- mining and fishing have a few recipes too, but they're leveled by gathering
local GATHERED = { [186] = true, [356] = true }
function ns.HasRoute(line) return ns.SkillData[line] ~= nil and not GATHERED[line] end

function ns.RecipeName(id)
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
    return info and info.name or "Recipe " .. id
end

-- 0 orange, 1 yellow, 2 green, 3 gray at this skill
function ns.SkillColor(r, skill)
    return skill >= r.gray and 3 or skill >= r.green and 2 or skill >= r.yellow and 1 or 0
end

-- A recipe by its spell, and its profession; nil for any other spell
function ns.FindRecipe(id)
    for line, spells in pairs(ns.SkillData) do
        if spells[id] and ns.HasRoute(line) then
            for _, r in ipairs((Recipes(line))) do if r.id == id then return r, line end end
        end
    end
end

local function Known(id)
    if C_SpellBook and C_SpellBook.IsSpellKnown and Enum.SpellBookSpellBank then
        if C_SpellBook.IsSpellKnown(id, Enum.SpellBookSpellBank.Player) then return true end
    end
    local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(id)
    return info and info.learned or false
end

---------------------------------------------------------------------------------------------- what things cost

-- Without a price: from what vendors pay for it, on the high side, so that a similar recipe with known prices wins
local function Guess(item)
    local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(item))
    if sell and sell > 0 then return sell * 6 end
    if not asked[item] and C_Item.RequestLoadItemDataByID then
        asked[item] = true
        C_Item.RequestLoadItemDataByID(item)              -- the route is worked out again once the game answers
    end
    return GUESS
end

-- One calculation's view of the world: what there is, what was used of it, what was made on the way
local function World(makers)
    local w = { makers = makers, stock = {}, own = {}, others = {}, price = {}, taken = {}, made = {}, known = {}, waits = {} }
    function w.Left(item, d)
        if not w.stock[item] then
            local bags, bank = ns.Mine(item)
            w.own[item], w.others[item] = bags + bank, {}
            w.stock[item] = bags + bank
            for _, c in ipairs(ns.Others(item)) do
                w.stock[item] = w.stock[item] + c.total
                table.insert(w.others[item], { name = c.name, left = c.total })
            end
        end
        return w.stock[item] - (w.taken[item] or 0) - (d.used[item] or 0)
    end
    -- what one costs, and true if that's only a guess to compare recipes with
    function w.Price(item)
        if not w.price[item] then
            local price = ns.Price(item)
            w.price[item] = { price or Guess(item), not price }
        end
        return w.price[item][1], w.price[item][2]
    end
    function w.Known(id)
        if w.known[id] == nil then w.known[id] = Known(id) end
        return w.known[id]
    end
    -- made once a day or so: no way to level
    function w.Waits(id)
        if w.waits[id] == nil then
            local wait, daily
            if C_TradeSkillUI.GetRecipeCooldown then wait, daily = C_TradeSkillUI.GetRecipeCooldown(id) end
            w.waits[id] = daily or (wait or 0) > 0
        end
        return w.waits[id]
    end
    return w
end

local function New() return { used = {}, fromMade = {}, buy = {}, make = {}, guess = {}, learn = {} } end
local function Copy(d)
    local c = New()
    for k, t in pairs(d) do for i, n in pairs(t) do c[k][i] = n end end
    return c
end
local function Add(t, item, n) t[item] = (t[item] or 0) + n end

-- Comes with the profession: nobody teaches it
local function Starter(id)
    local _, skill, item, _, ways = ns.RecipeFacts(id)
    return ways == "" and not item and skill <= 1
end

-- What it costs to be able to make a part: nothing if you can, a trainer's price, or nil
local function PartFee(w, id, d)
    if w.Known(id) or d.learn[id] or Starter(id) then return 0 end
    local _, _, _, _, ways, fee = ns.RecipeFacts(id)
    return ways and ways:find("t") and fee or nil
end

-- Takes n of an item from what was made on the way and what there is, then buys or makes the rest, whichever is
-- cheaper. Fills d, d.guess with the part of the cost that is only guessed; returns the whole cost.
local function Obtain(w, item, n, d, depth, skill)
    local take = math.min(math.max((w.made[item] or 0) - (d.fromMade[item] or 0), 0), n)
    if take > 0 then Add(d.fromMade, item, take); n = n - take end
    take = math.min(math.max(w.Left(item, d), 0), n)
    if take > 0 then Add(d.used, item, take); n = n - take end
    if n < 0.001 then return 0 end
    local price, guessed = w.Price(item)
    local cost = price * n
    if depth < DEEP then
        for _, maker in ipairs(w.makers[item] or {}) do
            local fee = maker.skill <= skill and not w.Waits(maker.id) and PartFee(w, maker.id, d)
            if fee then
                local try, sum = Copy(d), fee
                if fee > 0 then try.learn[maker.id] = fee end
                for _, m in ipairs(maker.mats) do
                    sum = sum + Obtain(w, m.id, m.need * n / maker.makes, try, depth + 1, skill)
                end
                if sum < cost then
                    Add(try.make, item, n)
                    for k, t in pairs(try) do d[k] = t end
                    return sum
                end
            end
        end
    end
    Add(d.buy, item, n)
    if guessed then Add(d.guess, item, cost) end
    return cost
end

-- What learning it costs, how, and whether that cost is a guess; nil if there is no telling where to get it
local function Learning(w, r)
    if w.Known(r.id) then return 0 end
    local _, _, item, tradable, ways, fee = ns.RecipeFacts(r.id)
    if not ways then return nil end
    if Starter(r.id) then return 0 end
    if item and tradable and w.Left(item, New()) > 0 then return 0, { how = "have", item = item } end
    if ways:find("t") and fee then return fee, { how = "trainer", fee = fee, item = item } end
    if not item then return nil end
    local price, guessed = w.Price(item)
    if not guessed then return price, { how = "buy", fee = price, item = item } end
    if ways:find("v") then return price, { how = "vendor", item = item }, true end
    return nil
end

-- For Upgrades.lua: a profession's recipes, what there is, and whether you could get a recipe (and how: nil if it comes
-- with the profession)
function ns.RecipesOf(line) return (Recipes(line)) end
function ns.NewWorld() return World({}) end
function ns.CanLearn(w, r)
    local fee, learn = Learning(w, r)
    return fee ~= nil, learn
end

---------------------------------------------------------------------------------------------- the route

-- Moves what a choice uses into the world, and into the step it belongs to
local function Commit(w, step, d)
    for item, n in pairs(d.fromMade) do Add(w.made, item, -n) end
    for item, n in pairs(d.used) do
        local mine = math.min(math.max(w.own[item] - (w.taken[item] or 0), 0), n)
        Add(w.taken, item, n)
        if mine > 0 then Add(step.own, item, mine) end
        n = n - mine
        for _, c in ipairs(w.others[item]) do
            local take = math.min(c.left, n)
            if take > 0.001 then
                c.left, n = c.left - take, n - take
                step.mail[c.name] = step.mail[c.name] or {}
                Add(step.mail[c.name], item, take)
            end
        end
    end
    for item, n in pairs(d.buy) do Add(step.buy, item, n) end
    for item, n in pairs(d.make) do Add(step.make, item, n) end
    for id, fee in pairs(d.learn) do
        w.known[id] = true
        step.parts[#step.parts + 1] = { id = id, fee = fee }
    end
end

-- The steps from `rank` (with the tier you have ending at `cap`) to 300:
--   { id, recipe, from, to, crafts, cost, guess (the part of cost without a known price), learn, own, buy, make = { [item] = n }, mail = { [name] = { [item] = n } },
--     parts = recipes for parts to learn at a trainer, { { id, fee }, ... } }
--   { tier = the tier to learn there, at = skill }
--   { gap = true, from, to } where nothing known gives skill
-- choices, if given: { { id, from, to }, ... }, recipes picked elsewhere (the companion). One is only followed where this
-- calculation allows it too, and where it doesn't add things without a price; everywhere else the cheapest goes.
-- pause, if given, is called along the way, so the work can be spread over frames.
function ns.Route(line, rank, cap, choices, pause)
    local list, makers = Recipes(line)
    local w, steps, s = World(makers), {}, rank
    local reagent = {}
    for _, r in ipairs(list) do for _, m in ipairs(r.mats) do reagent[m.id] = true end end
    local current
    while s < TOP do
        if s >= cap then
            local tier
            for _, t in ipairs(ns.Tiers[line] or {}) do if t.max > cap then tier = t; break end end
            if not tier then break end
            steps[#steps + 1], cap, current = { tier = tier, at = s }, tier.max, nil
        end
        local best, picked, wanted
        for _, c in ipairs(choices or {}) do if s >= c.from and s < c.to then wanted = c.id; break end end
        for _, r in ipairs(list) do
            if pause then pause() end
            if r.skill <= s and r.gray > s and not w.Waits(r.id) then
                local fee, learn, guessed = Learning(w, r)
                if fee then
                    local to, crafts = math.min(s + BLOCK, cap, r.gray), 0
                    for k = s, to - 1 do crafts = crafts + 1 / ns.Chance(r, k) end
                    local d, cost = New(), 0
                    for _, m in ipairs(r.mats) do cost = cost + Obtain(w, m.id, m.need * crafts, d, 0, s) end
                    if guessed then d.guess.fee = fee end
                    local points = to - s
                    local e = { r = r, d = d, to = to, crafts = crafts, cost = cost, fee = fee, learn = learn,
                                score = (cost / points + fee / math.max(math.min(r.gray - s, SPREAD), points)),
                                effort = crafts / points }
                    if current and current.id == r.id then e.score = e.score / STAY; e.effort = e.effort / STAY end
                    if not best or e.score < best.score or e.score == best.score and e.effort < best.effort then best = e end
                    if r.id == wanted then picked = e end
                end
            end
        end
        if picked and (not next(picked.d.guess) or next(best.d.guess)) then best = picked end
        if not best then
            -- nothing gives skill here: say so and go on where something does
            local to = math.min(s + BLOCK, cap)
            local last = steps[#steps]
            if last and last.gap then last.to = to else steps[#steps + 1] = { gap = true, from = s, to = to } end
            s, current = to, nil
        else
            local r = best.r
            if not current or current.id ~= r.id then
                current = { id = r.id, recipe = r, from = s, crafts = 0, cost = 0, guess = 0, learn = best.learn,
                            own = {}, buy = {}, make = {}, mail = {}, parts = {} }
                steps[#steps + 1] = current
            end
            Commit(w, current, best.d)
            if best.learn and best.learn.how == "have" then Add(w.taken, best.learn.item, 1) end
            w.known[r.id] = true
            current.crafts, current.cost = current.crafts + best.crafts, current.cost + best.cost + best.fee
            for _, n in pairs(best.d.guess) do current.guess = current.guess + n end
            current.to = best.to
            if r.item and reagent[r.item] then Add(w.made, r.item, best.crafts * r.makes) end
            s = best.to
        end
    end
    return steps
end

-- cost, crafts, how much of the cost is guessed, points no recipe covers
function ns.RouteTotal(steps)
    local cost, crafts, guess, gap = 0, 0, 0, 0
    for _, s in ipairs(steps) do
        if s.id then cost, crafts, guess = cost + s.cost, crafts + math.ceil(s.crafts - 0.001), guess + s.guess end
        if s.tier then cost = cost + (s.tier.cost or 0) end
        if s.gap then gap = gap + s.to - s.from end
    end
    return cost, crafts, guess, gap
end
