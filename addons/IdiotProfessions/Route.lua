-- The cheapest way to level a profession, from where you are to 300. Everything you and your other characters already
-- have counts as free and is used up along the way, so the route changes with what you own. Prices are Auctionator's.
-- It decides five points at a time and is an estimate: the game doesn't tell the exact chance of a skill-up. Your own
-- crafts correct it (Skillups.lua). Whole routes are compared with each other, so a pattern is only bought when everything
-- it saves up to 300 is worth more than its price.
local _, ns = ...

local TOP, BLOCK, DEEP = 300, 5, 3
local STAY = 1.05        -- keep crafting the same thing unless another is this much cheaper
local RUNS = 40          -- routes to compare at most
local TRIP = 50          -- getting a pattern is a trip: besides its price it has to save this many copper per skill point (1g 20s at 240)
local OWNED = 0.1        -- what you own is free, but of two routes the one that leaves you more of it is better
local GAP = 100000       -- a point no recipe covers weighs as much as this many copper
local NEVER = 10000000   -- price of a material that can't be bought
local CAST = 5           -- seconds a craft takes if the game doesn't say
-- what a minute of crafting may cost to save it, in copper: next to nothing on the cheapest route, 10 gold on the fastest.
-- The fastest one grows with the skill up to that, so a low level character isn't sent to buy what it can't pay.
local MINUTE = { cheap = 60, fast = 100000 }
local GUESS = 1000       -- copper, for something the game hasn't told anything about yet
-- Mooncloth and the transmutes: days between two crafts. The game only says so for recipes you know
local DAYS = { [18560] = true, [11479] = true, [11480] = true, [17187] = true, [17559] = true, [17560] = true, [17561] = true,
               [17562] = true, [17563] = true, [17564] = true, [17565] = true, [17566] = true, [25146] = true }
-- What some recipes need beside a campfire: { profession, skill it takes to place one }. Anyone at the camp can use it, and it's gone
-- after a quarter of an hour. An anvil can be placed too, but those stand in every town.
local STATIONS = {
    [279970] = { 171, 140 }, [279990] = { 171, 300 },    -- Fermenter, Alchemy Laboratory
    [279955] = { 164, 300 }, [279987] = { 333, 300 },    -- Master Forge, Arcane Forge
    [279989] = { 202, 300 }, [279952] = { 186, 300 },    -- Anarchist's Workbench, Molten Foundry
    [279941] = { 165, 125 }, [279945] = { 165, 300 },    -- Tanning Rack, Sewing Machine
    [279943] = { 197, 140 }, [279959] = { 197, 300 },    -- Spinning Wheel, Loom
    [279982] = { 185, 300 },                             -- Iron Oven
}
local STANDS = 900       -- seconds
local parsed, asked = {}, {}

---------------------------------------------------------------------------------------------- recipes

-- Moves where a recipe changes color to what the game itself showed. IdiotStashDB.colors = { [recipe] = { after, by, ... } }:
-- it turns yellow after the first skill and by the second, then the same for green and gray
local function Fit(r)
    local c = IdiotStashDB and IdiotStashDB.colors and IdiotStashDB.colors[r.id]
    if not c then return end
    for i, k in ipairs({ "yellow", "green", "gray" }) do r[k] = math.min(math.max(r[k], c[2 * i - 1] + 1), c[2 * i]) end
end

-- What the game shows now: kept only where the bundled numbers say something else
local function Compare(r, skill, color)
    if ns.SkillColor(r, skill) == color then return end
    IdiotStashDB.colors = IdiotStashDB.colors or {}
    local c = IdiotStashDB.colors[r.id] or { 0, 999, 0, 999, 0, 999 }
    for i = 1, 3 do
        if color >= i then c[2 * i] = math.min(c[2 * i], skill) else c[2 * i - 1] = math.max(c[2 * i - 1], skill) end
        -- a game update changed it: what was seen before is worth nothing
        if c[2 * i - 1] >= c[2 * i] then c[2 * i - 1], c[2 * i] = color >= i and 0 or skill, color >= i and skill or 999 end
    end
    IdiotStashDB.colors[r.id] = c
    Fit(r)
    ns.ForgetResults()
end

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
        Fit(r)
        list[#list + 1] = r
        if r.item then
            makers[r.item] = makers[r.item] or {}
            table.insert(makers[r.item], r)
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    local reagent = {}
    for _, r in ipairs(list) do for _, m in ipairs(r.mats) do reagent[m.id] = true end end
    parsed[line] = { list = list, makers = makers, reagent = reagent }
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

local function Learned(id)
    if C_SpellBook and C_SpellBook.IsSpellKnown and Enum.SpellBookSpellBank then
        if C_SpellBook.IsSpellKnown(id, Enum.SpellBookSpellBank.Player) then return true end
    end
    local info = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(id)
    return info and info.learned or false
end

-- The game only tells which recipes you know once you opened the profession, so it is saved then:
-- IdiotStashDB.chars[GUID].known = { [skill line] = { [recipe] = true } }
function ns.RecordRecipes()
    local line = ProfessionsFrame and ProfessionsFrame:IsVisible() and ns.OpenLine()
    if not line or not ns.SkillData[line] or not ns.Skill(line) then return end
    local T = C_TradeSkillUI
    if T.IsTradeSkillLinked and T.IsTradeSkillLinked() or T.IsTradeSkillGuild and T.IsTradeSkillGuild() then return end
    local me, known, _, rank = IdiotStashDB.chars[UnitGUID("player")], {}, ns.Skill(line)
    if not me then return end
    for _, r in ipairs((Recipes(line))) do
        if Learned(r.id) then
            known[r.id] = true
            local info = T.GetRecipeInfo and T.GetRecipeInfo(r.id)
            local color = info and info.relativeDifficulty
            if type(color) == "number" and color >= 0 and color <= 3 then Compare(r, rank, color) end
        end
        local item = ns.StationOf(r.id)
        if item then
            IdiotStashDB.stations = IdiotStashDB.stations or {}
            IdiotStashDB.stations[r.id] = item
        end
    end
    if not next(known) then return end                    -- not loaded yet
    me.known = me.known or {}
    me.known[line] = known
end

local function Saved(line)
    local me = IdiotStashDB and IdiotStashDB.chars and IdiotStashDB.chars[UnitGUID and UnitGUID("player") or ""]
    return me and me.known and me.known[line]
end

local function Known(id)
    if Learned(id) then return true end
    local line = ns.RecipeFacts(id)
    local saved = line and Saved(line)
    return saved and saved[id] or false
end

-- Whether there's any telling which recipes of a profession you know
function ns.KnowsRecipes(line)
    if Saved(line) then return true end
    for _, r in ipairs((Recipes(line))) do if Learned(r.id) then return true end end
    return false
end

---------------------------------------------------------------------------------------------- what it costs, and how long it takes

-- Asks the game for an item it hasn't loaded, once; the route is worked out again when it answers
local function Ask(item)
    if asked[item] or not C_Item.RequestLoadItemDataByID then return end
    asked[item] = true
    C_Item.RequestLoadItemDataByID(item)
end

-- Seconds one craft takes, nil if the game doesn't say
local function Seconds(id)
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
    local ms = info and info.castTime
    return ms and ms > 0 and ms / 1000 or nil
end

-- Whether there's any telling how long a profession's crafts take
function ns.KnowsTimes(line)
    for _, r in ipairs((Recipes(line))) do if Seconds(r.id) then return true end end
    return false
end

function ns.HasStations(line)
    for _, s in pairs(STATIONS) do if s[1] == line then return true end end
    return false
end
function ns.StationSkill(item) return STATIONS[item][2] end

-- The campfire item a recipe needs, nil if none. The game says what a recipe needs by name, so names are compared; kept in
-- IdiotStashDB.stations = { [recipe] = item } for when the profession wasn't opened yet
local function Station(id)
    local kept = IdiotStashDB and IdiotStashDB.stations
    if kept and kept[id] then return kept[id] end
    if not C_TradeSkillUI.GetRecipeRequirements then return nil end
    local ok, needs = pcall(C_TradeSkillUI.GetRecipeRequirements, id)
    for _, need in ipairs(ok and needs or {}) do
        for item in pairs(STATIONS) do
            local name = C_Item.GetItemNameByID(item)
            if not name then Ask(item) end
            if name and need.name and need.name:find(name, 1, true) then return item end
        end
    end
end

ns.StationOf = Station

-- Whether the route keeps to recipes that need none
function ns.AvoidsCamp() return IdiotStashDB and IdiotStashDB.avoidCamp or false end

-- "cheap" or "fast": what the player wants the route to save
function ns.LevelFor() return IdiotStashDB and IdiotStashDB.levelFor == "fast" and "fast" or "cheap" end

-- Without a price: from what vendors pay for it, on the high side, so that a similar recipe with known prices wins.
-- What binds when picked up can't be bought at all.
local function Guess(item)
    local sell, bind
    if C_Item.GetItemInfo then sell, _, _, bind = select(11, C_Item.GetItemInfo(item)) end
    if bind == 1 or bind == 4 then return NEVER end
    if sell and sell > 0 then return sell * 6 end
    Ask(item)
    return GUESS
end

-- One calculation's view of the world: what there is, what was used of it, what was made on the way.
-- from: another world of the same moment, whose answers from the game are used again
local function World(makers, from)
    local w = { makers = makers, taken = {}, made = {}, known = {}, gone = {} }
    for _, k in ipairs({ "stock", "own", "others", "price", "learned", "waits", "sells", "secs", "facts", "crafts", "stations" }) do w[k] = from and from[k] or {} end
    function w.Left(item, d)
        if not w.stock[item] then
            local bags, bank = ns.Mine(item)
            w.own[item], w.others[item] = bags + bank, {}
            w.stock[item] = bags + bank
            for _, c in ipairs(ns.Others(item)) do
                w.stock[item] = w.stock[item] + c.total
                table.insert(w.others[item], { name = c.name, n = c.total })
            end
        end
        return w.stock[item] - (w.taken[item] or 0) - (d and d.used[item] or 0)
    end
    -- what one costs, and true if that's only a guess to compare recipes with
    function w.Price(item)
        if not w.price[item] then
            local price = ns.Price(item)
            w.price[item] = { price or Guess(item), not price }
        end
        return w.price[item][1], w.price[item][2]
    end
    function w.Facts(id)
        local f = w.facts[id]
        if not f then
            f = { ns.RecipeFacts(id) }
            w.facts[id] = f
        end
        return f[1], f[2], f[3], f[4], f[5], f[6]
    end
    -- how many crafts it takes from one skill to another
    function w.Crafts(r, from, to)
        local of = w.crafts[r.id] or {}
        w.crafts[r.id] = of
        local key = from * 1000 + to
        if not of[key] then
            local n = 0
            for k = from, to - 1 do n = n + 1 / ns.Chance(r, k) end
            of[key] = n
        end
        return of[key]
    end
    function w.Seconds(id)
        w.secs[id] = w.secs[id] or Seconds(id) or CAST
        return w.secs[id]
    end
    -- what a vendor pays for one
    function w.Sells(item)
        if not w.sells[item] then
            local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(item))
            if not sell then Ask(item) end
            w.sells[item] = sell or 0
        end
        return w.sells[item]
    end
    function w.Station(id)
        if w.stations[id] == nil then w.stations[id] = Station(id) or false end
        return w.stations[id]
    end
    function w.Known(id)
        if w.known[id] then return true end
        if w.learned[id] == nil then w.learned[id] = Known(id) end
        return w.learned[id]
    end
    -- made once a day or so: no way to level
    function w.Waits(id)
        if w.waits[id] == nil then
            local wait, daily
            if C_TradeSkillUI.GetRecipeCooldown then wait, daily = C_TradeSkillUI.GetRecipeCooldown(id) end
            w.waits[id] = DAYS[id] or daily or (wait or 0) > 0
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
local function Starter(w, id)
    local _, skill, item, _, ways = w.Facts(id)
    return ways == "" and not item and skill <= 1
end

-- What it costs to be able to make a part: nothing if you can, a trainer's price, or nil
local function PartFee(w, id, d)
    if w.Known(id) or d.learn[id] or Starter(w, id) then return 0 end
    local _, _, _, _, ways, fee = w.Facts(id)
    return ways and ways:find("t") and fee or nil
end

-- Takes n of an item from what was made on the way and what there is, then buys or makes the rest, whichever is
-- cheaper (w.rate: copper a second of crafting counts for). Fills d, d.guess with the part of the cost that is only
-- guessed; returns the whole cost, and the seconds it takes to make the parts.
local function Obtain(w, item, n, d, depth, skill)
    local take = math.min(math.max((w.made[item] or 0) - (d.fromMade[item] or 0), 0), n)
    if take > 0 then Add(d.fromMade, item, take); n = n - take end
    take = math.min(math.max(w.Left(item, d), 0), n)
    if take > 0 then Add(d.used, item, take); n = n - take end
    if n < 0.001 then return 0, 0 end
    local price, guessed = w.Price(item)
    local cost = price * n
    if depth < DEEP then
        for _, maker in ipairs(w.makers[item] or {}) do
            local fee = maker.skill <= skill and not w.Waits(maker.id) and PartFee(w, maker.id, d)
            local secs = fee and w.Seconds(maker.id) * n / maker.makes
            if fee and fee + secs * w.rate < cost then
                local try, sum = Copy(d), fee
                if fee > 0 then try.learn[maker.id] = fee end
                for _, m in ipairs(maker.mats) do
                    local c, t = Obtain(w, m.id, m.need * n / maker.makes, try, depth + 1, skill)
                    sum, secs = sum + c, secs + t
                end
                if sum + secs * w.rate < cost then
                    Add(try.make, item, n)
                    for k, t in pairs(try) do d[k] = t end
                    return sum, secs
                end
            end
        end
    end
    Add(d.buy, item, n)
    if guessed then Add(d.guess, item, cost) end
    return cost, 0
end

-- What learning it costs, how, and whether that cost is a guess; nil if there is no telling where to get it
local function Learning(w, r)
    if w.Known(r.id) then return 0 end
    local _, _, item, tradable, ways, fee = w.Facts(r.id)
    if not ways then return nil end
    if Starter(w, r.id) then return 0 end
    if item and tradable and w.Left(item) > 0 then return 0, { how = "have", item = item } end
    if item and (C_Item.GetItemCount and C_Item.GetItemCount(item, true) or 0) > 0 then return 0, { how = "have", item = item } end
    local open, sold = ns.RecipeOpen(r.id)
    if not open then return nil end
    if ways:find("t") and fee then return fee, { how = "trainer", fee = fee, item = item } end
    if not item then return nil end
    if w.price["r" .. item] == nil then w.price["r" .. item] = { ns.RecipePrice(item, sold) } end
    local price, how, days = unpack(w.price["r" .. item])
    if price then return price, { how = how, fee = price, item = item, days = days } end
    if ways:find("v") and sold then
        -- sold by vendors, but by none for your faction
        local spots, _, others = ns.WhereTo(r.id)
        if #spots == 0 and others then return nil end
        -- what vendors ask is about four times what they pay; on the high side if that isn't known either
        local sell = C_Item.GetItemInfo and select(11, C_Item.GetItemInfo(item))
        if not sell then Ask(item) end
        return math.max((sell or 0) * 4, r.skill * 60), { how = "vendor", item = item }, true
    end
    return nil
end

-- For Upgrades.lua: a profession's recipes, what there is, and whether you could get a recipe (and how: nil if it comes
-- with the profession)
function ns.RecipesOf(line) return (Recipes(line)) end
function ns.NewWorld() local w = World({}); w.rate = 0; return w end
function ns.CanLearn(w, r)
    local fee, learn = Learning(w, r)
    return fee ~= nil, learn
end

---------------------------------------------------------------------------------------------- the route

-- Moves what a choice uses into the world, and into the step it belongs to
local function Commit(w, step, d)
    for item, n in pairs(d.fromMade) do Add(w.made, item, -n) end
    for item, n in pairs(d.used) do
        step.value = step.value + n * w.Price(item)
        local mine = math.min(math.max(w.own[item] - (w.taken[item] or 0), 0), n)
        Add(w.taken, item, n)
        if mine > 0 then Add(step.own, item, mine) end
        n = n - mine
        for _, c in ipairs(w.others[item]) do
            local gone = w.gone[item] or {}
            w.gone[item] = gone
            local take = math.min(c.n - (gone[c.name] or 0), n)
            if take > 0.001 then
                Add(gone, c.name, take)
                n = n - take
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

-- What getting a recipe counts for besides its price
local function Trip(learn, skill) return learn and (learn.how == "buy" or learn.how == "vendor") and TRIP * skill or 0 end

-- One route, always taking what looks cheapest for the next points. How it looks at that, in o:
--   spread: the price of learning a recipe is weighed over at most this many points
--   own: how much of its price something you own counts for (0: none, 1: all)
--   avoid: no recipes that need something at a campfire
--   paid = { [recipe] = true }: learned on this route anyway, so its price doesn't count; banned: not to be learned
local function Run(line, rank, cap, choices, pause, facts, o)
    local list, makers = Recipes(line)
    local w, steps, s = World(makers, facts), {}, rank
    local reagent = parsed[line].reagent
    local current
    while s < TOP do
        w.rate = MINUTE[o.goal] / 60 * (o.goal == "fast" and math.max(s / TOP, 0.1) or 1)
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
            if r.skill <= s and r.gray > s and not w.Waits(r.id) and not o.banned[r.id] and not (o.avoid and w.Station(r.id)) then
                local fee, learn, guessed = Learning(w, r)
                if fee then
                    local to = math.min(s + BLOCK, cap, r.gray)
                    local crafts, points = w.Crafts(r, s, to), to - s
                    local d, cost, secs = New(), 0, w.Seconds(r.id) * crafts
                    local pay = o.paid[r.id] and 0 or (fee + Trip(learn, s)) / math.max(math.min(r.gray - s, o.spread), points)
                    local sells = r.item and not reagent[r.item] and crafts * r.makes * w.Sells(r.item) or 0
                    -- what has to stand at the camp: one for every quarter of an hour
                    local station, camp, camps = w.Station(r.id), 0, 0
                    if station then
                        local left = w.camp and w.camp.item == station and w.camp.left or 0
                        camps = math.max(math.ceil((secs - left) / STANDS), 0)
                        if camps > 0 then camp = Obtain(w, station, camps, d, DEEP, s) end
                        pay = pay + camp / math.max(math.min(TOP - s, o.spread), points)
                    end
                    -- worked out only as far as it can still be the best
                    local most = best and r.id ~= wanted and (best.score * STAY - pay) * points + sells
                    for _, m in ipairs(r.mats) do
                        if most and cost + secs * w.rate > most then cost = NEVER break end
                        local c, t = Obtain(w, m.id, m.need * crafts, d, 0, s)
                        cost, secs = cost + c, secs + t
                    end
                    if guessed then d.guess.fee = fee end
                    local worth = 0
                    if o.own > 0 then for item, n in pairs(d.used) do worth = worth + n * w.Price(item) end end
                    -- a vendor takes what isn't needed for something else. Never more than it cost: crafting isn't a way to earn here
                    local back = math.min(sells, cost)
                    local e = { r = r, d = d, to = to, crafts = crafts, cost = cost, fee = fee, learn = learn, back = back, secs = secs,
                                station = station, camps = camps, camp = camp, bench = w.Seconds(r.id) * crafts,
                                score = (cost - back + o.own * worth + secs * w.rate) / points + pay }
                    if current and current.id == r.id then e.score = e.score / STAY end
                    if cost < NEVER and camp < NEVER then
                        if not best or e.score < best.score then best = e end
                        if r.id == wanted then picked = e end
                    end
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
                current = { id = r.id, recipe = r, from = s, crafts = 0, cost = 0, station = best.station or nil, guess = 0, value = 0, back = 0, secs = 0, haste = 0, learn = best.learn, fee = best.fee,
                            own = {}, buy = {}, make = {}, mail = {}, parts = {} }
                steps[#steps + 1] = current
            end
            Commit(w, current, best.d)
            if best.learn and best.learn.how == "have" then Add(w.taken, best.learn.item, 1) end
            w.known[r.id] = true
            if best.station then
                local left = w.camp and w.camp.item == best.station and w.camp.left or 0
                w.camp = { item = best.station, left = left + best.camps * STANDS - best.bench }
            end
            current.crafts, current.cost = current.crafts + best.crafts, current.cost + best.cost + best.camp + best.fee
            for _, n in pairs(best.d.guess) do current.guess = current.guess + n end
            current.secs, current.haste = current.secs + best.secs, current.haste + best.secs * w.rate
            current.to, current.back = best.to, current.back + best.back
            if r.item and reagent[r.item] then Add(w.made, r.item, best.crafts * r.makes) end
            s = best.to
        end
    end
    return steps
end

-- What a whole route weighs: what it costs, the time it takes, the trips for patterns, a little for the things you own that it uses up, and gaps
local function Weight(steps)
    local sum = 0
    for _, s in ipairs(steps) do
        if s.id then sum = sum + s.cost - s.back + s.value * OWNED + s.haste + Trip(s.learn, s.from) end
        if s.gap then sum = sum + (s.to - s.from) * GAP end
    end
    return sum
end

-- The steps from `rank` (with the tier you have ending at `cap`) to 300:
--   { id, recipe, from, to, crafts, cost, guess (the part of cost without a known price), value (of what you own and it uses), back (from a vendor for what was made),
--     station (the campfire item it needs), secs (of crafting, parts included), learn, fee, own, buy, make = { [item] = n }, mail = { [name] = { [item] = n } },
--     parts = recipes for parts to learn at a trainer, { { id, fee }, ... } }
--   { tier = the tier to learn there, at = skill }
--   { gap = true, from, to } where nothing known gives skill
-- choices, if given: { { id, from, to }, ... }, recipes picked elsewhere (the companion). One is only followed where this
-- calculation allows it too, and where it doesn't add things without a price; everywhere else the cheapest goes.
-- pause, if given, is called along the way, so the work can be spread over frames.
function ns.Route(line, rank, cap, choices, pause)
    Recipes(line)
    local facts, runs, goal, avoid = World({}), 0, ns.LevelFor(), ns.AvoidsCamp()
    local best, weight, how
    local function Try(o)
        if runs >= RUNS then return false end
        runs = runs + 1
        local steps = Run(line, rank, cap, choices, pause, facts, o)
        local sum = Weight(steps)
        if best and sum >= weight - 1 then return false end
        best, weight, how = steps, sum, o
        return true
    end
    for _, own in ipairs({ 0, 1 }) do
        for _, spread in ipairs({ BLOCK, 15, 30, 60 }) do Try({ goal = goal, avoid = avoid, spread = spread, own = own, paid = {}, banned = {} }) end
    end
    if not avoid then Try({ goal = goal, avoid = true, spread = how.spread, own = how.own, paid = {}, banned = {} }) end
    -- what it pays to learn: would it be cheaper without it, and is it used wherever it pays once it's learned?
    local better = true
    while better and runs < RUNS do
        better = false
        local paid, all = {}, {}
        for _, s in ipairs(best) do if s.id and s.learn and s.fee > 0 then paid[#paid + 1], all[s.id] = s, true end end
        table.sort(paid, function(a, b) return a.fee > b.fee end)
        if #paid > 0 and Try({ goal = goal, avoid = how.avoid, spread = how.spread, own = how.own, paid = all, banned = how.banned }) then better = true end
        for _, s in ipairs(paid) do
            local banned, rest = { [s.id] = true }, {}
            for id in pairs(how.banned) do banned[id] = true end
            for id in pairs(all) do if not banned[id] then rest[id] = true end end
            if Try({ goal = goal, avoid = how.avoid, spread = how.spread, own = how.own, paid = rest, banned = banned }) then better = true; break end
        end
    end
    return best
end

---------------------------------------------------------------------------------------------- kept, and worked out a bit per frame

local SLICE = 4          -- milliseconds of work per frame
local stamp, kept = 0, {}   -- kept[line] = { steps, rank, cap, stamp }
ns.OnUpdate(function() ns.RecordRecipes(); stamp = stamp + 1 end)

local function Wanted() return ns.LevelFor() .. tostring(ns.AvoidsCamp()) end
local function Again()
    stamp, kept = stamp + 1, {}
    ns.RefreshGuide()
    ns.RefreshStrip()
end
function ns.SetLevelFor(goal) IdiotStashDB.levelFor = goal == "fast" and "fast" or nil; Again() end
function ns.SetAvoidCamp(on) IdiotStashDB.avoidCamp = on or nil; Again() end

local function Fresh(line, rank, cap)
    local k = kept[line]
    return k and k.stamp == stamp and k.rank == rank and k.cap == cap and k.steps or nil
end

-- The route, worked out again only if something changed
function ns.KeptRoute(line, rank, cap, pause)
    local steps = Fresh(line, rank, cap)
    if steps then return steps end
    local at, wanted = stamp, Wanted()
    steps = ns.Route(line, rank, cap, ns.choices and ns.choices[line], pause)
    if wanted == Wanted() then kept[line] = { steps = steps, rank = rank, cap = cap, stamp = at } end
    return steps
end

local job
local function Work()
    if not job then return end
    if InCombatLockdown and InCombatLockdown() then C_Timer.After(2, Work) return end
    local clock = debugprofilestop or function() return 0 end
    job.start = clock()
    local ok, err = coroutine.resume(job.co, function() if clock() - job.start > SLICE then coroutine.yield() end end)
    if ok and coroutine.status(job.co) ~= "dead" then
        job.later = true
        C_Timer.After(0, Work)
        return
    end
    local later = job.later
    job = nil
    if not ok then geterrorhandler()(err) return end
    if later then ns.RefreshGuide(); ns.RefreshStrip() end
end

-- For the guide: the route, or the last one (nil if there's none) and true while it is being worked out
function ns.RouteNow(line, rank, cap)
    local steps = Fresh(line, rank, cap)
    if steps then return steps end
    if not job then
        job = { co = coroutine.create(function(pause) ns.KeptRoute(line, rank, cap, pause) end) }
        Work()
        steps = Fresh(line, rank, cap)
        if steps then return steps end
    end
    local old = kept[line]
    if not old or old.cap ~= cap or old.rank > rank then return nil, true end
    local out = {}
    for _, s in ipairs(old.steps) do if (s.to or s.at) > rank or s.tier and s.at >= rank then out[#out + 1] = s end end
    return out, true
end

-- cost, crafts, how much of the cost is guessed, points no recipe covers, what a vendor pays for what was made, seconds
function ns.RouteTotal(steps)
    local cost, crafts, guess, gap, back, secs = 0, 0, 0, 0, 0, 0
    for _, s in ipairs(steps) do
        if s.id then cost, crafts, guess = cost + s.cost, crafts + math.ceil(s.crafts - 0.001), guess + s.guess; back, secs = back + s.back, secs + s.secs end
        if s.tier then cost = cost + (s.tier.cost or 0) end
        if s.gap then gap = gap + s.to - s.from end
    end
    return cost, crafts, guess, gap, back, secs
end

-- Everything the route still has to buy, up to a skill: { { id, name, n, price (for all), vendor (text, if one sells it),
-- recipe = true for a pattern, days (since it was seen at auction) }, ... }, the auction house first; then what trainers
-- and skill tiers cost. The route uses what you own; what shopping plans for other things set aside is bought again.
function ns.RouteList(steps, to)
    local need, used, ids, out, fees = {}, {}, {}, {}, 0
    local function Row(item, n, price, recipe, vendor, days)
        out[#out + 1] = { id = item, name = ns.ItemName(item), n = n, price = price, recipe = recipe, vendor = vendor, days = days }
    end
    for _, s in ipairs(steps) do
        if s.tier and s.at < to then fees = fees + (s.tier.cost or 0) end
        if s.id and s.from < to then
            ids[s.id] = true
            for item, n in pairs(s.buy) do Add(need, item, n) end
            for item, n in pairs(s.own) do Add(used, item, n) end
            for _, list in pairs(s.mail) do for item, n in pairs(list) do Add(used, item, n) end end
            for _, p in ipairs(s.parts) do fees = fees + p.fee end
            local l = s.learn
            if l and l.how == "trainer" then fees = fees + l.fee
            elseif l and l.how ~= "have" then
                Row(l.item, 1, l.fee, true, l.how == "vendor" and (ns.VendorText((ns.WhereTo(s.id))) or "a vendor") or nil, l.days)
            end
        end
    end
    local kept, w = {}, World({})
    for _, p in ipairs(IdiotStashDB.plans or {}) do
        for _, m in ipairs(ids[p.recipe] and {} or p.mats) do Add(kept, m.id, ns.PlanNeed(p, m)) end
    end
    for item, n in pairs(kept) do
        local have = w.Left(item)
        local short = math.min((used[item] or 0) + math.min(n, have) - have, used[item] or 0)
        if short > 0 then Add(need, item, short) end
    end
    for item, n in pairs(need) do
        n = math.ceil(n - 0.001)
        local price, sellers = ns.Price(item), ns.Sellers(item)
        if n > 0 then Row(item, n, price and price * n, nil, #sellers > 0 and (ns.VendorText(sellers) or "a vendor") or nil) end
    end
    table.sort(out, function(a, b)
        if (a.vendor == nil) ~= (b.vendor == nil) then return a.vendor == nil end
        if a.recipe ~= b.recipe then return a.recipe == true end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return out, fees
end
