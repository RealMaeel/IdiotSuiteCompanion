-- Where a quest's items come from (Sources.lua), in the small made-up world of world.lua.
local T = dofile("addon-tests/leveling/world.lua")
local check = T.check
T.names[50] = "The Old Mine"
InCombatLockdown = function() return false end
IdiotSuiteButton = IdiotSuiteButton or {}

-- who sells, drops, holds and gives what
local ITEMS = {
  [700] = { name = "Oak Plank", mobs = { 1600 } },
  [701] = { name = "Silver Ingot", things = { 90 } },
  [702] = { name = "Clean Gem", quests = { 61 } },
  [703] = { name = "Smith's Notes" },
  [704] = { name = "Bronze Bar" },
  [705] = { name = "Strange Cog" },
  [706] = { name = "Dull Gem", mobs = { 1601, 1602 } },
  [707] = { name = "Thread", shops = { 60 } },
  [708] = { name = "Big Shard" },
  [14344] = { name = "Bright Shard" },
}
local I, bags, bank = T.lib.Item, {}, {}
I.name = function(id) return ITEMS[id] and ITEMS[id].name end
I.npcDrops = function(id) return ITEMS[id] and ITEMS[id].mobs end
I.objectDrops = function(id) return ITEMS[id] and ITEMS[id].things end
I.itemDrops = function(id) return ITEMS[id] and ITEMS[id].boxes end
I.vendors = function(id) return ITEMS[id] and ITEMS[id].shops end
I.questRewards = function(id) return ITEMS[id] and ITEMS[id].quests end
T.lib.Npc.factionID = function() return 1 end
T.lib.Object = { name = function(id) return id == 90 and "Silver Ingot" or nil end, spawns = function(id) return id == 90 and { [50] = { { -1, -1 } } } or {} end }
C_Item.GetItemNameByID = function() end
C_Item.GetItemCount = function(id, all) return (bags[id] or 0) + (all and bank[id] or 0) end
T.lib.Quest.extraObjectives, T.lib.Quest.requiredSourceItems = function() end, function() end
C_QuestLog.RequestLoadQuestByID = function() end
GetRealZoneText = function() return T.here or "Darkwood" end

local function Items(...) local o = {}; for _, e in ipairs({ ... }) do o[#o + 1] = type(e) == "table" and e or { e } end; return { nil, nil, o } end
T.Quest(60, 10, { set = { name = "A Fine Blade", objectives = Items({ 703, nil, 5 }, 700, 701, 702), objectivesText = { "Bring 2 Oak Plank and the rest to the smith." } } })
T.Quest(61, 40, { set = { name = "The Gem", objectives = Items(706), parentQuest = 60 } })
T.Quest(62, 10, { set = { name = "Odds and Ends", objectives = Items(704, 705, 707, 14344) } })
for id = 1, 6 do T.Quest(id, 10) end
T.npcs[1600] = { name = "Woodcarver", zone = 50, at = { 0, 0 }, inside = true }
T.npcs[1601] = { name = "Lake Witch", zone = 40, all = { { 10, 10 }, { 12, 12 } } }
T.npcs[1602] = { name = "Friendly Guard", zone = 40, at = { 30, 30 }, friend = "AH" }
T.npcs[60].name = "Smith Arn"
C_QuestLog.GetNumQuestLogEntries = function() local n = 0; for _ in pairs(T.log) do n = n + 1 end return n end
C_QuestLog.GetInfo = function(i) local k = {}; for id in pairs(T.log) do k[#k + 1] = id end; table.sort(k); return { questID = k[i], title = T.quests[k[i]].name } end
C_QuestLog.GetQuestObjectives = function() return {} end

-- the game's own tooltips
local hooks, tip = {}, {}
EventRegistry = { RegisterCallback = function(_, e, fn, owner) hooks[e] = function(...) fn(owner, ...) end end }
GameTooltip.AddLine = function(_, t) tip[#tip + 1] = t end
Enum = { TooltipDataType = { Item = 1 } }
local onItem
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) onItem = fn end }

local ns = T.Load()
ns.Plain = function(v) return v end
ns.Tradable = function(id) return id == 705 end
local S = ns.Sources
local function Plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Text(quest) local o = {}; for _, l in ipairs(S.Lines(quest)) do o[#o + 1] = Plain(l.text); for _, m in ipairs(l.more) do o[#o + 1] = "  " .. Plain(m) end end return table.concat(o, "\n") end
local function Has(text, want) return text:find(want, 1, true) ~= nil end

T.log[60] = true
local t = Text(60)
check("a mob inside a dungeon, and how many", Has(t, "Oak Plank 0/2: dropped by Woodcarver inside The Old Mine"), t)
check("something that lies there", Has(t, "Silver Ingot: lies there to pick up inside The Old Mine"))
check("another quest's reward, and who gives that one", Has(t, 'Clean Gem: reward of the quest "The Gem", from Giver 61 in Westhill'))
check("what that quest takes, but not from your own side", Has(t, "It takes Dull Gem: dropped by Lake Witch in Westhill") and not Has(t, "Friendly Guard"))
check("not in the data: says so, and who to ask", Has(t, "Smith's Notes: not in the quest data. It's probably given by Smith Arn in Darkwood"))

IdiotSuiteButton.makers = function(item) if item == 704 then return { names = { "Pim Vale" }, maybe = {}, line = "Mining", skill = 65 } end end
S.Forget(true)
T.log[62] = true
t = Text(62)
check("who of yours can make it", Has(t, "Bronze Bar: Pim Vale can make it (Mining)"), t)
check("honest when nothing is known", Has(t, "Strange Cog: where it comes from isn't known yet. It can be traded, so look on the auction house"))
check("a vendor", Has(t, "Thread: sold by Smith Arn in Darkwood ("))
check("disenchanting", Has(t, "Bright Shard: from disenchanting"))
IdiotSuiteButton.makers = function() return { names = {}, maybe = {}, line = "Mining", skill = 65 } end
S.Forget()
check("or which profession", Has(Text(62), "Bronze Bar: made with Mining 65"))
IdiotSuiteButton.makers = function() error("old version") end
S.Forget()
check("an error there is no error here", Has(Text(62), "Bronze Bar: where it comes from isn't known yet"))

bags[700] = 2
bank[701] = 1
t = Text(60)
check("what you have is left out", not Has(t, "Oak Plank"))
check("what is in the bank says so", Has(t, "Silver Ingot: in your bank"))
bags[700], bank[701] = 1, nil
check("it counts along", Has(Text(60), "Oak Plank 1/2"))

-- tooltips
hooks["QuestMapLogTitleButton.OnEnter"]({}, 60)
check("the quest log's tooltip says it", Has(table.concat(tip, "\n"), "Where to get it") and Has(table.concat(tip, "\n"), "Woodcarver"))
tip = {}
hooks["QuestMapLogTitleButton.OnEnter"]({}, 61)
check("only for quests in the log", #tip == 0)
hooks["OnQuestBlockHeader.OnEnter"]({}, 60, false)
check("the tracker's too, with the quest's name", tip[1] == "A Fine Blade" and Has(table.concat(tip, "\n"), "The Old Mine"), tip[1])
tip = {}
S.Forget(true)
local _, late = S.Log()
check("looked up one at a time", late == 60)
S.Warm() T.Settle()
_, late = S.Log()
check("until all are", late == nil and #S.Log() == 2)
onItem(GameTooltip, { id = 700 })
check("on the item itself", Has(table.concat(tip, "\n"), "For A Fine Blade") and Has(table.concat(tip, "\n"), "Woodcarver"), table.concat(tip, " "))
tip = {}
onItem(GameTooltip, { id = 999 })
check("not on others", #tip == 0)

-- the next-stop box
T.here = "The Old Mine"
local here = table.concat(S.Here({}), "\n")
check("where you are, for other quests", Has(here, "Oak Plank") and Has(here, "for A Fine Blade") and not Has(here, "Clean Gem"), Plain(here))
check("not what the route does already", not Has(table.concat(S.Here({ [60] = true }), "\n"), "Oak Plank"))
T.here = "Elsewhere"
check("nothing elsewhere", #S.Here({}) == 0)
C_SuperTrack = { GetSuperTrackedQuestID = function() return 60 end }
here = S.Here({})
check("the quest you follow says all it misses", Has(here[1], "A Fine Blade") and #here == 5, #here)
C_SuperTrack = nil

-- learning
T.here = "Darkwood"
S.Warm(S.Look) T.Settle()
UnitGUID = function(u) return u == "npc" and "Creature-0-1-1-1-60-0000000001" or "Player-1-1" end
UnitName = function(u) return u == "npc" and "Smith Arn" or "Testy" end
T.Fire("GOSSIP_SHOW")
bags[703] = 1
S.Look()
bags[703] = nil
check("given while talking: remembered", Has(Text(60), "Smith's Notes: given by Smith Arn in Darkwood (you got it there before)"), Text(60))
T.Fire("MAIL_SHOW")
bags[705] = 1
S.Warm(S.Look) T.Settle()
check("out of the mail: not", not IdiotPrepDB.found[705])
GetNumLootItems = function() return 1 end
GetLootSlotLink = function() return "|Hitem:705::|h[Strange Cog]|h" end
GetLootSourceInfo = function() return "Creature-0-1-1-1-1601-0000000002" end
bags[705] = nil
S.Warm(S.Look) T.Settle()
T.Fire("LOOT_OPENED")
bags[705] = 1
S.Look()
bags[705] = nil
check("looted: remembered with who had it", Has(Text(62), "Strange Cog: dropped by Lake Witch in Darkwood"), Text(62))

-- the guide's window and box
local G = ns.Guide
IdiotPrepDB.guide = true
T.Fire("PLAYER_LOGIN") T.Settle()
G.Replan() T.Settle()
ns.GuideCommand("guide") T.Settle()
local stay = G.plan and G.plan.stays[1]
check("the box works with it", stay and stay.stops[1] and type(G.BoxLines(stay.stops[1], stay)) == "table")
local seen = false
for _, r in ipairs(IdiotLevelingGuide.rightWell.list.rows or {}) do if r.line and Has(r.line.text or "", "A Fine Blade needs") then seen = true end end
check("the window lists it", seen)
T.End()
