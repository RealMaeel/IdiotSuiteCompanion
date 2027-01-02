-- Idiot Leveling: run outside the game against a small made-up quest database (texlua / Lua 5.3)
local DIR = "addons/IdiotLeveling"
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end

-- frames that remember text, shown state and scripts
local methods = {}
local function Obj()
  return setmetatable({ _shown = true, _enabled = true }, { __index = function(_, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:find("^%u") then return function() end end
  end })
end
function methods.Show(s) local was = s._shown; s._shown = true; if not was and s._OnShow then s:_OnShow() end end
function methods.Hide(s) s._shown = false end
function methods.IsShown(s) return s._shown end
function methods.SetShown(s, v) if v then s:Show() else s:Hide() end end
function methods.SetText(s, t) s._text = t end
function methods.GetText(s) return s._text or "" end
function methods.SetScript(s, k, f) s["_" .. k] = f end
function methods.SetEnabled(s, v) s._enabled = v and true or false end
function methods.Enable(s) s._enabled = true end
function methods.Disable(s) s._enabled = false end
function methods.SetChecked(s, v) s._checked = v and true or false end
function methods.GetChecked(s) return s._checked end
function methods.CreateFontString() return Obj() end
function methods.CreateTexture() return Obj() end
function methods.RegisterEvent() end
function methods.GetFrameLevel() return 1 end
function methods.Click(s) if s._checked ~= nil then s._checked = not s._checked end; s:_OnClick() end
local frames = {}
CreateFrame = function() local f = Obj(); frames[#frames + 1] = f; return f end
UIParent, GameTooltip, DEFAULT_CHAT_FRAME = Obj(), Obj(), Obj()
UISpecialFrames, SlashCmdList, tinsert = {}, {}, table.insert
local later = {}
C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
local function Settle() while #later > 0 do table.remove(later, 1)() end end
local clock = 0
debugprofilestop = function() clock = clock + 1; return clock end   -- every step runs out of time: tests the slicing

-- the character: a level 32 human mage
local LEVEL, CLASS, RACE = 32, 8, 1
UnitLevel = function() return LEVEL end
UnitClass = function() return "Mage", "MAGE", CLASS end
UnitFactionGroup = function() return "Alliance" end
GetRealZoneText = function() return "Elsewhere" end
UnitRace = function() return "Human", "Human", RACE end
C_SkillInfo = { GetNumSkillLines = function() return 1 end, GetSkillLineInfo = function() return { skillID = 185, rank = 50 } end }
C_Reputation = { GetFactionDataByID = function() end }
C_Map = { GetAreaInfo = function(id) return ({ [33] = "Stranglethorn Vale", [10] = "Duskwood", [1519] = "Stormwind City" })[id] end }

-- items: name, bind, drops, vendors, reward-only
local ITEMS = {
  [1] = { "Torn Page 1", 0, { 9 } }, [2] = { "Torn Page 2", 0, { 9 } }, [3] = { "Troll Ear", 4, { 9 } },
  [4] = { "Silk Cloth", 0, { 9 } }, [5] = { "Red Dye", 0, nil, { 7, 8, 11, 12, 13, 14 } }, [6] = { "Bound Chapter", 0, nil, nil, { 99 } },
  [7] = { "Fancy Sword", 2, { 9 }, { 8 } }, [8] = { "Unknown Thing", 0, { 9 } },
}
local LOADED, BAGS, BANK = {}, {}, {}
local requested = {}
C_Item = {
  GetItemInfo = function(id)
    if not LOADED[id] then return nil end
    return ITEMS[id][1], nil, 1, 1, 1, "", "", 20, "", 1, 1, 0, 0, ITEMS[id][2]
  end,
  RequestLoadItemDataByID = function(id) requested[id] = true end,
  GetItemNameByID = function(id) return LOADED[id] and ITEMS[id][1] or nil end,
  GetItemCount = function(id, bank) return (BAGS[id] or 0) + (bank and BANK[id] or 0) end,
  GetItemIconByID = function() return 1 end,
}
-- quests
local function Quest(t)
  t.objectives = t.objectives or {}
  if t.want then t.objectives[3] = {}; for i, id in ipairs(t.want) do t.objectives[3][i] = { id } end end
  t.requiredLevel, t.questLevel, t.zoneOrSort = t.requiredLevel or 30, t.questLevel or 35, t.zoneOrSort or 33
  return t
end
local QUESTS = {
  [101] = Quest { name = "Lost Pages", want = { 1, 2 } },
  [102] = Quest { name = "Ears", want = { 3 } },                                              -- quest drop, not tradable
  [103] = Quest { name = "Cloth and Kills", want = { 4 }, objectives = { { { 5 } } } },         -- also a kill
  [104] = Quest { name = "Dyed Flags", want = { 4, 5 }, preQuestSingle = { 90 }, objectivesText = { "Bring 6 Silk Cloth and 1 Red Dye." } },
  [105] = Quest { name = "The Book", want = { 6 } },                                          -- items only quests give
  [106] = Quest { name = "Horde Only", want = { 4 }, requiredRaces = 178 },
  [107] = Quest { name = "Warriors", want = { 4 }, requiredClasses = 1 },
  [108] = Quest { name = "Done Already", want = { 4 } },
  [109] = Quest { name = "Too High", want = { 4 }, requiredLevel = 45, questLevel = 50 },
  [110] = Quest { name = "Gray", want = { 4 }, requiredLevel = 5, questLevel = 10 },
  [111] = Quest { name = "Again and Again", want = { 4 }, specialFlags = 1 },
  [112] = Quest { name = "Smiths", want = { 4 }, requiredSkill = { 164, 100 } },
  [113] = Quest { name = "Class Errand", want = { 7 }, zoneOrSort = -161, finishedBy = { { 70 } } },
  [114] = Quest { name = "Not In This Game", want = { 8 } },
  [115] = Quest { name = "Soon", want = { 1 }, requiredLevel = 36, questLevel = 38 },
  [116] = Quest { name = "Half Tradable", want = { 1, 3 } },
  [90] = Quest { name = "Before Flags" },
}
local COMPLETED, LOG = { [108] = true }, {}
local COUNTS = { [101] = { { "Torn Page 1", 1 }, { "Torn Page 2", 1 } }, [103] = { { "Silk Cloth", 10 } }, [113] = { { "Fancy Sword", 1 } } }
C_QuestLog = {
  IsQuestFlaggedCompleted = function(id) return COMPLETED[id] or false end,
  IsOnQuest = function(id) return LOG[id] or false end,
  GetTrivialRange = function() return 8 end,
  RequestLoadQuestByID = function() end,
  GetQuestObjectives = function(id)
    local out = {}
    for _, c in ipairs(COUNTS[id] or {}) do out[#out + 1] = { type = "item", text = "0/" .. c[2] .. " " .. c[1], numRequired = c[2] } end
    return out
  end,
}

-- QuestieDB's reading rules: numbers are 0 when unset, tables nil, objectives {}
local NUMBERS = { requiredLevel = 1, questLevel = 1, requiredMaxLevel = 1, requiredRaces = 1, requiredClasses = 1, specialFlags = 1,
                  nextQuestInChain = 1, parentQuest = 1, requiredSpecialization = 1, requiredSpell = 1, zoneOrSort = 1 }
local LIB = {
  Quest = setmetatable({ GetAllIds = function() local t = {} for id in pairs(QUESTS) do t[#t + 1] = id end table.sort(t) return t end },
    { __index = function(_, field) return function(id)
      local q = QUESTS[id]; if not q then return nil end
      if q[field] ~= nil then return q[field] end
      return NUMBERS[field] and 0 or nil
    end end }),
  Item = {
    name = function(id) return ITEMS[id][1] end, npcDrops = function(id) return ITEMS[id][3] end,
    objectDrops = function() end, itemDrops = function() end,
    vendors = function(id) return ITEMS[id][4] end, questRewards = function(id) return ITEMS[id][5] end,
  },
  Npc = {
    zoneID = function() return 10 end,
    factionID = function(id) return id == 14 and 1555 or 1 end,
    name = function(id) return ({ [7] = "Far Fred", [8] = "Horde Hal", [11] = "Near Nell", [12] = "City Cid", [13] = "Nowhere Ned", [14] = "Faire Fay" })[id] end,
    friendlyToFaction = function(id) return id == 8 and "H" or id == 7 and "AH" or "A" end,
    spawns = function(id)
      return ({ [7] = { [10] = { { 70.4, 40 } } }, [8] = { [33] = { { 1, 1 } } }, [11] = { [35] = { { 27.2, 77.4 } } },
                [12] = { [1519] = { { 50, 50 } } }, [14] = { [33] = { { 5, 5 } } } })[id]
    end,
  },
  Enum = { raceMaskById = { [1] = 1, [2] = 2, [95] = 4294967296 } },
  Support = { Get = function() return { private = { subZoneToParentZone = "return { [35] = 33 }" } } end },
  GetStartingReputation = function() return 0 end,
}
local contract
local ns = {}
dofile("addon-shared/IdiotSuiteStyle.lua")
time, GetTime = time or os.time, GetTime or os.clock
for _, file in ipairs({ "IdiotSuiteSynced.lua", "Core.lua", "Quests.lua", "Window.lua" }) do assert(loadfile(DIR .. "/" .. file))("IdiotLeveling", ns) end
local ev = frames[2]  -- the first is for the nameplates (plates_tests.lua)
ev:_OnEvent("ADDON_LOADED", "IdiotLeveling")

-- without QuestieDB
SlashCmdList.IDIOTPREP("")
check("no QuestieDB: says what is needed", ns.win:IsShown() and ns.win.empty:GetText():find("QuestieDB") ~= nil)
check("no QuestieDB: nothing to send", not ns.win.send._enabled and not ns.win.all._enabled)
SlashCmdList.IDIOTPREP("")
GetLibQuestieDB = function(n) contract = n; return nil, "too old" end
SlashCmdList.IDIOTPREP("")
check("old QuestieDB: says to update it", ns.win.empty:GetText():find("Update QuestieDB") ~= nil)
SlashCmdList.IDIOTPREP("")
GetLibQuestieDB = function(n) contract = n; return LIB end

SlashCmdList.IDIOTPREP("")
Settle()
check("asks for the contract it was written against", contract == 8, contract)
check("items not known yet: waits for the game", ns.win.empty:GetText():find("Checking") ~= nil and requested[1], ns.win.empty:GetText())
for id in pairs(ITEMS) do LOADED[id] = true; ev:_OnEvent("ITEM_DATA_LOAD_RESULT", id, true) end
ev:_OnEvent("QUEST_DATA_LOAD_RESULT", 101, true)
Settle()

local function find(name, zones)
  for _, z in ipairs(zones or (ns.Zones())) do
    for _, e in ipairs(z.quests) do if e.quest.name == name then return e, z end end
  end
end
local pages, zone = find("Lost Pages")
check("tradable pages are listed", pages and pages.complete and #pages.items == 2)
check("in its zone", zone and zone.name == "Stranglethorn Vale")
check("class quest goes where it is handed in", select(2, find("Class Errand")).name == "Duskwood")
for _, name in ipairs({ "Ears", "The Book", "Horde Only", "Warriors", "Done Already", "Too High", "Gray",
                        "Again and Again", "Smiths", "Cloth and Kills", "Half Tradable" }) do
  check("left out: " .. name, not find(name))
end
check("within the level range: Soon", find("Soon") ~= nil)
local flags = find("Dyed Flags")
check("needs an earlier quest", flags and flags.quest.earlier == 90)
check("amount from the quest text", flags and flags.items[1].wanted == 6 and flags.items[2].wanted == 1)
local names = {}
for _, v in ipairs(flags.items[2].vendors) do names[#names + 1] = v.name .. "@" .. v.zoneName end
names = table.concat(names, ", ")
check("vendors: quest zone first, then a city, other faction, nowhere and the faire left out",
  names == "Near Nell@Stranglethorn Vale, City Cid@Stormwind City, Far Fred@Duskwood", names)
check("sold only by the other faction: not a vendor item", not find("Class Errand").items[1].vendor)
ns.win.zone = 33
ns.Refresh()
local shown
for _, row in ipairs(ns.win.list.rows) do
  if row:IsShown() and row.left:GetText():find("Vendor:") then shown = row end
end
check("the window names the vendor, place and how many more", shown and shown.left:GetText():find("Near Nell, Stranglethorn Vale (27, 77)", 1, true)
  and shown.left:GetText():find("+2 more", 1, true) ~= nil, shown and shown.left:GetText())
local tipLines = {}
shown.tip({ AddLine = function(_, t) tipLines[#tipLines + 1] = t end, AddDoubleLine = function(_, a, b) tipLines[#tipLines + 1] = a .. " " .. b end })
check("pointing at it lists them all", table.concat(tipLines, "|"):find("Far Fred Duskwood (70, 40)", 1, true) ~= nil)
IdiotPrepDB.skipVendor = true

-- a quest the game says it doesn't have
check("before the game answers it is shown", find("Not In This Game") ~= nil)
ev:_OnEvent("QUEST_DATA_LOAD_RESULT", 114, false); Settle()
check("quest the game doesn't know is dropped", not find("Not In This Game"))

IdiotPrepDB.instantOnly = false
local kills = find("Cloth and Kills")
check("partial quests when asked for", kills and not kills.complete and kills.items[1].wanted == 10)
check("half tradable is partial, tradable half only", find("Half Tradable") and not find("Half Tradable").complete and #find("Half Tradable").items == 1)

-- shopping
IdiotPrepDB.hideCollected = false
BAGS[4], BANK[4], BAGS[1] = 3, 2, 1
local all = ns.Zones()
local items, vendors = ns.Missing(all)
local by = {}
for _, m in ipairs(items) do by[m.name] = m end
check("two quests' silk added up, minus bags and bank", by["Silk Cloth"] and by["Silk Cloth"].missing == 11, by["Silk Cloth"] and by["Silk Cloth"].missing)
check("vendor items skipped and counted", not by["Red Dye"] and vendors == 1)
IdiotPrepDB.skipVendor = false
by = {}; for _, m in ipairs((ns.Missing(ns.Zones()))) do by[m.name] = m end
check("vendor items when asked for", by["Red Dye"] ~= nil)
check("unknown amounts are marked", by["Torn Page 1"] and by["Torn Page 1"].unsure)
IdiotPrepDB.off[103] = true
by = {}; for _, m in ipairs((ns.Missing(ns.Zones()))) do by[m.name] = m end
check("an unticked quest isn't shopped for", by["Silk Cloth"].missing == 1, by["Silk Cloth"].missing)

-- Auctionator
check("without Auctionator the button says so", ns.win.send:GetText() == "Auctionator Required" and not ns.win.send._enabled)
local lists = {}
Auctionator = { API = { v1 = {
  ConvertToSearchString = function(caller, t) assert(type(caller) == "string"); return ('"%s";%s;%d'):format(t.searchString, t.categoryKey, t.quantity) end,
  CreateShoppingList = function(caller, name, terms) assert(type(caller) == "string"); lists[name] = terms end,
  GetAuctionPriceByItemID = function(_, id) return id == 4 and 150 or nil end,
} } }
for _, z in ipairs(ns.Zones()) do if z.id == 33 then ns.win.zone = 33 end end
ns.Refresh()
check("send button on, with the item count", ns.win.send._enabled and ns.win.send:GetText():find("Send Zone %(%d+%)") ~= nil, ns.win.send:GetText())
check("header shows the cost", ns.win.sub:GetText():find("about 1s 50c") ~= nil, ns.win.sub:GetText())
ns.win.send:_OnClick()
local got = table.concat(lists["Idiot Leveling: Stranglethorn Vale"] or {}, " | ")
check("zone list made in Auctionator", got:find('"Silk Cloth";;1', 1, true) and got:find('"Torn Page 2"', 1, true), got)
check("other zones aren't in it", not got:find("Fancy Sword"))
check("says it was saved", ns.win.status:GetText():find("Saved") ~= nil, ns.win.status:GetText())
ns.win.all:_OnClick()
check("one list for all zones", table.concat(lists["Idiot Leveling: All zones"], " "):find("Fancy Sword") ~= nil)

-- Idiot Professions says who can make it (its Make.lua): buy or make, and what is bought then
do
  local clicked, asked, pick = nil, nil, 2
  local old = IdiotSuiteButton
  local function OptionList(parent)
    local list = { lines = {} }
    function list:Set(c) self.choice = c; return c and 40 or 0 end
    return list
  end
  IdiotSuiteButton = { buyOrMake = {
    List = function(wants, keep)
      local made, buy = nil, {}
      for _, w in ipairs(wants) do if w.id == 4 then made = w else buy[w.id] = w.n end end
      asked = keep
      local maker = { guid = "P-2", name = "Pim Vale" }
      if not made then return { buy = buy, choices = {}, steps = {} } end
      if pick == 1 then buy[4] = made.n else buy[900] = made.n * 2 end
      local c = { id = 4, n = made.n, depth = 0, options = {}, pick = pick == 2 and maker or { buy = true } }
      return { buy = buy, choices = pick == 2 and { c, { id = 901, n = 3, depth = 1, parent = 4 } } or { c },
               steps = pick == 2 and { { id = 4, n = made.n, guid = "P-2", name = "Pim Vale" } } or {} }
    end,
    IsVendor = function() return false end, Price = function() return 10 end, Name = function(id) return id == 900 and "Raw Silk" or "Item " .. id end,
    OptionList = OptionList, MakerOf = function() return "pim" end, IsMine = function() return false end,
    GoTo = function(to, what) clicked = what end, MakeText = function(m) return m.name .. " makes", "from 2 Raw Silk" end, listeners = {},
  } }
  ns.win:Hide(); ns.win:Show(); ns.Refresh()
  local function Rows()
    local t = {}
    for _, row in ipairs(ns.win.list.rows) do if row:IsShown() then t[#t + 1] = row end end
    return t
  end
  local at, silk, part, step
  for i, row in ipairs(Rows()) do
    local c = row.options and row.options.choice
    if c and c.id == 4 then silk, at = row, i end
    if c and c.id == 901 then part = i end
    if row.left:GetText():find("Pim Vale makes 1 Item 4, from 2 Raw Silk", 1, true) then step = row end
  end
  check("make: the options are right below the item", silk and Rows()[at - 1].left:GetText():find("Silk Cloth", 1, true) ~= nil)
  check("make: those for its parts below that", part == at + 1, part)
  check("make: and who makes it at the end", step ~= nil and step == Rows()[#Rows()])
  check("make: what quests take isn't used up for it", asked and asked[4] ~= nil)
  silk:_OnMouseUp()
  check("make: a click goes to who makes it", clicked == "Item 4", clicked)
  check("make: the header counts the raw materials", ns.win.sub:GetText():find("about 20c", 1, true) ~= nil, ns.win.sub:GetText())
  ns.win.send:_OnClick()
  local terms = table.concat(lists["Idiot Leveling: Stranglethorn Vale"], " ")
  check("make: and so does the list", terms:find('"Raw Silk";;2', 1, true) and not terms:find("Silk Cloth", 1, true), terms)
  pick = 1
  check("make: a click in Idiot Professions redraws it", #IdiotSuiteButton.buyOrMake.listeners == 1)
  IdiotSuiteButton.buyOrMake.listeners[1]()
  ns.win.send:_OnClick()
  check("make: bought instead", table.concat(lists["Idiot Leveling: Stranglethorn Vale"], " "):find('"Silk Cloth";;1', 1, true) ~= nil)
  IdiotSuiteButton.buyOrMake.List = function() return nil end
  check("make: nothing known yet, all is bought", #ns.Shopping(ns.Zones()) == #ns.Missing(ns.Zones()))
  IdiotSuiteButton = old
  ns.Refresh()
  for _, row in ipairs(Rows()) do check("make: gone without it", not (row.options and row.options.choice)) end
end
Auctionator.API.v1.CreateShoppingList = function() error("changed") end
ns.win.send:_OnClick()
check("Auctionator refusing doesn't break the window", ns.win.status:GetText():find("didn't take") ~= nil)

-- level range and progress
ns.win.range:_OnClick(); Settle()
check("range button steps on and rescans", IdiotPrepDB.ahead == 10 and ns.win.range:GetText():find("10") ~= nil)
ns.win.range:_OnClick(); Settle()
check("+3 leaves out a level 36 quest", IdiotPrepDB.ahead == 3 and not find("Soon"))
COMPLETED[101] = true
ev:_OnEvent("QUEST_TURNED_IN", 101); Settle()
check("a finished quest leaves the list", not find("Lost Pages"))
COMPLETED[90] = true
ev:_OnEvent("QUEST_TURNED_IN", 90); Settle()
check("earlier quest done: no longer a chain", find("Dyed Flags").quest.earlier == nil)
QuestieLoader = { ImportModule = function(_, m)
  return m == "QuestieCorrections" and { hiddenQuests = { [104] = true, [113] = "HIDE_ON_MAP" } } or { AQWarEffortQuests = {} }
end }
ns.Scan(); Settle()
check("quests Questie knows aren't in the game are left out", not find("Dyed Flags") and find("Class Errand") ~= nil)
QuestieLoader = {}
ns.Scan(); Settle()
check("Questie changing its insides breaks nothing", find("Dyed Flags") ~= nil)
RACE, CLASS = 95, 1
ns.Scan(); Settle()
check("race masks past 32 bits don't crash or match", find("Warriors") ~= nil and not find("Horde Only"))
check("money", ns.Money(12345) == "1g 23s" and ns.Money(50) == "50c" and ns.Money(20000) == "2g")

local off
IdiotSuiteButton = { SayOff = function(n) off = n end }
ns.TurnOnShopping(false)
SlashCmdList.IDIOTPREP("")
check("shopping lists turned off: the command only says so", off == "Shopping lists by zone", off)
ns.TurnOnShopping(true); off = nil
check("and back on", pcall(SlashCmdList.IDIOTPREP, "") and off == nil)

do                                                         -- what the leveling guide says to buy
  IdiotPrepDB.instantOnly, IdiotPrepDB.chains, IdiotPrepDB.skipVendor, IdiotPrepDB.off = false, true, true, {}
  BAGS, BANK = {}, {}
  ns.Scan(); Settle(); ns.Notify(); Settle()
  local buy = ns.ToBuy(33)
  local names = {}
  for _, m in ipairs(buy and buy.items or {}) do names[m.name] = m end
  check("the guide hears what a zone needs, also from vendors", names["Red Dye"] and names["Red Dye"].vendor and names["Silk Cloth"] and buy.quests > 1)
  check("and nothing for a zone without such quests", ns.ToBuy(4242) == nil)
  ns.win:Hide()
  ns.OpenShopping(33)
  check("its button opens the list at that zone", ns.win:IsShown() and ns.win.current.id == 33)
  IdiotPrepDB.shopping = false
  check("no hints with the list switched off", ns.ToBuy(33) == nil)
end
io.write(fails == 0 and "ALL PASS\n" or (fails .. " FAILED\n"))
os.exit(fails == 0 and 0 or 1)
