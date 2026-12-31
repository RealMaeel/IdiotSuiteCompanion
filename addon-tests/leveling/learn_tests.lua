-- Leveling guide: learning from play where the guide was wrong (texlua / Lua 5.3)
local T = dofile("addon-tests/leveling/world.lua")
local check, Q = T.check, T.Quest
for id = 1, 6 do Q(id, 10) end
-- walking with someone takes long, for next to no XP
for id = 7, 9 do Q(id, 10, { xp = 60, set = { objectives = {}, triggerEnd = { "Escort", { [10] = { { 50, 50 } } } }, objectivesText = { "Escort Old Tom " .. id .. "." } } }) end
Q(30, 10, { after = 5 })
for id = 21, 24 do Q(id, 40, { xp = 100 }) end
local clock = 1000
time = function() return clock end
local who = "Player-1-1"
UnitGUID = function() return who end
local ns = T.Load()
local G, L = ns.Guide, ns.Learn
local function Plan() if G.base then G.base.stale = true end; G.Replan(); T.Settle() end
local function InRoute(id)
  for _, s in ipairs(G.plan.stays[1].stops) do for _, l in ipairs({ s.start, s.work, s.finish }) do for _, a in ipairs(l) do if a.q.id == id then return s, a end end end end
end
local function Why(id)
  for why, l in pairs(ns.Route.LeftOut(G.plan, G.plan.stays[1])) do for _, q in ipairs(l) do if q.id == id then return why end end end
end
local function Accept(id) T.log[id] = true; T.Fire("QUEST_ACCEPTED", id); T.Settle() end
local function Finish(id, xp) T.done[id], T.log[id] = true, nil; T.Fire("QUEST_REMOVED", id); T.Fire("QUEST_TURNED_IN", id, xp, 0); T.Settle() end
local function Drop(id) T.log[id] = nil; T.Fire("QUEST_REMOVED", id); T.Settle() end

Plan()
check("the made-up slow quests are left out", Why(7) == "slow" and Why(8) == "slow" and InRoute(1), Why(7))

-- a quest the guide had right leaves nothing behind
Accept(1); clock = clock + 300; Finish(1, 1200)
check("a quest that went by the guide isn't noted", not next(L.Mine()))

-- one it left out
Accept(7)
check("one it left out is, with the reason", L.Mine()[7] and L.Mine()[7].out == "slow" and L.Mine()[7].text == "Escort Old Tom 7.")
Accept(2); Finish(2, 1200)
clock = clock + 600; Finish(7, 60)
local r = L.Mine()[7]
check("with how it went", r.done == 10 and r.xp == 60 and r.others == 1 and r.pays > 0, r.done)
check("taking a slow one and dropping it says nothing new", (function() Accept(8); Drop(8); return not L.Mine()[8] end)())

-- dropped although the guide wanted it
Accept(3); Drop(3)
check("a quest of the route that was dropped is noted", L.Mine()[3] and L.Mine()[3].dropped)
Accept(5); Drop(5)

-- another character: once isn't enough, except when the local AI says so
who = "Player-1-2"; T.done = {}; Plan()
check("once isn't certain", Why(7) == "slow" and InRoute(3))
IdiotLeveling_Fixes = { format = 1, quests = { [3] = "leave", [5] = "leave", [4] = "leave" } }
Plan()
check("the AI's word settles it", Why(3) == "learned", Why(3))
check("but never without something that happened", InRoute(4))
check("and a quest that opens another one stays", InRoute(5))
for _, bad in ipairs({ 5, { format = 2 }, { format = 1, quests = 7 }, { format = 1, quests = { [3] = {}, [4] = 1 } } }) do IdiotLeveling_Fixes = bad; Plan() end
check("a broken file changes nothing", Why(7) == "slow" and InRoute(3) and not T.said, T.said)
IdiotLeveling_Fixes = nil
Accept(7); Finish(7, 60); Accept(3); Drop(3)
who = "Player-1-3"; T.done = {}; Plan()
do
  local rec = IdiotPrepDB.learn["Player-1-1"][7]
  local was, other = rec.xp, IdiotPrepDB.learn["Player-1-2"][7]
  IdiotPrepDB.learn["Player-1-2"][7], rec.xp = nil, rec.pays * rec.done
  who = "Player-1-3"; T.done = {}; Plan()
  check("one that was quick for what it gave is certain after once", InRoute(7))
  IdiotPrepDB.learn["Player-1-2"][7], rec.xp = other, was
end
Plan()
check("two characters are certain without the AI", InRoute(7) and Why(3) == "learned")

-- places
local s, a = InRoute(4)
check("a mob has the place from the quest data", s and not a.at.learned)
Accept(4)
local function Kill(n, x, y) T.me.x, T.me.y = x, y; T.progress[4] = n / 8; T.Fire("QUEST_WATCH_UPDATE", 4); T.Settle() end
local w = G.plan.quests[4].work[1]
local spot = w.spots[1]
Kill(1, spot.mx / 100, spot.my / 100)
check("progress at that place is nothing new", not L.Mine()[4])
local x, y = spot.mx > 50 and 0.1 or 0.9, spot.my > 50 and 0.1 or 0.9
Kill(2, x, y)
check("once elsewhere isn't used yet", L.Mine()[4].spots[1].n == 1 and #w.spots == 1)
Kill(3, x, y)
check("twice is, right away", #w.spots == 2 and w.spots[2].learned and math.abs(w.spots[2].mx - x * 100) < 1)
Plan()
check("and only once in the list", #G.plan.quests[4].work[1].spots == 2)
local _, at = InRoute(4)
local text = G.StopLines((InRoute(4)))
local said = false
for _, l in ipairs(text) do said = said or l.text:find("where you found it before", 1, true) end
check("the stop says where it's from", at.at.learned and said)
UnitOnTaxi = function() return true end
Kill(4, 0.5, 0.05)
check("nothing is learned in flight", L.Mine()[4].spots[1].n == 2)
UnitOnTaxi = nil
who = "Player-1-4"; T.done, T.log, T.progress = {}, {}, {}; Plan()
check("other characters go there too", #G.plan.quests[4].work[1].spots == 2)
IdiotPrepDB.learn["Player-1-3"][4].spots[1].mx = 400; Plan()
check("a place outside the zone isn't used", #G.plan.quests[4].work[1].spots == 1)

-- a quest nobody knew the place of
T.quests[6].objectives = { nil, { { 77 } } }
T.lib.Object.name = function() return "Old Chest" end
Plan()
check("a quest without a place can't be routed", Why(6) == "odd")
IdiotPrepDB.learn["Player-1-3"][6] = { name = "Quest 6", at = 1, spots = { { zone = 10, mx = 40, my = 40, n = 1, whole = true } } }
Plan()
check("until play has shown it", InRoute(6), Why(6))

-- habits
check("the usual measure for slow quests", not G.plan.slack)
for _, id in ipairs({ 7, 8, 9 }) do L.Mine()[id] = { name = "x", at = 1, out = "slow", done = 5 } end
Plan()
check("who keeps doing slow quests gets more of them", G.plan.slack == L.SLACK)

-- how fast this character kills
do
  local now = 0
  GetTime = function() return now end
  T.quests[2].objectivesText = { "Kill 40 Beast 2." }
  T.done, T.log, T.progress = {}, { [2] = true }, {}; Plan()
  T.Fire("QUEST_WATCH_UPDATE", 2)
  local list, usual = L.Tally().pace, G.plan.me.pace
  local w = G.plan.quests[2].work[1]
  local secs = ns.Route.KillSeconds(G.plan.me, 14, w.level) * w.factor * 1.5
  local function Kills(from, to) for i = from, to do now = now + secs; T.progress[2] = i / 8; T.Fire("QUEST_WATCH_UPDATE", 2) end end
  T.me.x, T.me.y = w.spots[1].mx / 100, w.spots[1].my / 100
  Kills(1, 7)
  check("kills are timed", #list == 6 and list[6] == 1.5 and not L.Pace(), list[6])
  IsInGroup = function() return true end
  T.progress[2] = 0; T.Fire("QUEST_WATCH_UPDATE", 2); Kills(1, 7)
  check("not in a group", #list == 6)
  IsInGroup = nil
  now = now + 900
  T.progress[2] = 0; T.Fire("QUEST_WATCH_UPDATE", 2); Kills(1, 7)
  check("a long break doesn't count", #list == 12, #list)
  for i = 1, 3 do T.progress[2] = 0; T.Fire("QUEST_WATCH_UPDATE", 2); Kills(1, 7) end
  Plan()
  check("a slower character gets longer times, once", math.abs(G.plan.me.pace - usual * 1.5) < 0.01, G.plan.me.pace)
  Plan()
  check("and not more with every new plan", math.abs(G.plan.me.pace - usual * 1.5) < 0.01)
  for i = 1, #list do list[i] = 9 end
  check("within limits", L.Pace() == 1.7)
  local t = L.Tally()
  check("what was seen is counted", t.moved > 30 and IdiotPrepDB.learnTally["Player-1-1"].took >= 5 and IdiotPrepDB.learnTally["Player-1-1"].handed == 3, IdiotPrepDB.learnTally["Player-1-1"].handed)
end
check("nothing went wrong on the way", not T.said, T.said)
T.End()
