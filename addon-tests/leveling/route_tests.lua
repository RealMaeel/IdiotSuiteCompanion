-- Leveling guide: the route calculation and the talents (texlua / Lua 5.3)
local T = dofile("addon-tests/leveling/world.lua")
local check, Q = T.check, T.Quest
local function Now() end
local function Plan(first, force)
  local ns = T.Load()
  ns.Library()
  local plan = ns.Route.Gather(T.lib, Now)
  return ns.Route.Plan(plan, Now, first, force), ns
end
local function Has(stay, id, kind)
  for i, stop in ipairs(stay.stops) do for _, a in ipairs(stop[kind]) do if a.q.id == id then return i end end end
end

for id = 1, 8 do Q(id, 10) end
for id = 21, 24 do Q(id, 40) end
Q(9, 10, { after = 1 })
Q(10, 10, { rank = 1 })                        -- elite mob
Q(11, 10, { inside = true })                   -- in a dungeon
Q(12, 10, { need = 30, level = 32 })
Q(13, 10, { level = 3 })
Q(14, 10, { reward = 501 })
local plan, ns = Plan()
local stay = plan.stays[1]
check("the zone with more to do comes first", stay.zone == 10, stay.zone)
check("the other zone comes after it", plan.stays[2].zone == 40)
check("a quest is taken, done and handed in, in that order", Has(stay, 2, "start") <= Has(stay, 2, "work") and Has(stay, 2, "work") <= Has(stay, 2, "finish"))
check("a follow-up comes after the quest before it", Has(stay, 9, "start") >= Has(stay, 1, "finish"))
check("no elite, dungeon, far too high or gray quests", not (Has(stay, 10, "start") or Has(stay, 11, "start") or Has(stay, 12, "start") or Has(stay, 13, "start")))
local function Ids(list) local out = {}; for i, q in ipairs(list or {}) do out[i] = q.id end; return table.concat(out, " ") end
local left = ns.Route.LeftOut(plan, stay)
check("those for a group are listed apart", Ids(left.group) == "10 11", Ids(left.group))
check("those that are too low too, and nothing that is in the route", Ids(left.low) == "13" and not left.after and not left.slow and not left.away, Ids(left.low))
check("levels and time add up", stay.from == 14 and stay.to > 14 and stay.secs > 600 and stay.quests == 10, stay.quests)
check("an upgrade is noticed", #stay.rewards == 1 and stay.rewards[1].item == 501 and stay.gain > 0)
check("a zone within reach can be put first", Plan(40).stays[1].zone == 40)

-- a much worse zone
for id = 22, 24 do T.quests[id] = nil end
T.quests[21].xp = 100
Q(22, 40, { xp = 100 })
check("a zone far below the best isn't gone on with", Plan(40).stays[1].zone == 10)
check("except when the player wants it", Plan(40, true).stays[1].zone == 40)

-- by where the character stands: Westhill is entered from Darkwood's side, its town is at the far end
do
  local keep = T.quests
  T.quests = {}
  for id = 61, 64 do Q(id, 40); T.npcs[id].at, T.npcs[id + 1000].at = { 85, 50 }, { 88, 55 } end
  Q(65, 40); T.npcs[65].at, T.npcs[1065].at = { 12, 50 }, { 14, 52 }
  Q(66, 40, { need = 16 }); Q(67, 40); Q(68, 40); T.npcs[68].zone = 10
  T.me.x = 0.95
  local p, n = Plan()
  local s = p.stays[1]
  check("coming on foot, the quest at the border comes before the town", s.zone == 40 and Has(s, 65, "start") == 1 and Has(s, 61, "start") > 1)
  check("the trip there isn't counted twice", s.stops[1].walk == 0 and s.travel > 0)
  local out = n.Route.LeftOut(p, s)
  check("what is left out has its reason", Ids(out.later) == "66" and out.later[1].fromLevel == 16 and not out.slow, Ids(out.later))
  n.Route.GrindRate = function() return 1e6 end
  check("also those that take longer than they're worth", Ids(n.Route.LeftOut(p, { zone = 40, stops = {}, to = 14 }).slow):find("67"))
  T.me.map, T.me.x = 2, 0.85
  s = Plan().stays[1]
  check("in the town already, the town comes first", Has(s, 61, "start") == 1)
  local at = n.Route.Start(p)
  at.pos.x = at.pos.x + 9000
  n.Route.Arrive(at, 40)
  check("from far away it starts where most is to do", at.pos == nil and at.arriving)
  T.me.map, T.me.x, T.quests = 1, 0.5, keep
end

-- escorts, errands to another zone, and quests that start from an item
do
  local keep = T.quests
  T.quests = {}
  for id = 71, 73 do Q(id, 10) end
  Q(74, 10, { set = { objectives = {}, specialFlags = 2, objectivesText = { "Escort Bob through the wolves." }, triggerEnd = { "Bob is safe", { [10] = { { 50, 50 } } } } } })
  Q(75, 10, { set = { objectives = {}, specialFlags = 3 } })
  Q(76, 10, { set = { objectives = {}, objectivesText = { "Talk to Giver 77." }, finishedBy = { { 77 } }, xp = 40 } })
  Q(77, 40)
  T.npcs[76].at = T.npcs[71].at
  Q(78, 10, { set = { startedBy = { [3] = { 900 } } } })
  Q(79, 10, { set = { objectives = {}, objectivesText = { "This quest is no longer available within the game." } } })
  Q(80, 10, { set = { objectives = {}, objectivesText = { "Speak with Giver 80." }, xp = 5 } })
  Q(81, 10, { set = { objectives = {}, objectivesText = { "Fight." }, specialFlags = 2 } })
  Q(82, 10, { set = { objectives = { { { 1071 } } }, objectivesText = { "Punish 5 guards." } } })
  local p, n = Plan(10, true)
  local s = p.stays[1]
  check("an escort is part of the route", Has(s, 74, "start") and Has(s, 74, "work") and Has(s, 74, "finish") and p.quests[74].work[1].each > 100)
  check("a repeatable quest isn't", not Has(s, 75, "start"))
  local at = Has(s, 76, "start")
  local a
  for _, x in ipairs(at and s.stops[at].start or {}) do if x.q.id == 76 then a = x end end
  check("an errand to another zone is taken along where you are anyway", at == Has(s, 71, "start") and a.to == 40)
  check("and handed in there", p.stays[2] and p.stays[2].zone == 40 and Has(p.stays[2], 76, "finish"))
  check("a quest no longer in the game isn't listed", not p.quests[79])
  check("talking to someone is never too slow", Has(s, 80, "finish"))
  check("nor is what the data can't describe left out", Has(s, 81, "finish"))
  check("the only number in the text is the count", p.quests[82].work[1].count == 5, p.quests[82].work[1].count)
  check("one that starts from an item is listed", Ids(n.Route.LeftOut(p, s).item) == "78")
  T.log[71], T.quests[71].finishedBy = true, { { 77 } }
  s = Plan(10, true).stays[1]
  check("one in the log is worked on here, though it's handed in elsewhere", Has(s, 71, "work") and not Has(s, 71, "finish"))
  T.log[71], T.quests = nil, keep
end

-- what is already done or in the log
T.done[2], T.log[3], T.progress[3], T.log[4], T.progress[4] = true, true, 1, true, 0.5
plan = Plan()
stay = plan.stays[1]
check("a done quest isn't offered", not Has(stay, 2, "start"))
check("a finished one in the log is only handed in", not Has(stay, 3, "start") and not Has(stay, 3, "work") and Has(stay, 3, "finish"))
check("half done is half the kills", math.abs(plan.quests[4].work[1].left - 0.5) < 0.01)

-- mobs that are bad for the character
T.me.class, T.me.id = "MAGE", 8
Q(5, 10, { mob = "Fire Elemental" })
stay = Plan().stays[1]
check("a fire mage is warned about fire mobs", stay.badSecs > 0 and stay.warnings[1005] and stay.warnings[1005].why == "may resist")
IdiotCheckMobStats = { Learn = { Tally = function(id, school) return id == 1006 and school == "fire" and { n = 10, i = 9, r = 0, p = 0 } or { n = 0 } end } }
stay = Plan().stays[1]
check("what the character's own fights showed counts", stay.warnings[1006] and stay.warnings[1006].why == "immune")
IdiotCheckMobStats = nil

-- a chain that goes to another zone and back, and a log that isn't as the guide would have it
do
  local keep = { T.quests, T.done, T.log, T.progress, T.me.map, T.me.x, T.me.y, T.me.level }
  T.quests, T.done, T.log, T.progress = {}, {}, {}, {}
  T.me.map, T.me.x, T.me.y, T.me.level = 1, 0.5, 0.5, 14
  for id = 1, 8 do Q(id, 10) end
  local function Who(id, zone, x, y) T.npcs[id] = { name = "Person " .. id, zone = zone, at = { x, y }, friend = "AH" } end
  Who(301, 10, 50, 52) Who(302, 40, 50, 50) Who(303, 40, 51, 50) Who(310, 10, 50, 51) Who(311, 40, 51, 51)
  local function Talk(id, from, to, after) Q(id, 10, { after = after, set = { objectives = {}, objectivesText = { "Talk." }, startedBy = { { from } }, finishedBy = { { to } } } }) end
  Talk(90, 301, 302) Talk(91, 302, 303, 90) Talk(92, 303, 301, 91)
  T.log[90] = true
  local plan, ns = Plan(10, true)
  local first = plan.stays[1]
  check("a quest that is ready elsewhere is a trip of its own", first.zone == 10 and first.stops[1].trip and first.stops[1].zone == 40)
  check("with what follows there, and the way back", Has(first, 91, "finish") and Has(first, 92, "start") and Has(first, 92, "finish") and not first.stops[Has(first, 92, "finish")].trip)
  T.me.map, T.done[90], T.done[91], T.log[90] = 2, true, true, nil
  first = Plan(10, true).stays[1]
  check("standing there, the quest that leads back is next", first.stops[1].trip and Has(first, 92, "start") == 1)
  -- the words in the box, with a flight
  local lib = T.lib
  local flags = { [310] = 8, [311] = 8 }
  lib.Npc.npcFlags, lib.Npc.GetAllIds, lib.Enum.npcFlags = function(id) return flags[id] or 0 end, function() return { 310, 311 } end, { FLIGHT_MASTER = 8 }
  T.me.map, T.done, T.log = 1, {}, { [90] = true }
  local plan2, ns2 = Plan(10, true)
  local G = ns2.Guide
  G.plan = plan2
  first = plan2.stays[1]
  local text = T.Box(first.stops[1], first)
  check("the box says whom to fly with", text:find("Fly to .-: talk to Person 310"), text)
  check("and the arrow goes there first", select(2, G.PinKey(first.stops[1])).id == 310)
  -- not worth the trip: said, not dropped
  T.quests[90].xp, T.quests[91].xp, T.quests[92].xp = 5, 5, 5
  plan2, ns2 = Plan(10, true)
  G = ns2.Guide; G.plan = plan2; first = plan2.stays[1]
  check("one that isn't worth the trip is still named", not first.stops[1].trip and T.Box(first.stops[1], first):find("Hand in later: Quest 90, in ", 1, true))
  check("and listed", Ids(ns2.Route.LeftOut(plan2, first).handin) == "90" or Has(first, 90, "finish"))
  -- done some other way
  Q(95, 10, { rank = 1 })
  T.log, T.progress = { [95] = true }, { [95] = 1 }
  check("a finished group quest is handed in", Has(Plan(10, true).stays[1], 95, "finish"))
  Q(96, 10, { level = 3 })
  T.log, T.progress = { [96] = true }, { [96] = 1 }
  check("so is one that is long too low", Has(Plan(10, true).stays[1], 96, "finish"))
  Q(97, 10); Q(98, 10, { after = 97 }); T.quests[97].nextQuestInChain = 98
  T.log, T.progress = { [97] = true, [98] = true }, { [97] = 1 }
  first = Plan(10, true).stays[1]
  check("a follow-up started early doesn't hide the quest before it", Has(first, 97, "finish") and Has(first, 98, "work"))
  C_QuestLog.IsFailed = function(id) return id == 98 end
  plan2, ns2 = Plan(10, true)
  G = ns2.Guide; G.plan = plan2; first = plan2.stays[1]
  check("a failed quest is said, and not worked on", not Has(first, 98, "work") and T.Box(first.stops[1], first):find("Quest 98 failed: abandon it", 1, true))
  C_QuestLog.IsFailed = nil
  T.log, T.progress = { [95] = true }, {}
  plan2, ns2 = Plan(10, true)
  G = ns2.Guide; G.plan = plan2; first = plan2.stays[1]
  check("a group quest that was taken is in the route", Has(first, 95, "work") and Has(first, 95, "finish"))
  T.log = {}
  plan2, ns2 = Plan(10, true)
  check("one that wasn't isn't", not Has(plan2.stays[1], 95, "start"))
  local giver, mob = plan2.quests[95].start[1], plan2.quests[95].work[1].spots[1]
  local by, way = { zone = 10, c = giver.c, x = giver.x, y = giver.y }, { stops = { { work = { true }, c = mob.c, x = mob.x + 100, y = mob.y } } }
  local also = ns2.Route.Also(plan2, by, way)
  check("but it's named at its giver, when the route goes there anyway", #also == 1 and also[1].id == 95, #also)
  way.stops[1].x = mob.x + 900
  check("not when it doesn't", #ns2.Route.Also(plan2, by, way) == 0)
  way.stops[1].x, by.x = mob.x, giver.x + 900
  check("and not elsewhere", #ns2.Route.Also(plan2, by, way) == 0)
  C_QuestLog.GetMaxNumQuestsCanAccept = function() return 2 end
  T.log = { [97] = true, [95] = true }; T.progress = {}
  plan2, ns2 = Plan(10, true)
  G = ns2.Guide; G.plan = plan2; first = plan2.stays[1]
  check("a full log says what to drop", G.LogTrouble(first)[1] == "Quest log full: drop Quest 95, it takes a group", G.LogTrouble(first)[1])
  C_QuestLog.GetMaxNumQuestsCanAccept = nil
  -- three quests from one place, done in one go
  T.quests, T.done, T.log, T.progress = {}, {}, {}, {}
  for id = 1, 3 do
    Q(id, 10, { set = { startedBy = { { 301 } }, finishedBy = { { 301 } } } })
    T.npcs[id + 1000].at = { 60 + 9 * id, 52 + 6 * id }
  end
  T.log = { [1] = true, [2] = true, [3] = true }
  plan2, ns2 = Plan(10, true)
  first = plan2.stays[1]
  check("work in one area is all done before going back", #first.stops == 4 and #first.stops[4].finish == 3, #first.stops)
  T.progress = { 0.5 }
  local s0 = ns2.Route.Start(plan2)
  ns2.Route.BestStay(plan2, s0, 10, Now)
  check("trying several routes leaves the log as it is", not next(s0.log[1].done) and not next(s0.log[2].done) and s0.log[3] ~= nil)
  -- work close by is put off while a quest that opens a bit further has work in the same place, when that saves a trip
  T.quests, T.done, T.progress, T.log = {}, {}, {}, {}
  Who(501, 10, 40, 50) Who(502, 10, 10, 50) Who(503, 10, 38, 52)
  local function Kill(id, mob, x, y, giver, o) Q(id, 10, o or {}); T.npcs[id + 1000].at = { x, y }; T.quests[id].startedBy, T.quests[id].finishedBy = { { giver } }, { { giver } } end
  Kill(1, 1001, 75, 50, 501)                                             -- far east
  Kill(2, 1002, 25, 50, 501)                                             -- a bit west: opens the next one
  Kill(3, 1003, 76, 51, 501, { after = 2 })                              -- far east again
  T.log = { [1] = true }
  T.me.map, T.me.x, T.me.y = 1, 0.68, 0.5
  plan2, ns2 = Plan(10, true)
  local east = 0
  for _, stop in ipairs(plan2.stays[1].stops) do if #stop.work > 0 and stop.mx > 60 then east = east + 1 end end
  check("one trip to an area, once its follow-up is open too", east == 1 and plan2.stays[1].quests == 3, east)
  -- two turn-ins ready: the closest, whichever way you go
  T.quests, T.done, T.progress = {}, {}, { 1, 1 }
  Who(401, 10, 30, 50) Who(402, 10, 60, 50)
  Q(1, 10, { set = { finishedBy = { { 401 } } } }) Q(2, 10, { set = { finishedBy = { { 402 } } } })
  T.log = { [1] = true, [2] = true }
  T.me.map, T.me.x, T.me.y = 1, 0.35, 0.5
  plan2, ns2 = Plan(10, true)
  local g = ns2.Guide
  g.plan, g.from, g.inside = plan2, ns2.Route.Here(), 10
  local settle, went, last = T.Settle, {}, nil
  for x = 35, 56 do
    T.me.x = x / 100
    g.Follow(); settle()
    local id = g.NextStop().finish[1].q.id
    if id ~= last then went[#went + 1] = id .. "@" .. x; last = id end
  end
  for x = 56, 34, -1 do
    T.me.x = x / 100
    g.Follow(); settle()
    local id = g.NextStop().finish[1].q.id
    if id ~= last then went[#went + 1] = id .. "@" .. x; last = id end
  end
  check("the closest turn-in is next, and it changes once each way", #went == 3 and went[1] == "1@35" and went[2]:find("^2@4[678]") and went[3]:find("^1@4[234]"), table.concat(went, " "))
  -- what kind of work it is
  local function Line(w) local q = { id = 1, name = "Q", work = { w } }; return ns2.Guide.StopLines({ finish = {}, start = {}, work = { { q = q, i = 1, at = {} } } })[1] end
  check("kill, loot, pick up and use read apart",
    Line({ kind = "kill", name = "Wolf", count = 8 }).text == "Kill 8 Wolf" and Line({ kind = "kill", name = "Wolf", itemName = "Heart", count = 3, from = "Wolf or Worg" }).text == "Loot 3 Heart from Wolf or Worg"
    and Line({ kind = "gather", itemName = "Herb", from = "Herb" }).text == "Pick up Herb from the ground" and Line({ kind = "gather", itemName = "Map", from = "Old Crate" }).text == "Pick up Map from Old Crate"
    and Line({ kind = "use", name = "Valve" }).text == "Use Valve")
  check("with an icon each", Line({ kind = "kill", name = "Wolf" }).icon ~= Line({ kind = "kill", name = "Wolf", itemName = "Heart" }).icon)
  lib.Npc.npcFlags, lib.Npc.GetAllIds, lib.Enum.npcFlags = nil, nil, nil
  T.quests, T.done, T.log, T.progress, T.me.map, T.me.x, T.me.y, T.me.level = table.unpack(keep)
end

-- nothing to do
for id in pairs(T.quests) do T.done[id] = true end
plan = Plan()
check("without quests it says to kill mobs", plan.stays[1].grind and #plan.stays == 1 and plan.stays[1].to == 20)

---------------------------------------------------------------- talents: the order must be allowed by the game
for class, c in pairs(ns.CLASSES) do
  for _, key in ipairs(c.order) do
    local spec, trees, name = c[key], ns.TREES[class], class .. " " .. key
    local have, inTree, sum, bad = {}, { 0, 0, 0 }, 0, nil
    for _, step in ipairs(spec.talents) do
      local t = ns.Talents.Find(class, step[1], step[2])
      if not t then bad = "no talent " .. step[2] break end
      for _ = 1, step[3] do
        if inTree[step[1]] < (t[3] - 1) * 5 then bad = bad or step[2] .. " too early (" .. inTree[step[1]] .. " points)" end
        local pre = t[5] and trees[step[1]][t[5]]
        if pre and (have[pre] or 0) < pre[2] then bad = bad or step[2] .. " needs " .. pre[6] end
        have[t] = (have[t] or 0) + 1
        if have[t] > t[2] then bad = bad or step[2] .. " has only " .. t[2] end
        inTree[step[1]], sum = inTree[step[1]] + 1, sum + 1
      end
    end
    check(name .. ": every point can be taken when it's its turn", not bad, bad)
    check(name .. ": 51 points", sum == 51, sum)
    for _, list in ipairs({ spec.before, spec.fight }) do
      for _, e in ipairs(list) do if e["until"] and e["until"] <= e[2] then check(name .. ": no spell ends before it starts", false, e[1]) end end
    end
    if spec.build then
      local out = {}
      for i, tree in ipairs(trees) do
        local s = ""
        for _, t in ipairs(tree) do s = s .. (have[t] or 0) end
        out[i] = s:gsub("0+$", "")
      end
      check(name .. ": ends in the build it names", table.concat(out, "-"):gsub("%-+$", "") == spec.build, table.concat(out, "-"))
    end
    for _, list in ipairs({ spec.before, spec.fight, c.always }) do
      for _, e in ipairs(list) do if type(e[1]) ~= "number" or type(e[2]) ~= "number" or type(e[3]) ~= "string" then check(name .. ": spells are complete", false, e[1]) end end
    end
  end
end
local classes = 0
for class, c in pairs(ns.CLASSES) do
  classes = classes + 1
  for tree = 1, 3 do
    local points = { 0, 0, 0 }
    for _, step in ipairs(c[c.pages[tree]].talents) do points[step[1]] = points[step[1]] + step[3] end
    check(class .. ": points in tree " .. tree .. " open a page for that tree", points[tree] == math.max(points[1], points[2], points[3]), c.pages[tree])
  end
end
check("all nine classes have pages", classes == 9, classes)
local order = ns.CLASSES.PALADIN.retribution.talents
local first = ns.Talents.Next("PALADIN", order, {}, 6)
check("the first point comes at level 10", first[1].level == 10 and first[1].rank == 1 and first[6].level == 15)
local def = ns.Talents.Find("PALADIN", 3, "Benediction")[1]
local other = ns.Talents.Find("PALADIN", 1, "Divine Strength")[1]
local after = ns.Talents.Next("PALADIN", order, { [def] = 5, [other] = 2 }, 1)[1]
check("points spent elsewhere count", after.name == "Conviction" and after.level == 17, after.name .. after.level)

-- one hand against two: a shield is no upgrade for someone with a two-hander
do
  local W = ns.Rewards
  local function Gain(slots, value, worn) return (W.Gain({ slots = slots, value = value }, worn, 100, 20, false)) end
  local function Two(one) return { [16] = 50, [17] = 0, two = true, one = one } end
  check("no hand free for a shield", Gain({ 17 }, 30, Two(0)) == 0)
  check("a one-hander counts for less than its score", Gain({ 16 }, 60, Two(-15)) == 0 and Gain({ 16 }, 70, Two(-15)) > 0)
  check("without sims a fighter keeps the two-hander", Gain({ 16 }, 900, Two(-math.huge)) == 0)
  check("a two-hander counts for more", Gain({ 16, two = true }, 45, { [16] = 50, [17] = 0, one = -15 }) > 0)
  check("another two-hander is compared as always", Gain({ 16, two = true }, 55, Two(-15)) > 0 and Gain({ 16, two = true }, 45, Two(-15)) == 0)
  local worn = Two(0)
  W.Gain({ slots = { 16 }, value = 70 }, worn, 100, 20, true)
  check("then there is a hand free", not worn.two and Gain({ 17 }, 30, worn) > 0)
end
T.End()
