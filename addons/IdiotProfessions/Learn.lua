-- Where a recipe you don't know yet comes from, what it costs at the auction house, and what the next skill tier needs.
-- The people and places are read from the player's own "What's Training?" addon, auction prices from Auctionator.
local _, ns = ...

local CALLER = "Idiot Professions"
local GREEN, AMBER, GRAY, TEAL = "|cff40d060", "|cffffb040", "|cff9a9a9a", "|cff33cc99"
local WAYS = { t = "Taught by a trainer", v = "Sold by a vendor", q = "From a quest", d = "Drops from enemies",
               c = "Made by another profession", o = "Found in the world" }
local recipes

---------------------------------------------------------------------------------------------- what the data says

-- line, skill needed, item that teaches it or nil, whether that can be traded, ways to get it, the trainer's price
function ns.RecipeFacts(spell)
    if not recipes then
        recipes = {}
        for line, list in pairs(ns.RecipeData) do
            for id, text in pairs(list) do recipes[id] = { line, text } end
        end
    end
    local r = recipes[spell]
    if not r then return nil end
    local skill, item, ways, cost = r[2]:match("^(%d+) (%-?%d+) (%a*) ?(%d*)$")
    item = tonumber(item)
    return r[1], tonumber(skill), item ~= 0 and math.abs(item) or nil, item > 0, ways, tonumber(cost)
end

-- Whether this character could learn it at all (faction, specialization), and whether a vendor would sell it now (reputation,
-- another currency than gold)
function ns.RecipeOpen(spell)
    local needs, mine = ns.RecipeNeeds[spell], (UnitFactionGroup("player"))
    local open, sold = true, true
    for kind, value in (needs or ""):gmatch("(%a)(%S+)") do
        if kind == "f" then open = open and value == mine
        elseif kind == "v" then sold = sold and value == mine
        elseif kind == "m" then sold = false
        elseif kind == "s" then
            local known = C_SpellBook and C_SpellBook.IsSpellKnown or IsPlayerSpell
            open = open and known ~= nil and known(tonumber(value)) or false
        elseif kind == "r" then
            local liked = false
            for faction, standing in value:gmatch("(%d+):(%d)") do
                local f = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(tonumber(faction))
                liked = liked or f and (f.reaction or 0) >= tonumber(standing) or false
            end
            sold = sold and liked
        end
    end
    return open, open and sold
end

-- What's Training? keeps its places in an addon of its own that loads when asked for
local function Places()
    if ns.places == nil then
        if not WhatsTraining_RecipeSourcesData and C_AddOns.LoadAddOn then
            pcall(C_AddOns.LoadAddOn, "WhatsTraining_RecipeSources")
        end
        local d = WhatsTraining_RecipeSourcesData
        ns.places = type(d) == "table" and type(d.sources) == "table" and type(d.recipes) == "table" and d or false
    end
    return ns.places or nil
end

local function Area(id)
    local name = id and C_Map.GetAreaInfo(id)
    return name ~= "" and name or nil
end

-- These sources as { name, zone, zoneName, x, y }, the other faction's left out, handiest first
local function Spots(data, list)
    local out, side = {}, (UnitFactionGroup("player"))
    for _, v in ipairs(list or {}) do
        local s = data.sources[type(v) == "table" and v.source or v]
        if s and s.name and (not s.side or s.side == side) then
            local p = s.places and s.places[1] or {}
            local pins = p.pins or {}
            out[#out + 1] = { name = s.name, zone = p.area or 0, zoneName = Area(p.area) or "", x = pins[1], y = pins[2] }
        end
    end
    return ns.Handiest(out)
end

local function Ours(sides)
    if not sides or #sides == 0 then return true end
    for _, s in ipairs(sides) do if s == (UnitFactionGroup("player")) then return true end end
    return false
end

local function QuestText(data, quests)
    for _, q in ipairs(quests or {}) do
        for _, a in ipairs(q.alternatives or {}) do
            if Ours(a.sides) then
                local level, from = a.level or q.level, Spots(data, a.starts)
                return (q.name or "?") .. (level and (" (level %d)"):format(level) or "")
                    .. (from[1] and ", from " .. ns.VendorText(from) or "")
            end
        end
    end
end

local METHODS = { fishing = "fishing", pickpocket = "pickpocketing" }
local function DropText(data, drops)
    local out, seen = {}, {}
    for _, d in ipairs(drops or {}) do
        local text
        local how = METHODS[d.method]
        local area = Area(d.area)
        if d.category == "world" and d.levels then
            text = ("any enemy of level %d to %d"):format(d.levels[1], d.levels[2])
        else
            local spots = Spots(data, d.sources)
            if spots[1] then
                text = spots[1].name .. (#spots > 1 and (" +%d more"):format(#spots - 1) or "")
                area = area or (spots[1].zoneName ~= "" and spots[1].zoneName or nil)
            end
            text = text and area and text .. ", " .. area or text or area
            if text and how then text = text .. " (" .. how .. ")" end
        end
        if text and not seen[text] then seen[text] = true; out[#out + 1] = text end
    end
    if #out == 0 then return nil end
    local more = #out - 2
    return table.concat(out, "; ", 1, math.min(#out, 2)) .. (more > 0 and (" +%d more"):format(more) or "")
end

-- Lines that say where this spell is learned. Second return: the trainers, else the vendors, for the full list.
local function WhereLines(spell)
    local data = Places()
    local r = data and data.recipes[spell]
    if not r then return {}, {} end
    local lines, trainers, vendors = {}, Spots(data, r.trainers), Spots(data, r.vendors)
    local quest, drop = QuestText(data, r.quests), DropText(data, r.drops)
    if trainers[1] then lines[#lines + 1] = AMBER .. "Trainer:|r " .. ns.VendorText(trainers) end
    if vendors[1] then lines[#lines + 1] = AMBER .. "Vendor:|r " .. ns.VendorText(vendors) end
    if quest then lines[#lines + 1] = AMBER .. "Quest:|r " .. quest end
    if drop then lines[#lines + 1] = AMBER .. "Drop:|r " .. drop end
    return lines, trainers[1] and trainers or vendors
end

-- The people who teach or sell a recipe, handiest first, which of the two they are, and true if there are only vendors of
-- the other faction
function ns.WhereTo(spell)
    local data = Places()
    local r = data and data.recipes[spell]
    if not r then return {} end
    local trainers = Spots(data, r.trainers)
    if trainers[1] then return trainers, "trainer" end
    local vendors = Spots(data, r.vendors)
    return vendors, "vendor", #vendors == 0 and #(r.vendors or {}) > 0
end

---------------------------------------------------------------------------------------------- prices

function ns.Money(copper)
    copper = math.floor(copper + 0.5)
    if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then return C_CurrencyInfo.GetCoinTextureString(copper) end
    return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- What one costs in copper: the vendor's price Auctionator noted at a merchant, or its last auction price, if lower.
-- For something a vendor sells that was never seen at one: four times what vendors pay for it, their usual markup.
function ns.Price(item)
    local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
    local best
    for _, ask in ipairs({ "GetVendorPriceByItemID", "GetAuctionPriceByItemID" }) do
        local ok, price
        if v1 and v1[ask] then ok, price = pcall(v1[ask], CALLER, item) end
        if ok and price and (not best or price < best) then best = price end
    end
    if not best and #ns.Sellers(item) > 0 then
        local sell = select(11, C_Item.GetItemInfo(item))
        if sell and sell > 0 then best = sell * 4 end
    end
    return best
end

-- What a recipe's item costs, "vendor" or "buy" (auction house), and how many days ago it was seen there. Auctionator
-- forgets the day after three weeks; a listing that old isn't counted.
function ns.RecipePrice(item, sold)
    local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
    if not v1 then return nil end
    local function Ask(what)
        if not v1[what] then return nil end
        local ok, n = pcall(v1[what], CALLER, item)
        return ok and n or nil
    end
    local vendor, auction = Ask("GetVendorPriceByItemID"), Ask("GetAuctionPriceByItemID")
    local days = auction and Ask("GetAuctionAgeByItemID")
    if auction and v1.GetAuctionAgeByItemID and not days then auction = nil end
    if vendor and sold ~= false and not (auction and auction < vendor) then return vendor, "vendor" end
    if auction then return auction, "buy", days end
end

-- What Auctionator last saw it listed for, or that it hasn't; nil without Auctionator
function ns.AuctionLine(item)
    local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
    if not (v1 and v1.GetAuctionPriceByItemID) then return nil end
    local ok, price = pcall(v1.GetAuctionPriceByItemID, CALLER, item)
    if not ok then return nil end
    if not price then return GRAY .. "Auction house: not seen there by Auctionator|r" end
    local known, days = false, nil
    if v1.GetAuctionAgeByItemID then known, days = pcall(v1.GetAuctionAgeByItemID, CALLER, item) end
    -- Auctionator forgets the age after three weeks
    local age = not known and "" or not days and " (over 3 weeks ago)" or days >= 1 and (" (%d days ago)"):format(days) or ""
    return ("%sAuction house:|r %s%s%s|r"):format(GREEN, ns.Money(price), GRAY, days == 1 and " (yesterday)" or age)
end

---------------------------------------------------------------------------------------------- your skills

-- name, rank, highest rank for now; nil if you don't have the profession
function ns.Skill(line)
    local s = C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID and C_SkillInfo.GetSkillLineInfoByID(line)
    if not s or ns.issecret(s.rank) or ns.issecret(s.maxRank) or (s.maxRank or 0) <= 0 then return nil end
    return s.name, s.rank or 0, s.maxRank
end

-- The tier after the one you have: the tier, your rank, your cap, the profession's name
function ns.NextTier(line)
    local name, rank, cap = ns.Skill(line)
    if not name then return nil end
    for _, t in ipairs(ns.Tiers[line] or {}) do
        if cap < t.max then return t, rank, cap, name end
    end
    return nil, rank, cap, name
end

local function Need(ok, text) return (ok and GREEN or AMBER) .. text .. "|r" end

-- "Journeyman (up to 150): skill 50, level 10, costs 5s", what it asks for in green once you have it, and where
function ns.TierLines(line)
    local t, rank = ns.NextTier(line)
    if not t then return nil end
    local level = UnitLevel("player")
    local text = ("%s (up to %d): %s"):format(t.name, t.max, Need(rank >= t.skill, "skill " .. t.skill))
    if t.level > 0 then text = text .. ", " .. Need(level >= t.level, "level " .. t.level) end
    if t.cost then text = text .. ", costs " .. ns.Money(t.cost) end
    local lines = WhereLines(t.spell)
    if #lines == 0 then lines[1] = GRAY .. (t.item and "From a book a vendor sells|r" or t.cost and "From a trainer|r" or "From a quest|r") end
    table.insert(lines, 1, text)
    return lines, rank >= t.skill and level >= t.level
end

---------------------------------------------------------------------------------------------- for the recipe panel

-- The panel's rows above the materials: the next tier once your skill allows it, and how to learn this recipe.
-- { { text, id = item or nil, vendors = the full list }, ... }
function ns.LearnRows(info)
    local out = {}
    local line, skill, item, tradable, ways = ns.RecipeFacts(info.recipeID)
    if not line then return out end
    local t, rank = ns.NextTier(line)
    if t and rank >= t.skill then
        local _, list = WhereLines(t.spell)
        out[1] = { text = "|cffffd100Next tier|r\n" .. table.concat(ns.TierLines(line), "\n"), id = t.item, vendors = list }
    end
    if info.learned ~= false then return out end
    local name, have = ns.Skill(line)
    local lines, list = WhereLines(info.recipeID)
    if #lines == 0 then
        for w in ways:gmatch("%a") do
            if not lines[WAYS[w]] then lines[#lines + 1], lines[WAYS[w]] = WAYS[w], true end
        end
        if #lines > 0 and not Places() then
            lines[#lines + 1] = GRAY .. "The What's Training? addon adds who and where.|r"
        end
    end
    if item and tradable then
        for _, c in ipairs(ns.Others(item)) do
            table.insert(lines, 1, ("%s%s has it:|r %s%s%s|r"):format(TEAL, c.name, ns.Split(c), GRAY, ns.Ago(c.seen)))
        end
        lines[#lines + 1] = ns.AuctionLine(item)
    end
    if #lines == 0 then lines[1] = GRAY .. "Nobody knows where yet.|r" end
    table.insert(lines, 1, "|cffffd100Learn it|r" .. (skill > 0 and "  " .. Need((have or 0) >= skill, (name or "skill") .. " " .. skill) or ""))
    out[#out + 1] = { text = table.concat(lines, "\n"), id = item, vendors = list }
    return out
end
