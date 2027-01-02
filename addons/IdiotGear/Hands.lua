-- One hand or two? Pawn only compares a weapon with the kind you hold: with a two-hander on, it says nothing about
-- one-handers, shields and off-hands, and the other way round. This compares what both hands would hold, before and after,
-- and says it in the tooltip, in the bags and for things you can craft.
--
-- Adding up the scores of both hands isn't enough: for a retribution paladin or a warrior, seals, talents and instant
-- attacks make more of a big two-hander. The companion sims how much that is for each character (hands in
-- GearWeights.lua: points to add for a one-hander, "one", or two weapons, "dual"). Without sims, SHARE below is used.
local _, ns = ...
local H = {}
ns.Hands = H

local issecret = issecretvalue or function() return false end
local USELESS = -1000000
local SAME = 0.03               -- closer than 3%: too close to call
local OFF_HAND = 0.5            -- an off-hand weapon hits for half (the companion counts it the same way)
-- Without sims: how much of a one-hander's weapon damage counts next to a two-hander's. Rounded from sims at levels 21 to 60.
local SHARE = { PALADIN = { one = 0.4 }, WARRIOR = { one = 0.4, dual = 1 } }
local DUAL = { WARRIOR = 20, HUNTER = 20, ROGUE = 10 }                  -- the level two weapons are learned at
local SHIELD_SPECS = { PALADIN = 2, WARRIOR = 3 }                       -- Protection: always a one-hander and a shield
local DPS = { "Dps", "MeleeDps", "MainHandDps", "OneHandDps", "TwoHandDps", "OffHandDps" }

local MAIN = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OFF = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }
local TWO = "INVTYPE_2HWEAPON"
H.ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true,
               INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true }
local function Equip(link) return link and select(4, C_Item.GetItemInfoInstant(link)) end
local function Name(link) return link and (link:match("%[(.-)%]") or (C_Item.GetItemInfo(link))) or "?" end

-- It is for the other way of fighting than what is worn
function H.Other(equip, main, off)
    if equip == TWO then return main ~= nil and Equip(main) ~= TWO or main == nil and off ~= nil end
    return H.ONE_HAND[equip] and Equip(main) == TWO or false
end

-- What is saved with a Pawn scale: { one, dual } in points, or { shield = true } for a tank; nil if nothing is known
function H.ForScale(name, class)
    if not PawnGetProviderScaleName then return nil end
    if SHIELD_SPECS[class] and name == PawnGetProviderScaleName("Classic", class .. SHIELD_SPECS[class]) then return { shield = true } end
    local w = ns.MyWeights and ns.MyWeights()
    if not (w and w.hands and name == ns.PawnScaleName()) then return nil end
    local factor = ns.ScaleFactor(w)
    return { one = (w.hands.one or 0) * factor, dual = w.hands.dual and w.hands.dual * factor }
end

-- The part of an item's worth that is weapon damage
local function Damage(link, values)
    local item, sum = PawnGetItemData(link), 0
    for _, stat in ipairs(DPS) do
        local n, v = item and item.UnenchantedStats and item.UnenchantedStats[stat], values[stat]
        if type(n) == "number" and v and v > 0 then sum = sum + n * v end
    end
    return sum
end

-- What both hands are worth together; nil if that can't be worn or told. Second return: true while the game is fetching.
local function Both(c, s, main, off)
    if not main then return ns.Bags.Worth(off, s.values) end
    local sum, wait = ns.Bags.Worth(main, s.values)
    if not sum or sum <= 0 then return nil, wait end
    if Equip(main) == TWO then return sum end
    local share, hands, kind = SHARE[c.class], s.hands, "one"
    local damage = Damage(main, s.values)
    if off then
        local more
        more, wait = ns.Bags.Worth(off, s.values)
        if not more or more <= 0 and off ~= c.worn[17] then return nil, wait end
        sum = sum + more
        local d = Damage(off, s.values)
        if d > 0 then
            kind = "dual"
            sum, damage = sum - d * (1 - OFF_HAND), damage + d * OFF_HAND
        end
    end
    if hands and hands[kind] then return math.max(sum + hands[kind], 0) end
    return sum - damage * (1 - (share and share[kind] or 1))
end

-- The one-handed things in your bags that could go with it: a link each
local partners
function H.Partners()
    if partners then return partners end
    local list, all = {}, true
    local _, class = UnitClass("player")
    local level = UnitLevel("player")
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local c = C_Container.GetContainerItemInfo(bag, slot)
            local link = c and not issecret(c) and not issecret(c.hyperlink) and c.hyperlink
            if link then
                local _, _, _, equip, _, kind, sub = C_Item.GetItemInfoInstant(link)
                local need = H.ONE_HAND[equip] and select(5, C_Item.GetItemInfo(link))
                if H.ONE_HAND[equip] and not need then all = false end
                -- fishing poles and tools are no weapons
                if need and need <= level and ns.Bags.CanUse(class, level, kind, sub) and sub ~= 14 and sub ~= 20 then list[#list + 1] = link end
            end
        end
    end
    partners = all and list or nil                        -- the game is still loading one: look again next time
    return list
end

-- Something one-handed came into the bags or left: what goes with what changed. True if so.
local last = ""
function H.BagsChanged()
    partners = nil
    local now = table.concat(H.Partners(), " ")
    local changed = now ~= last
    last = now
    return changed
end

-- Compares an item for the other way of fighting, for each scale. c is a character as Bags.lua saves it, with = links of
-- things it could be held with. Returns a list of { scale, more = 0.12 for 12% better (negative: worse), with = link or nil,
-- shield = true if this spec needs a shield whatever the numbers say }, the best first. nil and true while the game is fetching.
function H.Compare(c, link, equip, with)
    local out = {}
    for _, s in ipairs(c.scales or {}) do
        local hands = s.hands
        if s.no1h and H.ONE_HAND[equip] or s.no2h and equip == TWO then
            -- you said you don't want to see these
        elseif hands and hands.shield then
            out[#out + 1] = { scale = s.name, shield = true, more = 0 }
        else
            local now, wait = Both(c, s, c.worn[16], c.worn[17])
            if wait then return nil, true end
            local new, partner
            local function Try(main, off, other)
                local sum, w = Both(c, s, main, off)
                wait = wait or w
                if sum and (not new or sum > new) then new, partner = sum, other end
            end
            if equip == TWO then
                Try(link)
            else
                local dual = DUAL[c.class] and c.level >= DUAL[c.class] and (s.values.IsOffHand or 0) > USELESS
                local function Fits(e) return e ~= "INVTYPE_WEAPON" and e ~= "INVTYPE_WEAPONOFFHAND" or dual end
                if MAIN[equip] then Try(link) end
                for _, p in ipairs(with or {}) do
                    local e = Equip(p)
                    if p ~= link then
                        if MAIN[equip] and OFF[e] and Fits(e) then Try(link, p, p) end
                        if OFF[equip] and MAIN[e] and Fits(equip) then Try(p, link, p) end
                    end
                end
            end
            if wait then return nil, true end
            if new and now and now > 0 then
                out[#out + 1] = { scale = s.name, more = new / now - 1, with = partner }
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.shield or false) ~= (b.shield or false) then return not a.shield end
        if a.more ~= b.more then return a.more > b.more end
        return a.scale < b.scale
    end)
    return out
end

local function Percent(more) return more < 1 and ("%d%%"):format(math.max(math.floor(more * 100 + 0.5), 1)) or "over 100%" end

-- One of them in plain words, and "better", "worse", "same" or "shield"
function H.Say(r, c, equip)
    local worn = Name(c.worn[16] or c.worn[17]) .. (c.worn[16] and c.worn[17] and " + " .. Name(c.worn[17]) or "")
    if r.shield then return "needs a one-hander and a shield.", "shield" end
    local this = r.with and "With " .. Name(r.with) .. " from your bags: " or equip ~= TWO and "With nothing in the other hand: " or ""
    if r.more > SAME then return ("%s%s better than your %s."):format(this, Percent(r.more), worn), "better" end
    if r.more < -SAME then
        -- the other way round: how much better is what you hold
        return ("%sno upgrade, your %s is %s better."):format(this, worn, Percent(1 / math.max(1 + r.more, 0.01) - 1)), "worse"
    end
    return ("%sabout as good as your %s."):format(this, worn), "same"
end

H.SAME = SAME
function H.On() return not IdiotCheckGearDB or IdiotCheckGearDB.upgrades ~= false end

---------------------------------------------------------------------------------------------- tooltip

local COLOR = { better = { 0.1, 1, 0.1 }, worse = { 1, 0.4, 0.4 }, same = { 1, 0.82, 0 }, shield = { 0.8, 0.8, 0.8 } }

function H.AddLines(tooltip)
    if not H.On() or not (tooltip and tooltip.GetItem and PawnGetItemData) then return end
    local _, link = tooltip:GetItem()
    if not link or issecret(link) then return end
    local me = ns.Bags.Me()
    if not (me and me.scales and me.scales[1]) then return end
    local _, _, _, equip, _, kind, sub = C_Item.GetItemInfoInstant(link)
    if sub == 14 or sub == 20 or not H.Other(equip, me.worn[16], me.worn[17]) then return end
    if C_Item.IsEquippedItem and C_Item.IsEquippedItem(link) then return end
    local need = select(5, C_Item.GetItemInfo(link)) or 0
    if not ns.Bags.CanUse(me.class, math.max(me.level, need), kind, sub) then return end
    local list = H.Compare(me, link, equip, H.Partners())
    if not list then return end
    tooltip:AddLine("Idiot Gear: one hand or two?", 0.2, 0.8, 0.6)
    if not list[1] then
        tooltip:AddLine("  Nothing in your bags to hold with it, so it can't replace your two-hander.", 0.8, 0.8, 0.8, true)
        return
    end
    for i = 1, math.min(#list, 3) do
        local text, kindOf = H.Say(list[i], me, equip)
        local color = COLOR[kindOf]
        local of = (#me.scales > 1 or kindOf == "shield") and list[i].scale:gsub("^Idiot Gear: ", "") .. (kindOf == "shield" and " " or ": ") or ""
        tooltip:AddLine("  " .. of .. text, color[1], color[2], color[3], true)
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
        local ok, err = pcall(H.AddLines, tooltip)
        if not ok and ns.debug then ns.Print("one hand or two error: " .. tostring(err)) end
    end)
end
