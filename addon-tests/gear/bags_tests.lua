-- Selling tips in the bags (IdiotGear/Bags.lua), outside the game with made-up items, characters, quests and prices
local pass, fail = 0, 0
local function check(cond, name, extra)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. name .. "  [" .. tostring(extra) .. "]") end
end
local function has(text, part, name) check(text and text:find(part, 1, true) ~= nil, name, text) end

unpack = unpack or table.unpack
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tinsert, UISpecialFrames, SlashCmdList = table.insert, {}, {}
local methods, frames = {}, {}
local function Obj(kind, name, parent)
    local o = setmetatable({ _shown = true, _parent = parent, _lines = {}, _ev = {} }, { __index = function(_, k)
        return methods[k] or type(k) == "string" and k:find("^%u") and function() end or nil
    end })
    if name then _G[name] = o end
    frames[#frames + 1] = o
    return o
end
function methods.Show(s) s._shown = true end
function methods.Hide(s) local was = s._shown; s._shown = false; if was and s._OnHide then s:_OnHide() end end
function methods.SetShown(s, v) if v then s:Show() else s:Hide() end end
function methods.IsShown(s) return s._shown end
methods.IsVisible = methods.IsShown
function methods.IsMouseOver() return true end
function methods.GetFrameLevel() return 1 end
function methods.CreateTexture(s) return Obj("T", nil, s) end
function methods.CreateFontString(s) return Obj("F", nil, s) end
function methods.SetText(s, t) s._text = t end
function methods.SetTexture(s, t) s._texture = t end
function methods.SetScript(s, k, f) s["_" .. k] = f end
methods.HookScript = methods.SetScript
function methods.RegisterEvent(s, e) s._ev[e] = true end
function methods.SetOwner(s, o) s._owner = o; s._lines = {} end
function methods.GetOwner(s) return s._owner end
function methods.AddLine(s, t) s._lines[#s._lines + 1] = t end
function methods.AddDoubleLine(s, a, b) s._lines[#s._lines + 1] = a .. " | " .. b end
CreateFrame = Obj
UIParent, GameTooltip, MerchantFrame = Obj(), Obj(), Obj()
MerchantFrame:Hide()
function GameTooltip:SetBagItem() end
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) said[#said + 1] = t end }
hooksecurefunc = function(t, k, f)
    if type(t) == "string" then t, k, f = _G, t, k end
    local old = t[k]; t[k] = function(...) local r = old(...); f(...); return r end
end
local later, clock = {}, 0
C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
local function Settle() local n = 0; while #later > 0 do n = n + 1; assert(n < 500, "never settles"); clock = clock + 1; table.remove(later, 1)() end end
GetTime = function() return clock end
debugprofilestop = function() return 0 end
local fighting, alt = false, false
InCombatLockdown = function() return fighting end
IsAltKeyDown = function() return alt end
local SECRET = {}
issecretvalue = function(v) return v == SECRET end

---------------------------------------------------------------------------------------------- the world
local WHO = { guid = "P-1", first = "Mira", last = "Vale", class = "MAGE", id = 8, level = 30 }
UnitGUID = function() return WHO.guid end
UnitName = function() return WHO.first, WHO.last end
UnitClass = function() return WHO.class, WHO.class, WHO.id end
UnitRace = function() return "Human", "Human", 1 end
UnitLevel = function() return WHO.level end
GetRealmName = function() return "Testrealm" end
UnitFactionGroup = function() return "Alliance" end
local profs = {}
GetProfessions = function() return 1 end
GetProfessionInfo = function() return 1, 1, 1, 1, 1, 1, profs[1] end

-- id = { name, quality, need, equip, price, class, sub, set, int, str, armor kind }
local I = {
    [1] = { "Broken Fang", 0, 0, "", 5, 15, 0 }, [2] = { "Linen Cloth", 1, 0, "", 10, 7, 5 },
    [10] = { "Worn Hood", 2, 20, "INVTYPE_HEAD", 300, 4, 1, int = 5 }, [11] = { "Fine Hood", 2, 28, "INVTYPE_HEAD", 400, 4, 1, int = 9 },
    [12] = { "Weak Hood", 2, 20, "INVTYPE_HEAD", 200, 4, 1, int = 2 }, [13] = { "Iron Helm", 2, 25, "INVTYPE_HEAD", 500, 4, 3, str = 9 },
    [14] = { "Old Helm", 2, 10, "INVTYPE_HEAD", 100, 4, 3, str = 2 }, [15] = { "Set Hood", 2, 20, "INVTYPE_HEAD", 200, 4, 1, 77, int = 1 },
    [16] = { "Odd Hood", 2, 20, "INVTYPE_HEAD", 200, 4, 1, int = 1, use = true }, [17] = { "Quest Hood", 2, 20, "INVTYPE_HEAD", 200, 4, 1, int = 1 },
    [18] = { "Done Hood", 2, 20, "INVTYPE_HEAD", 200, 4, 1, int = 1 }, [19] = { "Orc Hood", 2, 20, "INVTYPE_HEAD", 200, 4, 1, int = 1 },
    [20] = { "Lucky Charm", 2, 20, "INVTYPE_TRINKET", 200, 4, 0 }, [21] = { "Mining Pick", 1, 1, "INVTYPE_WEAPONMAINHAND", 20, 2, 14 },
    [22] = { "Gray Hood", 0, 1, "INVTYPE_HEAD", 9, 4, 1, int = 1 }, [23] = { "Late Hood", 2, 35, "INVTYPE_HEAD", 200, 4, 1, int = 1 },
    [24] = { "Far Helm", 2, 60, "INVTYPE_HEAD", 900, 4, 3, str = 40 }, [25] = { "Rare Hood", 3, 20, "INVTYPE_HEAD", 600, 4, 1, int = 1 },
    [260001] = { "New Rare Hood", 3, 20, "INVTYPE_HEAD", 600, 4, 1, int = 1 }, [264908] = { "Heirloom", 2, 1, "INVTYPE_FINGER", 100, 4, 0 },
    [30] = { "Great Staff", 2, 20, "INVTYPE_2HWEAPON", 900, 2, 10, int = 9 }, [31] = { "Small Wand", 2, 20, "INVTYPE_HOLDABLE", 200, 4, 0, int = 1 },
    [32] = { "Priceless", 1, 1, "INVTYPE_HEAD", 0, 4, 1 },
}
local missing, requested = {}, {}
local function ID(link) return type(link) == "number" and link or tonumber(link:match("item:(%d+)")) end
local function Link(id) return "|Hitem:" .. id .. "|h[" .. I[id][1] .. "]|h" end
C_Item = {
    GetItemInfo = function(l)
        local it = I[ID(l)]
        if not it or missing[ID(l)] then return nil end
        return it[1], Link(ID(l)), it[2], 1, it[3], "", "", 1, it[4], 1, it[5], it[6], it[7], 1, 0, it[8]
    end,
    GetItemInfoInstant = function(l) local it = I[ID(l)]; return ID(l), "", "", it[4], 1, it[6], it[7] end,
    RequestLoadItemDataByID = function(id) requested[#requested + 1] = id end,
    GetItemSpell = function(id) return I[id].use and "Glow" or nil end,
    GetItemIconByID = function() return 1 end, GetItemQualityByID = function(id) return I[id][2] end,
}
local BAG, FREE, INSET = {}, 3, nil          -- BAG[slot] = { id, bound, count, locked }
C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and 30 or 0 end,
    GetContainerNumFreeSlots = function(b) return b == 0 and FREE or 0, 0 end,
    GetContainerItemInfo = function(b, s)
        local it = b == 0 and BAG[s]
        if not it then return nil end
        return { itemID = it[1], hyperlink = Link(it[1]), isBound = it[2], stackCount = it[3] or 1, isLocked = it[4], hasNoValue = I[it[1]][5] == 0 }
    end,
    GetContainerItemQuestInfo = function() return {} end,
    GetContainerItemEquipmentSetInfo = function(_, s) return INSET == s, "Main" end,
    PickupContainerItem = function(_, s) CURSOR = s end,
}
GetCursorInfo = function() if CURSOR then return "item", BAG[CURSOR][1] end end
CursorHasItem = function() return CURSOR ~= nil end
ClearCursor = function() CURSOR = nil end
local deleted = {}
DeleteCursorItem = function() deleted[#deleted + 1] = BAG[CURSOR][1]; BAG[CURSOR] = nil; CURSOR = nil end
local WORN = {}
GetInventoryItemLink = function(_, slot) return WORN[slot] and Link(WORN[slot]) end

-- Pawn, as far as it is used: one scale per class, "upgrade" is more than what is worn
PawnCommon = { Scales = {
    mage = { LocalizedName = "Mage: Frost", Values = { Int = 1, IsMail = -1000000, bonus = 1 }, class = "MAGE" },
    warrior = { LocalizedName = "Warrior: Arms", Values = { Str = 1 }, class = "WARRIOR" },
} }
PawnIsReady = function() return true end
PawnIsScaleVisible = function(n) return PawnCommon.Scales[n].class == WHO.class end
PawnResetTooltips = function() end
PawnGetItemData = function(l)
    local it = I[ID(l)]
    return { Link = l, id = ID(l), UnenchantedStats = { Int = it.int, Str = it.str, MeleeDps = it.dps, IsMail = it[7] == 3 and 1 or nil, bonus = 50 } }
end
PawnIsItemAnUpgrade = function(item)
    local it = I[item.id]
    local key = WHO.class == "MAGE" and "int" or "str"
    local worn = WORN[1] and I[WORN[1]][key] or 0
    if WORN[1] == item.id then return nil, nil, { x = true } end
    if (it[key] or 0) > worn then
        return { { PercentUpgrade = (it[key] - worn) / worn, LocalizedScaleName = "Mage: Frost" } }
    end
end
local PRICE = {}
Auctionator = { API = { v1 = { GetAuctionPriceByItemLink = function(_, l) return PRICE[ID(l)] end } } }

-- quests: 100 wants 17, 101 (done) wanted 18, 102 is for orcs and wants 19
local QUEST = { [100] = { "The Hood", 17 }, [101] = { "Old News", 18 }, [102] = { "For the Horde", 19, 2 } }
local quest = { GetAllIds = function() return { 100, 101, 102 } end,
    objectives = function(q) return { nil, nil, { { QUEST[q][2] } } } end, requiredSourceItems = function() end, sourceItemId = function() return 0 end,
    specialFlags = function() return 0 end, requiredClasses = function() return 0 end, requiredRaces = function(q) return QUEST[q][3] or 0 end,
    name = function(q) return QUEST[q][1] end }
GetLibQuestieDB = function() return { Quest = quest, Item = { startQuest = function() return nil end }, Enum = { raceMaskById = { 1, 2 } } } end
C_QuestLog = { IsQuestFlaggedCompleted = function(q) return q == 101 end }

-- the bag addon and the game's own bags
local widget, refreshed = nil, 0
Baganator = { Constants = { RefreshReason = { ItemWidgets = 1 } }, API = {
    RegisterCornerWidget = function(_, _, update, init, at) widget = { update = update, init = init, at = at } end,
    RequestItemButtonsRefresh = function() refreshed = refreshed + 1 end } }
local buttons = {}
for i = 1, 3 do local b = Obj(); b.GetBagID = function() return 0 end; b.GetID = function() return i end; buttons[i] = b end
ContainerFrameCombinedBags = Obj()
function ContainerFrameCombinedBags:UpdateItems() end
function ContainerFrameCombinedBags:EnumerateValidItems() return ipairs(buttons) end

---------------------------------------------------------------------------------------------- go
dofile("addon-shared/IdiotSuiteStyle.lua")
local ns = { SET_STAT = "bonus", Print = function(t) said[#said + 1] = t end }
assert(loadfile("addons/IdiotGear/Hands.lua"))("IdiotGear", ns)
assert(loadfile("addons/IdiotGear/Bags.lua"))("IdiotGear", ns)
local B = ns.Bags
local ev
for _, f in ipairs(frames) do if f._OnEvent then ev = f end end
local function Fire(e, a) ev:_OnEvent(e, a); Settle() end
Fire("ADDON_LOADED", "IdiotGear")

-- a warrior first, then the mage whose bags are looked at
WHO = { guid = "P-2", first = "Bron", last = "Vale", class = "WARRIOR", id = 1, level = 40 }
WORN = { [1] = 14, [16] = 30 }
Fire("PLAYER_ENTERING_WORLD")
WHO = { guid = "P-1", first = "Mira", last = "Vale", class = "MAGE", id = 8, level = 30 }
WORN = { [1] = 10 }
Fire("PLAYER_ENTERING_WORLD")
local saved = IdiotCheckGearDB.bagAdvice
check(saved.chars["P-2"].name == "Bron Vale" and #saved.chars["P-2"].scales == 1, "characters are saved with their Pawn scales")
check(saved.chars["P-2"].scales[1].values.bonus == nil, "the set bonus score isn't")

local function Look(id, bound) BAG = { { id, bound } }; B.Reset(); Settle(); return B.Judge(0, 1) end
local function What(id, bound) local v = Look(id, bound); return v and v.what, v and v.why, v end

check(What(1) == "sell", "gray: vendor")
check(What(22) == "sell", "gray gear that is no upgrade: vendor")
check(What(2) == nil, "cloth: says nothing")
check(What(32) == false, "worth nothing to a vendor: says nothing", What(32))
check(What(21) == nil, "a mining pick: says nothing")
check(What(20, true) == nil, "a trinket Pawn can't score: says nothing")
check(What(12, true) == "sell", "soulbound and worse: vendor")
check(What(25, true) == "sell", "an old rare one too")
check(What(11, true) == "wear", "better: wear it")
check(What(13, true) == "sell", "soulbound mail for a mage: vendor")
check(What(23, true) == nil, "can't wear it yet and Pawn says no: says nothing")

-- needed later
local what, why = What(17, true)
check(what == "keep", "a quest needs it: keep", what); has(why, "The Hood", "and names the quest")
check(What(18, true) == "sell", "that quest is done: vendor")
check(What(19, true) == "sell", "soulbound, and only the other faction has the quest")
check(What(19) ~= "sell", "but not when it could be passed on", What(19))
check(What(15, true) == "keep", "part of a set: keep")
check(What(16, true) == "keep", "has a use: keep")
check(What(260001, true) == "keep", "rare and new in Forever: keep")
what, why = What(264908, true)
check(what == "keep", "a known secret: keep"); has(why, "Dawn Waker", "and says which")
INSET = 1; check(What(12, true) == "keep", "in an equipment set: keep"); INSET = nil


-- not soulbound
check(What(12) == nil, "no auction price: no icon"); has(select(2, What(12)), "scan the auction house", "but says why")
PRICE[12] = 400
check(What(12) == "sell", "2 silver more: vendor")
PRICE[12] = 5000
check(What(12) == "auction", "50 silver: auction house")
B.SetLimit(10000)
check(What(12) == "sell", "unless the limit is higher")
B.SetLimit(1000)
local _, w, v = What(13)
check(v.what == "send" and v.title == "Send to Bron Vale", "better for the warrior: send it", v.title); has(w, "Warrior: Arms", "and says for what")
PRICE[13] = 90000; _, _, v = What(13)
has(v.more, "Or auction it", "and that it is worth something"); PRICE[13] = nil
check(What(24) ~= "send", "not if they're 20 levels short")
check(What(14) ~= "send", "not if it's no better")
saved.chars["P-2"].realm = "Elsewhere"; check(What(13) ~= "send", "not to another realm"); saved.chars["P-2"].realm = "Testrealm"

-- one hand or two: both hands together, before and after (Hands.lua)
do
    I[50] = { "Plain Sword", 2, 20, "INVTYPE_WEAPON", 200, 2, 7, int = 4 }
    I[51] = { "Big Orb", 2, 20, "INVTYPE_HOLDABLE", 200, 4, 0, int = 6 }
    I[52] = { "Late Orb", 2, 40, "INVTYPE_HOLDABLE", 200, 4, 0, int = 90 }
    local H = ns.Hands
    local function Wear(t) WORN = t; Fire("PLAYER_EQUIPMENT_CHANGED") end
    local function Tip(id, ...)
        BAG = { { id, true } }
        for _, other in ipairs({ ... }) do BAG[#BAG + 1] = { other, true } end
        Fire("BAG_UPDATE_DELAYED")
        local lines = {}
        H.AddLines({ GetItem = function() return I[id][1], Link(id) end, AddLine = function(_, t) lines[#lines + 1] = t end })
        return table.concat(lines, "\n"), B.Judge(0, 1)
    end
    Wear({ [1] = 10, [16] = 50 })
    local t, v = Tip(30)
    has(t, "over 100% better than your Plain Sword.", "hands: a staff against a one-hander"); check(v.what == "wear", "hands: and the bag says upgrade")
    Wear({ [1] = 10, [16] = 50, [17] = 51 })
    t, v = Tip(30)
    has(t, "no upgrade, your Plain Sword + Big Orb is 11% better.", "hands: the off-hand counts too")
    check(v.what == nil and v.why:find("11%% better"), "hands: no upgrade, but never marked to sell", v.why)
    Wear({ [1] = 10, [16] = 30 })
    t = Tip(50); has(t, "With nothing in the other hand: no upgrade, your Great Staff is over 100% better.", "hands: a one-hander alone")
    t, v = Tip(50, 51, 31, 52)
    has(t, "With Big Orb from your bags: 11% better than your Great Staff.", "hands: with the best thing in your bags to go with it")
    check(v.what == "wear", "hands: then it is an upgrade")
    check(not t:find("Late Orb"), "hands: not with what you can't wear yet")
    Tip(50); check(B.Judge(0, 1).what == nil, "hands: the orb is gone, so is the tip")
    t = Tip(31); has(t, "Nothing in your bags to hold with it", "hands: an off-hand alone can't replace a staff")
    t = Tip(51, 50); has(t, "With Plain Sword from your bags: 11% better", "hands: or from the off-hand's side")
    check(Tip(11) == "", "hands: nothing about a hood")
    IdiotCheckGearDB.upgrades = false; check(Tip(50) == "", "hands: can be turned off"); IdiotCheckGearDB.upgrades = nil

    -- fighters: a one-hander's damage isn't worth as much, as the sims say
    I[60] = { "Great Axe", 2, 20, "INVTYPE_2HWEAPON", 900, 2, 1, dps = 20 }
    I[61] = { "Sharp Axe", 2, 20, "INVTYPE_WEAPON", 900, 2, 0, dps = 18, str = 5 }
    I[62] = { "Round Shield", 2, 20, "INVTYPE_SHIELD", 900, 4, 6, str = 10 }
    I[63] = { "Second Axe", 2, 20, "INVTYPE_WEAPON", 900, 2, 0, dps = 18 }
    local mage, scale = WHO, { LocalizedName = "Paladin: Retribution", Values = { Str = 1, MeleeDps = 6, IsOffHand = -1000000 }, class = "PALADIN" }
    PawnCommon.Scales.ret = scale
    PawnGetProviderScaleName = function(a, b) return a .. "/" .. b end
    ns.PawnScaleName = function() return "ret" end
    WHO = { guid = "P-9", first = "Tamsin", last = "Vale", class = "PALADIN", id = 2, level = 21 }
    Wear({ [16] = 60 })
    t = Tip(61, 62); has(t, "With Round Shield from your bags: no upgrade, your Great Axe is over 100% better", "hands: without sims, a rough share") 
    ns.MyWeights = function() return { hands = { one = -15 } } end
    ns.ScaleFactor = function() return 2 end
    Wear({ [16] = 60 }); t = Tip(61, 62)
    has(t, "With Round Shield from your bags: no upgrade, your Great Axe is 29% better.", "hands: with the sims' number (108 + 15 - 30 against 120)")
    check(saved.chars["P-9"].scales[1].hands.one == -30, "hands: saved for the other characters")
    t = Tip(63, 61); check(not t:find("With Sharp Axe"), "hands: a paladin never gets two weapons")
    Wear({ [16] = 61, [17] = 62 }); t = Tip(60); has(t, "29% better than your Sharp Axe + Round Shield.", "hands: and the other way round")
    PawnCommon.Scales["Classic/PALADIN2"] = { LocalizedName = "Paladin: Protection", Values = { Str = 1, MeleeDps = 2 }, class = "PALADIN" }
    Wear({ [16] = 61, [17] = 62 }); t = Tip(60)
    has(t, "Paladin: Protection needs a one-hander and a shield.", "hands: a tank keeps the shield"); has(t, "Paladin: Retribution: 29%", "hands: each scale its line")
    PawnCommon.Scales["Classic/PALADIN2"] = nil
    saved.chars["P-9"] = nil

    -- a warrior with two weapons
    PawnCommon.Scales.ret = nil
    PawnCommon.Scales.warrior.Values.MeleeDps = 6
    ns.PawnScaleName = function() return "warrior" end
    ns.MyWeights = function() return { hands = { one = -20, dual = 5 } } end
    WHO = { guid = "P-8", first = "Tamsin", last = "Vale", class = "WARRIOR", id = 1, level = 21 }
    Wear({ [16] = 60 }); t = Tip(61, 63)
    has(t, "With Second Axe from your bags: 48% better than your Great Axe.", "hands: two weapons, the second for half")
    WHO.level = 19; Wear({ [16] = 60 }); I[61][3], I[63][3] = 1, 1; t = Tip(61, 63)
    check(not t:find("Second Axe"), "hands: not before level 20", t)
    PawnCommon.Scales.warrior.Values.MeleeDps, saved.chars["P-8"] = nil, nil
    ns.MyWeights, ns.PawnScaleName, ns.ScaleFactor, PawnGetProviderScaleName = nil, nil, nil, nil
    WHO = mage
    Wear({ [1] = 10 })
end

-- what is worn isn't loaded yet: not "no upgrade"
missing[10] = true
check(Look(12, true) == nil and requested[#requested] == 10, "waits for the game")
missing[10] = nil; Fire("ITEM_DATA_LOAD_RESULT", 10)
check(B.Judge(0, 1).what == "sell", "then knows")
missing[14] = true; Look(13)
Fire("ITEM_DATA_LOAD_RESULT", 14)
check(B.Judge(0, 1) ~= nil, "an item the game never sends doesn't block it")
missing[14] = nil

profs[1] = 333; _, _, v = What(12, true); has(v.more, "disenchant", "an enchanter hears about disenchanting"); profs[1] = nil

-- profession materials: Idiot Professions says who needs them
I[40] = { "Copper Bar", 1, 0, "", 10, 7, 7 }
I[41] = { "Tasty Potion", 1, 0, "", 10, 0, 1 }
local USE, BANKED = {}, nil
IdiotSuiteButton = { materials = { listeners = {}, For = function(id) return USE[id] end } }
local function Needs(t) t.others, t.seen = t.others or {}, { "Mira Vale", "Bron Vale" }; t.mine = t.mine or 0; USE[40] = t end
C_Item.GetItemCount = function(id) local n = BANKED or 0; for _, it in pairs(BAG) do if it[1] == id then n = n + (it[3] or 1) end end return n end
local function Stacks(...) BAG = {}; for i, n in ipairs({ ... }) do BAG[i] = { 40, false, n } end
    B.MaterialsChanged(); Settle()
    local out = {}
    for i = 1, #BAG do local x = B.Judge(0, i); out[i] = x and x.what or "-" end
    return table.concat(out, " ") end
PRICE[40] = 12
local bron = { name = "Bron Vale", n = 15, why = "leveling Leatherworking (15)" }
Needs({ mine = 30, why = "leveling Blacksmithing (30)" })
local got = Stacks(5, 20, 20, 20)
check(got == "sell keep keep sell", "materials: what you need is kept, the rest goes", got)
has(B.Judge(0, 2).why, "Needed for leveling Blacksmithing (30). You have 65.", "materials: says for what")
has(B.Judge(0, 4).more, "You have enough for leveling Blacksmithing", "materials: says why the rest can go")
BANKED = 25; got = Stacks(20, 20); check(got == "keep sell", "materials: the bank counts", got); BANKED = nil
Needs({ mine = 10, why = "leveling Blacksmithing (10)", others = { bron } })
got = Stacks(20, 20, 20); check(got == "keep send sell", "materials: you first, then the others", got)
has(B.Judge(0, 1).more, "Also: Bron Vale needs 15 more for leveling Leatherworking (15).", "materials: names both")
check(B.Judge(0, 2).title == "Send to Bron Vale", "materials: who to send it to")
Needs({ others = { bron }, vendor = true }); got = Stacks(20)
check(got == "sell", "materials: no letters for what a vendor sells", got)
Needs({}); has(B.Judge(0, 1) and (Stacks(20) and B.Judge(0, 1).more), "Checked: Mira Vale, Bron Vale", "materials: says who was checked")
PRICE[40] = 100
got = Stacks(20); check(got == "auction", "materials: the limit goes by everything left over", got)
got = Stacks(2); check(got == "sell", "materials: a few aren't worth the trip", got)
-- recipes further on, learned or not: no amount, so all of it stays
Needs({ later = "Alchemy: Elixir of Agility (skill 185) and 3 more" }); got = Stacks(20, 20)
check(got == "keep keep", "materials: what a later recipe takes is never sold", got)
has(B.Judge(0, 1).why, "Elixir of Agility (skill 185)", "materials: says which recipe")
Needs({ mine = 20, why = "leveling Alchemy (20)", later = "x" }); got = Stacks(20, 20)
check(got == "keep keep", "materials: also beyond what the route takes", got)
has(B.Judge(0, 2).more, "You have enough for leveling Alchemy", "materials: says the route has enough")
local zed = { { name = "Zed Vale", why = "Alchemy: y" } }
Needs({ laterOthers = zed }); got = Stacks(20)
check(got == "send" and B.Judge(0, 1).title == "Send to Zed Vale", "materials: another character's later recipe", got)
Needs({ laterOthers = zed, vendor = true }); got = Stacks(20)
check(got == "-", "materials: no letter and no coin if a vendor sells it", got)
Needs({ unsure = "Log in once with Zed." }); got = Stacks(20)
check(got == "-" and B.Judge(0, 1).why == "Log in once with Zed.", "materials: never sold while someone wasn't seen", got)
Needs({ mine = 5, why = "x", unsure = "Log in once with Zed." }); got = Stacks(5); check(got == "keep", "materials: but what is needed is kept", got)

Needs({}); C_QuestLog.IsOnQuest = function(q) return q == 100 end; QUEST[100][2] = 40
USE[17] = USE[40]; BAG = { { 17 } }; B.MaterialsChanged(); Settle()
check(B.Judge(0, 1).what == "keep", "materials: a quest in the log needs it"); USE[17], C_QuestLog.IsOnQuest = nil, nil; QUEST[100][2] = 17
USE[41] = USE[40]; BAG = { { 41 } }; B.MaterialsChanged(); Settle()
check(B.Judge(0, 1).what == nil, "materials: a potion nobody needs gets no icon")
-- recipes: one for whoever can learn it, the rest can go
do
    local book
    IdiotSuiteButton.materials.Book = function(id) return id == 40 and book or nil end
    local function Book(t) t.book, t.ready, t.mine, t.others, t.none = true, true, t.mine or 0, t.others or {}, "Mira Vale knows it."; book = t end
    local pim = { name = "Pim Vale", n = 1, why = "Tailoring, now 200" }
    PRICE[40] = 12
    Book({ mine = 1, why = "Tailoring 150, now 90", others = { pim } }); got = Stacks(1, 1, 1)
    check(got == "keep send sell", "recipes: yours, theirs, spare", got)
    has(B.Judge(0, 1).why, "You can learn this (Tailoring 150, now 90).", "recipes: says why to keep it")
    check(B.Judge(0, 2).title == "Send to Pim Vale", "recipes: names who can learn it")
    Book({}); got = Stacks(1); check(got == "sell" and B.Judge(0, 1).more == "Mira Vale knows it.", "recipes: nobody needs it", got)
    PRICE[40] = 90000; B.Reset(); Settle(); check(B.Judge(0, 1).what == "auction", "recipes: worth auctioning")
    Book({ unsure = "Open Tailoring on Pim Vale once to see if they know this." }); Stacks(1)
    check(B.Judge(0, 1).what == nil and B.Judge(0, 1).why:find("Open Tailoring"), "recipes: not sure, no icon")
    Book({ others = { pim } }); BAG = { { 40, true, 1 } }; B.MaterialsChanged(); Settle()
    check(B.Judge(0, 1).what == "sell", "recipes: soulbound can't be sent or auctioned", B.Judge(0, 1).what)
    IdiotSuiteButton.materials.Book, PRICE[40] = nil, 12
end
USE = {}; got = Stacks(20); check(got == "-", "materials: without Idiot Professions, no icon", got)
IdiotSuiteButton = nil

-- icons
Look(12, true)
local icon = widget.init(Obj())
check(widget.at.corner == "bottom_left" and widget.update(icon, { itemLocation = { bagID = 0, slotIndex = 1 } }) == true, "Baganator: shows it")
check(icon.picture._texture == B.ICONS.sell[1], "with the coin")
local judge = B.Judge
B.Judge = function() return { what = "auction" } end
widget.update(icon, { itemLocation = { bagID = 0, slotIndex = 1 } })
check(icon.letters._text == "AH", "auction: the letters AH", icon.letters._text)
B.Judge = judge
widget.update(icon, { itemLocation = { bagID = 0, slotIndex = 1 } })
check(icon.letters._text == "" and icon.picture._texture == B.ICONS.sell[1], "the same icon back to a coin: letters gone")
check(widget.update(icon, {}) == false, "Baganator: not in another character's bags")
BAG = { { 12, true }, { 2 }, { 17, true } }; B.Reset(); Settle()
ContainerFrameCombinedBags:UpdateItems()
local n = 0
for _, f in ipairs(frames) do if f.picture and f._shown and f._parent and f._parent.GetBagID and f._parent:GetBagID() == 0 then n = n + 1 end end
check(n == 2, "the game's bags: two of three have an icon", n)

-- Baganator is never asked to redraw: that blinks every item. Our icons follow by themselves.
do
    local button = Obj(); button.cornerPlugins = {}
    local mine, other = widget.init(button), Obj()
    button.cornerPlugins = { mine = mine, other = other }
    for _, p in pairs(button.cornerPlugins) do p.GetPoint = function() return "BOTTOMLEFT" end end
    BAG = { { 40, false, 20 } }
    USE, PRICE[40] = {}, 12
    IdiotSuiteButton = { materials = { listeners = {}, For = function(id) return USE[id] end } }
    USE[40] = { mine = 20, why = "x", others = {}, seen = {} }
    B.Reset(); Settle()
    button.BGR = { itemID = 40, itemLocation = { bagID = 0, slotIndex = 1 } }
    mine:SetShown(widget.update(mine, button.BGR)); other:Hide()
    check(mine:IsShown() and mine.look == B.ICONS.keep, "Baganator: a key")
    local was, painted = refreshed, 0
    mine.picture.SetTexture = function(s, t) painted = painted + 1; s._texture = t end
    for _ = 1, 20 do Fire("BAG_UPDATE_DELAYED") end
    check(refreshed == was and painted == 0 and mine:IsShown(), "20 crafts: nothing is redrawn", painted)
    USE[40].mine = 0; Fire("BAG_UPDATE_DELAYED")
    check(mine.look == B.ICONS.sell and painted == 1 and refreshed == was, "a changed tip: only its own icon")

    -- not worked out yet: the old one stays, and Baganator hears no "wait"
    local judge = B.Judge
    B.Judge = function() return nil end
    check(widget.update(mine, button.BGR) == true and mine.look == B.ICONS.sell, "until the answer is there, the old icon stays")
    BAG[1][1] = 12; check(widget.update(mine, button.BGR) == false, "but not for another item"); BAG[1][1] = 40
    B.Judge = judge

    USE[40].unsure = "x"; Fire("BAG_UPDATE_DELAYED"); check(not mine:IsShown(), "no tip any more: gone")
    widget.update(mine, button.BGR); other:Show()
    USE[40].unsure = nil; Fire("BAG_UPDATE_DELAYED")
    check(mine:IsShown() and not other:IsShown(), "another icon in that corner makes room")
    USE[40].unsure = "x"; Fire("BAG_UPDATE_DELAYED")
    check(other:IsShown() and not mine:IsShown(), "and comes back")
    USE[40].unsure, button.BGR = nil, { itemID = 12 }; Fire("BAG_UPDATE_DELAYED")
    check(not mine:IsShown(), "a button that shows something else by now is left alone")
    IdiotSuiteButton, USE = nil, {}
    BAG = { { 12, true }, { 2 }, { 17, true } }; B.Reset(); Settle()
end

-- tooltip, and marking with Alt+right-click
GameTooltip:SetOwner(buttons[1]); GameTooltip:SetBagItem(0, 1)
has(table.concat(GameTooltip._lines, "\n"), "Idiot Gear | Sell to a vendor", "tooltip says what")
check(not B.catcher:IsShown(), "without Alt a click is the game's")
alt = true; Fire("MODIFIER_STATE_CHANGED", "LALT")
check(B.catcher:IsShown(), "with Alt it is ours")
B.catcher:_OnClick(); Settle()
check(B.Judge(0, 1).what == "keep", "once: always keep")
B.catcher:_OnClick(); Settle(); check(B.Judge(0, 1).why == "You said this can go.", "twice: always sell")
B.catcher:_OnClick(); Settle(); check(saved.marks[12] == nil, "three times: decide by itself")
alt = false; Fire("MODIFIER_STATE_CHANGED", "LALT"); check(not B.catcher:IsShown(), "Alt up: gone")

-- bags full
BAG = { { 12, true }, { 1, false, 4 }, { 1, false, 60 }, { 25, true }, { 17, true } }; FREE = 0
Fire("BAG_UPDATE_DELAYED"); 
check(B.window and B.window:IsShown() and B.window.item.slot == 2, "full: offers the least valuable stack")
check(#deleted == 0, "and deletes nothing by itself")
B.window.later:_OnClick(); Fire("BAG_UPDATE_DELAYED")
check(not B.window:IsShown(), "Not now: leaves you alone")
FREE = 1; Fire("BAG_UPDATE_DELAYED"); FREE = 0; Fire("BAG_UPDATE_DELAYED")
check(B.window:IsShown(), "until the bags fill up again")
BAG[2] = { 25, true }; B.window.delete:_OnClick()
check(#deleted == 0, "the item moved: nothing is deleted")
BAG[2] = { 1, false, 4 }; Fire("BAG_UPDATE_DELAYED"); B.window.delete:_OnClick()
check(#deleted == 1 and deleted[1] == 1 and BAG[2] == nil and BAG[1] and BAG[3], "Delete: only that stack")
BAG = { { 25, true }, { 17, true }, { 13 } }; B.Reset(); Settle()
check(not B.window:IsShown(), "nothing cheap to delete: no window")
BAG = { { 1 } }
Scrap2 = { Filters = { [5] = true }, Tags = { [5] = { autoClean = true } } }
Fire("BAG_UPDATE_DELAYED"); check(not B.window:IsShown(), "Scrap already asks: no second window"); Scrap2 = nil
fighting = true; Fire("BAG_UPDATE_DELAYED"); check(not B.window:IsShown(), "not in a fight")
fighting = false; Fire("PLAYER_REGEN_ENABLED"); check(B.window:IsShown(), "but right after it")
B.SetFull(false); Settle(); check(not B.window:IsShown(), "can be turned off")

-- off is off, secrets are left alone
B.TurnOn(false); Settle(); check(B.Judge(0, 1) == false, "turned off: nothing")
B.TurnOn(true); Settle()
local real = C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo = function() return SECRET end
check(B.Judge(0, 1) == false, "a value the game hides: nothing")
C_Container.GetContainerItemInfo = real

-- what Idiot Professions asks for the things you can craft (Crafted.lua)
do
    local keep = IdiotSuiteButton
    IdiotSuiteButton = {}
    assert(loadfile("addons/IdiotGear/Crafted.lua"))("IdiotGear", ns)
    local U, told = IdiotSuiteButton.upgrades, 0
    U.listeners[1] = function() told = told + 1 end
    WORN = { [1] = 10 }; Fire("PLAYER_EQUIPMENT_CHANGED")
    check(told > 0 and U.State() == "on", "crafted: ready, and tells when your gear changes", U.State())
    local u = U.For(11, 30)
    check(u and u.need == 28 and math.abs(u.more - 0.8) < 0.001 and u.score == 9 and not u.empty, "crafted: 80% better", u and u.more)
    check(U.For(12, 30) == false and U.For(13, 30) == false and U.For(2, 30) == false, "crafted: worse, mail for a mage, cloth")
    I[40] = { "Later Hood", 2, 34, "INVTYPE_HEAD", 200, 4, 1, int = 20 }
    check(U.For(40, 33) == false and U.For(40, 35).need == 34, "crafted: a level or two too early")
    missing[40] = true; B.Reset()
    check(U.For(40, 35) == nil and requested[#requested] == 40, "crafted: asks the game for an item it doesn't know")
    missing[40] = nil; Fire("ITEM_DATA_LOAD_RESULT", 40)
    check(U.For(40, 35) and U.For(40, 35).score == 20, "crafted: and then compares it")
    WORN = { [16] = 50 }; Fire("PLAYER_EQUIPMENT_CHANGED")
    u = U.For(30, 30); check(u and u.both:find("better than your Plain Sword") and not u.score, "crafted: a staff against a one-hander, in words", u and u.both)
    WORN = { [16] = 30 }; Fire("PLAYER_EQUIPMENT_CHANGED")
    check(U.For(50, 30) == false, "crafted: a one-hander that is worse than your staff")
    check(U.For(12, 30).empty, "crafted: an empty slot")
    IdiotCheckGearDB.crafted = false
    check(U.State() == "off", "crafted: can be turned off")
    IdiotCheckGearDB.crafted, IdiotSuiteButton, I[40] = nil, keep, nil
    WORN = { [1] = 10 }; Fire("PLAYER_EQUIPMENT_CHANGED")
end

-- the bank: Baganator's view and the game's own, while it is open
do
    local VAULT, real, slots = {}, C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots
    local open = false
    C_Container.GetContainerNumSlots = function(b) return b == 6 and open and 10 or slots(b) end
    C_Container.GetContainerItemInfo = function(b, s)
        if b ~= 6 then return real(b, s) end
        local it = open and VAULT[s]
        return it and { itemID = it[1], hyperlink = Link(it[1]), isBound = it[2], stackCount = it[3] or 1 } or nil
    end
    I[40], PRICE[40] = { "Copper Bar", 1, 0, "", 10, 7, 7 }, 12
    local count = C_Item.GetItemCount
    C_Item.GetItemCount = function() local n = 0
        for _, t in ipairs({ BAG, VAULT }) do for _, it in pairs(t) do if it[1] == 40 then n = n + it[3] end end end
        return n end
    local use = { mine = 20, why = "x", seen = {}, others = { { name = "Bron Vale", n = 20, why = "y" } } }
    IdiotSuiteButton = { materials = { listeners = {}, For = function(id) return id == 40 and use or nil end } }
    BAG, VAULT = { { 40, false, 20 }, { 40, false, 20 } }, { { 40, false, 20 }, { 12, true }, { 40, false, 20 } }
    local function Say(b, s) local v = B.Judge(b, s); return v and v.what or "-" end
    Fire("BANKFRAME_CLOSED")
    local shut = Say(0, 1) .. " " .. Say(0, 2)
    check(Say(6, 1) == "-", "bank: nothing while it is closed")
    open = true; Fire("BANKFRAME_OPENED")
    check(shut == "send sell" and Say(0, 1) .. " " .. Say(0, 2) == shut, "bank: opening it doesn't change the bags", shut)
    check(Say(6, 1) == "keep" and Say(6, 2) == "sell" and Say(6, 3) == "sell", "bank: keeps yours, sells the rest", Say(6, 1) .. Say(6, 2) .. Say(6, 3))
    has(B.Judge(6, 3).why, "for all 40", "bank: the rest is counted together")
    VAULT[4] = { 40, false, 5 }; check(Say(6, 4) == "sell", "bank: a stack that came after the count")

    check(widget.update(widget.init(Obj()), { itemLocation = { bagID = 6, slotIndex = 1 } }) == true, "bank: Baganator shows it")
    check(widget.update(widget.init(Obj()), { itemLocation = { bagID = 15, slotIndex = 1 } }) == false, "bank: not the account's")
    GameTooltip:SetOwner(buttons[1]); GameTooltip:SetBagItem(6, 2)
    has(table.concat(GameTooltip._lines, "\n"), "Idiot Gear | Sell to a vendor", "bank: the tooltip says it")

    local cells = {}
    for i = 1, 5 do local b = Obj(); b.GetBankTabID = function() return 6 end; b.GetContainerSlotID = function() return i end; cells[i] = b end
    BankPanel = Obj()
    function BankPanel:GenerateItemSlotsForSelectedTab() end
    function BankPanel:RefreshAllItemsForSelectedTab() end
    function BankPanel:EnumerateValidItems() local i = 0; return function() i = i + 1; if cells[i] then return cells[i], true end end end
    for _, loaded in ipairs({ false, true }) do
        C_AddOns = { IsAddOnLoaded = function(n) return n == "ItemTree" and loaded end }
        local n2 = { SET_STAT = "bonus", Print = ns.Print }
        assert(loadfile("addons/IdiotGear/Hands.lua"))("IdiotGear", n2)
        assert(loadfile("addons/IdiotGear/Bags.lua"))("IdiotGear", n2)
        local e2; for _, f in ipairs(frames) do if f._OnEvent then e2 = f end end
        local from = #frames
        function methods.SetPoint(s, p) s._point = p end
        function methods.GetPoint(s) return s._point end
        e2:_OnEvent("ADDON_LOADED", "IdiotGear"); e2:_OnEvent("PLAYER_ENTERING_WORLD"); Settle()
        BankPanel:GenerateItemSlotsForSelectedTab(); Settle()
        local shown, where = 0, nil
        for i = from + 1, #frames do local f = frames[i]
            if f.picture and f._shown and f._parent and rawget(f._parent, "GetBankTabID") then shown, where = shown + 1, f._point end
        end
        check(shown == 4, "the game's bank: an icon on all but the empty slot", shown)
        check(where == (loaded and "RIGHT" or "BOTTOMLEFT"), "place with ItemTree: " .. tostring(loaded), where)
        -- the same in Baganator, which puts it in the corner itself
        local button = Obj(); local icon = widget.init(button); icon:Hide(); icon:SetPoint("BOTTOMLEFT")
        local said2 = widget.update(icon, { itemLocation = { bagID = 6, slotIndex = 1 } })
        check(said2 == not loaded and icon:IsShown() == loaded, "Baganator: with ItemTree the corner stays free for others")
        check(icon:GetPoint() == (loaded and "RIGHT" or "BOTTOMLEFT"), "Baganator: place with ItemTree: " .. tostring(loaded), icon:GetPoint())
        icon:SetPoint("TOPLEFT"); widget.update(icon, { itemLocation = { bagID = 6, slotIndex = 1 } })
        check(icon:GetPoint() == "TOPLEFT", "Baganator: a corner the player picked is left alone")
        e2._OnEvent = nil
    end
    methods.SetPoint, methods.GetPoint, C_AddOns, BankPanel = nil, nil, nil, nil
    C_Container.GetContainerItemInfo, C_Container.GetContainerNumSlots, C_Item.GetItemCount = real, slots, count
    IdiotSuiteButton, I[40] = nil, nil
end

-- without the other addons, and while quests are being read
GetLibQuestieDB = nil
local function Fresh()
    local n2 = { SET_STAT = "bonus", Print = ns.Print }
    assert(loadfile("addons/IdiotGear/Hands.lua"))("IdiotGear", n2)
    assert(loadfile("addons/IdiotGear/Bags.lua"))("IdiotGear", n2)
    local e2 = frames[#frames]
    for _, f in ipairs(frames) do if f._OnEvent then e2 = f end end
    return n2.Bags, function(e, a) e2:_OnEvent(e, a) end
end
local B2, Fire2 = Fresh()
Fire2("ADDON_LOADED", "IdiotGear"); Fire2("PLAYER_ENTERING_WORLD"); Settle()
BAG = { { 12, true } }; B2.Reset(); Settle()
has(B2.Judge(0, 1).why, "needs QuestieDB", "without QuestieDB it says quests weren't checked")
PawnIsItemAnUpgrade, PawnGetItemData, PawnIsReady, PawnCommon = nil, nil, nil, nil
B2.Reset(); Settle(); check(B2.Judge(0, 1).what == nil, "without Pawn: no guess about gear")
BAG = { { 13, true } }; B2.Reset(); Settle(); check(B2.Judge(0, 1).what == "sell", "except what your class can't wear")

print(("bags_tests: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
