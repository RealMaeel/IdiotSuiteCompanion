-- What to do with the things in your bags and bank: sell to a vendor, auction, mail to another character, or keep because a quest
-- or a secret needs it. Shown as a small icon on the item and two lines in its tooltip. It only suggests: nothing is
-- ever sold or mailed, and something is only deleted when you press Delete in the "bags are full" window.
--
-- When it can't tell, it says nothing, so no icon means: decide yourself.
--   weapons and armor: worth it for you, or for another character? Pawn's scores decide.
--   not soulbound: is the auction house worth the trip? Auctionator's prices and your limit decide.
--   gray items: vendor.
--   profession materials: does a character need them for leveling a profession or a shopping plan? Idiot Professions
--     knows (IdiotSuiteButton.materials), and who can still learn from a recipe or pattern. What a recipe further on takes is kept too, learned or not. Without it: no icon.
-- Before anything is called sellable: quests (QuestieDB), item sets, equipment sets, "Use:" effects, known secrets.
--
-- IdiotCheckGearDB.bagAdvice = { on, limit = copper, full = true, marks = { [itemID] = "keep" / "sell" },
--   chars = { [GUID] = { name, realm, faction, class, level, worn = { [slot] = link },
--                        scales = { { name, values = { [Pawn stat] = worth }, no1h, no2h, hands = see Hands.lua } } } } }
local ADDON, ns = ...
local B = {}
ns.Bags = B

local issecret = issecretvalue or function() return false end
local POOR, UNCOMMON, RARE, LEGENDARY = 0, 2, 3, 5
local CONSUMABLE, WEAPON, ARMOR, GEM, TRADE_GOODS = 0, 2, 4, 3, 7
local USELESS = -1000000        -- Pawn's worth for "this class can't use that"
local BETTER = 1.03             -- 3% better is worth a letter
local AHEAD = 5                 -- another character may be this many levels short of wearing it
local CUT = 0.95                -- what the auction house leaves you
local FOREVER = 250000          -- items with higher numbers are new in Forever
B.LIMITS = { 100, 200, 500, 1000, 2500, 5000, 10000, 20000, 50000, 100000 }
local DEFAULT_LIMIT = 1000

-- Known secrets that start from, or need, something that looks like old gear
local DAWN = "Part of the Dawn Waker secret."
local SECRETS = {
    [264908] = "Wearing it shows hidden people and places, and the Dawn Waker secret needs it.",
    [280612] = "Its light shows hidden things, and the Dawn Waker secret needs it.",
    [264501] = DAWN, [276188] = DAWN, [282315] = DAWN, [18348] = DAWN,
    [273637] = "A mage can turn it into the Coldflame Saber.", [13964] = "A mage can turn it into Wit's Edge.",
    [284715] = "One of the two Partners in Crime rings.",
}
-- tools that are weapons to the game: mining picks, skinning knives, a hammer and a spanner
local TOOLS = { [2901] = true, [7005] = true, [12709] = true, [19901] = true, [5956] = true, [6219] = true }

local db, me                    -- the saved table, and this character in it
local cache, waiting = {}, false
local uses, shares, stacks = {}, {}, {}                 -- for materials: who needs them, how the stacks are shared out, verdicts
local before = {}               -- the last verdict per bag slot, shown until the new one is there: { link, verdict }
local held                      -- what lies where: [itemID] = { { at, n, bound, bank }, ... }, read when first needed
local function CountAgain() wipe(uses); wipe(shares); wipe(stacks); held = nil end

-- the character's own bags and bank tabs; the game tells what is in the bank only while it is open
local bagLast = (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0)
local bankFirst = Enum and Enum.BagIndex and Enum.BagIndex.CharacterBankTab_1 or 6
local bankLast = Enum and Enum.BagIndex and Enum.BagIndex.CharacterBankTab_9 or bankFirst + 8
local function InBank(bag) return bag >= bankFirst and bag <= bankLast end
local function Ours(bag) return bag >= 0 and bag <= bagLast or InBank(bag) end

---------------------------------------------------------------------------------------------- small things

function B.Money(copper)
    copper = math.floor(copper + 0.5)
    local f = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or GetCoinTextureString
    if f then return f(copper) end
    return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function Auctions() return Auctionator and Auctionator.API and Auctionator.API.v1 end
local function AuctionPrice(link)
    local v1 = Auctions()
    if not (v1 and v1.GetAuctionPriceByItemLink) then return nil end
    local ok, price = pcall(v1.GetAuctionPriceByItemLink, "Idiot Gear", link)
    return ok and price or nil
end

-- Asks the game for an item it hasn't loaded. false: it was asked before and has nothing to say.
local asked = {}
local function Load(id)
    if not id or asked[id] == "answered" then return false end
    if not asked[id] then asked[id] = "asked"; C_Item.RequestLoadItemDataByID(id) end
    return true
end

---------------------------------------------------------------------------------------------- who can wear what

-- armor: 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield. weapons: the game's own subclass numbers
local ARMOR_OF = { MAGE = 1, PRIEST = 1, WARLOCK = 1, ROGUE = 2, DRUID = 2, HUNTER = 3, SHAMAN = 3, WARRIOR = 4, PALADIN = 4 }
local WEAPONS_OF = {
    WARRIOR = " 0 1 2 3 4 5 6 7 8 10 13 15 16 18 ", PALADIN = " 0 1 4 5 6 7 8 ", HUNTER = " 0 1 2 3 6 7 8 10 13 15 18 ",
    ROGUE = " 2 3 4 7 13 15 16 18 ", PRIEST = " 4 10 15 19 ", SHAMAN = " 0 1 4 5 10 13 15 ", MAGE = " 7 10 15 19 ",
    WARLOCK = " 7 10 15 19 ", DRUID = " 4 5 10 13 15 ",
}
function B.CanUse(class, level, itemClass, sub)
    if itemClass == WEAPON then return (WEAPONS_OF[class] or ""):find(" " .. sub .. " ", 1, true) ~= nil end
    if sub == 6 then return class == "WARRIOR" or class == "PALADIN" or class == "SHAMAN" end
    if sub < 1 or sub > 4 then return true end
    local most = ARMOR_OF[class] or 4
    if level < 40 and most > 2 then most = most - 1 end   -- mail and plate are learned at 40
    return sub <= most
end

local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}
local ONE_HAND = ns.Hands.ONE_HAND

---------------------------------------------------------------------------------------------- your characters

-- Saves what this character wears and its Pawn scales, so the others can tell what would be better for it
function B.Record()
    if not db or InCombatLockdown() then return end
    local guid = UnitGUID("player")
    if not guid or issecret(guid) then return end
    local worn, any = {}, false
    for slot = 1, 18 do
        local link = slot ~= 4 and GetInventoryItemLink("player", slot)
        if link and not issecret(link) then worn[slot] = link; any = true end
    end
    if not any then return end                            -- at logout the game says you wear nothing
    local c = db.chars[guid] or {}
    db.chars[guid], me = c, c
    local first, last = UnitName("player")
    c.name = last and last ~= "" and not first:find("[%s%-]") and first .. " " .. last or first
    c.realm, c.faction, c.level = GetRealmName(), (UnitFactionGroup("player")), UnitLevel("player")
    c.class, c.worn = select(2, UnitClass("player")), worn
    if not (PawnIsReady and PawnIsReady() and PawnCommon and PawnCommon.Scales) then return end
    local scales = {}
    for name, s in pairs(PawnCommon.Scales) do
        if PawnIsScaleVisible(name) and type(s.Values) == "table" then
            local values = {}
            -- the set bonus score counts what you wear now, so it means nothing for the others
            for stat, v in pairs(s.Values) do if type(v) == "number" and v ~= 0 and stat ~= ns.SET_STAT then values[stat] = v end end
            scales[#scales + 1] = { name = s.LocalizedName or name, values = values,
                                    no1h = s.DoNotShow1HUpgrades or nil, no2h = s.DoNotShow2HUpgrades or nil,
                                    hands = ns.Hands.ForScale(name, c.class) }
        end
    end
    table.sort(scales, function(a, b) return a.name < b.name end)
    c.scales = scales
end

-- What an item is worth on a saved scale; nil if Pawn doesn't have it. Second return: true if the game is still fetching it.
local function Worth(link, values)
    if not C_Item.GetItemInfo(link) then
        return nil, Load((C_Item.GetItemInfoInstant(link)))
    end
    local item = PawnGetItemData(link)
    if not (item and item.UnenchantedStats) then return nil end
    local sum = 0
    for stat, n in pairs(item.UnenchantedStats) do
        local v = values[stat]
        if v and v <= USELESS then return 0 end
        if v and type(n) == "number" then sum = sum + v * n end
    end
    return sum
end

B.Worth = Worth

-- How much better this is than what the character wears: 0.12 is 12%, 1 for an empty slot; and for which scale
local function Better(c, it)
    local slots = SLOTS[it.equip]
    if not slots or not c.scales then return nil end
    if ns.Hands.Other(it.equip, c.worn[16], c.worn[17]) then   -- both hands together, before and after
        local list, wait = ns.Hands.Compare(c, it.link, it.equip, c == me and ns.Hands.Partners() or nil)
        local r = list and list[1]
        if not r or r.shield or r.more <= BETTER - 1 then return nil, nil, wait end
        return math.min(r.more, 1), r.scale, nil, r
    end
    local best, scale
    for _, s in ipairs(c.scales) do
        if not (s.no1h and ONE_HAND[it.equip]) and not (s.no2h and it.equip == "INVTYPE_2HWEAPON") then
            local new, wait = Worth(it.link, s.values)
            if wait then return nil, nil, true end
            local old = math.huge
            for _, slot in ipairs(slots) do
                local v = 0
                if c.worn[slot] then
                    v, wait = Worth(c.worn[slot], s.values)
                    if wait then return nil, nil, true end
                    v = v or math.huge                    -- not known: then it isn't beaten either
                end
                old = math.min(old, v)
            end
            if new and new > 0 and new > old * BETTER then
                local more = old > 0 and math.min(new / old - 1, 1) or 1
                if not best or more > best then best, scale = more, s.name end
            end
        end
    end
    return best, scale
end

function B.Me() return me end

-- Your gear and Pawn's scales have been read
function B.Ready() return me ~= nil and me.scales ~= nil and #me.scales > 0 end

-- An item you don't have (by its number), against what you wear now, up to this level. nil: Pawn or the game isn't ready
-- yet. false: no upgrade, or nobody can tell. Else { need = level, more = as in Better, scale, score, slot, equip, empty,
-- both = what it was compared with in words, if it is for one hand and you hold a two-hander or the other way round }
function B.Versus(id, most)
    if not (me and me.scales and PawnGetItemData) then return nil end
    local _, _, _, equip, _, class, sub = C_Item.GetItemInfoInstant(id)
    local slots = SLOTS[equip or ""]
    if not slots or class ~= WEAPON and class ~= ARMOR or not B.CanUse(me.class, most, class, sub) then return false end
    local name, link, _, _, need = C_Item.GetItemInfo(id)
    if not name then
        if Load(id) then return nil end
        return false
    end
    need = need or 0
    if need > most or not B.CanUse(me.class, math.max(me.level, need), class, sub) then return false end
    local more, scale, wait, both = Better(me, { link = link, equip = equip })
    if wait then return nil end
    if not more then return false end
    local out = { need = need, more = more, scale = scale, slot = slots[1], equip = equip, empty = true }
    if both then
        out.both, out.empty = ns.Hands.Say(both, me, equip), false
        return out                                        -- no score: it would stand for one hand only
    end
    for _, slot in ipairs(slots) do if me.worn[slot] then out.empty = false end end
    for _, s in ipairs(me.scales) do if s.name == scale then out.score = Worth(link, s.values) end end
    return out
end

-- Your other characters it is an upgrade for, the biggest first. Second return: true while the game is fetching items.
local function Wanted(it)
    local out, mine = {}, UnitGUID("player")
    if not PawnGetItemData then return out end
    for guid, c in pairs(db.chars) do
        if guid ~= mine and me and c.realm == me.realm and c.faction == me.faction and it.need <= (c.level or 0) + AHEAD
            and B.CanUse(c.class, math.max(c.level, it.need), it.class, it.sub) then
            local more, scale, wait = Better(c, it)
            if wait then return out, true end
            if more then
                out[#out + 1] = { name = c.name, more = more, scale = scale, at = it.need > c.level and it.need or nil }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.more ~= b.more then return a.more > b.more end
        return a.name < b.name
    end)
    return out
end

-- Is it worth wearing for you? "wear" (and how much better, for what), "keep" (already one of your best), "no",
-- "unknown" (third return: why, in words), or nil while Pawn or the game isn't ready. Fourth: the same for "wear".
local function ForMe(it)
    local _, class = UnitClass("player")
    local level = UnitLevel("player")
    if not B.CanUse(class, math.max(level, it.need), it.class, it.sub) then return "no" end
    if not PawnIsItemAnUpgrade then return "unknown" end
    if not PawnIsReady() then waiting = true; return nil end
    if not SLOTS[it.equip] then return "unknown" end
    if me and me.scales and ns.Hands.Other(it.equip, me.worn[16], me.worn[17]) then
        local list, wait = ns.Hands.Compare(me, it.link, it.equip, ns.Hands.Partners())
        if wait then return nil end
        if not list[1] then return "unknown", nil, nil, "Nothing in your bags to hold with it, so it can't replace your two-hander." end
        local text, kind = ns.Hands.Say(list[1], me, it.equip)
        text = list[1].scale .. (kind == "shield" and " " or ": ") .. text
        return kind == "better" and "wear" or "unknown", nil, nil, text
    end
    local scored = false
    for name, s in pairs(PawnCommon.Scales) do
        if PawnIsScaleVisible(name) and not (s.DoNotShow1HUpgrades and ONE_HAND[it.equip])
            and not (s.DoNotShow2HUpgrades and it.equip == "INVTYPE_2HWEAPON") then scored = true end
    end
    if not scored then return "unknown" end
    -- Pawn calls everything "no upgrade" while it can't read what you wear
    for _, slot in ipairs(SLOTS[it.equip]) do
        local link = GetInventoryItemLink("player", slot)
        if link and not C_Item.GetItemInfo(link) then
            if Load((C_Item.GetItemInfoInstant(link))) then return nil end
            return "unknown"
        end
    end
    local item = PawnGetItemData(it.link)
    if not (item and item.UnenchantedStats) then return "unknown" end
    local up, _, best, second = PawnIsItemAnUpgrade(item)
    if up and up[1] then
        table.sort(up, function(a, b) return (a.PercentUpgrade or 0) > (b.PercentUpgrade or 0) end)
        return "wear", up[1].PercentUpgrade, up[1].LocalizedScaleName
    end
    if best or second then return "keep" end
    -- Pawn goes by what you can wear today
    return it.need > level and "unknown" or "no"
end

---------------------------------------------------------------------------------------------- needed later?

-- itemID -> the quests that ask for it. Read from the player's own QuestieDB once per login, a bit per frame.
local quests, lib
local function Library()
    if lib == nil then
        local ok, l = false, nil
        if GetLibQuestieDB then ok, l = pcall(GetLibQuestieDB, 8, ADDON) end
        lib = ok and l or false
    end
    return lib or nil
end

local function ReadQuests()
    if quests then return end
    local L = Library()
    if not L then return end
    quests = { ready = false }
    local Q, i = L.Quest, 1
    local ok, ids = pcall(Q.GetAllIds)
    if not ok or type(ids) ~= "table" then quests, lib = nil, false return end
    local function Add(item, quest)
        if type(item) ~= "number" or item <= 0 then return end
        quests[item] = quests[item] or {}
        table.insert(quests[item], quest)
    end
    local function Read(id)
        for _, o in ipairs((Q.objectives(id) or {})[3] or {}) do Add(o[1], id) end
        for _, item in ipairs(Q.requiredSourceItems(id) or {}) do Add(item, id) end
        Add(Q.sourceItemId(id), id)
    end
    local function Step()
        local start = debugprofilestop()
        while i <= #ids do
            pcall(Read, ids[i])
            i = i + 1
            if debugprofilestop() - start > 4 then C_Timer.After(0, Step) return end
        end
        quests.ready = true
        B.Reset()
    end
    Step()
end

-- masks go past 32 bits, so no bit library here
local function InMask(mask, one)
    if not mask or mask == 0 or not one or one == 0 then return true end
    return math.floor(mask / one) % 2 == 1
end

-- The name of a quest that still needs this item, or nil. For soulbound items only quests this character can do count.
local function QuestFor(id, bound)
    local L = Library()
    if not L then return nil end
    local list = {}
    for _, q in ipairs(quests and quests[id] or {}) do list[#list + 1] = q end
    local ok, starts = pcall(L.Item.startQuest, id)
    if ok and type(starts) == "number" and starts > 0 then list[#list + 1] = starts end
    local _, _, classID = UnitClass("player")
    local _, _, raceID = UnitRace("player")
    for _, q in ipairs(list) do
        local good, name = pcall(function()
            local Q = L.Quest
            local again = (Q.specialFlags(q) or 0) % 2 == 1                          -- can be done over and over
            if C_QuestLog.IsQuestFlaggedCompleted(q) and not again then return nil end
            if bound and not (InMask(Q.requiredClasses(q), 2 ^ ((classID or 1) - 1))
                and InMask(Q.requiredRaces(q), L.Enum and L.Enum.raceMaskById and L.Enum.raceMaskById[raceID])) then return nil end
            return Q.name(q) or ("quest " .. q)
        end)
        if good and name then return name end
    end
end

-- Why this must not be sold, or nil
local function Needed(it)
    if SECRETS[it.id] then return SECRETS[it.id] end
    local info = C_Container.GetContainerItemQuestInfo(it.bag, it.slot)
    if info and (info.isQuestItem or info.questID) then return "It belongs to a quest." end
    local quest = QuestFor(it.id, it.bound)
    if quest then return ("Needed for the quest \"%s\"."):format(quest) end
    local inSet, sets = C_Container.GetContainerItemEquipmentSetInfo(it.bag, it.slot)
    if inSet then return ("In your equipment set %s."):format(sets or "") end
end

-- Soulbound gear that looks useless but may not be
local function Odd(it)
    if it.set and it.set > 0 then return "Part of an item set. Sets can be upgraded or have hidden bonuses." end
    if C_Item.GetItemSpell(it.id) then return "It has a \"Use:\" effect, so look before you sell it." end
    if it.id >= FOREVER and it.quality >= RARE then
        return "Rare and new in Forever: a secret may need it. Nothing known yet."
    end
end

---------------------------------------------------------------------------------------------- the verdict

local TITLE = { sell = "Sell to a vendor", auction = "Auction it", send = "Send to %s", keep = "Keep", wear = "Upgrade for you" }

local function Enchanter()
    if not (GetProfessions and GetProfessionInfo) then return false end
    for _, index in pairs({ GetProfessions() }) do
        if select(7, GetProfessionInfo(index)) == 333 then return true end
    end
    return false
end

local function Say(what, why, more)
    return { what = what, title = TITLE[what], why = why, more = more }
end

-- sell, or auction if that pays enough more; for n of it together
local function Trade(it, n)
    n = n or 1
    local price = AuctionPrice(it.link)
    if not price then
        return Say(nil, Auctions() and "No auction price yet: scan the auction house with Auctionator."
            or "Install Auctionator to see if it's worth auctioning.")
    end
    local gain = (price * CUT - it.price) * n
    local text = ("Auction about %s, vendor %s%s."):format(B.Money(price * n), B.Money(it.price * n), n > 1 and " for all " .. n or "")
    if gain >= db.limit then return Say("auction", text) end
    return Say("sell", ("%s Less than %s more isn't worth the trip."):format(text, B.Money(db.limit)))
end

---------------------------------------------------------------------------------------------- profession materials

-- Who needs it, from Idiot Professions; false if it's no material or the addon isn't there
local function Use(id)
    if uses[id] == nil then
        local m = IdiotSuiteButton and IdiotSuiteButton.materials
        local ok, use = pcall(m and m.Book or function() end, id)
        if not (ok and use) then ok, use = pcall(m and m.For or function() end, id) end
        uses[id] = ok and use or false
    end
    return uses[id]
end

local function Held(id)
    if not held then
        held = {}
        for bag = 0, bankLast do
            for slot = 1, Ours(bag) and C_Container.GetContainerNumSlots(bag) or 0 do
                local c = C_Container.GetContainerItemInfo(bag, slot)
                if c and not issecret(c) and not issecret(c.itemID) and c.itemID then
                    held[c.itemID] = held[c.itemID] or {}
                    table.insert(held[c.itemID], { at = bag * 100 + slot, n = c.stackCount or 1, bound = c.isBound, bank = InBank(bag) })
                end
            end
        end
    end
    return held[id] or {}
end

-- Hands out the stacks of an item: first what you need yourself, then the others, the rest can go. Your own share comes from
-- the bank first, the others' from the bags first, so opening the bank doesn't change what the bags say.
-- { [bag * 100 + slot] = "keep", one of use.others, or "spare"; spare = how many }
local function Share(id, use)
    if shares[id] then return shares[id] end
    local list, out, seen = {}, { spare = 0 }, 0
    for _, s in ipairs(Held(id)) do
        list[#list + 1] = s
        seen = seen + s.n
    end
    local function Sort(bank)
        table.sort(list, function(a, b)                    -- soulbound ones are only good for you; then full stacks
            if a.bank ~= b.bank then return a.bank == bank end
            if a.bound ~= b.bound then return a.bound or false end
            if a.n ~= b.n then return a.n > b.n end
            return a.at < b.at
        end)
    end
    out.all = C_Item.GetItemCount(id, true) or seen
    local mine, i, short = use.mine - math.max(out.all - seen, 0), 1, nil
    out.spare = math.max(-mine, 0)                         -- in the bank, which is closed
    Sort(true)
    for _, s in ipairs(list) do
        if mine > 0 then out[s.at], mine = "keep", mine - s.n end
    end
    Sort(false)
    for _, s in ipairs(list) do
        if not out[s.at] then
            local to = not s.bound and not use.vendor and use.others[i]
            if to then
                out[s.at], short = to, (short or to.n) - s.n
                if short <= 0 then i, short = i + 1, nil end
            else
                out[s.at], out.spare = "spare", out.spare + s.n
            end
        end
    end
    shares[id] = out
    return out
end

local function Others(use, but)
    local out = {}
    for _, o in ipairs(use.vendor and {} or use.others) do
        if o ~= but then out[#out + 1] = ("%s needs %d more for %s."):format(o.name, o.n, o.why) end
    end
    return out[1] and "Also: " .. table.concat(out, " ") or nil
end

-- The verdict for a material. nil: nobody needs it and it isn't plain trade goods, so the other rules decide.
local function Material(it, use)
    local at = it.bag * 100 + it.slot
    if not Share(it.id, use)[at] then held, shares[it.id] = nil, nil end     -- it came after the last count
    local share = Share(it.id, use)
    local to = share[at]
    if to == "keep" then
        return Say("keep", ("Needed for %s. You have %d."):format(use.why, share.all), Others(use))
    end
    if type(to) == "table" then
        local v = Say("send", ("They need %d more for %s."):format(to.n, to.why), Others(use, to))
        v.title = v.title:format(to.name)
        return v
    end
    -- recipes further on: nobody knows how many it takes, so all of it
    local other = (use.laterOthers or {})[1]
    if use.later or other then
        local why = use.later and ("Recipes you can still level with use it. %s."):format(use.later)
            or ("%s can use it later. %s."):format(other.name, other.why)
        if it.class == CONSUMABLE then return Say(nil, why) end
        if use.later then
            return Say("keep", why, use.why and ("You have enough for %s."):format(use.why) or Others(use))
        end
        if use.vendor or it.bound then return Say(nil, why, use.vendor and "A vendor sells it too." or nil) end
        local v = Say("send", why)
        v.title = v.title:format(other.name)
        return v
    end
    -- potions, food and gear are good for more than crafting
    if it.class ~= TRADE_GOODS and it.class ~= GEM or C_Item.GetItemSpell(it.id) then return nil end
    if use.unsure then return Say(nil, use.unsure) end
    if it.id >= FOREVER and it.quality >= RARE then return Say("keep", Odd(it)) end
    local v
    if it.bound or it.quality == POOR then v = Say("sell", "Nobody needs it for a profession.") else v = Trade(it, share.spare) end
    local enough = use.why and ("You have enough for %s."):format(use.why) or nil
    v.more = enough or "No profession or plan needs it. Checked: " .. table.concat(use.seen, ", ") .. "."
    if v.what == "sell" and it.price <= 0 then v.what, v.title = nil, nil end
    return v
end

-- A recipe: to learn, for whoever can learn it, or for nobody. One copy each, the rest can go.
local function Book(it, use)
    local at = it.bag * 100 + it.slot
    if not Share(it.id, use)[at] then held, shares[it.id] = nil, nil end
    local share = Share(it.id, use)
    local to, more = share[at], nil
    for _, o in ipairs(use.others) do
        if o ~= to then more = (more and more .. " " or "Also: ") .. ("%s can learn it (%s)."):format(o.name, o.why) end
    end
    if to == "keep" then return Say("keep", ("You can learn this (%s)."):format(use.why), not it.bound and more or nil) end
    if type(to) == "table" then
        local v = Say("send", ("They can learn this (%s)."):format(to.why), more)
        v.title = v.title:format(to.name)
        return v
    end
    local spare = (use.mine > 0 or use.others[1]) and "One is enough for everyone who can learn it." or use.none
    if it.bound then                                       -- the others can't get it, so only you count
        if use.mine == 0 and use.unsure and not use.ready then return Say(nil, use.unsure) end
        if it.price <= 0 then return Say(nil, "Soulbound, and you have no use for it.") end
        return Say("sell", use.mine > 0 and spare or "Soulbound, and there is nothing in it for you to learn.")
    end
    if use.unsure then return Say(nil, use.unsure) end
    local v = Trade(it, share.spare)
    v.more = spare
    if v.what == "sell" and it.price <= 0 then v.what, v.title = nil, nil end
    return v
end

local function Decide(it)
    local mark = db.marks[it.id]
    if mark == "keep" then return Say("keep", "You said to keep this.") end
    if mark == "sell" then return Say("sell", "You said this can go.") end
    if it.quality >= LEGENDARY then return Say(nil) end
    local gear = (it.class == WEAPON or it.class == ARMOR) and it.equip ~= "INVTYPE_BODY" and it.equip ~= "INVTYPE_TABARD"
    local junk = it.quality == POOR
    if it.use then
        -- only quests you're on: nearly every herb and cloth is asked for by some quest
        local info = C_Container.GetContainerItemQuestInfo(it.bag, it.slot)
        if SECRETS[it.id] or info and (info.isQuestItem or info.questID) then return Say("keep", Needed(it)) end
        for _, q in ipairs(quests and quests[it.id] or {}) do
            if C_QuestLog.IsOnQuest and C_QuestLog.IsOnQuest(q) then return Say("keep", "A quest in your log needs it.") end
        end
        if it.use.book then return Book(it, it.use) end
        local v = Material(it, it.use)
        if v then return v end
    end
    if it.price <= 0 then return Say(nil) end
    if not gear and not junk then return Say(nil) end
    -- fishing poles, tools
    if gear and (TOOLS[it.id] or it.class == WEAPON and (it.sub == 14 or it.sub == 20)) then return Say(nil) end
    if quests and not quests.ready then return nil end

    local why = Needed(it)
    if why then return Say("keep", why) end
    if gear then
        local use, more, scale, hands = ForMe(it)
        if use == nil then return nil end
        -- hands: the tooltip says it already, unless that is turned off
        if use == "wear" and hands then
            local v = Say("wear", hands, it.need > UnitLevel("player") and ("From level %d."):format(it.need) or nil)
            v.hands = true
            return v
        end
        if use == "wear" then
            return Say("wear", ("%s: %s%s"):format(scale or "Pawn", more and more < 1 and ("%.0f%% better than what you wear."):format(more * 100)
                or "much better than what you wear.", it.need > UnitLevel("player") and (" From level %d."):format(it.need) or ""))
        end
        if use == "keep" then return Say(nil, "One of your best for its slot, says Pawn.") end
        if not junk and not it.bound then
            local who, wait = Wanted(it)
            if wait then return nil end
            if who[1] then
                local v = Say("send", ("%s: %s%s"):format(who[1].scale, who[1].more < 1 and ("%.0f%% better than what they wear."):format(who[1].more * 100)
                    or "much better than what they wear.", who[1].at and (" They can wear it at level %d."):format(who[1].at) or ""))
                v.title = v.title:format(who[1].name)
                if who[2] then v.more = "Also an upgrade for " .. who[2].name .. "." end
                local price = AuctionPrice(it.link)
                if price and price * CUT - it.price >= db.limit then
                    v.more = (v.more and v.more .. " " or "") .. ("Or auction it: about %s."):format(B.Money(price))
                end
                return v
            end
        end
        if use == "unknown" and not junk then
            local v = not it.bound and Trade(it)
            if v and v.what == "auction" then
                v.more = hands or "Pawn can't compare it with what you wear, so look first."
                return v
            end
            if hands then
                v = Say(nil, hands)
                v.hands = true
                return v
            end
            return Say(nil, "Pawn can't compare it with what you wear: decide yourself.")
        end
    end
    if junk then return Say("sell", gear and "Gray, and no upgrade for you." or "Gray: only good for selling.") end
    if not it.bound then return Trade(it) end
    why = Odd(it)
    if why then return Say("keep", why) end
    local v = Say("sell", "Soulbound, no upgrade for you, and no quest needs it.")
    if not Library() then v.why = "Soulbound and no upgrade for you. Quests weren't checked: that needs QuestieDB." end
    if it.quality >= UNCOMMON and Enchanter() then v.more = "Or disenchant it." end
    return v
end

-- The verdict for a bag slot, or nil while something isn't known yet. false: empty, or the game won't say.
local frameAt, spent = 0, 0
function B.Judge(bag, slot)
    if not db or not db.on then return false end
    local c = C_Container.GetContainerItemInfo(bag, slot)
    if issecret(c) or not c or issecret(c.itemID) or issecret(c.isBound) or issecret(c.hyperlink) or not c.hyperlink then return false end
    local use = Use(c.itemID)
    if c.hasNoValue and not use then return false end
    local key = c.hyperlink .. (c.isBound and "b" or "")
    local store = cache
    if use then key, store = key .. bag .. ":" .. slot, stacks end   -- each stack may have another answer
    local v = store[key]
    if not v then
        -- a few milliseconds per frame: the rest comes in the next ones
        if GetTime() ~= frameAt then frameAt, spent = GetTime(), 0 end
        if spent > 5 then waiting = true; return nil end
        local name, _, quality, _, need, _, _, _, equip, _, price, class, sub, _, _, set = C_Item.GetItemInfo(c.hyperlink)
        if not name then return not Load(c.itemID) and false or nil end
        price = price or 0
        if price <= 0 and not use then return false end
        local start = debugprofilestop()
        local ok
        ok, v = pcall(Decide, { id = c.itemID, link = c.hyperlink, bound = c.isBound, bag = bag, slot = slot, quality = quality or 1,
                     need = need or 0, equip = equip, price = price, class = class, sub = sub, set = set, use = use or nil })
        spent = spent + debugprofilestop() - start
        if not ok then                                    -- an addon asked here has changed: say nothing about this item
            if ns.debug then ns.Print("bag tips error: " .. tostring(v)) end
            v = Say(nil)
        end
        if not v then return nil end                      -- drawn again when the answer comes in
        v.quality, v.price, v.id, v.link = quality or 1, price, c.itemID, c.hyperlink
        store[key], before[bag * 100 + slot] = v, { c.hyperlink, v }
    end
    return v
end

---------------------------------------------------------------------------------------------- the icons

-- drawn from pictures every client has; the auction house gets letters, as a hammer reads as "needs repair"
-- Only our own icons are ever redrawn: asking a bag addon to refresh makes every item in the bags blink.
local ICONS = {
    sell = { "Interface\\Icons\\INV_Misc_Coin_01", 1, 0.82, 0 }, auction = { "AH", 0.3, 0.75, 1, letters = true },
    send = { "Interface\\Icons\\INV_Letter_15", 0.35, 0.95, 0.5 }, keep = { "Interface\\Icons\\INV_Misc_Key_03", 0.85, 0.5, 1 },
}
B.ICONS = ICONS

function B.NewIcon(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(16, 16)
    f.button = parent
    f.rim = f:CreateTexture(nil, "BACKGROUND", nil, -1)    -- dark, so it stands out from the item's picture
    f.rim:SetPoint("TOPLEFT", -1, 1)
    f.rim:SetPoint("BOTTOMRIGHT", 1, -1)
    f.rim:SetColorTexture(0, 0, 0, 0.9)
    f.edge = f:CreateTexture(nil, "BACKGROUND")
    f.edge:SetAllPoints()
    f.picture = f:CreateTexture(nil, "ARTWORK")
    f.picture:SetPoint("TOPLEFT", 1, -1)
    f.picture:SetPoint("BOTTOMRIGHT", -1, 1)
    f.picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.letters = f:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    f.letters:SetPoint("CENTER")
    f.letters:SetTextColor(1, 0.82, 0)
    return f
end

-- true: there is something to show. While the verdict isn't known, what was there before stays.
function B.Paint(icon, bag, slot)
    local v = B.Judge(bag, slot)
    if waiting then B.Soon() end
    if v == nil then
        local old, c = before[bag * 100 + slot], C_Container.GetContainerItemInfo(bag, slot)
        v = old and c and old[1] == c.hyperlink and old[2]
    end
    local look = v and v.what and ICONS[v.what]
    if not look then return false end
    if icon.look == look then return true end
    icon.look = look
    if look.letters then
        icon.picture:SetColorTexture(0.05, 0.05, 0.06, 1)
    else
        icon.picture:SetTexture(look[1])
    end
    icon.letters:SetText(look.letters and look[1] or "")
    icon:SetWidth(look.letters and 21 or 16)
    icon.edge:SetColorTexture(look[2], look[3], look[4], 1)
    return true
end

-- ItemTree draws on the same items and can use all four corners, the bottom left one for professions. With it on, ours goes to
-- the middle of the right edge, always, so you know where to look. Only from our usual corner: another one is the player's choice.
local function Crowded() return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("ItemTree") and true or false end
local function Place(icon)
    if not Crowded() then return false end
    if icon:GetPoint() == "BOTTOMLEFT" then
        icon:ClearAllPoints()
        icon:SetPoint("RIGHT", icon.button, "RIGHT", -1, 1)
        icon:SetFrameLevel(icon.button:GetFrameLevel() + 12)
    end
    return icon:GetPoint() == "RIGHT"
end

-- the game's own bags and bank
local own, frames = {}, {}
local function PaintButton(button, bag, slot)
    local icon = own[button]
    if not icon then
        icon = B.NewIcon(button)
        icon:SetPoint("BOTTOMLEFT", 1, 1)
        icon:SetFrameLevel(button:GetFrameLevel() + 3)
        own[button] = icon
    end
    Place(icon)
    icon:SetShown(Ours(bag) and B.Paint(icon, bag, slot))
end
local function PaintFrame(frame)
    if frame == BankPanel then                             -- its list has the button first, and other names for the place
        for button in frame:EnumerateValidItems() do PaintButton(button, button:GetBankTabID(), button:GetContainerSlotID()) end
        return
    end
    for _, button in frame:EnumerateValidItems() do PaintButton(button, button:GetBagID(), button:GetID()) end
end

local function HookOwnBags()
    local list = { ContainerFrameCombinedBags }
    for i = 1, NUM_TOTAL_BAG_FRAMES or NUM_CONTAINER_FRAMES or 13 do list[#list + 1] = _G["ContainerFrame" .. i] end
    for _, frame in ipairs(list) do
        if frame.UpdateItems and frame.EnumerateValidItems then
            frames[#frames + 1] = frame
            hooksecurefunc(frame, "UpdateItems", function(self) pcall(PaintFrame, self) end)
        end
    end
    local bank = BankPanel
    if bank and bank.EnumerateValidItems then
        frames[#frames + 1] = bank
        for _, name in ipairs({ "GenerateItemSlotsForSelectedTab", "RefreshAllItemsForSelectedTab" }) do
            if bank[name] then hooksecurefunc(bank, name, function(self) pcall(PaintFrame, self) end) end
        end
    end
end

local inBaganator = false
local drawn = setmetatable({}, { __mode = "k" })        -- Baganator's: [icon] = the item it was last asked about

-- Baganator shows one icon per corner. If ours comes later than another one there, that one makes room.
local function Uncover(icon, show)
    if show == icon:IsShown() then return end
    icon:SetShown(show)
    if not show then
        if icon.covers then icon.covers:Show(); icon.covers = nil end
        return
    end
    for _, other in pairs(icon.button.cornerPlugins or {}) do
        if other ~= icon and other:IsShown() and other:GetPoint() == icon:GetPoint() then other:Hide(); icon.covers = other end
    end
end

local function PaintDrawn()
    for icon, details in pairs(drawn) do
        local at = icon.button and icon.button.BGR == details and details.itemLocation
        if at and at.bagID and at.slotIndex then           -- else the button shows another item by now
            local c = C_Container.GetContainerItemInfo(at.bagID, at.slotIndex)
            if c and not issecret(c) and not issecret(c.itemID) and c.itemID == details.itemID then
                Uncover(icon, B.Paint(icon, at.bagID, at.slotIndex))
            end
        end
    end
end

local function HookBaganator()
    local api = Baganator and Baganator.API
    if inBaganator or not (api and api.RegisterCornerWidget) then return end
    inBaganator = pcall(api.RegisterCornerWidget, "Idiot Gear: sell, auction, send, keep", "idiot_gear_bags", function(icon, details)
        drawn[icon], icon.covers = nil, nil
        local at = details and details.itemLocation       -- none when you look at another character's bags
        if not (at and at.bagID and at.slotIndex) or not Ours(at.bagID) then return false end
        drawn[icon] = details
        local show = B.Paint(icon, at.bagID, at.slotIndex) -- never nil: Baganator would hide its other icons and ask every frame
        if Place(icon) then                                -- out of the corner, so that one is free for Baganator's next icon
            icon:SetShown(show)
            return false
        end
        return show
    end, B.NewIcon, { corner = "bottom_left", priority = 1 })
end

function B.Refresh()
    for _, frame in ipairs(frames) do if frame:IsVisible() then pcall(PaintFrame, frame) end end
    pcall(PaintDrawn)
end

-- Draws everything again shortly; many changes at once become one
local queued = false
local function Soon()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued, waiting = false, false
        B.Refresh()
        B.CheckFull()
        if waiting then Soon() end                        -- some had to wait for their turn
    end)
end
B.Soon = Soon

-- Something the verdicts rest on changed
function B.Reset()
    wipe(cache)
    CountAgain()
    if db then Soon() end
end

-- Who needs which materials changed, or how many you have
function B.MaterialsChanged()
    CountAgain()
    if db and db.on then Soon() end
end

local again = false
function B.ScalesChanged()
    if again then return end
    again = true
    C_Timer.After(1, function() again = false; B.Record(); B.Reset() end)
end

---------------------------------------------------------------------------------------------- tooltip and Alt+right-click

local over = {}                 -- the bag slot under the mouse: { owner, bag, slot }
local catcher

function B.AddLines(tooltip, bag, slot)
    local v = B.Judge(bag, slot)
    if not v then return end
    local look = v.what and ICONS[v.what]
    local said = v.hands and ns.Hands.On()                -- Hands.lua has just put it in the tooltip
    if v.title then
        tooltip:AddDoubleLine("Idiot Gear", v.title, 0.2, 0.8, 0.6, look and look[2] or 0.35, look and look[3] or 0.95, look and look[4] or 0.5)
    elseif v.why and not said then
        tooltip:AddLine("Idiot Gear", 0.2, 0.8, 0.6)
    end
    if v.why and not said then tooltip:AddLine(v.why, 0.8, 0.8, 0.8, true) end
    if v.more then tooltip:AddLine(v.more, 0.8, 0.8, 0.8, true) end
    local mark = db.marks[v.id]
    if v.title or v.why or IsAltKeyDown() then
        tooltip:AddLine("Alt+right-click: " .. (mark == "keep" and "always sell this" or mark == "sell" and "let Idiot Gear decide" or "always keep this"),
            0.5, 0.5, 0.5)
    end
    tooltip:Show()
end

-- keep -> sell -> decide by itself
function B.Mark(id)
    local mark = db.marks[id]
    db.marks[id] = mark == nil and "keep" or mark == "keep" and "sell" or nil
    B.Reset()
end

-- With Alt held, an unseen button lies over the item, so the right-click marks it instead of using or selling it
local function Cover()
    if not (db and db.on and IsAltKeyDown() and over.owner and over.owner:IsVisible() and over.owner:IsMouseOver()) then
        catcher:Hide()
        return
    end
    catcher:SetParent(over.owner)
    catcher:SetFrameLevel(over.owner:GetFrameLevel() + 10)
    catcher:ClearAllPoints()
    catcher:SetAllPoints(over.owner)
    catcher:Show()
end

local function OnBagItem(tooltip, bag, slot)
    if not db or not db.on or type(bag) ~= "number" or not Ours(bag) then return end
    local owner = tooltip:GetOwner()
    if owner and owner ~= catcher then
        over.owner, over.bag, over.slot = owner, bag, slot
        if IsAltKeyDown() then Cover() end
    end
    B.AddLines(tooltip, bag, slot)
end

local function BuildCatcher()
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:Hide()
    catcher:RegisterForClicks("RightButtonUp")
    if catcher.SetPassThroughButtons then pcall(catcher.SetPassThroughButtons, catcher, "LeftButton") end
    local function Tip()
        GameTooltip:SetOwner(catcher, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(over.bag, over.slot)
    end
    catcher:SetScript("OnEnter", Tip)
    catcher:SetScript("OnLeave", function(self) GameTooltip:Hide(); self:Hide() end)
    catcher:SetScript("OnClick", function()
        local v = B.Judge(over.bag, over.slot)
        if v then B.Mark(v.id); Tip() end
    end)
    B.catcher = catcher
end

---------------------------------------------------------------------------------------------- bags full

local quiet = false             -- "Not now": until there was room again

local function HasRoom()
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        if issecret(free) or (free or 0) > 0 and (family or 0) == 0 then return true end
    end
    return false
end

-- Scrap has the same window: one is enough
local function ScrapDoesIt()
    local tag = Scrap2 and Scrap2.Filters and Scrap2.Filters[5] and Scrap2.Tags and Scrap2.Tags[5]
    return tag and tag.autoClean or false
end

-- The least valuable stack that is marked for the vendor. Rare and better things are never offered.
function B.Cheapest()
    local best
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local v = B.Judge(bag, slot)
            if v == nil then return nil, true end
            if v and v.what == "sell" and v.quality < RARE then
                local c = C_Container.GetContainerItemInfo(bag, slot)
                local worth = v.price * (c.stackCount or 1)
                if not c.isLocked and (not best or worth < best.worth) then
                    best = { bag = bag, slot = slot, link = c.hyperlink, id = c.itemID, count = c.stackCount or 1, worth = worth }
                end
            end
        end
    end
    return best
end

local win
local function BuildWindow()
    local S = IdiotSuiteStyle
    win = S.Window({ name = "IdiotGearBagsFull", w = 300, h = 142, title = "Your bags are full", footer = true })
    win.icon = S.Icon(win.body, 32)
    win.icon:SetPoint("TOPLEFT", 12, -10)
    win.text = S.Text(win.body)
    win.text:SetPoint("TOPLEFT", win.icon, "TOPRIGHT", 10, 0)
    win.text:SetWidth(232)
    win.delete = S.Button(win.footer, "Delete it", 120, 24, true)
    win.delete:SetPoint("RIGHT", -10, 0)
    win.delete:SetScript("OnClick", function() B.Delete(win.item) end)
    win.later = S.Button(win.footer, "Not now", 100, 24)
    win.later:SetPoint("LEFT", 10, 0)
    win.later:SetScript("OnClick", function() win:Hide() end)
    win:HookScript("OnHide", function() if not win.done then quiet = true end end)
    B.window = win
end

-- Only the very stack that was shown, and only from a click
function B.Delete(item)
    win.done = true
    win:Hide()
    local c = C_Container.GetContainerItemInfo(item.bag, item.slot)
    if InCombatLockdown() or not c or c.isLocked or c.hyperlink ~= item.link or (c.stackCount or 1) ~= item.count then
        ns.Print("That item moved, so nothing was deleted.")
        return
    end
    ClearCursor()
    C_Container.PickupContainerItem(item.bag, item.slot)
    local kind, id = GetCursorInfo()
    if kind == "item" and id == item.id then
        DeleteCursorItem()
        if not CursorHasItem() then ns.Print(("Deleted %s%s."):format(item.link, item.count > 1 and " x" .. item.count or "")) end
    end
    ClearCursor()
end

function B.CheckFull()
    if not (db and db.on and db.full) or HasRoom() or ScrapDoesIt() then
        quiet = false
        if win and win:IsShown() then win.done = true; win:Hide() end
        return
    end
    if quiet or InCombatLockdown() or CursorHasItem() or MerchantFrame and MerchantFrame:IsShown() then return end
    local item = B.Cheapest()
    if not item then
        if win and win:IsShown() then win.done = true; win:Hide() end
        return
    end
    if not win then BuildWindow() end
    win.item, win.done = item, false
    win.icon:SetItem(item.id)
    win.text:SetText(("Least valuable thing marked for the vendor:\n%s%s, worth %s"):format(item.link,
        item.count > 1 and " x" .. item.count or "", B.Money(item.worth)))
    win:Show()
end

---------------------------------------------------------------------------------------------- settings and events

function B.TurnOn(on)
    db.on = on and true or false
    if db.on then ReadQuests() end
    B.Reset()
end
function B.IsOn() return db == nil or db.on end
function B.Limit() return db and db.limit or DEFAULT_LIMIT end
function B.SetLimit(copper) db.limit = copper; B.Reset() end
function B.AsksWhenFull() return db ~= nil and db.full end
function B.SetFull(on) db.full = on and true or false; quiet = false; Soon() end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, a)
    if event == "ADDON_LOADED" then
        if a == "Baganator" and db then HookBaganator() end
        if a ~= ADDON then return end
        IdiotCheckGearDB = IdiotCheckGearDB or {}
        IdiotCheckGearDB.bagAdvice = IdiotCheckGearDB.bagAdvice or {}
        db = IdiotCheckGearDB.bagAdvice
        if db.on == nil then db.on = true end
        if db.full == nil then db.full = true end
        db.limit, db.marks, db.chars = db.limit or DEFAULT_LIMIT, db.marks or {}, db.chars or {}
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
                             "ITEM_DATA_LOAD_RESULT", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "AUCTION_HOUSE_CLOSED",
                             "MERCHANT_CLOSED", "PLAYER_REGEN_ENABLED", "EQUIPMENT_SETS_CHANGED", "MODIFIER_STATE_CHANGED",
                             "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED" }) do
            pcall(self.RegisterEvent, self, e)
        end
        BuildCatcher()
        -- Pawn's scales or their switches changed
        if PawnResetTooltips then hooksecurefunc("PawnResetTooltips", B.ScalesChanged) end
        local m = IdiotSuiteButton and IdiotSuiteButton.materials
        if m then m.listeners[#m.listeners + 1] = B.MaterialsChanged end
        HookOwnBags()
        HookBaganator()
        if GameTooltip and GameTooltip.SetBagItem then
            hooksecurefunc(GameTooltip, "SetBagItem", function(...) pcall(OnBagItem, ...) end)
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Pawn adds its scales in the first moments after a login, and Idiot Gear's own a little later
        C_Timer.After(5, function() B.Record(); if db.on then ReadQuests() end; B.Reset() end)
    elseif event == "MODIFIER_STATE_CHANGED" then
        if a == "LALT" or a == "RALT" then Cover() end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        if asked[a] then asked[a] = "answered"; Soon() end   -- only the ones asked for here
    elseif event == "BAG_UPDATE_DELAYED" then
        if ns.Hands.BagsChanged() then B.Reset() end
        B.MaterialsChanged()
    elseif event == "BANKFRAME_OPENED" or event == "BANKFRAME_CLOSED" or event == "PLAYERBANKSLOTS_CHANGED" then
        B.MaterialsChanged()
    elseif event == "MERCHANT_CLOSED" or event == "PLAYER_REGEN_ENABLED" then
        Soon()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" then
        C_Timer.After(0.5, function() B.Record(); B.Reset() end)
    else
        B.Reset()
    end
end)
