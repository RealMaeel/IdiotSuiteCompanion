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
T.End()
