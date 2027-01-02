-- Leveling guide: important quests and dungeon quests (texlua / Lua 5.3)
local T = dofile("addon-tests/leveling/world.lua")
local check, Q = T.check, T.Quest
local function Now() end
T.names[500] = "Deep Hole"
T.dungeons = { [500] = { "Deep Hole", nil, 0, { { 40, 50, 50 } } } }
for id = 1, 6 do Q(id, 10) end
Q(21, 40)
Q(22, 40, { level = 3, need = 1 })                                      -- long too low, but the way to the dungeon
Q(23, 40, { level = 20, need = 15, after = 22, set = { zoneOrSort = 500 } })
T.npcs[1023].zone, T.npcs[1023].inside = 500, true
Q(24, 40, { level = 20, need = 15, set = { zoneOrSort = 500 } })        -- given inside
T.npcs[24].zone, T.npcs[24].inside, T.npcs[1024].zone, T.npcs[1024].inside = 500, true, 500, true
Q(31, 40, { set = { zoneOrSort = -141 } })                              -- class quests, the second after the first
Q(32, 40, { after = 31, need = 12, set = { zoneOrSort = -141 } })
Q(33, 10, { need = 40, level = 40, set = { objectivesText = { "Complete this quest to choose your first mount." } } })
Q(5505, 10, { need = 55, level = 60, reward = 777 })
Q(80001, 10, { set = { zoneOrSort = -141, } })
T.lib.Item.name = function(id) return "Item " .. id end
C_Item.GetItemNameByID = function() end
T.lib.Item.class = function(id) return id == 777 and 13 or 2 end
local db = T.lib.Support.Get
T.lib.Support.Get = function(what) local out = db(what); if what == "QuestXP" then out.db[80001] = nil end; return out end

local ns = T.Load()
ns.Library()
local O, G = ns.Goals, ns.Guide
local function Ids(list, f) local out = {}; for i, t in ipairs(list) do out[i] = (f and t.q or t).id end; return table.concat(out, " ") end
G.Replan()
T.Settle()
local plan = G.plan
local goals = plan.goals
check("the quests are gone through after the route", goals ~= nil)
check("of a chain of class quests the last one is listed", Ids(goals.class, true) == "32", Ids(goals.class, true))
check("another season's quest isn't", not Ids(goals.class, true):find("80001"))
check("the mount and the key are found", Ids(goals.mount, true) == "33" and Ids(goals.key, true) == "5505")
check("a dungeon has its quests, also those given inside", #goals.dungeons == 1 and Ids(goals.dungeons[1].quests) == "23 24", goals.dungeons[1] and Ids(goals.dungeons[1].quests))
check("what's open now is suggested", Ids(O.First(plan), true) == "32", Ids(O.First(plan), true))
check("the quests of the chain are marked for the route", plan.quests[31].must == "class" and plan.quests[32].must == "class" and not plan.quests[1].must)
check("the leveling route stays the first choice", G.Choice() == nil and not plan.stays[1].goal)
local tip = T.Box(G.Target())
check("the box says what is open, and what the way there teaches", tip:find("Open to you: Quest 32 %(class quest: teaches Spell1066%)"), tip)   -- 31 is Aquatic Form's
local function Target(id) for _, k in ipairs({ "class", "mount", "key" }) do for _, t in ipairs(plan.goals[k]) do if t.q.id == id then return t end end end end
local function What(id) plan.gives = nil; return O.What(plan, Target(id)) end
check("a mount quest says it's for riding", What(33) == "riding skill for your first mount", What(33))
check("a key names itself and what it opens", What(5505) == "gives Item 777, opens Scholomance", What(5505))
check("a step says what it teaches or leads to", O.About(plan, plan.quests[31]) == "teaches Spell1066" and G.Tag({ tag = "class", q = plan.quests[31] }, {}):find("teaches Spell1066"))
IsPlayerSpell = function(id) return id == 1066 end
check("a spell the character has isn't named", What(32) == "class quest", What(32))
C_QuestInfoSystem = { GetQuestRewardSpells = function(id) return id == 32 and { 900, 901 } or {} end,
  GetQuestRewardSpellInfo = function(_, s) return { name = "Holy " .. s, isSpellLearned = s == 900, isTradeskill = false, hideSpellLearnText = false } end }
GetNumQuestLogRewards = function(id) return id == 32 and 1 or 0 end
GetQuestLogRewardInfo = function() return "Old Belt" end
check("what the game says comes first", What(32) == "class quest: teaches Holy 900, gives Old Belt", What(32))
plan.gives = nil
check("and a step to it says so", O.About(plan, plan.quests[31]) == "leads to Holy 900", O.About(plan, plan.quests[31]))
C_QuestInfoSystem.GetQuestRewardSpells = function() error("secret") end
check("the game refusing to say it doesn't hurt", What(5505):find("^gives"))
IsPlayerSpell, C_QuestInfoSystem, GetNumQuestLogRewards, GetQuestLogRewardInfo, plan.gives = nil, nil, nil, nil, nil

-- the way to an important quest
local function Way(stay)
  local out = {}
  for _, stop in ipairs(stay.stops) do
    for _, k in ipairs({ "finish", "start", "work" }) do for _, a in ipairs(stop[k]) do out[#out + 1] = ({ finish = "-", start = "+", work = "*" })[k] .. a.q.id end end
  end
  return table.concat(out, " ")
end
G.Choose("important", 32)
T.Settle()
local stay = G.plan.stays[1]
check("one quest: all before it, in order", stay.goal and Way(stay) == "+31 *31 -31 +32 *32 -32", Way(stay))
check("the box is about that quest", stay.goal.name == "Quest 32" and not T.Box(G.Target()):find("Open to you"))
T.log[31] = true
G.Update() T.Settle()
check("a quest that was taken isn't taken again", Way(G.plan.stays[1]) == "*31 -31 +32 *32 -32", Way(G.plan.stays[1]))
T.log[31], T.done[31] = nil, true
G.Update() T.Settle()
check("and it goes on with the next one", Way(G.plan.stays[1]) == "+32 *32 -32", Way(G.plan.stays[1]))
G.Skip() T.Settle()
check("a skipped quest is said to be skipped", #G.plan.stays[1].stops == 0 and O.State(G.plan, G.plan.stays[1], G.plan.quests[32]) == "you skipped it")
G.Unskip() T.Settle()
check("and can be brought back", Way(G.plan.stays[1]) == "+32 *32 -32")

-- the mount is for later
G.Choose("important", 33) T.Settle()
local text = O.State(G.plan, G.plan.stays[1], O.Goal(G.plan, G.Choice()).quests[1])
check("one for a higher level says from when", #G.plan.stays[1].stops == 0 and text == "from level 40", text)

-- a dungeon, at the highest level: every quest is far too low for the leveling route
G.Choose("dungeon")
T.Settle()
check("without a dungeon the leveling route goes on", G.Choice().show == "dungeon" and not G.plan.stays[1].goal)
T.me.level = 60
G.Choose("dungeon", 500)
T.Settle()
stay = G.plan.stays[1]
check("a dungeon: what comes before its quests first, then inside, then out again", Way(stay):find("^%+22 %*22 %-22 %+23 %+24 ") and Way(stay):find("%-23"), Way(stay))
local inside = false
for _, s in ipairs(stay.stops) do inside = inside or s.inside and s.inside.name == "Deep Hole" end
check("it says what is inside", inside)
local out, back = false, false
for _, s in ipairs(stay.stops) do back = back or out and s.inside ~= nil; out = out or inside and not s.inside and #s.finish > 0 and s.finish[1].q.id == 23 end
check("and all of it before going out again", not back)
ns.GuideCommand("guide")
T.Settle()
local win = IdiotLevelingGuide
local function Text(list) local out = {}; for _, r in ipairs(list.rows) do if r.shown then out[#out + 1] = r.line.text .. (r.line.side and " | " .. r.line.side or "") end end; return table.concat(out, "\n") end
local detail = Text(win.rightWell.list)
check("each dungeon quest says who gives it, where, and what comes first", detail:find("Quest 23\n[^\n]*from Giver 23, Westhill %(%d+, %d+%)|r\n[^\n]*Do first:|r [^\n]*Quest 22"), detail)
check("also one that is given inside", detail:find("Quest 24\n[^\n]*from Giver 24, inside Deep Hole"), detail)
ns.GuideCommand("guide")
T.done[22] = true
T.log[23] = true
G.Update() T.Settle()
check("the box names the dungeon", T.Box(G.Target()):find("Inside Deep Hole"), T.Box(G.Target()))

-- the window
ns.GuideCommand("guide")
T.Settle()
check("the list has the dungeons and how far they are", Text(win.leftWell.list):find("Deep Hole\n.*0 of 2 quests done"), Text(win.leftWell.list))
check("the button says what the route is for", win.mode.text == "Dungeon quests" and win.back.shown, win.mode.text)
local row
for _, r in ipairs(win.rightWell.list.rows) do if r.shown and r.line.text:find("Quest 24\n") then row = r.line end end
row.click()
check("a click on a quest points the arrow at who gives it", G.Target().start[1] and G.Target().start[1].q.id == 24)
check("the way is shown", Text(win.rightWell.list):find("The way there"))
win.mode.scripts.OnClick(win.mode) T.Settle()                           -- no menu in this client: the next one
check("then all quests: nothing left at the highest level", win.mode.text == "All quests, for leveling" and win.empty.text:find("highest level"))
T.me.level = 14
win.mode.scripts.OnClick(win.mode) T.Settle()
check("then the important ones, everything that can be done", win.mode.text == "Important quests" and G.Choice().key == "all")
local left = Text(win.leftWell.list)
check("by kind, with what a key opens", left:find("Class quests") and left:find("Mounts") and left:find("opens Scholomance") and left:find("from level 40"), left)
win.back.scripts.OnClick() T.Settle()
check("back to leveling, with those first at the top and what they give", G.Choice() == nil and Text(win.leftWell.list):find("^Do these first\nQuest 32\n[^\n]*class quest"), Text(win.leftWell.list))
win.leftWell.list.rows[2].line.click() T.Settle()
check("a click on it goes there", G.Choice().key == 32 and G.plan.stays[1].goal.name == "Quest 32")
check("its page says what you get", Text(win.rightWell.list):find("What you get"), Text(win.rightWell.list))
MenuUtil = { CreateContextMenu = function(_, make) local list = {}; T.menu = list
  make(nil, { CreateRadio = function(_, text, is, set) list[#list + 1] = { text = text, is = is, set = set } end }) end }
win.mode.scripts.OnClick(win.mode)
check("the menu has the three and marks the chosen one", #T.menu == 3 and T.menu[2].is() and not T.menu[1].is())
T.menu[1].set() T.Settle()
check("and picks one", G.Choice() == nil)

-- a quest that starts with an item a mob in the dungeon drops
T.done[22], T.log[23] = nil, nil
Q(25, 40, { level = 20, need = 15, set = { startedBy = { nil, nil, { 700 } }, zoneOrSort = 500 } })
T.npcs[1025].zone, T.npcs[1025].inside = 500, true
T.lib.Item.name = function() return "Old Note" end
T.lib.Item.npcDrops = function(id) return id == 700 and { 1025 } or nil end
T.lib.Item.objectDrops = function() end
G.base = nil
T.me.level = 60
G.Choose("dungeon", 500) T.Settle()
local q25
for _, q in ipairs(G.plan.stays[1].goal.quests) do if q.id == 25 then q25 = q end end
check("a quest from an item says who drops it, and where", q25 and O.Where(q25) == "starts with the Old Note, dropped by Beast 25, inside Deep Hole", q25 and O.Where(q25))
T.me.level = 14

-- reputation: known from QuestieDB, or noticed at the giver
do
  local standing = { [576] = 900 }
  C_Reputation.GetFactionDataByID = function(id) return standing[id] and { name = "Timbermaw Hold", currentStanding = standing[id] } end
  T.lib.Enum.factionIDs = { GELKIS_CLAN_CENTAUR = 92 }
  Q(41, 10, { set = { requiredMinRep = { 576, 3000 } } })
  Q(42, 10, { set = { requiredMinRep = { 576, 3000 } } })
  Q(43, 10, { set = { requiredMinRep = { 92, 3000 } } })
  Q(44, 10, { set = { requiredMaxRep = { 576, 500 } } })
  Q(45, 40, { level = 20, need = 12, set = { zoneOrSort = 500, requiredMinRep = { 576, 9000 } } })
  T.npcs[1045].zone, T.npcs[1045].inside = 500, true
  Q(46, 40, { level = 20, need = 12, after = 45, set = { zoneOrSort = 500 } })
  T.npcs[1046].zone, T.npcs[1046].inside = 500, true
  G.Mine().goal, G.base = nil, nil
  G.Replan() T.Settle()
  check("quests without the reputation aren't in the route", not G.plan.quests[41] and not G.plan.quests[43] and not G.plan.quests[44])
  local said = {}
  for _, l in ipairs(G.LeftOut(G.plan, { zone = 10, stops = {}, to = 14 })) do said[#said + 1] = l[1] .. ": " .. table.concat(l[2], ", ") end
  said = table.concat(said, "\n")
  check("the zone says which reputation is missing, and how much", said:find("Need Friendly with Timbermaw Hold (2,100 to go): Quest 41, Quest 42", 1, true)
    and said:find("Need Friendly with Gelkis Clan Centaur (3,000 to go): Quest 43", 1, true) and not said:find("Quest 44"), said)
  G.Choose("dungeon", 500) T.Settle()
  local plan, stay = G.plan, G.plan.stays[1]
  local by = {}
  for _, q in ipairs(stay.goal.quests) do by[q.id] = O.State(plan, stay, q) end
  check("a dungeon quest says it too", by[45] == "needs Honored with Timbermaw Hold (8,100 to go)", by[45])
  check("and one that comes after it", by[46] == "\"Quest 45\" comes first and needs Honored with Timbermaw Hold (8,100 to go)", by[46])
  check("the way leaves both out", not (" " .. Way(stay) .. " "):find("%+45") and not Way(stay):find("%+46"), Way(stay))
  standing[576] = 1200
  T.Fire("UPDATE_FACTION") T.Settle()
  check("a bit more reputation changes nothing", G.plan == plan)
  standing[576] = 3000
  T.Fire("UPDATE_FACTION") T.Settle()
  check("enough of it opens the quests", G.plan ~= plan and G.plan.quests[41] and T.said:find("opened 2 quests"), T.said)
  G.Mine().goal = nil
  G.Replan() T.Settle()

  local first
  for _, stop in ipairs(G.plan.stays[1].stops) do first = first or stop.start[1] and stop.start[1].q end
  UnitGUID = function(u) return u == "npc" and "Creature-0-1-1-1-" .. first.id .. "-0000000001" or "Player-1-1" end
  local offered = { { questID = first.id } }
  C_GossipInfo = { GetAvailableQuests = function() return offered end, GetActiveQuests = function() return {} end }
  local function Routed(id) for _, stop in ipairs(G.plan.stays[1].stops) do for _, a in ipairs(stop.start) do if a.q.id == id then return true end end end return false end
  T.Fire("GOSSIP_SHOW") T.Settle()
  check("a quest that is offered stays", Routed(first.id))
  offered = {}
  T.Fire("GOSSIP_SHOW") T.Settle()
  check("one the giver doesn't offer is left out, and it says so", not Routed(first.id) and T.said:find(first.name .. " isn't offered to you here yet", 1, true), T.said)
  offered = { { questID = first.id } }
  T.Fire("GOSSIP_SHOW") T.Settle()
  check("it's back as soon as it is offered", Routed(first.id))
  UnitGUID, C_GossipInfo = function() return "Player-1-1" end, nil
  for id = 41, 46 do T.quests[id] = nil end
end

-- after an update that only had a /reload, the new file isn't there: all as before
ns.Goals, G.plan = nil, nil
G.Mine().goal = { show = "important", key = "all" }
G.base = nil
G.Replan() T.Settle()
ns.GuideRefresh()
check("without the new file the guide is as it was", G.plan.stays[1] and not G.plan.stays[1].goal and not win.mode.shown)
T.End()
