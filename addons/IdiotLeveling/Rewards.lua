-- Leveling guide: which quest rewards are upgrades for this character, and how much an upgrade is worth.
-- What stats are worth comes from the companion's sims of this character (Idiot Gear), or, without those, from the
-- plain list below. The items' stats come from the game.
local _, ns = ...
local W = {}
ns.Rewards = W

-- how a class can fight while leveling: the first is used when the talents don't say otherwise
W.STYLES = {
    WARRIOR = { "melee" }, ROGUE = { "melee" }, HUNTER = { "ranged" }, MAGE = { "caster" }, WARLOCK = { "caster" },
    PRIEST = { "caster" }, PALADIN = { "melee", "caster" }, SHAMAN = { "melee", "caster" }, DRUID = { "melee", "caster" },
}
-- what one point of a stat is worth next to the style's main stat. Rough on purpose: sims replace it.
local WORTH = {
    caster = { INTELLECT = 1, SPIRIT = 0.7, STAMINA = 0.4, SPELL_POWER = 0.8, SPELL_DAMAGE_DONE = 0.8, SPELL_HEALING_DONE = 0.1,
               POWER_REGEN0 = 0.9, MANA_REGENERATION = 0.9, CRIT = 5, HIT = 4 },
    melee = { STRENGTH = 1, AGILITY = 0.8, STAMINA = 0.5, ATTACK_POWER = 0.45, CRIT = 6, HIT = 6, DAMAGE_PER_SECOND = 6 },
    ranged = { AGILITY = 1, STAMINA = 0.4, INTELLECT = 0.2, ATTACK_POWER = 0.45, RANGED_ATTACK_POWER = 0.45, CRIT = 6, HIT = 6 },
}
-- the companion's names (Pawn's) for the same stats
local FROM_SIM = {
    Strength = "STRENGTH", Agility = "AGILITY", Stamina = "STAMINA", Intellect = "INTELLECT", Spirit = "SPIRIT",
    Ap = "ATTACK_POWER", SpellDamage = "SPELL_POWER", CritRating = "CRIT", HitRating = "HIT", HasteRating = "HASTE",
    MainHandDps = "DAMAGE_PER_SECOND", Mp5 = "POWER_REGEN0", Armor = "ARMOR",
}
local ALIAS = { CRIT_RATING = "CRIT", CRIT_MELEE_RATING = "CRIT", CRIT_SPELL_RATING = "CRIT", CRIT_RANGED_RATING = "CRIT",
                HIT_RATING = "HIT", HIT_MELEE_RATING = "HIT", HIT_SPELL_RATING = "HIT", HASTE_RATING = "HASTE",
                MELEE_ATTACK_POWER = "ATTACK_POWER", SPELL_DAMAGE_DONE = "SPELL_POWER", MANA_REGENERATION = "POWER_REGEN0" }

-- armor: 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield. weapons: the game's own subclass numbers
local ARMOR = { MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2, HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 }
local WEAPONS = {
    WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }, PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
    HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 18 }, ROGUE = { 2, 3, 4, 7, 13, 15, 16, 18 }, PRIEST = { 4, 10, 15, 19 },
    SHAMAN = { 0, 1, 4, 5, 10, 13, 15 }, MAGE = { 7, 10, 15, 19 }, WARLOCK = { 7, 10, 15, 19 }, DRUID = { 4, 5, 10, 13, 15 },
}
for class, list in pairs(WEAPONS) do
    local set = {}
    for _, n in ipairs(list) do set[n] = true end
    WEAPONS[class] = set
end

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16 },
    INVTYPE_2HWEAPON = { 16, two = true }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}
W.SLOT_NAMES = { "head", "neck", "shoulders", "shirt", "chest", "waist", "legs", "feet", "wrists", "hands", "ring", "ring",
                 "trinket", "trinket", "back", "weapon", "off hand", "ranged" }

function W.CanUse(class, level, itemClass, sub)
    if itemClass == 4 then
        if sub == 0 then return true end                                -- rings, necks, held in the off hand
        if sub == 6 then return class == "WARRIOR" or class == "PALADIN" or class == "SHAMAN" end
        local most = ARMOR[class] or 1
        if level < 40 and most > 2 then most = most - 1 end             -- mail and plate are learned at 40
        return sub <= most
    end
    return itemClass == 2 and WEAPONS[class] ~= nil and WEAPONS[class][sub] == true
end

-- { stat = worth }, whether it comes from this character's sims, and what those say about one hand against two
function W.Worth(style)
    local all = type(IdiotCheckGear_Weights) == "table" and IdiotCheckGear_Weights.chars
    local mine = type(all) == "table" and all[UnitName("player") or ""]
    local _, class = UnitClass("player")
    if type(mine) == "table" and mine.class == class and type(mine.scale) == "table" then
        local out = {}
        for name, v in pairs(mine.scale) do
            if FROM_SIM[name] and type(v) == "number" then out[FROM_SIM[name]] = v end
        end
        -- points to add for a one-hander next to a two-hander, from the sims: see IdiotGear/Hands.lua
        return out, true, type(mine.hands) == "table" and tonumber(mine.hands.one) or nil
    end
    return WORTH[style] or WORTH.melee, false
end

local function StatsOf(link)
    local get = C_Item and C_Item.GetItemStats or GetItemStats
    local ok, stats = pcall(get, link)
    return ok and type(stats) == "table" and stats or {}
end

function W.Value(link, worth)
    local sum = 0
    for key, amount in pairs(StatsOf(link)) do
        local name = key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_NAME$", "")
        if key == "RESISTANCE0_NAME" then name = "ARMOR" end
        name = worth[name] and name or ALIAS[name] or name
        if type(amount) == "number" then sum = sum + (worth[name] or 0) * amount end
    end
    return sum
end

-- what is worn now: { [slot] = value, two = a two-hander, one = points to add for a one-hander instead }, and the total
function W.Worn(worth, style, one)
    local out, total = {}, 0
    local main = GetInventoryItemLink("player", 16)
    out.two = main and select(4, C_Item.GetItemInfoInstant(main)) == "INVTYPE_2HWEAPON" or nil
    -- for fighters without sims nobody can tell, and their two-hander is usually better
    out.one = one or style == "melee" and -math.huge or 0
    for slot = 1, 18 do
        local link = slot ~= 4 and GetInventoryItemLink("player", slot)
        out[slot] = link and W.Value(link, worth) or 0
        total = total + out[slot]
    end
    return out, total
end

-- questID -> { itemID, ... }: every weapon and piece of armor quests give, and in W.others everything else they give (keys, totems...).
-- Built once, a bit at a time.
function W.Index(lib, breathe)
    if W.byQuest then return W.byQuest end
    local out, others, I = {}, {}, lib.Item
    for _, item in ipairs(I.GetAllIds()) do
        breathe()
        local class = I.class(item)
        local to = (class == 2 or class == 4) and out or others
        for _, quest in ipairs(I.questRewards(item) or {}) do
            to[quest] = to[quest] or {}
            table.insert(to[quest], item)
        end
    end
    W.others = others
    W.byQuest = out
    return out
end

-- The best reward of a quest: { item, slot, value, link }, or nil. Second return: true while the game is fetching one.
function W.Best(lib, quest, class, level, worth)
    local best, waiting
    for _, item in ipairs(W.byQuest and W.byQuest[quest] or {}) do
        if W.CanUse(class, level, lib.Item.class(item), lib.Item.subClass(item)) then
            local name, link, _, _, need, _, _, _, equip = C_Item.GetItemInfo(item)
            if not name then
                waiting = true
                W.asked = W.asked or {}
                if not W.asked[item] then
                    W.asked[item] = true
                    C_Item.RequestLoadItemDataByID(item)
                end
            elseif SLOTS[equip] and (need or 0) <= level + 2 then
                local value = W.Value(link or ("item:" .. item), worth)
                if value > 0 and (not best or value > best.value) then
                    best = { item = item, name = name, slots = SLOTS[equip], value = value }
                end
            end
        end
    end
    return best, waiting
end

-- How much better it makes the character: 0.03 is 3 percent. worn is changed when take is set.
function W.Gain(reward, worn, total, level, take)
    local slots, low = reward.slots, nil
    if worn.two and slots[1] == 17 then return 0, 17 end                  -- no hand free for it
    for _, s in ipairs(slots) do if not low or worn[s] < worn[low] then low = s end end
    local old = worn[low] + (slots.two and worn[17] or 0)
    local more = reward.value - old
    if slots[1] == 16 then
        if worn.two and not slots.two then more = more + worn.one
        elseif slots.two and not worn.two and worn[16] > 0 and worn.one > -math.huge then more = more - worn.one end
    end
    if more <= 0 then return 0, low end
    if take then
        worn[low] = reward.value
        if slots.two then worn[17] = 0 end
        if low == 16 then worn.two = slots.two end
    end
    return math.min(more / (total + 4 * level + 20), 0.15), low
end
