-- Finds the quests this character can do soon that ask for items, and what is known about those items.
local _, ns = ...

ns.quests = {}           -- the quests found by the last scan: { id, name, level, zone, items = { itemID, ... }, ... }
local tradable = {}      -- itemID -> true / false, once the game has answered
local asked = {}         -- itemID -> true while waiting for the game
local questGone = {}     -- questID -> true: the game doesn't know this quest
local questAsked = {}

---------------------------------------------------------------------------------------------- the character

-- masks go past 32 bits (Skyborne), so no bit library here
local function InMask(mask, one)
    if not mask or mask == 0 then return true end
    if not one or one == 0 then return false end
    return math.floor(mask / one) % 2 == 1
end

ns.InMask = InMask

local function Done(id) return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false end
local function Active(id) return C_QuestLog.IsOnQuest(id) and true or false end

local function TrivialRange()
    local n = C_QuestLog.GetTrivialRange and C_QuestLog.GetTrivialRange()
    return (type(n) == "number" and n > 0) and n or 7
end

-- { [skill line] = rank }, and whether the list is complete (a folded heading in the skill window hides lines)
local function Skills()
    local out, complete = {}, false
    if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
        complete = true
        for i = 1, C_SkillInfo.GetNumSkillLines() do
            local s = C_SkillInfo.GetSkillLineInfo(i)
            if s and s.isHeader then
                if s.isCollapsed then complete = false end
            elseif s and s.skillID then
                out[s.skillID] = s.rank or 0
            end
        end
        if not next(out) then complete = false end
    end
    return out, complete
end

local function Standing(lib, faction)
    local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(faction)
    if data and data.currentStanding then return data.currentStanding end
    local ok, start = pcall(lib.GetStartingReputation, faction)
    return ok and start or 0
end

-- The reputation a quest asks for that isn't there: faction, how much it has to be, how much it is, and true if it's too much already
function ns.Lacks(lib, id)
    local rep = lib.Quest.requiredMinRep(id)
    local have = rep and Standing(lib, rep[1])
    if rep and have < rep[2] then return rep[1], rep[2], have end
    rep = lib.Quest.requiredMaxRep(id)
    have = rep and Standing(lib, rep[1])
    if rep and have >= rep[2] then return rep[1], rep[2], have, true end
end

local TIERS = { [-42000] = { 1, "Hated" }, [-6000] = { 2, "Hostile" }, [-3000] = { 3, "Unfriendly" }, [0] = { 4, "Neutral" }, [3000] = { 5, "Friendly" },
                [9000] = { 6, "Honored" }, [21000] = { 7, "Revered" }, [42000] = { 8, "Exalted" } }
local function Number(n) return (tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")) end
function ns.FactionName(lib, faction)
    local data = C_Reputation and C_Reputation.GetFactionDataByID and C_Reputation.GetFactionDataByID(faction)
    if data and data.name and data.name ~= "" then return data.name end
    for key, id in pairs(lib.Enum and lib.Enum.factionIDs or {}) do     -- one the character hasn't met
        if id == faction then return (tostring(key):lower():gsub("_", " "):gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end):gsub(" Of ", " of "):gsub(" And ", " and ")) end
    end
    return "a faction"
end
-- "Friendly with Timbermaw Hold (2,100 to go)", or nil when nothing is missing
function ns.LacksText(lib, id)
    local faction, need, have, most = ns.Lacks(lib, id)
    if not faction or most then return nil end
    local tier = TIERS[need]
    local name = tier and (_G["FACTION_STANDING_LABEL" .. tier[1]] or tier[2]) or "more reputation"
    return ("%s with %s (%s to go)"):format(name, ns.FactionName(lib, faction), Number(need - have))
end

function ns.Character(lib)
    local _, _, classID = UnitClass("player")
    local _, _, raceID = UnitRace("player")
    local skills, complete = Skills()
    return {
        level = UnitLevel("player"), trivial = TrivialRange(),
        class = 2 ^ ((classID or 1) - 1), race = lib.Enum.raceMaskById[raceID],
        skills = skills, skillsComplete = complete,
    }
end

---------------------------------------------------------------------------------------------- can they do it?

-- The quest that still has to be done first, or nil. A quest that is under way counts as "first" too: until it is
-- handed in, this one can't be started.
local function Earlier(lib, id)
    local Q = lib.Quest
    local parent = Q.parentQuest(id)
    if parent and parent ~= 0 and not Active(parent) then return parent end
    local single = Q.preQuestSingle(id)
    if single then
        for _, q in ipairs(single) do if Done(math.abs(q)) then return nil end end
        return math.abs(single[1])
    end
    for _, q in ipairs(Q.preQuestGroup(id) or {}) do
        local ok = Done(math.abs(q))
        if not ok and q > 0 then
            for _, other in ipairs(Q.exclusiveTo(q) or {}) do ok = ok or Done(other) end
        end
        if not ok then return math.abs(q) end
    end
end

ns.Earlier = Earlier

-- Fits the character? Returns true and an optional note, or false. me.anyRep: also when only reputation is missing.
function ns.Fits(lib, id, me, ahead)
    local Q = lib.Quest
    if Active(id) and not Done(id) then return true end                                     -- in the log is in the log, however it got there
    local need = Q.requiredLevel(id) or 0
    if need > me.level + ahead then return false end
    local level = Q.questLevel(id) or 0
    if level > 0 and level < me.level - me.trivial then return false end   -- gray: hardly any XP
    if level > me.level + ahead + 5 then return false end                  -- red: not a leveling quest yet
    local most = Q.requiredMaxLevel(id) or 0
    if most > 0 and most < me.level then return false end
    if Done(id) then return false end
    if not InMask(Q.requiredRaces(id), me.race) or not InMask(Q.requiredClasses(id), me.class) then return false end
    if (Q.specialFlags(id) or 0) % 2 ~= 0 then return false end            -- repeatable. 2 is fine: an escort, or a place to go to
    for _, other in ipairs(Q.exclusiveTo(id) or {}) do
        if Done(other) or Active(other) then return false end
    end
    local nextInChain = Q.nextQuestInChain(id) or 0
    if nextInChain ~= 0 and (Done(nextInChain) or Active(nextInChain)) then return false end
    local faction, _, _, most = ns.Lacks(lib, id)
    if faction and (most or not me.anyRep) then return false end
    if (Q.requiredSpecialization(id) or 0) > 0 or (Q.requiredSpell(id) or 0) > 0 then return false end
    local skill, note = Q.requiredSkill(id), nil
    if skill then
        local rank = me.skills[skill[1]]
        if rank and rank < skill[2] then return false end
        if not rank and me.skillsComplete then return false end
        if not rank then note = "profession" end
    end
    return true, note
end

---------------------------------------------------------------------------------------------- items

local sellers = {}       -- itemID -> { { name, zone, zoneName, x, y }, ... }, only vendors your faction can use
local CITIES = { [1519] = true, [1537] = true, [1657] = true, [1637] = true, [1638] = true, [1497] = true }

local DARKMOON = 1555     -- the faire's faction template

local function ZoneName(zone) return C_Map.GetAreaInfo(zone) or ("Zone " .. zone) end

-- Who sells it and where. Vendors of the other faction, or that stand nowhere, are no help and are left out;
-- so are the Darkmoon Faire's, which are away most of the month.
local function Sellers(lib, item)
    if sellers[item] then return sellers[item] end
    local out, side = {}, (UnitFactionGroup("player") or ""):sub(1, 1)
    for _, npc in ipairs(lib.Item.vendors(item) or {}) do
        local friends = lib.Npc.friendlyToFaction(npc)
        if friends and friends:find(side, 1, true) and lib.Npc.factionID(npc) ~= DARKMOON then
            for zone, spots in pairs(lib.Npc.spawns(npc) or {}) do
                local at = spots[1]
                zone = ns.ParentZone(zone)
                local place = { name = lib.Npc.name(npc) or "?", zone = zone, zoneName = ZoneName(zone) }
                if at and at[1] and at[1] > 0 then place.x, place.y = at[1], at[2] end   -- -1: inside a dungeon
                out[#out + 1] = place
            end
        end
    end
    sellers[item] = out
    return out
end

-- The same vendors, handiest first: in the quest's zone, where you are now, a city of yours, anywhere else
local function Handiest(list, questZone)
    local here, out = GetRealZoneText(), {}
    local function Rank(v)
        return v.zone == questZone and 1 or v.zoneName == here and 2 or CITIES[v.zone] and 3 or 4
    end
    for i, v in ipairs(list) do out[i] = v end
    table.sort(out, function(a, b)
        local ra, rb = Rank(a), Rank(b)
        if ra ~= rb then return ra < rb end
        if a.zoneName ~= b.zoneName then return a.zoneName < b.zoneName end
        return a.name < b.name
    end)
    return out
end

-- Who sells it, the handiest first
function ns.Vendors(lib, item, zone) return Handiest(Sellers(lib, item), zone) end

-- Something you can only get as another quest's reward can't be bought or gathered beforehand
local function HasSource(lib, item)
    local I = lib.Item
    return (I.npcDrops(item) or I.objectDrops(item) or I.itemDrops(item) or I.vendors(item)) ~= nil
        or not I.questRewards(item)
end

-- true / false, or nil while the game is still fetching the item
function ns.Tradable(item)
    if tradable[item] ~= nil then return tradable[item] end
    local name, _, _, _, _, _, _, _, _, _, _, _, _, bind = C_Item.GetItemInfo(item)
    if name then
        tradable[item] = bind == 0 or bind == 2 or bind == 3   -- never binds, or only when equipped or used
        return tradable[item]
    end
    if not asked[item] then
        asked[item] = true
        C_Item.RequestLoadItemDataByID(item)
    end
end

function ns.ItemLoaded(item, success)
    if not asked[item] then return end
    asked[item] = nil
    if not success then tradable[item] = false end
    ns.NotifySoon()
end

function ns.QuestLoaded(id, success)
    if not questAsked[id] then return end
    questAsked[id] = "answered"
    if not success then questGone[id] = true end
    ns.NotifySoon()
end

function ns.ItemName(item)
    return C_Item.GetItemNameByID(item) or (ns.lib and ns.lib.Item.name(item)) or ("Item " .. item)
end

-- How many the quest wants: the game's own objectives first, then the number in the quest text. nil: not known.
function ns.Wanted(quest, item)
    if not questAsked[quest.id] then
        questAsked[quest.id] = "asked"
        C_QuestLog.RequestLoadQuestByID(quest.id)
    end
    local name = ns.ItemName(item)
    for _, o in ipairs(C_QuestLog.GetQuestObjectives(quest.id) or {}) do
        if o.type == "item" and o.text and o.text:find(name, 1, true) and (o.numRequired or 0) > 0 then
            return o.numRequired
        end
    end
    local text = table.concat(quest.text or {}, " ")
    local at = text:find(name, 1, true)
    if at then
        local n = text:sub(1, at - 1):match("(%d+)%D?%s*$")
        if n then return tonumber(n) end
    end
end

---------------------------------------------------------------------------------------------- the scan

function ns.ParentZone(area)
    if not ns.parents then
        ns.parents = {}
        local data = ns.lib.Support.Get("ZoneDB")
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

-- Where the quest is: its own zone, or for class and other quests without one, where it is handed in
local function ZoneOf(lib, id)
    local zone = lib.Quest.zoneOrSort(id) or 0
    if zone <= 0 then
        local npcs = (lib.Quest.finishedBy(id) or {})[1]
        zone = npcs and npcs[1] and lib.Npc.zoneID(npcs[1]) or 0
    end
    if zone <= 0 then return nil end
    return ns.ParentZone(zone)
end

local function Any(t) return t ~= nil and next(t) ~= nil end

-- nil when the quest asks for no items
local function Read(lib, id)
    local Q = lib.Quest
    local o = Q.objectives(id) or {}
    if not Any(o[3]) then return nil end
    local items = {}
    for _, entry in ipairs(o[3]) do items[#items + 1] = entry[1] end
    if #items == 0 then return nil end
    local zone = ZoneOf(lib, id)
    if not zone then return nil end
    return {
        id = id, name = Q.name(id) or ("Quest " .. id), level = Q.questLevel(id) or 0,
        requiredLevel = Q.requiredLevel(id) or 0, zone = zone, items = items, text = Q.objectivesText(id),
        -- anything besides bringing items: kills, objects, talking, reputation, a place to go
        other = Any(o[1]) or Any(o[2]) or Any(o[4]) or Any(o[5]) or Any(o[6]) or Any(Q.triggerEnd(id))
            or Any(Q.extraObjectives(id)) or Any(Q.requiredSourceItems(id)),
        active = Active(id),
    }
end

-- Quests that aren't in the game now: finished world events, duplicates. QuestieDB doesn't say, but Questie keeps
-- lists, so ask it when it is there. Without Questie, or if it changes, nothing is left out.
function ns.NotInGame()
    local ok, hidden, war = pcall(function()
        return QuestieLoader:ImportModule("QuestieCorrections").hiddenQuests,
            QuestieLoader:ImportModule("QuestieQuestBlacklist").AQWarEffortQuests
    end)
    hidden, war = ok and type(hidden) == "table" and hidden or {}, ok and type(war) == "table" and war or {}
    return function(id) return hidden[id] == true or war[id] ~= nil end   -- a text value only means "not on the map"
end

-- Goes through every quest a few milliseconds at a time, so the game doesn't stutter. done() at the end.
function ns.Scan(done)
    local lib = ns.Library()
    if not lib then return false end
    ns.scanToken = (ns.scanToken or 0) + 1
    local token, ids, me = ns.scanToken, lib.Quest.GetAllIds(), ns.Character(lib)
    local ahead, found, i, gone = IdiotPrepDB.ahead, {}, 1, ns.NotInGame()
    ns.scanning, ns.stale = true, false
    local function Step()
        if token ~= ns.scanToken then return end       -- a newer scan took over
        local start = debugprofilestop()
        while i <= #ids do
            local id = ids[i]
            i = i + 1
            local fits, note = false, nil
            if not gone(id) then fits, note = ns.Fits(lib, id, me, ahead) end
            local q = fits and Read(lib, id)
            if q then
                q.note, q.earlier = note, not q.active and Earlier(lib, id) or nil
                found[#found + 1] = q
            end
            if debugprofilestop() - start > 6 then
                C_Timer.After(0, Step)
                return
            end
        end
        ns.quests, ns.scanning, ns.scanned = found, false, true
        if done then done() end
        ns.Notify()
    end
    Step()
    return true
end

---------------------------------------------------------------------------------------------- what to show

local function AuctionPrice(item)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.GetAuctionPriceByItemID then return nil end
    local ok, price = pcall(api.GetAuctionPriceByItemID, "IdiotPrep", item)
    return ok and price or nil
end

local function Entry(lib, q, rows, complete)
    local entry = { quest = q, complete = complete, items = {}, collected = true, on = not IdiotPrepDB.off[q.id] }
    for _, item in ipairs(rows) do
        local bags, all, wanted = C_Item.GetItemCount(item), C_Item.GetItemCount(item, true), ns.Wanted(q, item)
        local vendors = Handiest(Sellers(lib, item), q.zone)
        entry.items[#entry.items + 1] = {
            id = item, name = ns.ItemName(item), wanted = wanted, have = all, bags = bags,
            enough = all >= (wanted or 1), price = AuctionPrice(item),
            vendor = #vendors > 0, vendors = vendors,
            drop = (lib.Item.npcDrops(item) or lib.Item.objectDrops(item) or lib.Item.itemDrops(item)) ~= nil,
        }
        entry.collected = entry.collected and entry.items[#entry.items].enough
    end
    return entry
end

-- The scan's quests as zones, lowest level first:
-- { { id, name, level, quests = { { quest, complete, on, items = { { id, name, wanted, have, price, ... } } } } } }
-- complete: bringing the items finishes it. Second return: how many items the game is still fetching.
function ns.Zones()
    local lib, zones, order, waiting = ns.Library(), {}, {}, 0
    if not lib then return order, 0 end
    local db = IdiotPrepDB
    for _, q in ipairs(ns.quests) do
        local rows, complete, known = {}, not q.other, true
        -- quests the filters leave out anyway don't need their items fetched
        local fits = not questGone[q.id] and not (q.other and db.instantOnly) and not (q.earlier and not db.chains)
        for _, item in ipairs(fits and q.items or {}) do
            local ok = HasSource(lib, item) and ns.Tradable(item)
            if ok == nil then
                waiting, known = waiting + 1, false
            elseif ok then
                rows[#rows + 1] = item
            else
                complete = false
            end
        end
        if known and #rows > 0 and (complete or not db.instantOnly) then
            local z = zones[q.zone]
            if not z then
                z = { id = q.zone, name = C_Map.GetAreaInfo(q.zone) or ("Zone " .. q.zone), level = 99, quests = {} }
                zones[q.zone] = z
                order[#order + 1] = z
            end
            z.level = math.min(z.level, math.max(q.level, 1))
            z.quests[#z.quests + 1] = Entry(lib, q, rows, complete)
        end
    end
    for _, z in ipairs(order) do
        table.sort(z.quests, function(a, b)
            local ka = (a.complete and 0 or 2) + (a.quest.earlier and 1 or 0)
            local kb = (b.complete and 0 or 2) + (b.quest.earlier and 1 or 0)
            if ka ~= kb then return ka < kb end
            if a.quest.level ~= b.quest.level then return a.quest.level < b.quest.level end
            return a.quest.id < b.quest.id
        end)
    end
    table.sort(order, function(a, b)
        if a.level ~= b.level then return a.level < b.level end
        return a.name < b.name
    end)
    return order, waiting
end

-- What is still missing for the ticked quests in these zones, each item once. Second return: how many
-- more only a vendor is needed for. unsure: the game didn't say how many the quest wants, so 1 is counted.
-- all: don't leave out what a vendor sells, whatever the player ticked.
function ns.Missing(zones, all)
    local byItem, list = {}, {}
    for _, z in ipairs(zones) do
        for _, e in ipairs(z.quests) do
            for _, it in ipairs(e.on and e.items or {}) do
                local m = byItem[it.id]
                if not m then
                    m = { id = it.id, name = it.name, wanted = 0, have = it.have, vendor = it.vendor, price = it.price }
                    byItem[it.id] = m
                    list[#list + 1] = m
                end
                m.wanted = m.wanted + (it.wanted or 1)
                m.unsure = m.unsure or not it.wanted
            end
        end
    end
    local out, vendors = {}, 0
    for _, m in ipairs(list) do
        m.missing = m.wanted - m.have
        if m.missing > 0 then
            if m.vendor and IdiotPrepDB.skipVendor and not all then vendors = vendors + 1 else out[#out + 1] = m end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out, vendors
end

-- What to buy for these zones once your characters made what they can, as chosen in Idiot Professions: as ns.Missing, and
-- third what it says: { choices, steps, ... } (Make.lua there), nil without that addon.
function ns.Shopping(zones)
    local make = IdiotSuiteButton and IdiotSuiteButton.buyOrMake
    if not make then return ns.Missing(zones) end
    local wants, keep, known = {}, {}, {}
    for _, m in ipairs((ns.Missing(zones, true))) do
        wants[#wants + 1], known[m.id] = { id = m.id, n = m.missing }, m
    end
    for _, z in ipairs(zones) do                          -- what the quests take isn't there to make other things from
        for _, e in ipairs(z.quests) do
            for _, it in ipairs(e.on and e.items or {}) do keep[it.id] = (keep[it.id] or 0) + (it.wanted or 1) end
        end
    end
    local ok, list = pcall(make.List, wants, keep)
    if not ok or not list then return ns.Missing(zones) end
    local out, vendors = {}, 0
    for id, n in pairs(list.buy) do
        local m = known[id]
        local vendor, price = m and m.vendor, m and m.price
        if not m then vendor, price = make.IsVendor(id), make.Price(id) end
        if vendor and IdiotPrepDB.skipVendor then vendors = vendors + 1
        else out[#out + 1] = { id = id, name = m and m.name or make.Name(id), missing = n, vendor = vendor, price = price, unsure = m and m.unsure } end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out, vendors, list
end

-- Makes (or replaces) an Auctionator shopping list. Returns how many items it has, or nil if Auctionator can't.
function ns.SendList(name, items)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api or not api.CreateShoppingList or not api.ConvertToSearchString or #items == 0 then return nil end
    local ok, err = pcall(function()
        local terms = {}
        for _, m in ipairs(items) do
            terms[#terms + 1] = api.ConvertToSearchString("IdiotPrep",
                { searchString = m.name, isExact = true, categoryKey = "", quantity = m.missing })
        end
        api.CreateShoppingList("IdiotPrep", name, terms)
    end)
    if not ok then return nil, err end
    return #items
end
