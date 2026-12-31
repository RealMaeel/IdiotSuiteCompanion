-- Who sells an item and where, read from the player's own QuestieDB addon (nothing is copied from it).
local ADDON, ns = ...

local CONTRACT = 8       -- the QuestieDB contract this was written against
local CITIES = { [1519] = true, [1537] = true, [1657] = true, [1637] = true, [1638] = true, [1497] = true }
local DARKMOON = 1555    -- the faire's faction template
local sellers = {}       -- itemID -> { { name, zone, zoneName, x, y }, ... }

function ns.Library()
    if ns.lib == nil then
        local ok, lib = false, nil
        if GetLibQuestieDB then ok, lib = pcall(GetLibQuestieDB, CONTRACT, ADDON) end
        ns.lib = ok and lib or false
    end
    return ns.lib or nil
end

local function ParentZone(lib, area)
    if not ns.parents then
        ns.parents = {}
        local data = lib.Support.Get("ZoneDB")
        for _, key in ipairs({ "subZoneToParentZone", "subZoneToParentZoneOverride" }) do
            local src = data and data.private and data.private[key]
            local ok, t = pcall(function()
                return type(src) == "string" and (loadstring or load)(src)() or src
            end)
            if ok and type(t) == "table" then
                for k, v in pairs(t) do ns.parents[k] = v end
            end
        end
    end
    return ns.parents[area] or area
end

-- Vendors of the other faction, or that stand nowhere, are no help and are left out; so are the Darkmoon Faire's,
-- which are away most of the month.
local function Find(lib, item)
    local out, side = {}, (UnitFactionGroup("player") or ""):sub(1, 1)
    for _, npc in ipairs(lib.Item.vendors(item) or {}) do
        local friends = lib.Npc.friendlyToFaction(npc)
        if friends and friends:find(side, 1, true) and lib.Npc.factionID(npc) ~= DARKMOON then
            for zone, spots in pairs(lib.Npc.spawns(npc) or {}) do
                local at = spots[1]
                zone = ParentZone(lib, zone)
                local v = { name = lib.Npc.name(npc) or "?", zone = zone, zoneName = C_Map.GetAreaInfo(zone) or ("Zone " .. zone) }
                if at and at[1] and at[1] > 0 then v.x, v.y = at[1], at[2] end   -- -1: inside a dungeon
                out[#out + 1] = v
            end
        end
    end
    return out
end

-- Handiest first: where you are now, a city, anywhere else
function ns.Handiest(list)
    local here = GetRealZoneText()
    local function Rank(v) return v.zoneName == here and 1 or CITIES[v.zone] and 2 or 3 end
    table.sort(list, function(a, b)
        local ra, rb = Rank(a), Rank(b)
        if ra ~= rb then return ra < rb end
        if a.zoneName ~= b.zoneName then return a.zoneName < b.zoneName end
        return a.name < b.name
    end)
    return list
end

-- Empty if no vendor is known
function ns.Sellers(item)
    local lib = ns.Library()
    if not lib then return {} end
    if not sellers[item] then
        local ok, list = pcall(Find, lib, item)
        sellers[item] = ok and list or {}
    end
    return ns.Handiest(sellers[item])
end

function ns.Place(v)
    return v.zoneName .. (v.x and (" (%.0f, %.0f)"):format(v.x, v.y) or "")
end

-- "Tailor Bob, Stormwind City (43, 73) +12 more", or nil
function ns.VendorText(list)
    if #list == 0 then return nil end
    return ("%s, %s%s"):format(list[1].name, ns.Place(list[1]), #list > 1 and (" +%d more"):format(#list - 1) or "")
end
