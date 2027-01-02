-- texlua tests/gear_tests.lua   (run from the IdiotGear project folder)
local pass, fail = 0, 0
local function check(cond, name)
    if cond then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. name) end
end

-- ---------------------------------------------------------------- mock WoW API
INVSLOT_HEAD, INVSLOT_NECK, INVSLOT_SHOULDER, INVSLOT_BODY, INVSLOT_CHEST = 1, 2, 3, 4, 5
INVSLOT_WAIST, INVSLOT_LEGS, INVSLOT_FEET, INVSLOT_WRIST, INVSLOT_HAND = 6, 7, 8, 9, 10
INVSLOT_FINGER1, INVSLOT_FINGER2, INVSLOT_TRINKET1, INVSLOT_TRINKET2 = 11, 12, 13, 14
INVSLOT_BACK, INVSLOT_MAINHAND, INVSLOT_OFFHAND, INVSLOT_RANGED = 15, 16, 17, 18

local inCombat = false
local links = {
    [1] = "|cffffffff|Hitem:10657:0:0:0:0:0:0:0:22|h[Talbar Mantle]|h|r",
    [16] = "|cnIQ2:|Hitem:6447:803:0:0:0:0:1017:0:22|h[Worn Turtle Shell Shield]|h|r",
}
function InCombatLockdown() return inCombat end
function GetInventoryItemLink(unit, slot) return links[slot] end
function UnitName() return "Testy Shaman" end
function UnitClass() return "Shaman", "SHAMAN" end
function UnitRace() return "Tauren", "Tauren" end
function UnitLevel() return 22 end
function UnitGUID() return "P-1" end
function GetRealmName() return "Testrealm" end
function UnitFactionGroup() return "Horde" end
C_Container = { GetContainerNumFreeSlots = function() return 5, 0 end }
function time() return 1797700000 end
function date(fmt, t) return "Dec 20 00:00" end
function strsplit(sep, s)
    local out = {}
    for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
    return table.unpack(out)
end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strlower(s) return s:lower() end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
SlashCmdList = {}

local timers = {}
C_Timer = {
    NewTimer = function(_, fn) local t = { fn = fn, Cancel = function(self) self.dead = true end }; timers[#timers + 1] = t; return t end,
    After = function(_, fn) timers[#timers + 1] = { fn = fn } end,
}
local function runTimers()
    local list = timers; timers = {}
    for _, t in ipairs(list) do if not t.dead then t.fn() end end
end

-- talents through C_Traits: rank 5 in two Enhancement talents
local SHAMAN_ENH_FIRST = nil
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = {
    GetConfigInfo = function() return { treeIDs = { 10 } } end,
    GetTreeNodes = function() return { 100, 101 } end,
    GetNodeInfo = function(_, nodeID) return { currentRank = (nodeID == 100) and 5 or 2, activeEntry = { entryID = nodeID } } end,
    GetEntryInfo = function(_, entryID) return { definitionID = entryID == 100 and SHAMAN_ENH_FIRST or SHAMAN_ENH_SECOND } end,
}

local frames = {}
local magicMeta
magicMeta = { __index = function() return function() return setmetatable({}, magicMeta) end end }
function CreateFrame()
    local f = setmetatable({ events = {}, scripts = {} }, magicMeta)
    function f:RegisterEvent(e) self.events[e] = true end
    function f:SetScript(name, fn) self.scripts[name] = fn; if name == "OnEvent" then self.handler = fn end end
    function f:CreateFontString()
        local fs = setmetatable({}, magicMeta)
        function fs:SetText(t) self.text = t end
        return fs
    end
    function f:GetChecked() return self.checked end
    function f:SetChecked(v) self.checked = v end
    frames[#frames + 1] = f
    return f
end
local settingsRegistered
Settings = {
    RegisterCanvasLayoutCategory = function(panel, name) return { GetID = function() return name end, panel = panel } end,
    RegisterAddOnCategory = function(cat) settingsRegistered = cat end,
    OpenToCategory = function(id) settingsOpened = id end,
}
PawnIsScaleVisible = function(name) return pawn and pawn.visible[name] end
local weaponSets = { [1] = true, [2] = true }
PawnGetShowUpgradesForWeapons = function(name, set) return weaponSets[set] end
PawnSetShowUpgradesForWeapons = function(name, set, show) weaponSets[set] = show end
local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.handler and (event == "ADDON_LOADED" or f.events[event]) then f.handler(f, event, ...) end
    end
end

-- mock Pawn
local pawn = { providers = {}, scales = {}, visible = {} }
PawnAddPluginScaleProvider = function(id, name, fn) pawn.providers[id] = { name = name, fn = fn } end
PawnAddPluginScale = function(provider, internal, label, color, values, norm)
    pawn.scales['"' .. provider .. '":' .. internal] = { label = label, values = values, norm = norm }
end
PawnGetProviderScaleName = function(p, s) return '"' .. p .. '":' .. s end
PawnSetScaleVisible = function(name, v) pawn.visible[name] = v end

-- ---------------------------------------------------------------- load the addon
local ns = {}
local function load(file)
    local chunk = assert(loadfile("addons/IdiotGear/" .. file))
    chunk("IdiotGear", ns)
end
dofile("addon-shared/IdiotSuiteStyle.lua")
time, GetTime = time or os.time, GetTime or os.clock
load("IdiotSuiteSynced.lua")
load("GearWeights.lua")
load("Talents.lua")
-- read the generated Enhancement tree's first two talent IDs from the vendored table
local src = io.open("addons/IdiotGear/Talents.lua"):read("a")
local shamanBlock = src:match("SHAMAN = {(.-)}%s*,%s*%-%-%s*Elemental")
local enh = src:match("SHAMAN = {.-%-%- Elemental%s*{%s*([%d,%s]+)}")
local ids = {}
for id in (enh or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
SHAMAN_ENH_FIRST, SHAMAN_ENH_SECOND = ids[1], ids[3]
check(SHAMAN_ENH_FIRST ~= nil, "found Enhancement talent ids in vendored table")
load("Core.lua")
load("Pawn.lua")
check(pawn.providers.IdiotSuite ~= nil, "registers Pawn provider at load")
load("SetBonus.lua")
load("Picks.lua")
load("Hands.lua")
load("Bags.lua")
load("Options.lua")
check(settingsRegistered and settingsRegistered.GetID() == "Idiot Gear", "options panel registered")
local panel = settingsRegistered.panel

fire("ADDON_LOADED", "IdiotGear")
check(type(IdiotCheckGearDB.chars) == "table", "db created")

-- ---------------------------------------------------------------- snapshot
fire("PLAYER_EQUIPMENT_CHANGED")
runTimers()
local snap = IdiotCheckGearDB.chars["Testy Shaman"]
check(snap ~= nil, "snapshot saved after equipment change")
check(snap and snap.class == "SHAMAN" and snap.race == "Tauren" and snap.level == 22, "class/race/level")
check(snap and snap.gear[1].id == 10657 and snap.gear[1].enchant == nil, "head item parsed")
check(snap and snap.gear[15] and snap.gear[15].id == 6447 and snap.gear[15].enchant == 803
      and snap.gear[15].random_suffix == 1017, "main hand parsed from |cn link with enchant and suffix")
check(snap and snap.gear[2] == false and #snap.gear == 17, "17 slots, empty = false")
check(snap and snap.talents == "-502", "talent string in sim format: " .. tostring(snap and snap.talents))
check(snap and snap.tree == 2, "main tree = Enhancement")

-- in combat: wait, then save after combat
IdiotCheckGearDB.chars["Testy Shaman"] = nil
inCombat = true
fire("PLAYER_EQUIPMENT_CHANGED")
runTimers()
check(IdiotCheckGearDB.chars["Testy Shaman"] == nil, "no snapshot in combat")
inCombat = false
fire("PLAYER_REGEN_ENABLED")
runTimers()
check(IdiotCheckGearDB.chars["Testy Shaman"] ~= nil, "snapshot after combat ends")

-- ---------------------------------------------------------------- Pawn scale
pawn.providers.IdiotSuite.fn()
check(next(pawn.scales) == nil, "no scale without weights")
IdiotCheckGear_Weights = { generated = "x", chars = { ["Testy Shaman"] = {
    specName = "Enhancement Shaman", generated = "2026-12-20 01:00",
    scale = { Strength = 1, Ap = 0.5, HitRating = 0, Intellect = -0.1, MainHandDps = 2.3 } } } }
pawn.providers.IdiotSuite.fn()
local sc = pawn.scales['"IdiotSuite":simmed-Testy Shaman']
check(sc ~= nil, "scale added for this character")
check(sc and sc.values.Strength == 1 and sc.values.Ap == 0.5 and sc.values.MainHandDps == 2.3, "values passed")
check(sc and sc.values.HitRating == nil and sc.values.Intellect == nil, "zero and negative weights left out")
PawnIsInitialized = true
PawnCommon = { Scales = { ['"IdiotSuite":simmed-Testy Shaman'] = {} } }
fire("PLAYER_ENTERING_WORLD")
runTimers()
runTimers()
check(pawn.visible['"IdiotSuite":simmed-Testy Shaman'] == true, "scale shown once")
pawn.visible = {}
fire("PLAYER_ENTERING_WORLD")
runTimers()
runTimers()
check(pawn.visible['"IdiotSuite":simmed-Testy Shaman'] == nil, "visibility not forced again")

-- logout after WoW unloaded the gear: must not wipe the good snapshot
local good = IdiotCheckGearDB.chars["Testy Shaman"]
local savedLinks = links
links = {}
local savedTraits = C_Traits
C_Traits = nil
fire("PLAYER_LOGOUT")
check(IdiotCheckGearDB.chars["Testy Shaman"] == good, "empty read at logout keeps the good snapshot")
check(IdiotCheckGearDB.chars["Testy Shaman"].gear[1].id == 10657, "gear still there after logout")

-- login: gear not loaded at first, appears a moment later -> retried and saved
IdiotCheckGearDB.chars["Testy Shaman"] = nil
fire("PLAYER_ENTERING_WORLD")
runTimers()                                     -- first try: nothing loaded
check(IdiotCheckGearDB.chars["Testy Shaman"] == nil, "nothing saved while gear isn't loaded")
links = savedLinks
runTimers()                                     -- retry: gear is there now (talents still not)
local s2 = IdiotCheckGearDB.chars["Testy Shaman"]
check(s2 ~= nil and s2.gear[1].id == 10657, "retry saves once gear loads")
check(s2 and s2.talents == "", "no talents yet and nothing older to keep")
C_Traits = savedTraits
fire("PLAYER_TALENT_UPDATE")
runTimers()
check(IdiotCheckGearDB.chars["Testy Shaman"].talents == "-502", "talents filled in when they load")
-- talents unreadable later at the same level: keep the last good talents
C_Traits = nil
fire("PLAYER_EQUIPMENT_CHANGED")
runTimers()
check(IdiotCheckGearDB.chars["Testy Shaman"].talents == "-502", "unreadable talents keep last good ones")
C_Traits = savedTraits

-- options panel
panel.scripts.OnShow()
check(true, "options panel refreshes without errors")
-- the sims' number for one hand against two is in the companion's scale: Pawn's may be another size
check(math.abs(ns.ScaleFactor({ scale = { Strength = 1, MainHandDps = 6 } }) - 1) < 0.001, "without a starter scale both are the same size")

-- weapon checkboxes: uncheck 2H -> Pawn told to hide 2H upgrades for our scale
local boxes = {}
for _, f in ipairs(frames) do if f.scripts.OnClick and f ~= ns.Bags.catcher then boxes[#boxes + 1] = f end end
panel.scripts.OnShow()
local twoHandBox = boxes[#boxes - 2]               -- then set bonuses, then the bags-full window
twoHandBox:SetChecked(false)
twoHandBox.scripts.OnClick(twoHandBox)
check(weaponSets[2] == false and weaponSets[1] == true, "2H checkbox sets Pawn's 2H upgrade option only")
for _, f in ipairs(boxes) do f.scripts.OnClick(f) end
check(true, "options buttons run without errors")
SlashCmdList.IDIOTCHECKGEAR("options")
check(settingsOpened == "Idiot Gear", "/igear options opens the panel")

-- merge with Pawn's starter scale (Pawn's Enhancement Shaman values on Forever, from its scale list)
local starter = { Strength = 1, Agility = 0.3, Intellect = 0.6, Stamina = 0.3, Spirit = 0.5, Armor = 0.005,
    HitRating = 6.56552, CritRating = 7.65, HasteRating = 4.818, ExpertiseRating = 14.069, SpellPenetration = 0.11,
    Ap = 0.42, SpellDamage = 0.3, DefenseRating = 0.075, DodgeRating = 0.472, ParryRating = 0.472, Mp5 = 1.2,
    Hp5 = 1, FireResist = 0.04, NatureSpellDamage = 0.3, MeleeDps = 6, IsPlate = -1000000 }
-- The test shaman's real per-point sim numbers (level 23; hit and expertise left out below 60)
local raw = { Strength = 0.3298, Agility = 0.0882, Intellect = 0.2638, Spirit = 0.02, Ap = 0.1499, SpellDamage = 0.1033,
    CritRating = 2.0921, HasteRating = 2.6422, Mp5 = 0.1578, MainHandDps = 2.0985, OffHandDps = 0,
    NatureSpellDamage = 0.0356, FireSpellDamage = 0.0676 }
local final, anchor = ns.MergeScale(starter, raw, {})
check(anchor == "Strength", "lined up on Strength")
check(final.Strength == 1, "Strength = 1 like Pawn's")
check(math.abs(final.Spirit - 0.061) < 0.002, "Spirit from the sim (" .. final.Spirit .. ")")
check(math.abs(final.CritRating - 6.343) < 0.01, "Crit from the sim per 1% (" .. final.CritRating .. ")")
check(math.abs(final.MeleeDps - 6.362) < 0.01 and final.MainHandDps == nil, "weapon DPS goes into Pawn's MeleeDps, not twice")
check(final.OffHandDps == nil, "off-hand DPS only if Pawn's scale uses it")
check(final.HitRating == 6.56552 and final.ExpertiseRating == 14.069, "hit and expertise keep Pawn's values")
check(final.Stamina == 0.3 and final.Armor == 0.005 and final.SpellPenetration == 0.11 and final.Hp5 == 1,
    "every stat the sim doesn't measure keeps Pawn's value")
check(final.IsPlate == -1000000, "Pawn's can't-use rules kept")
check(final.FireSpellDamage and final.FireSpellDamage > 0, "simmed stats Pawn didn't weight are added")
local f2 = ns.MergeScale(starter, raw, { Stamina = 1.2 })
check(f2.Stamina == 1.2, "your survival override wins")
-- The test shaman's chest pieces: equipped Armor of the Fang vs Feral Harness of the Gorilla
local function score(v, item) local t = 0; for k, n in pairs(item) do t = t + (v[k] or 0) * n end; return t end
local fang = { Armor = 91, Strength = 3, Intellect = 3, Spirit = 10 }
local gorilla = { Armor = 81, Strength = 5, Intellect = 5 }
check(math.abs(score(starter, fang) - 10.26) < 0.01, "Pawn's starter score for the equipped chest matches the tooltip (10.3)")
local fs, gs = score(final, fang), score(final, gorilla)
print(("  Idiot Gear scores: Armor of the Fang %.2f, Feral Harness %.2f (Pawn: %.2f vs %.2f)"):format(
    fs, gs, score(starter, fang), score(starter, gorilla)))
check(fs > 5 and gs > 5, "Idiot Gear scores are on Pawn's scale now")

-- the plugin scale uses the merge, without normalization
PawnCommon.Scales['"Classic":SHAMAN2'] = { Values = starter }
IdiotCheckGear_Weights.chars["Testy Shaman"] = { specName = "Enhancement Shaman", class = "SHAMAN", tree = 2,
    raw = raw, survival = {}, scale = { Strength = 1 } }
pawn.providers.IdiotSuite.fn()
runTimers()
local sc2 = pawn.scales['"IdiotSuite":simmed-Testy Shaman']
check(sc2.norm == nil, "no normalization, like Pawn's own scales")
check(sc2.values.Stamina == 0.3 and sc2.values.MeleeDps > 6, "Pawn gets the merged scale")
check(ns.PawnSpecID("DRUID", 3) == 4 and ns.PawnSpecID("DRUID", 2) == 2 and ns.PawnSpecID("MAGE", 3) == 3,
    "druid Restoration is Pawn's spec 4")
PawnCommon.Scales['"Classic":SHAMAN2'] = nil
local v3, merged3 = ns.BuildValues(IdiotCheckGear_Weights.chars["Testy Shaman"])
check(not merged3 and v3.Strength == 1, "without Pawn's starter scale it falls back to the simmed scale")

-- ---------------------------------------------------------------- set bonuses
-- Pawn's line reader, stood in by a few of its patterns (the real one runs in game)
PawnRegexes = {}
PawnLookForSingleStat = function(_, stats, line)
    local n, stat = line:match("^%+(%d+) (%a+)$") -- like Pawn's "^%+?# Intellect$": no period
    if n then stats[stat] = (stats[stat] or 0) + tonumber(n); return true end
    n = line:match("^Equip: Increases attack power by (%d+)%.$")
    if n then stats.Ap = (stats.Ap or 0) + tonumber(n); return true end
    n = line:match("^Equip: Improves your chance to get a critical strike by (%d+)%%%.$")
    if n then stats.CritRating = (stats.CritRating or 0) + tonumber(n); return true end
    return false
end
local function viper(have, extra)
    local l = { "Feral Harness", "Binding", "Embrace of the Viper (" .. have .. "/5)", "  Belt of the Fang",
        "(2) Set: +10 Intellect.", "(3) Set: Increases attack power by 20.",
        "(4) Set: Your Nature spells have a chance to stun.", "(5) Set: +5 Stamina." }
    if extra then l[#l + 1] = extra end
    return l
end
local p = ns.ParseSet(viper(2))
check(ns.BonusStats("+10 Intellect.") and ns.BonusStats("+10 Intellect.").Intellect == 10, "reads Forever's \"+10 Intellect.\" with its period")
check(p and p.name == "Embrace of the Viper" and p.have == 2 and p.total == 5 and #p.bonuses == 4, "parses the set from the tooltip")
check(ns.ParseSet({ "Some Sword", "+5 Strength" }) == nil, "non-set items are ignored")
local learned = ns.ParseSet({ "Embrace of the Viper (3/5)", "Set: +10 Intellect.", "Set: Increases attack power by 20.",
    "(4) Set: Your Nature spells have a chance to stun." })
check(learned.bonuses[1].n == 2 and learned.bonuses[2].n == 3, "remembers piece counts for bonuses shown without them")

-- what you're wearing: two Viper pieces (head, waist) and a ring from another set
local wornTips = { [1] = viper(2), [6] = viper(2), [11] = { "Ring of Two", "Twin Set (1/2)", "(2) Set: +8 Agility." } }
local wornLinks = { [1] = "h", [5] = "chest", [6] = "w", [11] = "r1", [12] = "r2" }
GetInventoryItemLink = function(_, slot) return wornLinks[slot] end
local function tip(lines) local d = { lines = {} }; for i, t in ipairs(lines) do d.lines[i] = { leftText = t } end; return d end
C_TooltipInfo = { GetInventoryItem = function(_, slot) return tip(wornTips[slot] or { "Plain item" }) end }
ns.ResetWorn()
local values = { Intellect = 0.6, Ap = 0.42, Stamina = 0.3, Agility = 0.3 }
-- adding a third piece (chest, replacing a non-set chest) gains the (3) bonus
local r = ns.SetChanges(ns.ParseSet(viper(2)), { 5 }, values)
check(#r.changes == 1 and r.changes[1].gain and r.changes[1].n == 3, "a new piece gains the next set bonus")
check(math.abs(r.delta - 8.4) < 0.001, "and scores it with your weights (20 AP x 0.42 = 8.4): " .. r.delta)
-- replacing a Viper piece with a non-set item loses the (2) bonus
r = ns.SetChanges(nil, { 6 }, values)
check(#r.changes == 1 and not r.changes[1].gain and math.abs(r.delta + 6) < 0.001, "swapping a set piece out loses its bonus: " .. r.delta)
-- swapping a Viper piece for another Viper piece changes nothing
r = ns.SetChanges(ns.ParseSet(viper(2)), { 6 }, values)
check(#r.changes == 0, "same set in, same set out: no change")
-- rings: either slot; the one without a set piece is picked so the Twin Set isn't broken
r = ns.SetChanges(nil, { 11, 12 }, values)
check(#r.changes == 0, "picks the ring slot that doesn't break a set")
-- the second Twin ring completes that set
r = ns.SetChanges(ns.ParseSet({ "Twin Set (1/2)", "(2) Set: +8 Agility." }), { 11, 12 }, values)
check(#r.changes == 1 and math.abs(r.delta - 2.4) < 0.001, "the second piece of a 2-piece set gains it")
-- proc bonuses are listed but not scored
wornTips[5] = viper(2); wornLinks[5] = "c"; ns.ResetWorn()
r = ns.SetChanges(ns.ParseSet(viper(3)), { 7 }, values)
check(#r.changes == 1 and r.changes[1].n == 4 and r.changes[1].score == nil and r.delta == 0, "proc bonuses: shown, not scored")
-- tooltip lines
local added = {}
local fakeTip = { GetItem = function() return "Viper Leggings", "legslink" end,
    AddLine = function(_, t) added[#added + 1] = t end }
C_Item = { IsEquippedItem = function() return false end,
    GetItemInfoInstant = function() return 1, "Armor", "Leather", "INVTYPE_LEGS" end }
IdiotCheckGear_Weights.chars["Testy Shaman"] = { specName = "Enhancement Shaman", scale = values }
wornTips[5] = { "Plain chest" }; ns.ResetWorn()
ns.AddSetLines(fakeTip, tip(viper(2)))
check(added[1] == "Idiot Gear set bonuses: +8.4" and added[2]:find("Gain %(3%)") ~= nil, "tooltip shows the gain: " .. tostring(added[1]))
added = {}
IdiotCheckGearDB.setBonuses = false
ns.AddSetLines(fakeTip, tip(viper(2)))
check(#added == 0, "can be turned off")
SlashCmdList.IDIOTCHECKGEAR("sets")
check(IdiotCheckGearDB.setBonuses == true, "/igear sets toggles it back on")
added = {}
C_Item.IsEquippedItem = function() return true end
ns.AddSetLines(fakeTip, tip(viper(2)))
check(#added == 0, "nothing on items you're already wearing")

-- the set bonus goes into Pawn's score for the Idiot Gear scale only
C_Item.IsEquippedItem = function(link) return link == "equippedlink" end
local pawnItems = {
    legslink = { Link = "legslink", Stats = { Armor = 91 }, UnenchantedStats = { Armor = 91 }, Values = { "old" } },
    equippedlink = { Link = "equippedlink", Stats = { Armor = 81 }, Values = { "old" } },
}
PawnGetItemData = function(link) return pawnItems[link] end
C_TooltipInfo.GetHyperlink = function(link) return tip(viper(2)) end
ns.SetBonusGearChanged()
ns.HookPawn()
check(ns.pawnHooked, "wraps Pawn's item lookup")
local li = PawnGetItemData("legslink")
check(li.Stats.IdiotCheckSets == 8.4 and li.UnenchantedStats.IdiotCheckSets == 8.4 and li.Values == nil,
    "a set piece in your bags carries its set bonus score; Pawn recalculates")
local ei = PawnGetItemData("equippedlink")
check(ei.Stats.IdiotCheckSets == nil and ei.Values[1] == "old", "items you wear are left alone")
pawn.providers.IdiotSuite.fn()
local sc3 = pawn.scales['"IdiotSuite":simmed-Testy Shaman']
check(sc3.values.IdiotCheckSets == 1, "only the Idiot Gear scale values the set bonus stat")
IdiotCheckGearDB.setBonuses = false
ns.SetBonusGearChanged()
check(PawnGetItemData("legslink").Stats.IdiotCheckSets == nil, "turning set bonuses off takes them out of the score")
IdiotCheckGearDB.setBonuses = true
ns.SetBonusGearChanged()
added = {}
C_Item.IsEquippedItem = function() return false end
ns.AddSetLines(fakeTip, tip(viper(2)))
check(added[1] == "Idiot Gear set bonuses: +8.4  (in the Idiot Gear score)", "tooltip says it's counted: " .. tostring(added[1]))

-- professions, for crafted gear only the crafter can wear
do
    local key, linkOf = ns.CharKey(), GetInventoryItemLink
    GetInventoryItemLink = function() return "|Hitem:15222:0:0:0:0:0:0:0|h[Plain Mace]|h" end
    GetProfessions = nil
    check(ns.Snapshot("test") == true, "saves again")
    check(IdiotCheckGearDB.chars[key].gear[15].name == "Plain Mace", "item names are saved")
    check(IdiotCheckGearDB.chars[key].professions == nil, "no profession API: left out, not saved as none")
    GetProfessions = function() return 1, nil, 5 end
    GetProfessionInfo = function(i) return "x", 1, 1, 1, 0, 0, i == 1 and 165 or 185 end
    ns.Snapshot("test")
    local p = IdiotCheckGearDB.chars[key].professions
    table.sort(p)
    check(#p == 2 and p[1] == 165 and p[2] == 185, "professions are saved")
    GetInventoryItemLink = linkOf
end

-- upgrades from the companion
added = {}
check(ns.PickText(8174) == nil, "no upgrade list yet: nothing said")
SlashCmdList.IDIOTCHECKGEAR("next")
check(printed[#printed]:find("No upgrades to show yet") ~= nil, "/igear next without a list says what to do")
IdiotCheckGear_Picks = { ["Testy Shaman"] = {
    { id = 8174, name = "Reef Axe", slot = "Main hand", gain = 23, step = 1, stage = "", from = "Gelihast in Blackfathom Deeps" },
    { id = 14132, name = "Mooncloth Circlet", slot = "Head", stage = "pre-raid", from = "crafted: Tailoring" },
} }
ns.AddPickLine(fakeTip, { id = 8174 })
check(added[1] == "Idiot Gear upgrade: +23.0 DPS for you, step 1 in /igear next", "tooltip shows the simmed gain: " .. tostring(added[1]))
ns.AddPickLine(fakeTip, { id = 14132 })
check(added[2] == "Idiot Gear: recommended (pre-raid)", "unsimmed picks show without a gain: " .. tostring(added[2]))
ns.AddPickLine(fakeTip, { id = 1 })
ns.AddPickLine(fakeTip, {})
check(#added == 2, "nothing on other items")
C_Item.IsEquippedItem = function() return true end
ns.AddPickLine(fakeTip, { id = 8174 })
check(#added == 2, "nothing on items you wear")
SlashCmdList.IDIOTCHECKGEAR("next")
check(printed[#printed]:find("You wear all of it") ~= nil, "/igear next leaves out what you wear")
C_Item.IsEquippedItem = function() return false end
SlashCmdList.IDIOTCHECKGEAR("next")
check(printed[#printed]:find("Mooncloth Circlet %(pre%-raid pick%) %- crafted: Tailoring") ~= nil,
    "/igear next lists them: " .. tostring(printed[#printed]))

IdiotCheckGearDB.upgrades = false
ns.AddPickLine(fakeTip, { id = 8174 })
check(#added == 2, "turned off: no upgrade line")
IdiotCheckGearDB.upgrades = nil
ns.AddPickLine(fakeTip, { id = 8174 })
check(#added == 3, "...and on by default")

-- slash
SlashCmdList.IDIOTCHECKGEAR("")
check(#printed > 0 and printed[#printed - 1]:find("Saved: level 22") ~= nil, "/igear shows saved info")

print(("gear_tests: %d passed, %d failed"):format(pass, fail))
os.exit(fail == 0 and 0 or 1)
