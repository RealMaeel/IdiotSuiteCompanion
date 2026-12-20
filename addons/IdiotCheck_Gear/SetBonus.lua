-- Set bonuses in item tooltips. Neither Pawn nor the sim counts them, so for any item you could equip this adds
-- what wearing it would change: set bonuses you'd gain (completing a set) and ones you'd lose (swapping a set
-- piece out). Stat bonuses are read with Pawn's own tooltip patterns and scored with your Idiot Check weights;
-- effects like procs can't be turned into a number, so they're listed as "not scored".
local _, ns = ...

-- Pawn's item values come from an item's own stats, so the set bonus goes in as one extra stat that only the
-- Idiot Check scale values (at 1 per point). Pawn's Idiot Check score, its upgrade arrows and bag icons then all
-- include it, and no other scale changes.
ns.SET_STAT = "IdiotCheckSets"

local HEADER = "^(.-) %((%d+)/(%d+)%)$"
local NUMBERED = "^%((%d+)%) Set: (.+)$"
local PLAIN = "^Set: (.+)$" -- some clients drop the "(2)" from bonuses that are already active

-- equip slot for each item type; two entries = either slot, we pick the better one
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local EQUIP_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function Thresholds()
    IdiotCheckGearDB = IdiotCheckGearDB or {}
    IdiotCheckGearDB.setThresholds = IdiotCheckGearDB.setThresholds or {}
    return IdiotCheckGearDB.setThresholds
end

-- Set name, pieces worn and bonuses from an item's tooltip lines (a list of strings). nil if not a set item.
function ns.ParseSet(lines)
    local set
    for _, text in ipairs(lines) do
        if text then
            local name, have, total = text:match(HEADER)
            if name and not set then
                set = { name = name, have = tonumber(have), total = tonumber(total), bonuses = {} }
            elseif set then
                local n, bonus = text:match(NUMBERED)
                if not n then bonus = text:match(PLAIN) end
                if bonus then
                    set.bonuses[#set.bonuses + 1] = { n = tonumber(n), text = bonus }
                end
            end
        end
    end
    if not set or #set.bonuses == 0 then return nil end
    -- remember each bonus's piece count, for clients that hide it once the bonus is active
    local known = Thresholds()[set.name] or {}
    Thresholds()[set.name] = known
    for _, b in ipairs(set.bonuses) do
        if b.n then known[b.text] = b.n else b.n = known[b.text] end
    end
    return set
end

local function TooltipLines(data)
    local out = {}
    for i, line in ipairs(data and data.lines or {}) do out[i] = line.leftText or "" end
    return out
end

-- ---------------------------------------------------------------- what you're wearing (cached until gear changes)
local worn -- { [slot] = set or false }, counts = { [setName] = pieces }

function ns.ResetWorn() worn = nil end

local function Worn()
    if worn then return worn end
    worn = { slots = {}, counts = {} }
    for _, slot in ipairs(EQUIP_SLOTS) do
        local set = false
        if GetInventoryItemLink("player", slot) and C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
            set = ns.ParseSet(TooltipLines(C_TooltipInfo.GetInventoryItem("player", slot))) or false
        end
        worn.slots[slot] = set
        if set then worn.counts[set.name] = (worn.counts[set.name] or 0) + 1 end
    end
    return worn
end

-- ---------------------------------------------------------------- scoring
-- Stats in a bonus line, read with Pawn's own patterns (so the keys match Pawn's scales exactly)
function ns.BonusStats(text)
    if not (PawnLookForSingleStat and PawnRegexes) then return nil end
    local bare = text:gsub("%.%s*$", "") -- Pawn's "+# Stat" patterns have no period; Forever's set lines do
    for _, line in ipairs({ "Equip: " .. text, text, bare, "Equip: " .. bare .. "." }) do
        local stats = {}
        local ok, understood = pcall(PawnLookForSingleStat, PawnRegexes, stats, line, false)
        if ok and understood and next(stats) then return stats end
    end
    return nil
end

local function Score(text, values)
    local stats = values and ns.BonusStats(text)
    if not stats then return nil end
    local total, any = 0, false
    for stat, n in pairs(stats) do
        local v = values[stat]
        if v and v > 0 then total = total + v * n; any = true end
    end
    return any and total or 0
end

-- What putting `item` (a parsed set or nil) into `slots` changes. Returns the best choice of slot:
-- { delta = number, changes = { { gain = bool, n, text, score|nil } } }
function ns.SetChanges(item, slots, values, twoHand)
    local w = Worn()
    local best
    for _, slot in ipairs(slots) do
        local after = {}
        for k, v in pairs(w.counts) do after[k] = v end
        local touched = {}
        local function remove(s)
            local old = w.slots[s]
            if old then after[old.name] = after[old.name] - 1; touched[old.name] = old end
        end
        remove(slot)
        if twoHand and slot == 16 then remove(17) end
        if item then
            after[item.name] = (after[item.name] or 0) + 1
            touched[item.name] = item
        end
        local result = { delta = 0, changes = {} }
        for name, set in pairs(touched) do
            local before, now = w.counts[name] or 0, after[name] or 0
            for _, b in ipairs(set.bonuses) do
                local change
                if b.n then
                    if before < b.n and now >= b.n then change = true
                    elseif before >= b.n and now < b.n then change = false end
                elseif now < before then
                    change = false -- active bonus whose piece count we haven't learned yet
                end
                if change ~= nil then
                    local s = Score(b.text, values)
                    result.changes[#result.changes + 1] = { gain = change, n = b.n, text = b.text, score = s,
                        maybe = b.n == nil }
                    if s then result.delta = result.delta + (change and s or -s) end
                end
            end
        end
        if not best or result.delta > best.delta then best = result end
    end
    return best
end

-- the next bonus this set could give you, if wearing the item doesn't reach one
function ns.NextBonus(item)
    local have = (Worn().counts[item.name] or 0) + 1
    for _, b in ipairs(item.bonuses) do
        if b.n and b.n > have then return b, have end
    end
end

-- ---------------------------------------------------------------- the set bonus inside Pawn's score
local parsed = {}     -- link -> parsed set or false (an item's set never changes)
local deltas = {}     -- link -> score; cleared when your gear changes

function ns.SetDeltaForLink(link)
    if not link or (IdiotCheckGearDB and IdiotCheckGearDB.setBonuses == false) then return 0 end
    if deltas[link] then return deltas[link] end
    local d = 0
    local equipped = C_Item and C_Item.IsEquippedItem and C_Item.IsEquippedItem(link)
    local loc = not equipped and C_Item and C_Item.GetItemInfoInstant and select(4, C_Item.GetItemInfoInstant(link))
    local slots = loc and SLOTS[loc]
    local w = slots and ns.MyWeights and ns.MyWeights()
    local values = w and ns.BuildValues(w)
    if values then
        if parsed[link] == nil and C_TooltipInfo and C_TooltipInfo.GetHyperlink then
            parsed[link] = ns.ParseSet(TooltipLines(C_TooltipInfo.GetHyperlink(link))) or false
        end
        local result = ns.SetChanges(parsed[link] or nil, slots, values, loc == "INVTYPE_2HWEAPON")
        d = result and math.floor(result.delta * 100 + 0.5) / 100 or 0
    end
    deltas[link] = d
    return d
end

function ns.ApplySetStat(item, link)
    if not (item and item.Stats) then return end
    local d = ns.SetDeltaForLink(link or item.Link)
    if d == 0 then d = nil end
    if item.Stats[ns.SET_STAT] ~= d then
        item.Stats[ns.SET_STAT] = d
        if item.UnenchantedStats then item.UnenchantedStats[ns.SET_STAT] = d end
        item.Values = nil -- Pawn works the values out again
    end
end

local function HookPawn()
    if ns.pawnHooked or type(PawnGetItemData) ~= "function" then return end
    ns.pawnHooked = true
    local original = PawnGetItemData
    PawnGetItemData = function(link, ...)
        local item = original(link, ...)
        if item then
            local ok, err = pcall(ns.ApplySetStat, item, link)
            if not ok and ns.debug then ns.Print("set bonus error: " .. tostring(err)) end
        end
        return item
    end
end
ns.HookPawn = HookPawn
HookPawn()

local function GearChanged()
    ns.ResetWorn()
    wipe(deltas)
    if PawnClearCacheValuesOnly then PawnClearCacheValuesOnly() end
    if PawnResetTooltips then PawnResetTooltips() end
end
ns.SetBonusGearChanged = GearChanged

-- ---------------------------------------------------------------- tooltip
local function Fmt(n) return (n >= 0 and "+" or "") .. ("%.1f"):format(n) end

function ns.AddSetLines(tooltip, data)
    if IdiotCheckGearDB and IdiotCheckGearDB.setBonuses == false then return end
    if not tooltip or not tooltip.GetItem then return end
    local _, link = tooltip:GetItem()
    if not link then return end
    if C_Item and C_Item.IsEquippedItem and C_Item.IsEquippedItem(link) then return end
    local loc = C_Item and C_Item.GetItemInfoInstant and select(4, C_Item.GetItemInfoInstant(link))
    local slots = loc and SLOTS[loc]
    if not slots then return end
    local item = ns.ParseSet(TooltipLines(data))
    local w = ns.MyWeights and ns.MyWeights()
    local values = w and ns.BuildValues(w)
    local result = ns.SetChanges(item, slots, values, loc == "INVTYPE_2HWEAPON")
    if result and #result.changes > 0 then
        local scored = false
        for _, c in ipairs(result.changes) do if c.score then scored = true end end
        tooltip:AddLine("Idiot Check set bonuses" .. (scored and (": " .. Fmt(result.delta)) or "")
            .. ((scored and ns.pawnHooked) and "  (in the Idiot Check score)" or ""), 0.2, 0.8, 0.6)
        for _, c in ipairs(result.changes) do
            local verb = c.gain and "Gain" or (c.maybe and "May lose" or "Lose")
            local tail = c.score and ("  " .. Fmt(c.gain and c.score or -c.score)) or "  (not scored)"
            local r, g, b = 0.1, 1, 0.1
            if not c.gain then r, g, b = 1, 0.3, 0.3 end
            tooltip:AddLine(("  %s%s: %s%s"):format(verb, c.n and (" (" .. c.n .. ")") or "", c.text, tail), r, g, b, true)
        end
        if not values then tooltip:AddLine("  No Idiot Check weights yet, so nothing is scored.", 0.6, 0.6, 0.6, true) end
    elseif item then
        local b, have = ns.NextBonus(item)
        if b then
            local s = Score(b.text, values)
            tooltip:AddLine(("Idiot Check set: %d/%d with this. Next at %d: %s%s"):format(have, item.total or 0, b.n,
                b.text, s and ("  " .. Fmt(s)) or ""), 0.6, 0.6, 0.6, true)
        end
    end
end

-- ---------------------------------------------------------------- hooks
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function() GearChanged() end)

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        local ok, err = pcall(ns.AddSetLines, tooltip, data)
        if not ok and ns.debug then ns.Print("set bonus error: " .. tostring(err)) end
    end)
end
