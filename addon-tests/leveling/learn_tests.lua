-- Leveling guide: learning from play where the guide was wrong (texlua / Lua 5.3)
local T = dofile("addon-tests/leveling/world.lua")
local check, Q = T.check, T.Quest
for id = 1, 6 do Q(id, 10) end
-- walking with someone takes long, for next to no XP
for id = 7, 9 do Q(id, 10, { xp = 60, set = { objectives = {}, triggerEnd = { "Escort", { [10] = { { 50, 50 } } } }, objectivesText = { "Escort Old Tom " .. id .. "." } } }) end
Q(30, 10, { after = 5 })
for id = 21, 24 do Q(id, 40, { xp = 100 }) end
Q(40, 10, { rank = 1 }); Q(41, 10, { rank = 1 }); Q(43, 10, { rank = 1 }); Q(42, 10, { after = 1 })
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

-- one that opened with it
Accept(42)
check("nor is a follow-up that wasn't in the route yet", not L.Mine()[42] and L.Tally().left == 0)
Drop(42); L.Mine()[42] = nil; T.done[1] = nil; Plan()

-- too hard for one, the guide thought
local function Hit(id, n) T.progress[id] = n / 8; T.Fire("QUEST_WATCH_UPDATE", id); T.Settle() end
check("elites are for a group", Why(40) == "group" and Why(41) == "group")
Accept(40); Hit(40, 1); Hit(40, 2); Finish(40, 900)
Accept(41); Hit(41, 1); IsInGroup = function() return true end; Hit(41, 2); IsInGroup = nil; Finish(41, 900)
check("done alone, or with help", L.Mine()[40].alone == "plain" and not L.Mine()[40].helped and L.Mine()[41].helped)
do
  local was = who
  who, T.done = "Player-1-20", {}; Plan()
  check("your others get the one that can be done alone", InRoute(40) and Why(41) == "group", Why(40))
  -- done alone, but with a world buff
  who = was; Plan()
  local After, auras = C_Timer.After, { { name = "Songflower Serenade", spellId = 15366 } }
  C_Timer.After = function(s, fn) if s < 100 then After(s, fn) end end
  C_UnitAuras = { GetAuraDataByIndex = function(_, i) return auras[i] end }
  Accept(43); T.Fire("PLAYER_REGEN_DISABLED")
  auras = {}; InCombatLockdown = function() return true end
  Hit(43, 1); InCombatLockdown = function() return false end; Hit(43, 2); Finish(43, 900)
  check("done alone with a world buff is noted as that", L.Mine()[43].alone == "buffed", L.Mine()[43].alone)
  who, T.done = "Player-1-20", {}; Plan()
  check("your others don't get that one", Why(43) == "group" and InRoute(40))
  auras = { { name = "Warchief's Blessing", spellId = 16609 } }; T.Fire("UNIT_AURA", "player"); T.Settle()
  local stop = InRoute(43)
  local text = ""
  for _, l in ipairs(stop and G.StopLines(stop) or {}) do if l.q.id == 43 then text = l.text end end
  check("until they have a world buff too, and it says so", text:find("OK with Warchief's Blessing", 1, true), text)
  auras = {}; T.Fire("UNIT_AURA", "player"); T.Settle()
  check("and not any longer", Why(43) == "group" and InRoute(40))
  IdiotPrepDB.learn[was][43].alone = true; Plan()
  check("an older note doesn't say if there was one: the same", Why(43) == "group")
  L.Buff(); C_Timer.After, C_UnitAuras = After, nil
  who, T.said = was, nil
  for _, id in ipairs({ 40, 41, 43 }) do IdiotPrepDB.learn[who][id] = nil end
  Plan()
end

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
T.progress[4] = 4 / 8; T.Fire("QUEST_LOG_UPDATE"); T.Settle()
check("a count that comes in late is seen", L.Tally().watched >= 3 and L.Mine()[4].spots[1].n == 3)
Plan()
check("and only once in the list", #G.plan.quests[4].work[1].spots == 2)
local _, at = InRoute(4)
local text = G.StopLines((InRoute(4)))
local said = false
for _, l in ipairs(text) do said = said or l.text:find("where you found it before", 1, true) end
check("the stop says where it's from", at.at.learned and said)
UnitOnTaxi = function() return true end
Kill(5, 0.5, 0.05)
check("nothing is learned in flight", L.Mine()[4].spots[1].n == 3)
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
  local mine = L.Tally().pace
  local all, few = { table.unpack(mine) }, 10
  for i = #mine, few + 1, -1 do mine[i] = nil end
  for i = 1, few do mine[i] = 1 end
  check("too few kills to tell", not L.Pace())
  IdiotLeveling_OtherPace = { [UnitGUID("player")] = { 1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5, 1.5 }, someone = { 3 } }
  check("kills on your other computer count along", L.Pace() == 1.25 and #mine == few, L.Pace())
  IdiotLeveling_OtherPace = nil
  for i, v in ipairs(all) do mine[i] = v end
  local t = L.Tally()
  check("what was seen is counted", t.moved > 30 and IdiotPrepDB.learnTally["Player-1-1"].took >= 5 and IdiotPrepDB.learnTally["Player-1-1"].handed == 6, IdiotPrepDB.learnTally["Player-1-1"].handed)
end
-- putting what two computers learned in order
do
  local place = { zone = 130, mx = 10.04, my = 20 }
  local db = { learn = { a = { [1] = { hard = 5, bad = { [1] = { place }, start = {} } }, [2] = { name = "x", at = 1, spots = {} }, [3] = { dropped = true, done = 4, out = "slow" } } } }
  L.Tidy(db); L.Tidy(db)
  local r = db.learn.a
  check("wrong places are kept by where they are", r[1].bad[1]["130:100:200"] == place and not r[1].bad.start)
  check("whom it was too hard for is always said", r[1].style == false and r[1].buffs == false)
  check("a quest nothing is known about is dropped", r[2] == nil)
  check("done on one, dropped on the other: done", r[3].done == 4 and not r[3].dropped)
  L.Tidy({})
end
-- what the player says about a step
do
  T.said = nil
  who = "Player-1-9"; T.done, T.log, T.progress = {}, {}, {}
  IdiotPrepDB.learn, IdiotLeveling_Fixes = {}, nil
  T.npcs[1004].more = { 90, 90 }
  local spawns = T.lib.Npc.spawns
  T.lib.Npc.spawns = function(id) local out = spawns(id); local n = T.npcs[id]; if n.more then out[n.zone] = { n.at, n.more } end return out end
  T.log[4] = true; Plan()
  local function Line(id, kind)
    for _, s in ipairs(G.plan.stays[1].stops) do for _, l in ipairs(G.StopLines(s)) do if l.q.id == id and l.kind == kind then return l end end end
  end
  local function Say(kind, id, side) local l = Line(id, side or "work"); local ok = L.Say(kind, L.About(l)); T.Settle(); return ok, l end
  local rows = #G.plan.quests[4].work[1].spots
  local _, line = Say("where", 4)
  local after = Line(4, "work")
  check("not here: the guide tries the next place", rows == 2 and #G.plan.quests[4].work[1].spots == 1 and after and after.at.mx ~= line.at.mx, rows)
  Say("where", 4)
  check("and leaves it out when there is none left", Why(4) == "where" and not Line(4, "work"), Why(4))
  L.Undo(); T.Settle()
  check("the last word can be taken back", Line(4, "work") and #G.plan.quests[4].work[1].spots == 1)
  Say("hard", 4)
  check("too hard: put aside", Why(4) == "hard" and L.Mine()[4].hard == 14)
  check("with the level it comes back at", (function() for _, o in ipairs(G.LeftOut(G.plan, G.plan.stays[1])) do if o[1]:find("Too hard", 1, true) then return o[2][1] end end end)() == "Quest 4 (from level 16)")
  T.me.level = 16; Plan()
  check("until two levels later", Line(4, "work"))
  T.me.level = 14; Plan()
  who = "Player-1-8"; T.log = {}; Plan()
  check("other characters learn it too", Why(4) == "hard" and not next(G.Mine().skip or {}))
  who = "Player-1-9"; T.log = { [4] = true }; L.TakeBack(); G.Replan(); T.Settle()
  check("all of it can be taken back", Line(4, "work") and L.HowMany() == 0)

  -- too hard for one kind of character
  local style = G.plan.me.style
  local other = style == "caster" and "melee" or "caster"
  Say(other, 4)
  check("too hard for the other kind: it stays for this one", Line(4, "work") and L.HowMany() == 1)
  local Me = ns.Route.Me
  ns.Route.Me = function(...) local me = Me(...); me.style = other; return me end
  who = "Player-1-8"; T.log = {}; Plan()
  check("and the other kind leaves it out", Why(4) == "hard")
  T.me.level = 16; Plan()
  check("until two levels later as well", Line(4, "work"))
  T.me.level, ns.Route.Me = 14, Me
  who = "Player-1-9"; T.log = { [4] = true }; Plan()
  Say(style, 4)
  check("too hard for this kind", Why(4) == "hard")
  L.Undo(); T.Settle()
  check("undo goes back to what was said before", L.Mine()[4].style == other and Line(4, "work"))
  L.TakeBack(); G.Replan(); T.Settle()

  -- world buffs
  local After, auras, now = C_Timer.After, {}, 5000
  local Time = GetTime
  GetTime = function() return now end
  C_Timer.After = function(s, fn) if s < 100 then After(s, fn) end end
  C_UnitAuras = { GetAuraDataByIndex = function(_, i) return auras[i] end }
  local function Buffs(...) auras = { ... }; T.Fire("UNIT_AURA", "player"); T.Settle() end
  local cry = { name = "Rallying Cry of the Dragonslayer", spellId = 1, expirationTime = now + 7200 }
  Say("buffs", 4)
  check("fine with world buffs: out without one", Why(4) == "buffs", Why(4))
  Buffs({ name = "Mark of the Wild", spellId = 1126, expirationTime = now + 1800 })
  check("another buff doesn't count", Why(4) == "buffs")
  Buffs({ name = "Mark of the Wild", spellId = 1126 }, cry)
  check("back with one, and it says why", Line(4, "work") and Line(4, "work").text:find("OK with Rallying Cry", 1, true) and T.said:find("in your route now", 1, true), T.said)
  InCombatLockdown = function() return true end
  Buffs()
  check("nothing changes in combat", Line(4, "work"))
  InCombatLockdown = function() return false end
  T.Fire("PLAYER_REGEN_ENABLED"); T.Settle()
  check("the buff is gone: out again", Why(4) == "buffs")
  Buffs({ name = "In another language", spellId = 16609, expirationTime = now + 60 })
  check("one that is about to run out doesn't count", Why(4) == "buffs")
  issecretvalue = function(v) return v == "hidden" end
  Buffs({ name = "hidden", spellId = "hidden" })
  check("hidden buffs are no error", Why(4) == "buffs")
  issecretvalue = nil
  Buffs({ name = "In another language", spellId = 16609, expirationTime = now + 3600 })
  check("a buff is known by its spell too", Line(4, "work"))
  T.me.level, who, T.log = 12, "Player-1-8", {}; Plan()
  check("a lower character isn't sent there, buff or not", not Line(4, "work"))
  T.me.level = 14; Plan()
  check("another one of that level is", Line(4, "work"))
  who, T.log = "Player-1-9", { [4] = true }; Plan()
  Say("hard", 4)
  check("too hard with the buff: out all the same", Why(4) == "hard" and not L.Mine()[4].buffs)
  auras = {}; L.TakeBack(); G.Replan(); T.Settle()
  L.Buff(); GetTime, C_Timer.After, C_UnitAuras, T.said = Time, After, nil, nil

  T.me.x, T.me.y = 0.05, 0.95
  Say("here", 4)
  local l = Line(4, "work")
  check("it's here: that's where the guide sends you", l.at.learned and math.abs(l.at.mx - 5) < 1 and l.text:find("where you found it before", 1, true), l.at.mx)
  Say("where", 4)
  check("a learned place can be wrong as well", Line(4, "work") and not Line(4, "work").at.learned)
  Say("done", 4)
  check("done: on to handing in", not Line(4, "work") and Line(4, "finish"))
  L.Undo(); T.Settle()
  Say("long", 4)
  check("too long: left out", Why(4) == "long")
  L.TakeBack(); G.Replan(); T.Settle()
  Say("where", 2, "start")
  check("the only quest giver missing: the quest is skipped", G.Mine().skip[2] and Why(2) == "skipped" and T.said:find("Quest 2: the guide leaves it out", 1, true), T.said)
  L.Undo(); T.Settle()
  check("and comes back", Line(2, "start") and not G.Mine().skip[2])
  check("nonsense is refused", not L.Say("nonsense", L.About(Line(2, "start"))) and not L.Say("hard", { id = 9999 }))
  local c = table.concat(L.Choices(Line(2, "start")), " ")
  check("a quest giver has a shorter menu", c == "where done skip", c)

  -- the menu and the note window
  local menu, box = {}, nil
  local function Sub(list)
    return { CreateTitle = function() end, CreateDivider = function() end, CreateButton = function(_, text, fn)
      local more = {}; list[#list + 1] = { text = text, fn = fn, more = more }; return Sub(more) end }
  end
  MenuUtil = { CreateContextMenu = function(_, fn) menu = {}; fn(nil, Sub(menu)) end }
  local make = IdiotSuiteStyle.Window
  IdiotSuiteStyle.Window = function(o) local w = make(o); if o.title == "" then box = w end return w end
  G.SetTracker(true); T.Settle()
  local row
  for _, r in ipairs(box.rows) do if r.shown and r.step then row = row or r end end
  for _, r in ipairs(box.rows) do if r.shown and r.step and r.step.kind == "work" then row = r end end
  local step = row.step
  row.menu.scripts.OnClick()
  check("typed notes aren't offered while no AI can read them", menu[#menu].text == "Leave it out")
  IdiotLeveling_Fixes = { format = 1, reads = true }
  row.menu.scripts.OnClick()
  check("each step has its menu", row.menu.shown and menu[1].text == "It isn't here" and menu[#menu].text == "Something else...", #menu)
  local hard
  for _, m in ipairs(menu) do if m.text == "Too hard" then hard = m.more end end
  check("too hard has its own choices", hard and #hard == 4 and hard[1].text == "Too hard at this level" and hard[4].text == "Fine with world buffs")
  menu[#menu].fn()
  local ask = IdiotLevelingNote
  check("with a line for other words", ask.shown and ask.step.text == step.text)
  ask.input:SetText("   "); ask.save.scripts.OnClick()
  check("an empty note isn't kept", ask.shown and not IdiotPrepDB.notes)
  ask.input:SetText(" this one  is way over my head "); ask.save.scripts.OnClick()
  local n = IdiotPrepDB.notes[1]
  check("a note waits for the AI", not ask.shown and n.said == "this one is way over my head" and n.about.id == step.q.id and n.step == step.text)
  IdiotSuiteStyle.Window = make

  -- the AI's answer
  n.about.id, n.about.side = 4, 1
  IdiotLeveling_Fixes = { format = 1, notes = { [n.key] = "hard", other = "skip" } }
  G.Replan(); T.Settle()
  check("the AI's reading corrects the step", Why(4) == "hard" and #IdiotPrepDB.notes == 0)
  L.TakeBack()
  L.Write("blah", L.About(Line(2, "start")), "x")
  IdiotLeveling_Fixes = { format = 1, notes = { [IdiotPrepDB.notes[1].key] = "other" } }
  G.Replan(); T.Settle()
  check("one it can't place changes nothing, and says so", #IdiotPrepDB.notes == 0 and L.HowMany() == 0 and T.said:find("didn't tell the guide", 1, true))
  L.Write("blah", L.About(Line(2, "start")), "x")
  for _, bad in ipairs({ 5, { format = 1, notes = 3 }, { format = 1, notes = { [IdiotPrepDB.notes[1].key] = 7 } } }) do IdiotLeveling_Fixes = bad; G.Replan(); T.Settle() end
  check("a broken answer does no harm", T.said and not T.said:find("error", 1, true) and L.HowMany() == 0)
  IdiotLeveling_Fixes, T.said = nil, nil
end
check("nothing went wrong on the way", not T.said, T.said)
T.End()
