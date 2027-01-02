-- Leveling guide: works out where this character should quest next, and in which order to do the quests there.
-- Everything is a calculation on the player's own QuestieDB data. Times are estimates; they only have to be right
-- enough to tell a good zone from a bad one. No game frames in this file.
local _, ns = ...
local R = {}
ns.Route = R

R.AHEAD = 10             -- quests up to this many levels away are looked at
R.STAYS = 6              -- how many zones a plan has at most
local STEP_MS = 6        -- work per frame, so the game doesn't stutter
local HERE, AREA = 60, 220   -- yards: people you talk to in one stop, and how far around you kill in one stop
local function LogSize() return C_QuestLog.GetMaxNumQuestsCanAccept and C_QuestLog.GetMaxNumQuestsCanAccept() or 20 end
R.LogSize = LogSize

-- XP needed from each level to the next in the classic game. Scaled to what the game says for the current level.
local XP_TO_LEVEL = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000,
    17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600,
    62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200,
    147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
R.MAX = #XP_TO_LEVEL + 1

-- how long a class takes per mob next to the others, rest included, and how many levels above it still goes well
local CLASS = {
    HUNTER = { 0.85, 4 }, WARLOCK = { 0.9, 4 }, MAGE = { 0.95, 3 }, DRUID = { 1, 3 }, ROGUE = { 1, 3 }, SHAMAN = { 1, 3 },
    PRIEST = { 1.05, 3 }, PALADIN = { 1.1, 3 }, WARRIOR = { 1.15, 2 },
}
-- the damage a class can't easily swap for another kind, by talent tree (0: no talents yet)
local SCHOOL = {
    MAGE = { [0] = "fire", "arcane", "fire", "frost" }, WARLOCK = { [0] = "shadow", "shadow", "shadow", "fire" },
    PRIEST = { [0] = "holy", "holy", "holy", "shadow" }, SHAMAN = { [0] = "nature", "nature", "physical", "nature" },
    DRUID = { [0] = "nature", "arcane", "physical", "nature" }, PALADIN = { [0] = "physical", "holy", "physical", "physical" },
}
-- quest kinds that belong to a season, an event or a battleground
local EVENT_SORTS = { [-22] = true, [-25] = true, [-241] = true, [-284] = true, [-364] = true, [-365] = true, [-366] = true,
                      [-369] = true, [-370] = true, [-374] = true, [-375] = true, [-376] = true }
local CITIES = { [1519] = true, [1537] = true, [1657] = true, [1637] = true, [1638] = true, [1497] = true }
R.CITIES = CITIES

function R.XpForLevel(level) return (XP_TO_LEVEL[level] or 1e9) * (R.xpScale or 1) end

-- what a quest gives at this level: less when it is far below you
function R.QuestXp(q, level)
    local over = level - (q.level > 0 and q.level or level)
    return q.xp * (over <= 5 and 1 or over == 6 and 0.8 or over == 7 and 0.6 or over == 8 and 0.4 or over == 9 and 0.2 or 0.1)
end

local function KillSeconds(me, level, mob)
    local over = (mob or level) - level
    return (24 + 0.5 * level) * me.pace * (over > 0 and 1 + 0.12 * over or math.max(1 + 0.05 * over, 0.6))
end
R.KillSeconds = KillSeconds
local function KillXp(level) return 45 + 5 * level end
function R.GrindRate(me, level) return KillXp(level) / KillSeconds(me, level) end
local function Speed(level) return level >= 40 and 11.2 or 7 end        -- yards a second
R.Speed = Speed

---------------------------------------------------------------------------------------------- places

local function MapOf(zone)
    if not R.maps then
        R.maps = {}
        local data = ns.lib.Support.Get("ZoneDB")
        for _, key in ipairs({ "areaIdToUiMapIdOverride", "areaIdToUiMapId" }) do
            local src = data and data.private and data.private[key]
            local ok, t = pcall(function() return type(src) == "string" and (loadstring or load)(src)() or src end)
            R.maps[#R.maps + 1] = ok and type(t) == "table" and t or {}
        end
    end
    local map = R.maps[1][zone] or R.maps[2][zone]
    return map ~= 0 and map or nil
end

-- A spot in a zone (0 to 100) as yards in the world: continent, x, y. Zones the game has no map for become
-- their own little world.
local function Transform(zone)
    R.zones = R.zones or {}
    local t = R.zones[zone]
    if t then return t end
    t = { c = "zone" .. zone, x0 = 0, y0 = 0, dx = -3000, dy = -4500, map = MapOf(zone) }
    if t.map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, c, a, b = pcall(function()
            local c1, p = C_Map.GetWorldPosFromMapPos(t.map, CreateVector2D(0, 0))
            local _, q = C_Map.GetWorldPosFromMapPos(t.map, CreateVector2D(1, 1))
            return c1, { p:GetXY() }, { q:GetXY() }
        end)
        if ok and c and a[1] and b[1] and a[1] ~= b[1] then
            t.c, t.x0, t.y0, t.dx, t.dy = c, a[1], a[2], b[1] - a[1], b[2] - a[2]
        end
    end
    R.zones[zone] = t
    return t
end
R.Transform = Transform

local function Place(area, at)
    if not at or not at[1] or at[1] <= 0 then return nil end             -- -1: inside a dungeon
    local t = Transform(area)
    return { zone = ns.ParentZone(area), area = area, mx = at[1], my = at[2], c = t.c,
             x = t.x0 + t.dx * at[2] / 100, y = t.y0 + t.dy * at[1] / 100 }
end
R.Place = Place

local function Dist(a, b)
    if a.c ~= b.c then return 1e6 end
    return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end
R.Dist = Dist

-- seconds from one zone to another: running when it's near, otherwise flying part of the way
local function Travel(a, b, level)
    if not a or not b then return 0 end
    if a.c ~= b.c then return 900 end
    local d = Dist(a, b)
    return math.min(d * 1.3 / Speed(level), 120 + d / 22)
end

-- The flight masters of the character's side, from QuestieDB: places with who. Read once.
local DRUIDS = { [11798] = true, [11800] = true }                       -- they only fly druids
local function Masters(lib, breathe)
    local bit = lib.Enum and lib.Enum.npcFlags and lib.Enum.npcFlags.FLIGHT_MASTER
    if R.masters or not bit or not lib.Npc.npcFlags or not lib.Npc.GetAllIds then return end
    local out, side = {}, (UnitFactionGroup("player") or ""):sub(1, 1)
    for _, id in ipairs(lib.Npc.GetAllIds()) do
        breathe()
        if (lib.Npc.npcFlags(id) or 0) % (bit * 2) >= bit and not DRUIDS[id] then
            local friends = lib.Npc.friendlyToFaction(id)
            for area, list in pairs(friends and friends:find(side, 1, true) and lib.Npc.spawns(id) or {}) do
                local p = Place(area, list[1])
                if p then p.who, p.id = lib.Npc.name(id), id; out[#out + 1] = p end
            end
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    R.masters = out
end

-- false when the game says you haven't found this flight master yet. Also notes what the game calls the place.
local function Known(master)
    local map = C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap and Transform(master.area).map
    local ok, nodes = pcall(function() return map and C_TaxiMap.GetTaxiNodesForMap(map) end)
    local best, far
    for _, n in ipairs(ok and nodes or {}) do
        if n.position then
            local d = (n.position.x * 100 - master.mx) ^ 2 + (n.position.y * 100 - master.my) ^ 2
            if d < 100 and (not best or d < far) then best, far = n, d end
        end
    end
    master.place = best and type(best.name) == "string" and best.name:match("^[^,]+") or nil
    return not (best and best.isUndiscovered)
end

-- The flight master to talk to, and the one to land at, when flying is clearly faster than running
function R.Flight(from, to, level)
    if not R.masters or not from or not to or from.c ~= to.c then return nil end
    local a, b, near, there
    for _, m in ipairs(R.masters) do
        if m.c == from.c then
            local d, e = Dist(from, m), Dist(m, to)
            if not a or d < near then a, near = m, d end
            if (not b or e < there) and Known(m) then b, there = m, e end
        end
    end
    if not a or not b or a == b then return nil end
    local run = 1.3 / Speed(level)
    if (near + there) * run + 40 + Dist(a, b) / 22 < 0.7 * Dist(from, to) * run then return a, b end
end

-- the few spots where most of these creatures or objects stand
local function Spots(entity, ids, prefer)
    local cells, inside = {}, false
    for _, id in ipairs(ids) do
        for area, list in pairs(entity.spawns(id) or {}) do
            for _, at in ipairs(list) do
                local p = Place(area, at)
                if p then
                    local key = p.zone .. ":" .. tostring(p.c) .. ":" .. math.floor(p.x / AREA) .. ":" .. math.floor(p.y / AREA)
                    local c = cells[key]
                    if not c then
                        c = { zone = p.zone, area = p.area, c = p.c, x = 0, y = 0, mx = 0, my = 0, n = 0 }
                        cells[key] = c
                    end
                    c.n = c.n + 1
                    for _, k in ipairs({ "x", "y", "mx", "my" }) do c[k] = c[k] + p[k] end
                else
                    inside = true
                end
            end
        end
    end
    local out = {}
    for _, c in pairs(cells) do
        for _, k in ipairs({ "x", "y", "mx", "my" }) do c[k] = c[k] / c.n end
        out[#out + 1] = c
    end
    table.sort(out, function(a, b)
        local pa, pb = a.zone == prefer, b.zone == prefer
        if pa ~= pb then return pa end
        if a.n ~= b.n then return a.n > b.n end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    for i = #out, 6, -1 do out[i] = nil end
    return out, inside and #out == 0
end

-- Where the work of a stop is spread over: circles { c, x, y, r, zone, area, mx, my } in yards. Work with one fixed place has none.
local REACH, WIDE = 70, 140                                             -- the next one of the same patch, and how far a patch may go
local function Patch(work, at)
    local all, patch = {}, {}
    for _, id in ipairs(work.src and work.src[2] or {}) do
        for area, list in pairs(work.src[1].spawns(id) or {}) do
            for _, p in ipairs(list) do
                p = Place(area, p)
                if p and Dist(p, at) <= WIDE then all[#all + 1] = p end
            end
        end
    end
    if #all < 2 then return nil end
    table.sort(all, function(a, b) return Dist(a, at) < Dist(b, at) end)
    patch[1] = table.remove(all, 1)
    local i = 1
    while patch[i] do                                                    -- whatever stands near one of the patch belongs to it
        for k = #all, 1, -1 do
            if Dist(patch[i], all[k]) <= REACH then patch[#patch + 1] = table.remove(all, k) end
        end
        i = i + 1
    end
    local x, y, far = 0, 0, {}
    for _, p in ipairs(patch) do x, y = x + p.x / #patch, y + p.y / #patch end
    local mid = { c = at.c, x = x, y = y }
    for _, p in ipairs(patch) do far[#far + 1] = Dist(p, mid) end
    table.sort(far)
    mid.r = far[math.ceil(#far * 0.9)] + 15                              -- a straggler doesn't make it bigger
    return #patch > 1 and mid.r >= 25 and mid or nil
end

function R.Areas(stop)
    if stop.areas then return stop.areas end
    local out = {}
    for _, a in ipairs(stop.work) do
        local new = Patch(a.q.work[a.i], a.at)
        for _, old in ipairs(out) do                                     -- two quests in the same patch: one circle around both
            local d = new and Dist(old, new) or 0
            if new and d < math.max(old.r, new.r) then
                local big, small = old.r >= new.r and old or new, old.r >= new.r and new or old
                local r = math.max(big.r, (d + big.r + small.r) / 2)
                local t = d > 0 and (r - big.r) / d or 0
                old.x, old.y, old.r = big.x + (small.x - big.x) * t, big.y + (small.y - big.y) * t, r
                new = nil
            end
        end
        out[#out + 1] = new
    end
    for _, a in ipairs(out) do                                           -- and as a place on the map
        local t = Transform(stop.area)
        a.area, a.mx, a.my = stop.area, (a.y - t.y0) / t.dy * 100, (a.x - t.x0) / t.dx * 100
    end
    stop.areas = out
    return out
end

---------------------------------------------------------------------------------------------- mobs and the class

-- What your own fights taught Mob Stats. Everything about its saved data is in this one function.
local function Known(id)
    local ms = IdiotCheckMobStats
    if type(ms) ~= "table" or not ms.Learn then return nil end
    local ok, tally, danger, kinds = pcall(function()
        local all, list = {}, {}
        for _, s in ipairs({ "physical", "holy", "fire", "nature", "frost", "shadow", "arcane" }) do all[s] = ms.Learn.Tally(id, s) end
        for _, k in ipairs(ms.Abilities and ms.Abilities.Kinds(id) or {}) do list[k.kind.key] = true end
        local d = type(IdiotCheckMobStats_Learned) == "table" and IdiotCheckMobStats_Learned.danger
        return all, d and d[UnitGUID("player") or ""] and d[UnitGUID("player")][id], list
    end)
    if ok then return tally, danger, kinds end
end

local GUESS = { fire = { "fire", "flame", "magma", "lava", "ember", "cinder", "molten" }, frost = { "frost", "ice ", "snow", "glacial" },
                arcane = { "arcane", "mana " }, shadow = { "shadow", "void" }, nature = {}, holy = {}, physical = {} }
local CASTER_TROUBLE = { silence = true, drain = true }
local MELEE_TROUBLE = { disarm = true, thorns = true, flee = true, root = true }

-- How much longer this kind of mob takes this character, and why: 1 is normal. why: resists, danger, silence...
function R.MobFactor(me, id, name)
    me.mobs = me.mobs or {}
    local known = me.mobs[id]
    if known then return known[1], known[2] end
    local factor, why = 1, nil
    local tally, danger, kinds = Known(id)
    local t = tally and tally[me.school]
    if t and (t.n or 0) >= 4 then
        local bad = (t.i + t.r + 0.5 * t.p + (me.school == "physical" and 0.5 * (t.d + t.a + t.b + t.m) or 0)) / t.n
        if bad >= 0.2 then factor, why = 1 / math.max(1 - bad, 0.35), bad >= 0.6 and "immune" or "resists" end
    elseif me.school ~= "physical" and name then
        local low = " " .. name:lower() .. " "
        for _, w in ipairs(GUESS[me.school] or {}) do
            if low:find(w, 1, true) then factor, why = 1.35, "may resist" break end
        end
    end
    for kind in pairs(kinds or {}) do
        if (me.style == "caster" and CASTER_TROUBLE or MELEE_TROUBLE)[kind] and me.style ~= "ranged" then
            factor, why = factor * 1.15, why or kind
        end
    end
    if danger and ((danger.k or 0) > 0 or (danger.avg or 0) >= 45) then
        factor, why = factor * math.min(1.25 + 0.15 * (danger.k or 0), 1.9), (danger.k or 0) > 0 and "killed you" or "hits hard"
    end
    me.mobs[id] = { factor, why }
    return factor, why
end

---------------------------------------------------------------------------------------------- reading the quests

-- "Kill 10 Kobold Miners" and "Bring 8 Gold Dust": the number in front of the name
local function CountIn(text, name)
    if not name or name == "" then return nil end
    local at = text:find(name, 1, true)
    if not at and #name > 5 then at = text:find(name:sub(1, -3), 1, true) end      -- Wolf, Wolves
    if not at then return nil end
    local n = text:sub(1, at - 1):match("(%d+)%D?%s*$") or text:sub(at + #name):match("^e?s?%s*x?%s?(%d+)")
    return tonumber(n)
end

-- how often a mob drops an item, 0 to 1
local function DropRate(item, npc)
    if not R.drops then
        R.drops = {}
        local data = ns.lib.Support.Get("QuestieClassicItemDrops")
        for _, key in ipairs({ "cmangosData", "wowheadData" }) do
            local src = data and data[key]
            if type(src) == "string" then
                for id, body in src:gmatch("%[(%d+)%] = (%b{})") do R.drops[tonumber(id)] = body end
            end
        end
    end
    local body = R.drops[item]
    local rate = type(body) == "string" and tonumber(body:match("%[" .. npc .. "%] = ([%d%.]+)"))
    return rate and math.max(math.min(rate / 100, 1), 0.05) or nil
end

R.DropRate = DropRate

-- One thing a quest wants done: { secs, kills, spots = {...}, name, count, mob, why, elite }
local function KillWork(lib, me, ids, count, prefer, perKill)
    local N = lib.Npc
    local spots, inside = Spots(N, ids, prefer)
    local first, elite, one = ids[1], true, 0
    for _, id in ipairs(ids) do
        local rank = N.rank(id) or 0
        if rank == 0 or rank == 4 then elite = false end
    end
    for _, s in ipairs(spots) do one = one + s.n end
    if not perKill then count = count or (one <= 2 and 1 or 8) end
    local kills = (count or 6) / (perKill or 1)
    local name = N.name(first) or "?"
    local factor, why = R.MobFactor(me, first, name)
    local level = N.maxLevel(first) or 0
    return { kind = "kill", mob = first, name = name, kills = kills, count = count, level = level, factor = factor, why = why,
             spots = spots, inside = inside, elite = elite, src = { N, ids } }
end

-- The one or two of these you'll see the most of, by name: "Giant Grizzled Bear or Ferocious Grizzled Bear"
local function Usual(entity, ids, home)
    local list, seen = {}, {}
    for _, id in ipairs(ids) do
        local n, name = 0, entity.name(id)
        for area, at in pairs(entity.spawns(id) or {}) do if ns.ParentZone(area) == home then n = n + #at end end
        if name and not seen[name] then seen[name] = true; list[#list + 1] = { name = name, n = n, id = id } end
    end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.id < b.id end)
    local a, b = list[1], list[2]
    return a and (b and b.n * 3 >= a.n and b.n > 1 and a.name .. " or " .. b.name or a.name) or nil
end

-- the capitals of the other side
local FOES = { A = { [1637] = true, [1497] = true, [1638] = true }, H = { [1519] = true, [1537] = true, [1657] = true } }

-- from, to: where it can be got and handed in when that isn't with someone outside (an item, a dungeon)
local function Read(lib, me, id, from, to)
    local Q = lib.Quest
    local sort = Q.zoneOrSort(id) or 0
    if EVENT_SORTS[sort] then return nil end
    local text = table.concat(Q.objectivesText(id) or {}, " ")
    if text:find("no longer available", 1, true) then return nil end
    local q = { id = id, name = Q.name(id) or ("Quest " .. id), level = Q.questLevel(id) or 0, need = Q.requiredLevel(id) or 0,
                active = C_QuestLog.IsOnQuest(id) and true or false, work = {} }
    local home = sort > 0 and ns.ParentZone(sort) or nil
    -- who gives it and who takes it
    local function People(list, side)
        local out = {}
        for kind, entity in ipairs({ lib.Npc, lib.Object }) do
            local ids = {}
            for _, who in ipairs(list and list[kind] or {}) do
                local friends = kind == 1 and entity.friendlyToFaction(who)
                if kind == 2 or not friends or friends:find(side, 1, true) then ids[#ids + 1] = who end
            end
            for _, who in ipairs(ids) do
                for _, s in ipairs((Spots(entity, { who }, home))) do
                    s.who, s.object = entity.name(who) or "?", kind == 2
                    out[#out + 1] = s
                end
            end
        end
        return out
    end
    local side = (UnitFactionGroup("player") or ""):sub(1, 1)
    q.start, q.finish = People(Q.startedBy(id), side), People(Q.finishedBy(id), side)
    if from and #q.start == 0 then q.start = from end
    if to and #q.finish == 0 then q.finish = to end
    if #q.finish == 0 or (#q.start == 0 and not q.active) then return nil end
    home = home or q.finish[1].zone
    local o = Q.objectives(id) or {}
    -- "Punish 5 Deathguards": the only number in the text belongs to the only thing to do
    local only = #(o[1] or {}) + #(o[2] or {}) + #(o[3] or {}) + #(o[5] or {}) == 1 and select(2, text:gsub("%d+", "")) == 1
        and tonumber(text:match("%d+")) or nil
    if only and (only < 1 or only > 40) then only = nil end
    -- someone of your own side who isn't to be fought: talk to them
    local low = text:lower()
    local peace = not (low:find("slay") or low:find("kill") or low:find("defeat") or low:find("beat ")) and (low:find("speak") or low:find("learn") or low:find("inspect"))
    for _, e in ipairs(o[1] or {}) do
        local friends = peace and lib.Npc.friendlyToFaction(e[1])
        if friends and friends:find(side, 1, true) then
            local spots, inside = Spots(lib.Npc, { e[1] }, home)
            local name = lib.Npc.name(e[1]) or "?"
            q.work[#q.work + 1] = { kind = "go", name = name, say = (low:find("inspect") and "Look at " or "Talk to ") .. name, spots = spots, inside = inside, each = 15, count = 1 }
        else q.work[#q.work + 1] = KillWork(lib, me, { e[1] }, CountIn(text, lib.Npc.name(e[1])) or only, home) end
    end
    for _, e in ipairs(o[5] or {}) do
        q.work[#q.work + 1] = KillWork(lib, me, e[1], CountIn(text, e[3]) or CountIn(text, lib.Npc.name(e[2])) or only, home)
    end
    for _, e in ipairs(o[2] or {}) do
        local spots, inside = Spots(lib.Object, { e[1] }, home)
        local name = lib.Object.name(e[1]) or "?"
        q.work[#q.work + 1] = { kind = "use", name = name, count = CountIn(text, name) or 1, spots = spots, inside = inside, each = 15, src = { lib.Object, { e[1] } } }
    end
    for _, e in ipairs(o[3] or {}) do
        local item, w = e[1], nil
        local name = lib.Item.name(item) or "?"
        local count = CountIn(text, name) or only or 1
        local mobs, things = lib.Item.npcDrops(item), lib.Item.objectDrops(item)
        if things then
            local spots, inside = Spots(lib.Object, things, home)
            if #spots > 0 or not mobs then w = { kind = "gather", spots = spots, inside = inside, each = 18, src = { lib.Object, things }, from = Usual(lib.Object, things, home) } end
        end
        if not w and mobs then
            -- the best of the mobs in the quest's own zone
            local best, rate, any, much = nil, 0, nil, 0
            local function Normal(npc) local rank = lib.Npc.rank(npc) or 0 return rank == 0 or rank == 4 end
            for i, npc in ipairs(mobs) do
                if i > 60 then break end
                local r = DropRate(item, npc) or 0.35
                local at = lib.Npc.zoneID(npc)
                local v = r + (Normal(npc) and r >= 0.1 and 1 or 0)         -- an elite only when nothing else has it
                if not any or v > much then any, much = npc, v end
                if at and ns.ParentZone(at) == home and v > rate then best, rate = npc, v end
            end
            rate = best and DropRate(item, best) or 0.35
            local use, same = best or any, {}
            rate = best and rate or DropRate(item, use) or 0.35
            for i, npc in ipairs(mobs) do
                if i > 60 then break end
                local at = lib.Npc.zoneID(npc)
                if npc ~= use and Normal(npc) == Normal(use) and at and ns.ParentZone(at) == home and (DropRate(item, npc) or 0.35) >= rate * 0.6 then
                    same[#same + 1] = npc
                end
            end
            table.insert(same, 1, use)
            w = KillWork(lib, me, same, count, home, rate)
            w.from = Usual(lib.Npc, same, home) or w.name
        end
        if w then
            w.item, w.itemName, w.count = item, name, count
            q.work[#q.work + 1] = w
        elseif item ~= (Q.sourceItemId(id) or 0) and not (C_Item.GetItemCount and (C_Item.GetItemCount(item, true) or 0) >= count) then
            q.odd, q.needs = true, true                                 -- bought, crafted or from another quest
        end
    end
    -- walking with someone, or fighting off waves, takes its time
    local slow = text:find("[Ee]scort") or text:find("[Pp]rotect") or text:find("[Dd]efend") or text:find("safe")
    local trigger = Q.triggerEnd(id)
    if trigger and type(trigger[2]) == "table" then
        local spots = {}
        for area, list in pairs(trigger[2]) do
            local p = Place(area, list[1])
            if p then p.n = 1; spots[#spots + 1] = p end
        end
        q.work[#q.work + 1] = { kind = "go", name = trigger[1], spots = spots, inside = #spots == 0,
                                each = slow and 150 or 20, count = 1, slow = slow and true }
    elseif #q.work == 0 and (Q.specialFlags(id) or 0) % 4 >= 2 then
        -- something has to happen that the data doesn't describe: the quest text does
        q.work[1] = { kind = "go", name = q.name, spots = #q.start > 0 and q.start or q.finish, each = 150, count = 1, slow = true }
    end
    for _, w in ipairs(q.work) do
        -- what the other side meets in its own capital isn't for you: a demon to be summoned comes at your trainer's
        local foes = FOES[side] or {}
        for i = #w.spots, 1, -1 do if foes[w.spots[i].zone] then table.remove(w.spots, i); w.home = true end end
        if w.home and #w.spots == 0 then w.spots = #q.start > 0 and q.start or q.finish end
        q.group = q.group or w.elite or w.inside
        q.deep = q.deep or w.inside
        if #w.spots == 0 then q.odd, q.lost = true, true end               -- Learn.lua may know where
    end
    q.home = home
    -- what has to come before it
    q.single, q.all = Q.preQuestSingle(id), Q.preQuestGroup(id)
    q.exclusive = Q.exclusiveTo(id)
    local from, parent = Q.availableStartingWith(id) or 0, Q.parentQuest(id) or 0
    if from ~= 0 then q.from = from end
    if parent ~= 0 then q.parent = parent end
    return q
end

R.Read, R.Travel = Read, Travel

---------------------------------------------------------------------------------------------- the simulation

-- What is done, taken and worn at some point of the plan. Copies share nothing that changes.
local function Copy(s)
    local out = { level = s.level, xp = s.xp, pos = s.pos, time = s.time, done = {}, log = {}, logged = s.logged, worn = {},
                  here = s.here, inside = s.inside, failed = s.failed, other = s.other }
    for k in pairs(s.done) do out.done[k] = true end
    for k, st in pairs(s.log) do
        local done = {}
        for i, v in pairs(st.done or {}) do done[i] = v end
        out.log[k] = { done = done }
    end
    for k, v in pairs(s.worn) do out.worn[k] = v end
    return out
end

local function IsDone(s, id)
    id = math.abs(id)
    return s.done[id] or C_QuestLog.IsQuestFlaggedCompleted(id)
end

-- can it be picked up now?
local function Open(R_, s, q)
    if s.log[q.id] or s.done[q.id] or s.failed and s.failed[q.id] or q.need > s.level then return false end
    if q.level > 0 and (q.level > s.level + R_.me.above or s.level - q.level > 7) then return false end
    if q.parent and not s.log[q.parent] then return false end
    if q.from and not IsDone(s, q.from) and not s.log[q.from] then return false end
    for _, other in ipairs(q.exclusive or {}) do if s.done[other] or s.log[other] then return false end end
    if q.single then
        local any = false
        for _, p in ipairs(q.single) do any = any or IsDone(s, p) end
        if not any then return false end
    end
    for _, p in ipairs(q.all or {}) do
        local ok = IsDone(s, p)
        if not ok then
            local other = R_.quests[math.abs(p)]
            for _, x in ipairs(other and other.exclusive or {}) do ok = ok or IsDone(s, x) end
        end
        if not ok then return false end
    end
    return true
end

local function Seconds(plan, s, w)
    if w.kind == "kill" then
        return w.kills * (KillSeconds(plan.me, s.level, w.level > 0 and w.level or nil) * w.factor) * (w.left or 1)
    end
    return (w.count or 1) * w.each * (w.left or 1)
end

local function AddXp(s, xp)
    s.xp = s.xp + xp
    while s.level < R.MAX and s.xp >= R.XpForLevel(s.level) do
        s.xp = s.xp - R.XpForLevel(s.level)
        s.level = s.level + 1
    end
end

local function InZone(spots, zone)
    for _, s in ipairs(spots) do if s.zone == zone then return true end end
end

-- in the log with nothing left but handing it in
local function Ready(q, st)
    if not st then return false end
    for i in ipairs(q.work) do if not (st.done and st.done[i]) then return false end end
    return true
end

-- there and back again, to hand something in; nil for another continent
local function RoundTrip(s, from, to)
    return from and from.c == to.c and 2 * Travel(from, to, s.level) or nil
end

-- One for a group that was taken all the same: the player means to do it. Not in a dungeon, and not long before its level.
local function Meant(s, q) return s.log[q.id] and not q.deep and q.level <= s.level + 1 end

-- Is this quest worth doing as part of a stay in this zone?
local function Suits(plan, s, q, zone)
    if plan.skip and plan.skip[q.id] then return false end
    if Ready(q, s.log[q.id]) then return InZone(q.finish, zone) end      -- however it was done
    if q.odd or q.group and not Meant(s, q) or q.aside or q.leave and not s.log[q.id] then return false end
    if not s.log[q.id] and not InZone(q.start, zone) then return false end
    -- one in the log can be worked on here and handed in later
    local secs, kills, left = 0, 0, 0
    if not InZone(q.finish, zone) and not (s.log[q.id] and #q.work > 0) then
        if #q.work == 0 then return false end
        -- it ends elsewhere: the trip counts too, unless there's something to hand in there anyway
        local trip = RoundTrip(s, q.start[1], q.finish[1])
        if not trip then return false end
        for id in pairs(s.log) do
            local other = plan.quests[id]
            if other and other.finish[1].zone == q.finish[1].zone then trip = 0 end
        end
        secs = trip
    end
    local st = s.log[q.id]
    for i, w in ipairs(q.work) do
        local done = st and st.done and st.done[i]
        if not done and not InZone(w.spots, zone) then return false end
        left = left + (done and 0 or 1)
        secs = secs + (done and 0 or Seconds(plan, s, w))
        kills = kills + (w.kind == "kill" and w.kills or 0)
    end
    if left == 0 then return InZone(q.finish, zone) end                 -- only talking or handing in: quick, and it often opens more
    -- slower than just killing mobs: leave it
    local xp = R.QuestXp(q, s.level) + kills * KillXp(s.level)
    return q.keep or q.must or q.group or xp / (secs + 40) >= (plan.slack or 0.6) * R.GrindRate(plan.me, s.level)
end

-- The other zone a quest is all about, when it can be taken here and is only an errand there
local function Errand(q, zone)
    if q.odd or q.group or #q.work > 0 or not InZone(q.start, zone) or InZone(q.finish, zone) then return nil end
    return q.finish[1].zone
end

local function Nearest(spots, zone, pos)
    local best, far
    for _, s in ipairs(spots) do
        if s.zone == zone then
            local d = pos and Dist(pos, s) or -s.n
            if not best or d < far then best, far = s, d end
        end
    end
    return best, far
end

-- A trip to another zone to hand in what is ready there, taking along quests that only need talking: the ones that follow
-- there, and errands to the zone you come from. all: also what isn't worth the walk by itself.
-- Returns the stops, the state after them, the XP and the seconds, or nil.
local function Trip(plan, s, zone, to, ready, from)
    local try, stops, sum, secs, back = Copy(s), {}, 0, 0, 0
    local pos = s.inside == to and s.here or nil
    local there = pos and 0 or from and from.c == ready[1].at.c and Travel(from, ready[1].at, s.level)
    if not there then return nil end
    if #ready > 0 then back = Travel(ready[1].at, from or ready[1].at, s.level) end
    local logged = s.other or 0
    for _ in pairs(try.log) do logged = logged + 1 end
    local must = {}
    for _, r in ipairs(ready) do must[r.q.id] = true end
    while #stops < 12 do
        local best, far
        local function Try(kind, q, spots)
            local at, d = Nearest(spots, to, pos)
            if not at then return end
            d = pos and d < 1e6 and d or 0
            if best and d >= far then return end
            -- one that is ready is worth some steps more, as long as it isn't all across a zone for next to nothing
            local least = must[q.id] and (d <= 300 and 0 or 0.3) or 1
            if R.QuestXp(q, s.level) / (d * 1.3 / Speed(s.level) + 16) < least * R.GrindRate(plan.me, s.level) then return end
            best, far = { kind = kind, q = q, at = at }, d
        end
        for id, st in pairs(try.log) do
            local q = plan.quests[id]
            if q and InZone(q.finish, to) and Ready(q, st) and not (plan.skip and plan.skip[id]) then Try("finish", q, q.finish) end
        end
        if logged < LogSize() then
            for _, q in ipairs(plan.byZone[to] or {}) do
                if #q.work == 0 and not q.odd and not q.group and not (plan.skip and plan.skip[q.id]) and InZone(q.start, to)
                    and (InZone(q.finish, zone) or InZone(q.finish, to) and (q.single or q.all or q.from)) and Open(plan, try, q) then
                    Try("start", q, q.start)
                end
            end
        end
        if not best then break end
        local at, q = best.at, best.q
        local stop = stops[#stops]
        if not stop or Dist(stop, at) > HERE then
            stop = { trip = true, zone = to, area = at.area, mx = at.mx, my = at.my, c = at.c, x = at.x, y = at.y, start = {}, work = {},
                     finish = {}, who = at.who, secs = far * 1.3 / Speed(s.level) + (stop and 0 or there), walk = far }
            stops[#stops + 1] = stop
            secs = secs + stop.secs
            pos = at
        end
        table.insert(stop[best.kind], best)
        stop.secs, secs = stop.secs + 8, secs + 8
        if best.kind == "finish" then
            local xp = R.QuestXp(q, s.level)
            sum, stop.xp = sum + xp, (stop.xp or 0) + xp
            try.done[q.id], try.log[q.id] = true, nil
            logged = logged - 1
        else
            try.log[q.id] = {}
            logged = logged + 1
            must[q.id] = true
            if InZone(q.finish, zone) then sum = sum + R.QuestXp(q, s.level) end   -- handed in back here
        end
    end
    if #stops == 0 then return nil end
    return stops, try, sum, secs + back, back
end

-- Goes through a zone: always to the stop with the most to do for the way there. Changes s.
-- s.arriving: still on the way to the zone. s.aim: the place the player is going to now, kept unless another is much better.
-- Returns the stay, or nil when there's nothing to do.
-- way: how it chooses. { batch = how much coming back once more counts, pull = how much it goes for places with much to do,
-- detour = how far off the way something may lie to be done first, wait = how much a place is put off while other quests still open
-- more to do there }
R.WAYS = { { batch = 1, pull = 0.6, detour = 0.15 }, { batch = 0, pull = 0.6, detour = 0.15 }, { batch = 0.5, pull = 0.6, detour = 0.15 },
           { batch = 2, pull = 0.6, detour = 0.15 }, { batch = 1, pull = 0.3, detour = 0.3 }, { batch = 1, pull = 1, detour = 0.15 },
           { batch = 2, pull = 0.3, detour = 0.15 }, { batch = 0.5, pull = 1, detour = 0.3 },
           { batch = 1, pull = 0.6, detour = 0.15, wait = 1 }, { batch = 0, pull = 0.6, detour = 0.15, wait = 3 }, { batch = 2, pull = 0.6, detour = 0.15, wait = 3 },
           { batch = 1, pull = 1, detour = 0.15, wait = 3 } }
function R.Closer(far) return far * 0.85 - 10 end

-- the quests of a zone with work around this spot
local function Beside(plan, zone, at)
    plan.beside = plan.beside or {}
    local out = plan.beside[at]
    if out then return out end
    out = {}
    for _, q in ipairs(plan.byZone[zone] or {}) do
        local close = false
        for _, w in ipairs(q.work) do for _, p in ipairs(w.spots) do close = close or Dist(p, at) <= AREA end end
        if close and InZone(q.start, zone) then out[#out + 1] = q end
    end
    plan.beside[at] = out
    return out
end

-- Will this quest open by doing others that can be done here now, without this one? deep: how many are in between
local function Comes(plan, s, q, zone, without, deep)
    if q.odd or q.group or q.aside or q.leave or plan.skip and plan.skip[q.id] or q.need > s.level or q.level > s.level + plan.me.above then return false end
    for _, other in ipairs(q.exclusive or {}) do if s.done[other] or s.log[other] then return false end end
    local function Before(id)
        id = math.abs(id)
        if IsDone(s, id) then return true end
        local p = plan.quests[id]
        if not p or id == without.id or p.odd or p.group then return false end
        if s.log[id] then return InZone(p.finish, zone) end
        if not InZone(p.start, zone) or not InZone(p.finish, zone) then return false end
        return Open(plan, s, p) or deep < 3 and Comes(plan, s, p, zone, without, deep + 1)
    end
    if q.parent or q.from and not IsDone(s, q.from) then return false end
    local any = not q.single
    for _, id in ipairs(q.single or {}) do any = any or Before(id) end
    for _, id in ipairs(q.all or {}) do any = any and Before(id) end
    return any
end

-- how many quests are still to open for the place where this work is
local function Coming(plan, s, zone, a, mine)
    local n = 0
    for _, q in ipairs(Beside(plan, zone, a.at)) do
        if q ~= a.q and not s.done[q.id] and not mine[q.id] and not s.log[q.id] and not Open(plan, s, q) and Comes(plan, s, q, zone, a.q, 1) then n = n + 1 end
    end
    return math.min(n, 3)
end

function R.Stay(plan, s, zone, breathe, way)
    way = way or R.WAYS[1]
    local stay = { zone = zone, from = s.level, fromXp = s.xp, stops = {}, quests = 0, xp = 0, secs = 0, walk = 0, rewards = {},
                   gain = 0, killSecs = 0, badSecs = 0, warnings = {}, tripXp = 0, tripSecs = 0 }
    local list = {}
    for _, q in ipairs(plan.byZone[zone] or {}) do list[#list + 1] = q end
    local todo = {}          -- questID -> { [index of work] = true } still to do
    for id, st in pairs(s.log) do
        todo[id] = {}
        local q = plan.quests[id]
        for i in ipairs(q and q.work or {}) do if not (st.done and st.done[i]) then todo[id][i] = true end end
    end
    stay.ready = {}                                                     -- what can be handed in right now
    local mine, logged = {}, s.other or 0
    for id in pairs(s.log) do
        logged = logged + 1
        local q = plan.quests[id]
        if q and Suits(plan, s, q, zone) then
            mine[id] = true
            if Ready(q, s.log[id]) then stay.ready[id] = true end
        end
    end
    -- Quests that are ready to be handed in elsewhere: the trip, when it earns at least as much as staying, or when the zone
    -- is done, a bit less. Being there already, always.
    local asked
    local function Away(last)
        local by, sign = {}, { tostring(s.level), tostring(last) }
        for id, st in pairs(s.log) do
            local q = plan.quests[id]
            if q and Ready(q, st) and not InZone(q.finish, zone) and not (plan.skip and plan.skip[id]) then
                local to = q.finish[1].zone
                by[to] = by[to] or {}
                table.insert(by[to], { q = q, at = q.finish[1] })
                sign[#sign + 1] = id
            end
        end
        local inside = s.inside
        if inside and inside ~= zone then by[inside] = by[inside] or {} end
        table.sort(sign, function(a, b) return tostring(a) < tostring(b) end)
        sign = table.concat(sign, " ")
        if sign == asked and not inside then return false end
        asked = sign
        local best, value
        for to, ready in pairs(by) do
            breathe()
            table.sort(ready, function(a, b) return a.q.id < b.q.id end)
            local stops, after, xp, secs, back = Trip(plan, s, zone, to, ready, s.pos or s.here)
            if stops then
                local v = xp / secs / R.GrindRate(plan.me, s.level)
                -- one more quest for that place is being worked on: rather go once, for both
                local need = to == inside and 0 or last and 0.6 or 1
                for id in pairs(mine) do
                    local q = plan.quests[id]
                    if not last and next(todo[id] or {}) and InZone(q.finish, to) and not InZone(q.finish, zone) then need = math.max(need, 1.5) end
                end
                if to == inside then v = v + 100 end
                if v >= need and (not best or v > value or v == value and to < best.to) then
                    best, value = { to = to, stops = stops, after = after, back = back }, v
                end
            end
        end
        s.inside = nil
        if not best then return false end
        for i, stop in ipairs(best.stops) do
            if i == #best.stops then stop.secs = stop.secs + best.back end
            stay.quests, stay.xp = stay.quests + #stop.finish, stay.xp + (stop.xp or 0)
            stay.tripXp, stay.tripSecs = stay.tripXp + (stop.xp or 0), stay.tripSecs + stop.secs
            AddXp(s, stop.xp or 0)
            stop.level = s.level
            stay.secs, stay.walk = stay.secs + stop.secs, stay.walk + stop.walk
            s.time = s.time + stop.secs
            stay.stops[#stay.stops + 1] = stop
        end
        s.done, s.log, logged = best.after.done, best.after.log, s.other or 0
        for id, st in pairs(s.log) do
            logged = logged + 1
            local q = plan.quests[id]
            if not todo[id] then todo[id] = {} end
            if q and not mine[id] and Suits(plan, s, q, zone) then mine[id] = true end
        end
        s.aim = nil
        return true
    end
    local skip, level = {}, nil
    while #stay.stops < 400 do
        breathe()
        Away(false)
        if level ~= s.level then skip, level = {}, s.level end           -- a new level can make a quest worth it
        -- everything that could be done next, with its place
        local acts
        local function Act(kind, q, spots, i)
            local at = Nearest(spots, zone, s.pos)
            if at then acts[#acts + 1] = { kind = kind, q = q, at = at, i = i } end
        end
        repeat
            acts = {}
            for id in pairs(mine) do
                local q, left = plan.quests[id], false
                for i in pairs(todo[id]) do left = true; Act("work", q, q.work[i].spots, i) end
                if not left then Act("finish", q, q.finish) end
            end
            if logged < LogSize() then
                for _, q in ipairs(list) do
                    if not skip[q.id] and Open(plan, s, q) then
                        if Suits(plan, s, q, zone) then Act("start", q, q.start) else skip[q.id] = true end
                    end
                end
            end
        until #acts > 0 or not Away(true)
        if #acts == 0 then break end
        -- the best stop: near, and with much to do
        local cells = {}
        for _, a in ipairs(acts) do
            a.cell = math.floor(a.at.x / 160) .. ":" .. math.floor(a.at.y / 160)
            cells[a.cell] = (cells[a.cell] or 0) + (a.kind == "work" and 0.8 or 1)
        end
        local best, score
        for _, a in ipairs(acts) do
            local d = s.pos and Dist(s.pos, a.at) or 0
            if d >= 1e6 then d = 0 end
            -- handing in now while other work for the same people is still open means coming back once more: count that detour
            if a.kind ~= "work" and s.pos then
                local near, back
                for _, w in ipairs(acts) do
                    if w.kind == "work" then
                        local home = Nearest(w.q.finish, zone, a.at)
                        local far = Dist(s.pos, w.at)
                        if home and Dist(home, a.at) <= AREA and (not near or far < near) then near, back = far, w.at end
                    end
                end
                if back and near < 1e6 then d = d + way.batch * math.max(d + Dist(a.at, back) - near, 0) end
            end
            a.far = d
            local v = (d + 70) / (cells[a.cell] ^ way.pull) * (a.kind == "work" and 0.8 or 1)
            a.wait = way.wait and a.kind == "work" and Coming(plan, s, zone, a, mine) or 0
            if a.wait > 0 then v = v * (1 + way.wait * a.wait) end
            if s.aim and s.aim.c == a.at.c and Dist(s.aim, a.at) <= HERE then v = v * 0.7 end    -- no going back and forth
            if a.q.must or a.q.buff then v = v * 0.7 end                 -- a class quest, a mount, a key, or while a world buff lasts: sooner than the rest
            if not best or v < score or (v == score and a.q.id < best.q.id) then best, score = a, v end
        end
        -- something to hand in that is closer goes first. A clear bit closer, so it doesn't jump back and forth halfway.
        if s.pos then
            local far, near = Dist(s.pos, best.at), nil
            for _, a in ipairs(acts) do
                if a.kind == "finish" and a.far < R.Closer(far) and (not near or a.far < near.far) then near = a end
            end
            best = near or best
        end
        -- what lies on the way there comes first
        if s.pos and s.pos.c == best.at.c then
            local there, far = best.at, Dist(s.pos, best.at)
            local first = far
            for _, a in ipairs(acts) do
                local d = Dist(s.pos, a.at)
                if a.wait == 0 and d < first and d > HERE and d + Dist(a.at, there) - far <= way.detour * far + 30 then best, first = a, d end
            end
        end
        local at = best.at
        local d = s.pos and s.pos.c == at.c and Dist(s.pos, at) or 0
        if s.arriving then d, s.arriving = 0, nil end                   -- the trip to the zone is counted apart
        local stop = { zone = zone, area = at.area, mx = at.mx, my = at.my, c = at.c, x = at.x, y = at.y, start = {}, work = {},
                       finish = {}, who = at.who, secs = d * 1.3 / Speed(s.level), walk = d }
        if #stay.stops == 0 and best.wait == 0 then                      -- what is put off although it's closer, so that the box can say so
            for _, a in ipairs(acts) do
                if a.wait > 0 and s.pos and Dist(s.pos, a.at) < d then stay.putoff = stay.putoff or {}; stay.putoff[#stay.putoff + 1] = a.q end
            end
        end
        s.pos, s.aim = at, nil
        local killed
        for _, a in ipairs(acts) do
            local near = a.kind == "work" and AREA or HERE
            if a == best or Dist(at, a.at) <= near and (a.wait == 0 or best.kind == "work") then
                if a.kind == "finish" then
                    stop.secs = stop.secs + 8
                    stop.finish[#stop.finish + 1] = a
                    stay.quests = stay.quests + 1
                    local xp = R.QuestXp(a.q, s.level)
                    stay.xp = stay.xp + xp
                    AddXp(s, xp)
                    s.done[a.q.id], s.log[a.q.id], mine[a.q.id] = true, nil, nil
                    logged = logged - 1
                    if a.q.reward then
                        local gain, slot = ns.Rewards.Gain(a.q.reward, s.worn, plan.me.total, s.level, true)
                        if gain > 0.004 then
                            stay.gain = stay.gain + gain
                            stay.rewards[#stay.rewards + 1] = { quest = a.q, item = a.q.reward.item, name = a.q.reward.name,
                                                                gain = gain, slot = slot }
                        end
                    end
                elseif a.kind == "start" and logged < LogSize() then
                    stop.secs = stop.secs + 8
                    stop.start[#stop.start + 1] = a
                    s.log[a.q.id], mine[a.q.id], todo[a.q.id] = {}, true, {}
                    logged = logged + 1
                    for i in ipairs(a.q.work) do todo[a.q.id][i] = true end
                elseif a.kind == "work" then
                    local w = a.q.work[a.i]
                    local secs = Seconds(plan, s, w)
                    local shared = 0
                    if w.kind == "kill" then                             -- one kill can count for two quests
                        killed = killed or {}
                        local need = w.kills * (w.left or 1)
                        shared = math.min(killed[w.mob] or 0, need) / math.max(need, 0.01)
                        killed[w.mob] = math.max(killed[w.mob] or 0, need)
                        secs = secs * (1 - shared)
                    end
                    stop.secs = stop.secs + secs
                    stop.work[#stop.work + 1] = a
                    todo[a.q.id][a.i] = nil
                    s.log[a.q.id].done = s.log[a.q.id].done or {}
                    s.log[a.q.id].done[a.i] = true
                    if w.kind == "kill" then
                        local xp = w.kills * KillXp(s.level) * (w.left or 1) * (1 - shared)
                        stay.xp = stay.xp + xp
                        AddXp(s, xp)
                        stay.killSecs = stay.killSecs + secs / w.factor
                        if w.factor > 1.1 then
                            stay.badSecs = stay.badSecs + secs / w.factor
                            stay.warnings[w.mob] = { name = w.name, why = w.why, factor = w.factor }
                        end
                    end
                end
            end
        end
        -- errands to other zones are taken along where you are anyway
        for _, q in ipairs(list) do
            if logged < LogSize() - 5 and Errand(q, zone) and not (plan.skip and plan.skip[q.id]) and Open(plan, s, q) then
                local from = Nearest(q.start, zone, at)
                if from and Dist(at, from) <= HERE then
                    stop.secs = stop.secs + 8
                    stop.start[#stop.start + 1] = { kind = "start", q = q, at = from, to = Errand(q, zone) }
                    s.log[q.id], todo[q.id] = {}, {}
                    logged = logged + 1
                end
            end
        end
        stop.level = s.level
        stay.secs, stay.walk = stay.secs + stop.secs, stay.walk + d
        s.time = s.time + stop.secs
        stay.stops[#stay.stops + 1] = stop
        if s.level >= R.MAX then break end
    end
    -- what was taken but can't be finished goes back, so it doesn't fill the log
    stay.to, stay.toXp = s.level, s.xp
    if #stay.stops == 0 then return nil end
    return stay
end

-- An upgrade makes every fight after it a bit shorter: counted over the next few hours of play
local GEAR_SECONDS = 9000
local function Rate(plan, stay)
    -- trips to other zones say nothing about this one
    local xp, secs = stay.xp - stay.tripXp, stay.secs - stay.tripSecs
    return xp / math.max(secs + stay.travel - stay.gain * GEAR_SECONDS * 0.5, secs * 0.5, 60)
end

-- The same stay gone through in several ways, and the one that earns the most for the time. Changes nothing in s; stay.after is
-- the state at its end.
function R.BestStay(plan, s, zone, breathe, travel)
    local best, value
    for _, way in ipairs(R.WAYS) do
        local try = Copy(s)
        try.arriving, try.aim = s.arriving, s.aim
        local stay = R.Stay(plan, try, zone, breathe, way)
        if stay then
            stay.travel, stay.after, stay.way = travel or 0, try, way
            local v, stop = stay.xp / math.max(stay.secs, 60), stay.stops[1]
            if s.aim and stop.c == s.aim.c and Dist(stop, s.aim) <= HERE then v = v * 1.01 end   -- no change of plan for next to nothing
            if s.way == way then v = v * 1.02 elseif way.wait then v = v * 0.99 end                      -- putting off has to be worth it
            if not best or v > value * 1.001 then best, value = stay, v end
        end
    end
    return best
end

-- The zones worth going to now, best first. Each: a stay with rate (XP an hour), travel (seconds)
function R.Options(plan, s, breathe, last)
    local out = {}
    for zone in pairs(plan.byZone) do
        local open = 0
        for _, q in ipairs(plan.byZone[zone]) do if Open(plan, s, q) then open = open + 1 end end
        for id in pairs(s.log) do
            local q = plan.quests[id]
            if q and (q.home == zone or InZone(q.finish, zone)) then open = open + 1 end
        end
        if open >= 2 then
            local try = Copy(s)
            if zone ~= last then
                local at = R.Center(zone)
                R.Arrive(try, zone)
                local stay = R.Stay(plan, try, zone, breathe)
                if stay then stay.travel = Travel(s.pos, at, s.level); stay.after = try; out[#out + 1] = stay end
            else
                local stay = R.Stay(plan, try, zone, breathe)
                if stay then stay.travel, stay.after = 0, try; out[#out + 1] = stay end
            end
        end
    end
    for _, stay in ipairs(out) do
        stay.rate = Rate(plan, stay) * 3600
        -- a short stop isn't worth the trip, however good it looks on paper
        stay.levels = (stay.xp - stay.tripXp) / R.XpForLevel(stay.from)
        stay.score = stay.rate * math.min(0.55 + 0.45 * math.min(stay.levels, 1.5) / 1.5, 1)
    end
    for i = #out, 1, -1 do if out[i].levels < 0.12 then table.remove(out, i) end end
    table.sort(out, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.zone < b.zone
    end)
    return out
end

-- Quests of this zone that aren't part of the stay, by reason: { skipped = { q, ... }, group, odd, later, away, slow, after, low }
function R.LeftOut(plan, stay)
    local s, zone, out, inside = R.Start(plan, true), stay.zone, {}, {}
    local ready, later = R.Later(plan, zone), {}
    for _, q in ipairs(ready) do later[q.id] = q end
    local function Add(why, q) out[why] = out[why] or {}; table.insert(out[why], q) end
    for _, stop in ipairs(stay.stops) do
        for _, list in ipairs({ stop.start, stop.finish, stop.work }) do for _, a in ipairs(list) do inside[a.q.id] = true end end
    end
    for _, q in ipairs(plan.byZone[zone] or {}) do
        local gone = s.done[q.id] or inside[q.id] or not s.log[q.id] and not InZone(q.start, zone)
        for _, other in ipairs(q.exclusive or {}) do gone = gone or s.done[other] or s.log[other] or inside[other] end
        if not gone then
            q.fromLevel = math.max(q.need, math.min(q.level - plan.me.above, R.MAX))
            local here = InZone(q.finish, zone)
            for _, w in ipairs(q.work) do here = here and (#w.spots == 0 or InZone(w.spots, zone)) end
            if plan.skip and plan.skip[q.id] then Add("skipped", q)
            elseif q.aside then Add(q.aside, q)
            elseif q.leave and not s.log[q.id] then Add("learned", q)
            elseif later[q.id] then gone = true
            elseif q.group then Add("group", q)
            elseif q.odd then Add("odd", q)
            elseif q.fromLevel > s.level and not s.log[q.id] then Add("later", q)
            elseif q.level > 0 and s.level - q.level > 7 then Add("low", q)
            elseif not here then Add("away", q)
            elseif not Suits(plan, s, q, zone) then Add("slow", q)
            elseif q.level > 0 and stay.to - q.level > 7 then Add("low", q)
            else Add("after", q) end
        end
    end
    for _, q in ipairs(ready) do if not inside[q.id] then Add("handin", q) end end
    -- those too low for the character aren't in the plan at all: read them when they are asked for
    plan.repRead = plan.repRead or {}
    for _, id in ipairs(plan.rep or {}) do                              -- nor are those that ask for a reputation you don't have
        if plan.repRead[id] == nil then plan.repRead[id] = Read(ns.lib, plan.me, id) or false end
        local q = plan.repRead[id]
        if q and InZone(q.start, zone) and not (s.done[id] or s.log[id]) then
            q.lacks = ns.LacksText(ns.lib, id)
            if q.lacks then Add("rep", q) end
        end
    end
    plan.lowRead, plan.itemRead = plan.lowRead or {}, plan.itemRead or {}
    if not plan.lowRead[zone] then
        local list, found = {}, {}
        for _, id in ipairs(plan.items or {}) do
            local sort = ns.lib.Quest.zoneOrSort(id) or 0
            if sort > 0 and ns.ParentZone(sort) == zone then
                local need = ns.lib.Quest.requiredLevel(id) or 0
                found[#found + 1] = { id = id, name = ns.lib.Quest.name(id) or "?", level = ns.lib.Quest.questLevel(id) or 0, need = need }
            end
        end
        plan.itemRead[zone] = found
        for _, id in ipairs(plan.low or {}) do
            local sort = ns.lib.Quest.zoneOrSort(id) or 0
            local q = sort > 0 and ns.ParentZone(sort) == zone and Read(ns.lib, plan.me, id)
            if q and InZone(q.start, zone) then list[#list + 1] = q end
        end
        plan.lowRead[zone] = list
    end
    for _, q in ipairs(plan.itemRead[zone]) do
        if q.need <= s.level and not s.done[q.id] and not s.log[q.id] and not inside[q.id] then Add("item", q) end
    end
    for _, q in ipairs(plan.lowRead[zone]) do if not s.done[q.id] and not s.log[q.id] then Add("low", q) end end
    for _, list in pairs(out) do
        table.sort(list, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.id < b.id end)
    end
    return out
end

-- Quests for a group that lie on the way: open now, given near this stop, and done where the route goes anyway. { q, ... }
function R.Also(plan, stop, stay)
    local s, out = R.Start(plan, true), {}
    for _, q in ipairs(plan.byZone[stop.zone] or {}) do
        if q.group and not (q.deep or q.odd or q.aside or q.leave) and q.level <= s.level + 1 and not (plan.skip and plan.skip[q.id]) and Open(plan, s, q) then
            local near, way = false, false
            for _, p in ipairs(q.start) do near = near or Dist(p, stop) <= 150 end
            for _, other in ipairs(near and stay.stops or {}) do
                for _, w in ipairs(#other.work > 0 and q.work or {}) do for _, p in ipairs(w.spots) do way = way or Dist(p, other) <= AREA end end
            end
            if way then out[#out + 1] = q end
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

-- How much of a zone this character has done: quests handed in, and how many there are. Only those the guide would send you to at some
-- level, so a dungeon or a skipped quest doesn't keep it from getting full.
function R.Progress(plan, zone)
    local Q, wide = ns.lib.Quest, setmetatable({ trivial = 99 }, { __index = plan.me })
    if not plan.sorted then
        plan.sorted = {}
        local gone = ns.NotInGame()
        for _, id in ipairs(Q.GetAllIds()) do
            local sort = Q.zoneOrSort(id) or 0
            local home = sort > 0 and (Q.specialFlags(id) or 0) % 2 == 0 and not gone(id) and ns.ParentZone(sort)
            if home then plan.sorted[home] = plan.sorted[home] or {}; table.insert(plan.sorted[home], id) end
        end
    end
    local ours = plan.sorted[zone] or {}
    if not ours.read then
        local list = { read = true }
        for _, id in ipairs(ours) do
            local fits, note = true, nil
            if not C_QuestLog.IsQuestFlaggedCompleted(id) then fits, note = ns.Fits(ns.lib, id, wide, R.MAX) end
            local q = fits and not note and (plan.quests[id] or Read(ns.lib, plan.me, id))
            if q and not q.group and not q.odd and InZone(q.start, zone) then list[#list + 1] = q end
        end
        ours = list
        plan.sorted[zone] = ours
    end
    local done, all = 0, 0
    for _, q in ipairs(ours) do
        if C_QuestLog.IsQuestFlaggedCompleted(q.id) then done, all = done + 1, all + 1
        elseif not (plan.skip and plan.skip[q.id] or q.leave or q.aside) then
            local other = false                                          -- the other choice was taken
            for _, x in ipairs(q.exclusive or {}) do other = other or C_QuestLog.IsQuestFlaggedCompleted(x) end
            if not other then all = all + 1 end
        end
    end
    return done, all
end

-- Quests in the log that only have to be handed in, in another zone than this one
function R.Later(plan, zone)
    local out, s = {}, R.Start(plan, true)
    for id, st in pairs(s.log) do
        local q = plan.quests[id]
        if q and Ready(q, st) and not InZone(q.finish, zone) and not (plan.skip and plan.skip[id]) then out[#out + 1] = q end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

function R.Center(zone) return Place(zone, { 50, 50 }) end

-- The way into a zone: from nearby on foot, past the first quests. From far away it starts where most is to do, until you're
-- there and it goes by where you stand.
local ON_FOOT = 5000
function R.Arrive(s, zone)
    local at = R.Center(zone)
    local master, land = R.Flight(s.pos, at, s.level)
    if master and Dist(s.pos, master) <= 400 then s.pos = land end       -- next to a flight master: you'll come in by air
    if not (s.pos and at and s.pos.c == at.c and Dist(s.pos, at) <= ON_FOOT) then s.pos = nil end
    s.arriving = true
end

-- Quests in the log that the plan doesn't know yet: long too low, for another race's zone, from an item, taken early...
local function ReadLog(plan)
    if not (C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and plan.Add) then return 0 end
    local rows, count = C_QuestLog.GetNumQuestLogEntries()
    local known = 0
    for i = 1, rows or 0 do
        local info = C_QuestLog.GetInfo(i)
        local id = info and not info.isHeader and not info.isHidden and info.questID
        if id then
            if not plan.quests[id] and not plan.read[id] then
                plan.read[id] = true
                local q = Read(ns.lib, plan.me, id)
                if q then plan.Add(q) end
            end
            known = known + (plan.quests[id] and 1 or 0)
        end
    end
    return math.max((count or 0) - known, 0)
end

---------------------------------------------------------------------------------------------- the plan

function R.Me(lib)
    local me = ns.Character(lib)
    local _, class = UnitClass("player")
    me.classFile = class
    me.tree = ns.TalentTree and ns.TalentTree() or 0
    local styles = ns.Rewards.STYLES[class] or { "melee" }
    me.style = styles[1]
    if styles[2] and (me.tree == 1 or (class ~= "PALADIN" and me.tree == 3)) then me.style = styles[2] end
    me.school = me.style == "caster" and SCHOOL[class] and SCHOOL[class][me.tree] or "physical"
    if me.style == "caster" and me.school == "physical" then me.school = SCHOOL[class] and SCHOOL[class][1] or "arcane" end
    me.pace, me.above = (CLASS[class] or { 1, 3 })[1], (CLASS[class] or { 1, 3 })[2]
    local one
    me.worth, me.simmed, one = ns.Rewards.Worth(me.style)
    me.worn, me.total = ns.Rewards.Worn(me.worth, me.style, one)
    return me
end

-- the game's own objective, with its counts, for one piece of work of a quest in the log; nil when it can't be told which
function R.Objective(q, i)
    local w, list = q.work[i], C_QuestLog.GetQuestObjectives(q.id) or {}
    for _, o in ipairs(list) do
        if type(o.text) == "string" and o.text:find(w.itemName or w.name or "?", 1, true) then return o end
    end
    return #q.work == 1 and #list == 1 and list[1] or nil
end

-- how much of each objective of a quest in the log is still left
local function LogState(lib, q)
    local st = { done = {} }
    if C_QuestLog.ReadyForTurnIn and C_QuestLog.ReadyForTurnIn(q.id) or C_QuestLog.IsComplete and C_QuestLog.IsComplete(q.id) then
        for i in ipairs(q.work) do st.done[i] = true end
        return st
    end
    for i, w in ipairs(q.work) do
        local o = R.Objective(q, i)
        w.left = 1
        if o and o.finished or q.did and q.did[i] then st.done[i] = true
        elseif o and (o.numRequired or 0) > 0 then w.left = math.max(1 - (o.numFulfilled or 0) / o.numRequired, 0.05) end
    end
    return st
end

-- where the character stands, as a place
function R.Here()
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local at = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not at or not C_Map.GetWorldPosFromMapPos then return nil end
    local ok, c, p = pcall(C_Map.GetWorldPosFromMapPos, map, at)
    if not ok or not c or not p then return nil end
    local x, y = p:GetXY()
    return { c = c, x = x, y = y, n = 1 }
end

-- the zone of the plan the character is in, or nil
function R.HereZone(plan)
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    for zone in pairs(plan.byZone) do if map and Transform(zone).map == map then return zone end end
end

-- peek: only for showing something, while a route may be in the making: the plan stays as it is
function R.Start(plan, peek)
    local s = { level = UnitLevel("player"), xp = UnitXP("player") or 0, time = 0, done = {}, log = {}, worn = {}, pos = R.Here() }
    s.here, s.inside = s.pos, R.HereZone(plan)                          -- where you really are, for a trip to another zone
    for k, v in pairs(plan.me.worn) do s.worn[k] = v end
    if not peek then plan.other = ReadLog(plan) end
    s.failed, s.other = {}, plan.other or 0
    for id, q in pairs(plan.quests) do
        if C_QuestLog.IsOnQuest(id) and C_QuestLog.IsFailed and C_QuestLog.IsFailed(id) then s.failed[id] = q; s.other = s.other + 1
        elseif C_QuestLog.IsOnQuest(id) then s.log[id] = LogState(ns.lib, q)
        elseif C_QuestLog.IsQuestFlaggedCompleted(id) then s.done[id] = true
        else for _, w in ipairs(q.work) do w.left = nil end end
    end
    return s
end

-- Reads the quests for this character. breathe() is called often and may pause the work.
function R.Gather(lib, breathe)
    local me = R.Me(lib)
    local need, base = UnitXPMax("player"), XP_TO_LEVEL[me.level]
    R.xpScale = need and need > 0 and base and need / base or 1
    ns.Rewards.Index(lib, breathe)
    Masters(lib, breathe)
    local plan = { me = me, quests = {}, byZone = {}, waiting = 0, low = {}, items = {}, rep = {}, repOf = {} }
    local anyRep = setmetatable({ anyRep = true }, { __index = me })
    local low = setmetatable({ trivial = 99 }, { __index = me })
    local xp = lib.Support.Get("QuestXP")
    xp = xp and xp.db or {}
    local gone, sum, count = ns.NotInGame(), {}, {}
    plan.read = {}
    function plan.Add(q)
        local row = xp[q.id]
        q.xp = row and row[2] or (count[q.level] and sum[q.level] / count[q.level] * 0.7) or 50 * math.max(q.level, 1)
        local wait
        q.reward, wait = ns.Rewards.Best(lib, q.id, me.classFile, me.level + 3, me.worth)
        if wait then plan.waiting = plan.waiting + 1 end
        plan.quests[q.id] = q
        local seen = {}
        for _, spots in ipairs({ q.start, q.finish }) do
            for _, p in ipairs(spots) do
                if not seen[p.zone] then
                    seen[p.zone] = true
                    plan.byZone[p.zone] = plan.byZone[p.zone] or {}
                    table.insert(plan.byZone[p.zone], q)
                end
            end
        end
    end
    for id, row in pairs(xp) do                                         -- the usual XP per level, for quests without a number
        local l = row[1]
        if l and row[2] and row[2] > 0 then sum[l], count[l] = (sum[l] or 0) + row[2], (count[l] or 0) + 1 end
    end
    for _, id in ipairs(lib.Quest.GetAllIds()) do
        breathe()
        local fits, note = false, nil
        if not gone(id) then fits, note = ns.Fits(lib, id, me, R.AHEAD) end
        if not fits and not gone(id) then
            local level = lib.Quest.questLevel(id) or 0
            if level > 0 and level < me.level - me.trivial and ns.Fits(lib, id, low, R.AHEAD) then plan.low[#plan.low + 1] = id end
        end
        if not gone(id) and (lib.Quest.requiredMinRep(id) or lib.Quest.requiredMaxRep(id)) then
            plan.repOf[id] = ns.Lacks(lib, id) ~= nil                   -- to notice when that changes
            if not fits then
                local only, other = ns.Fits(lib, id, anyRep, R.AHEAD)
                if only and not other then plan.rep[#plan.rep + 1] = id end
            end
        end
        local q = fits and not note and Read(lib, me, id)
        if fits and not note and not q then
            -- one that starts from an item some mob drops can't be planned, but is worth knowing about
            local by, to = lib.Quest.startedBy(id), lib.Quest.finishedBy(id)
            local level = lib.Quest.questLevel(id) or 0
            local ours = false
            for _, npc in ipairs(to and to[1] or {}) do
                local friends = lib.Npc.friendlyToFaction(npc)
                ours = ours or not friends or friends:find((UnitFactionGroup("player") or ""):sub(1, 1), 1, true)
            end
            if by and by[3] and by[3][1] and ours and level <= me.level + me.above then plan.items[#plan.items + 1] = id end
        end
        if q then plan.Add(q) end
    end
    return plan
end

-- The next few zones. first: a zone to begin with, or to go on in, while it is good enough next to the fastest one.
-- force: also when it isn't, because the player wants it.
R.GOOD = 0.7
function R.Plan(plan, breathe, first, force)
    local s = R.Start(plan)
    plan.stays, plan.options, plan.picked = {}, nil, nil
    local here = R.HereZone(plan)
    for n = 1, R.STAYS do
        if s.level >= R.MAX or s.level >= plan.me.level + R.AHEAD then break end
        local options = R.Options(plan, s, breathe, here)
        local best = options[1]
        if n == 1 then
            plan.options = options
            for _, o in ipairs(options) do
                if o.zone == first and (force or o.score >= best.score * R.GOOD or o.rate >= best.rate * R.GOOD) then plan.picked = o end
            end
            best = plan.picked or best
            if best then                                                -- the one you'll go to: worked out with more care
                local try = Copy(s)
                if best.zone ~= here then R.Arrive(try, best.zone) end
                local stay = R.BestStay(plan, try, best.zone, breathe, best.travel)
                if stay then stay.rate, stay.levels, stay.score = best.rate, best.levels, best.score; best = stay end
            end
        end
        if not best or (not (n == 1 and plan.picked) and best.rate < 0.8 * R.GrindRate(plan.me, s.level) * 3600) then
            -- nothing good: kill mobs until the next level opens more quests
            local gap = R.XpForLevel(s.level) - s.xp
            local lastStay = plan.stays[#plan.stays]
            if lastStay and lastStay.grind then
                lastStay.to, lastStay.secs = s.level + 1, lastStay.secs + gap / R.GrindRate(plan.me, s.level)
            else
                plan.stays[#plan.stays + 1] = { grind = true, zone = here, from = s.level, to = s.level + 1, travel = 0, xp = gap,
                                                secs = gap / R.GrindRate(plan.me, s.level), stops = {}, rewards = {}, warnings = {}, quests = 0 }
            end
            AddXp(s, gap)
        else
            plan.stays[#plan.stays + 1] = best
            s, here = best.after, best.zone
        end
    end
    return plan
end

---------------------------------------------------------------------------------------------- running it bit by bit

-- Runs fn(breathe) over as many frames as it needs. A newer call with the same key stops an older one.
local running = {}
function R.Run(key, fn, done)
    local token = {}
    running[key] = token
    local start
    local co = coroutine.create(function()
        fn(function()
            if debugprofilestop() - start > STEP_MS then coroutine.yield() end
        end)
    end)
    local function Step()
        if running[key] ~= token then return end
        start = debugprofilestop()
        local ok, err = coroutine.resume(co)
        if not ok then
            running[key] = nil
            done(err or "error")
        elseif coroutine.status(co) == "dead" then
            running[key] = nil
            done()
        else
            C_Timer.After(0, Step)
        end
    end
    Step()
end
