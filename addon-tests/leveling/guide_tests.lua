-- Leveling guide: the plan over time, the companion's pick, the window and the next stop (texlua / Lua 5.3)
local T = dofile("addon-tests/leveling/world.lua")
local check, Q = T.check, T.Quest
for id = 1, 8 do Q(id, 10, { reward = id == 3 and 501 }) end
for id = 21, 27 do Q(id, 40, { xp = 1250 }) end
IdiotSuiteButton = { SayOff = function(t) T.off = t end }
local ns = T.Load()
local G = ns.Guide
local function First() return G.plan.stays[1] end
local function Texts(list) local out = {}; for _, r in ipairs(list.rows) do if r.shown then out[#out + 1] = r.text.text end end; return table.concat(out, "\n") end
local function Row(list, text) for _, r in ipairs(list.rows) do if r.shown and r.text.text:find(text, 1, true) then return r end end end

ns.GuideCommand("guide")
local win = IdiotLevelingGuide
check("it says so while it works", win.empty.text:find("Working", 1, true))
T.Settle()
check("the window shows the route", win.empty.text == "" and Row(win.leftWell.list, "Darkwood") and Row(win.leftWell.list, "Westhill"))
local right = Texts(win.rightWell.list)
check("with reasons, the reward and the stops", right:find("You're already there", 1, true) and right:find("Blade 501", 1, true) and right:find("Take Quest", 1, true))
do
  local row = Row(win.rightWell.list, "of this zone done")
  check("how much of the zone is done", row and row.text.text:find("0%", 1, true) and row.side.text:find("^0 of %d+ quests") and row.bar and not row.bar.shown, row and row.side.text)
  T.done[1] = true; ns.GuideRefresh()
  check("and it counts up, with a bar", row.side.text:find("^1 of ") and row.bar.shown and row.bar.w > 1 and Row(win.leftWell.list, "Darkwood").text.text:find("% done", 1, true), row.side.text)
  T.done[1] = nil; ns.GuideRefresh()
end
local r = Row(win.rightWell.list, "Blade 501")
r.scripts.OnEnter(r)
check("the reward has its tooltip", T.tip == "item501")

-- what to buy comes first
check("nothing to buy: no hint, but the list has its button", not right:find("Buy ", 1, true) and win.shop.shown and win.shop.text == "Shopping list")
do
  local real = ns.ToBuy
  ns.ToBuy = function(zone) return zone == 40 and { quests = 2, items = { { id = 7, name = "Silk Cloth", missing = 6, price = 100 }, { id = 8, name = "Red Dye", missing = 1, vendor = true } } } or { quests = 0, items = {} } end
  ns.GuideRefresh()
  check("a zone with things to buy says so in the route", Row(win.leftWell.list, "Westhill").text.text:find("Buy first: 2 items", 1, true) and not Row(win.leftWell.list, "Darkwood").text.text:find("Buy", 1, true))
  check("one without says that you have it all", Texts(win.rightWell.list):find("You have every item", 1, true))
  Row(win.leftWell.list, "Westhill").scripts.OnClick(Row(win.leftWell.list, "Westhill"))
  local text = Texts(win.rightWell.list)
  check("the zone itself starts with the items", text:find("\nBuy before you go\n6 Silk Cloth\n1 Red Dye\n", 1, true) and Row(win.rightWell.list, "Red Dye").side.text == "vendor", text)
  local opened
  local open = ns.OpenShopping
  ns.OpenShopping = function(zone) opened = zone end
  local last = Row(win.rightWell.list, "For 2 quests")
  last.button.scripts.OnClick(last.button)
  check("and a button to the list for that zone", opened == 40 and last.button.shown and win.shop.primary)
  ns.OpenShopping, ns.ToBuy = open, real
  IdiotPrepDB.shopping = false
  ns.GuideRefresh()
  check("without the shopping part there is no hint and no button", not win.shop.shown and not Texts(win.rightWell.list):find("Buy", 1, true))
  IdiotPrepDB.shopping = nil
  ns.GuideRefresh()
end

-- nameplates: a tick, or a button while they are off
do
  local off, mode, on = false, nil, false
  ns.Plates = { Off = function() return off end, TurnOn = function() on = true end, SetBars = function(m) mode = m; IdiotPrepDB.marks.hideBars = m; ns.GuideRefresh() end }
  IdiotPrepDB.marks = { hideBars = "combat" }
  ns.GuideRefresh()
  check("the tick for health bars is on", win.bars.shown and win.bars.checked and not win.plates.shown)
  win.bars:SetChecked(false); win.bars.scripts.OnClick(win.bars)
  check("unticked: bars always show", mode == "show" and not win.bars.checked)
  win.bars:SetChecked(true); win.bars.scripts.OnClick(win.bars)
  check("ticked: only in combat", mode == "combat" and win.bars.checked)
  off = true; ns.GuideRefresh()
  win.plates.scripts.OnClick(win.plates)
  check("nameplates off: a button instead", on and win.plates.shown and not win.bars.shown)
  ns.Plates, IdiotPrepDB.marks = nil, nil
  ns.GuideRefresh()
end

-- the player's choice
r = Row(win.leftWell.list, "Westhill")
r.scripts.OnClick(r)
check("another zone can be put first", win.go.shown and win.go.text == "Go here first")
win.go.scripts.OnClick(win.go)
T.Settle()
check("and is", First().zone == 40 and G.Mine().picked == 40 and Texts(win.rightWell.list):find("You chose this zone", 1, true))
win.go.scripts.OnClick(win.go)
T.Settle()
check("and taken back", First().zone == 10 and not G.Mine().picked and win.go.text ~= "Go here first")

-- the companion's pick
local mine = G.Mine()
check("the companion gets the good zones as plain facts", mine.class == "PALADIN" and mine.level == 14 and #mine.options == 2
  and mine.options[1].name == "Darkwood" and mine.options[1].upgrades[1]:find("Blade 501 %(weapon") and #mine.options[1].reasons > 0)
local function Pick(o) IdiotLeveling_Picks = { format = 1, chars = { ["Player-1-1"] = o } }; G.Replan(); T.Settle() end
Pick({ level = 14, zone = 40, why = { "easy", "grind", "nonsense" } })
right = Texts(win.rightWell.list)
check("the AI's pick is followed", First().zone == 40 and right:find("Picked by your local AI", 1, true))
check("with only those of its reasons that are true", right:find("No mobs known to be bad", 1, true) and not right:find("Few good quests", 1, true))
Pick({ level = 5, zone = 10, why = {} })
check("an old pick isn't", First().zone == 40 and not Texts(win.rightWell.list):find("local AI", 1, true))
Pick({ level = 14, zone = 99, why = {} })
check("nor a zone that isn't an option", First().zone == 40)
Pick({ level = 14, zone = 10, why = "x" })
check("bad reasons do no harm", First().zone == 10)
mine.started = true
Pick({ level = 14, zone = 40, why = {} })
check("a pick doesn't pull you out of a zone you've started", First().zone == 10)
for _, bad in ipairs({ 5, "x", { format = 1 }, { format = 2, chars = {} }, { format = 1, chars = { ["Player-1-1"] = 7 } } }) do
  IdiotLeveling_Picks = bad; G.Replan(); T.Settle()
end
check("nor does a broken file break anything", First().zone == 10 and not T.said, T.said)
IdiotLeveling_Picks = nil

-- the next stop
local box
do
  local make = IdiotSuiteStyle.Window
  IdiotSuiteStyle.Window = function(o) box = make(o); return box end
  ns.GuideCommand("next")
  IdiotSuiteStyle.Window = make
end
check("its title bar says how much of the zone is done", box.part.text == "0%", box.part.text)
T.done[1] = true; ns.GuideRefresh()
check("and counts up, like the guide window", box.part.text:find("^%d+%%$") and box.part.text ~= "0%", box.part.text)
T.done[1] = nil; ns.GuideRefresh()
check("the next stop gets a pin on the map", T.pin and T.pin.map == 1 and G.Mine().tracker)
local stop = G.NextStop()
local id = (stop.start[1] or stop.work[1]).q.id
for _, a in ipairs(stop.start) do T.log[a.q.id] = true end
T.me.x, T.me.y = stop.mx / 100, stop.my / 100
T.Fire("QUEST_ACCEPTED"); T.Settle()
local now = G.NextStop()
check("taking the quests moves on to the next thing", now ~= stop and #now.start + #now.work + #now.finish > 0 and not (now.start[1] and now.start[1].q.id == id))
T.done[id], T.log[id] = true, nil
T.Fire("QUEST_TURNED_IN"); T.Settle()
local again = false
for _, s in ipairs(First().stops) do for _, a in ipairs(s.start) do again = again or a.q.id == id end end
check("a quest that is done doesn't come back", not again)
local skip = G.NextStop()
G.Skip(); T.Settle()
check("a stop can be skipped", G.NextStop() ~= skip and win.unskip.shown and next(G.Mine().skip))
win.unskip.scripts.OnClick(win.unskip); T.Settle()
check("and brought back", not next(G.Mine().skip) and not win.unskip.shown)
-- the box counts along with the quest log
do
  local s = First().stops
  local work
  for _, x in ipairs(s) do if not work and x.work[1] then work = x end end
  local q = work.work[1].q
  local was = T.log[q.id]
  T.log[q.id] = true; T.progress[q.id] = 0.25
  local plain, l = G.StopLines(work)[#work.finish + #work.start + 1], G.StopLines(work, true)[#work.finish + #work.start + 1]
  check("work shows how far it is", l.count == "2/8" and l.text == "Kill Beast " .. q.id and plain.text == "Kill 8 Beast " .. q.id, l.text)
  T.progress[q.id] = 1
  check("up to all of it", G.StopLines(work)[#work.finish + #work.start + 1].count == "8/8")
  T.progress[q.id], T.log[q.id] = nil, nil
  check("and nothing before the quest is taken", not G.StopLines(work)[#work.finish + #work.start + 1].count)
  T.log[q.id] = was
  -- the box itself, twice a second
  local stops = First().stops
  First().stops = { work }
  T.log[q.id], T.progress[q.id] = true, 0.5
  box.scripts.OnUpdate(box, 1)
  check("the box counts by itself", box.rows[1].text.text:find("4/8|r  Kill Beast " .. q.id, 1, true) and box.rows[1].menu.shown, box.rows[1].text.text)
  First().stops = stops
  T.log[q.id], T.progress[q.id] = was, nil
end
-- it follows the character
T.Fire("PLAYER_LOGIN"); T.Settle()
do
  local plan, runs, run = G.plan, {}, ns.Route.Run
  ns.Route.Run = function(key, ...) runs[#runs + 1] = key; return run(key, ...) end
  local function Tick() runs = {}; T.tick(); T.Settle(); return table.concat(runs, " ") end
  local x, y = T.me.x, T.me.y
  check("standing still changes nothing", Tick() == "", table.concat(runs, " "))
  T.me.x = x > 0.5 and x - 0.3 or x + 0.3
  UnitOnTaxi = function() return true end
  check("nor does a flight", Tick() == "")
  UnitOnTaxi = nil
  check("having moved, the stops are worked out from there", Tick() == "stay" and G.plan == plan)
  T.me.map = 2
  check("in another zone all of it", Tick():find("guide"))
  check("but passing through doesn't change where to go", First().zone == 10, First().zone)
  G.Mine().started = nil
  T.log[21] = true; T.Fire("QUEST_ACCEPTED"); T.Settle()
  check("questing there does", First().zone == 40 and not G.Mine().picked, First().zone)
  T.log[21] = nil; T.me.map, T.me.x, T.me.y = 1, x, y
  G.Mine().zone = 10; G.Replan(); T.Settle()
  ns.Route.Run = run
end
T.quests[8].requiredLevel = 16; G.base.stale = true; G.Replan(); T.Settle()
check("a quest that isn't in the route is listed with the reason", Texts(win.rightWell.list):find("Too high for you now:.-Quest 8 %(from level 16%)"), Texts(win.rightWell.list))
T.quests[8].requiredLevel = 10; G.base.stale = true; G.Replan(); T.Settle()
T.me.level = 15
T.Fire("PLAYER_LEVEL_UP"); T.Settle()
check("a level later it is worked out anew", First().from == 15)
for q in pairs(T.quests) do if T.quests[q].zoneOrSort == 10 then T.done[q], T.log[q] = true, nil end end
T.Fire("QUEST_TURNED_IN"); T.Settle()
check("a finished zone gives way to the next one", First().zone == 40)
ns.GuideCommand("next")
check("the arrow stays when only the box is hidden", T.pin and not G.Mine().tracker)
ns.GuideCommand("arrow")
check("and goes when it is turned off", not T.pin and not G.Mine().arrow and win.arrow.checked == false)
TomTom = { AddWaypoint = function(_, map, x, y, o) T.arrow = o.title; return 7 end, RemoveWaypoint = function(_, uid) if uid == 7 then T.arrow = nil end end }
win.arrow:SetChecked(true)
win.arrow.scripts.OnClick(win.arrow)
check("with TomTom it's TomTom's arrow, also without the box", T.arrow and not T.pin and win.arrow.label.text == "TomTom arrow" and not G.Mine().tracker)
do
  local stops, adds, valid, add = First().stops, 0, true, TomTom.AddWaypoint
  local far = stops[#stops]
  for _, s in ipairs(stops) do if s.mx ~= stops[1].mx and T.arrow ~= G.StopTitle(s) then far = s break end end
  local line
  for i, s in ipairs(stops) do if s == far then line = Row(win.rightWell.list, i .. ".|r") end end
  line.scripts.OnClick(line)
  check("a click on a stop points there", G.Target() == far and T.arrow == G.StopTitle(far))
  local map, mx, my = T.me.map, T.me.x, T.me.y
  T.me.map, T.me.x, T.me.y = far.area == 10 and 1 or 2, far.mx / 100, far.my / 100
  G.Target()
  T.me.x = T.me.x > 0.5 and 0.05 or 0.95
  check("walking away from it goes back to the route", G.Target() == G.NextStop() and G.Target() ~= far)
  T.me.map, T.me.x, T.me.y = map, mx, my
  G.PointTo(far)
  G.Update(); T.Settle()
  check("and still does after an update", G.Target().mx == far.mx and G.Target() ~= G.NextStop())
  TomTom.IsValidWaypoint = function() return valid end
  TomTom.AddWaypoint = function(...) adds = adds + 1; valid = true; return add(...) end
  local x, y = T.me.x, T.me.y
  T.me.map, T.me.x, T.me.y = far.area == 10 and 1 or 2, far.mx / 100, far.my / 100
  valid = false; G.Point()
  check("TomTom may clear it on arrival", adds == 0)
  T.me.x = T.me.x > 0.5 and 0.1 or 0.9; G.Point()
  check("it comes back when you've wandered off", adds == 1)
  T.me.x, T.me.y = x, y
  local jumped
  TomTom.RegisterCallback = function(_, _, fn) jumped = fn end
  G.SetArrow(false); G.SetArrow(true)
  G.Follow(); T.Settle()
  adds = 0
  jumped("ArrowTargetChanged", { from = "Someone" }); G.Follow(); T.Settle()
  check("an arrow set by someone else is left alone", adds == 0)
  jumped("ArrowTargetChanged", { from = "TomTom/poi" }); G.Follow(); T.Settle()
  check("one that jumped away by itself is fetched back", adds == 1)
  QuestieAutomaticArrowDB = { enabled = true }
  QuestieAutomaticArrow = { SetAutoEnabled = function(_, on) QuestieAutomaticArrowDB.enabled = on end }
  ns.GuideRefresh()
  local rival = Row(win.rightWell.list, "Questie Automatic Arrow")
  check("another addon that moves the arrow is named", rival)
  rival.scripts.OnClick(rival)
  check("and can be turned off there", QuestieAutomaticArrowDB.enabled == false and not Row(win.rightWell.list, "Questie Automatic Arrow"))
  G.SetArrow(false); G.SetArrow(true)
  check("off and on again: back to the next stop", G.Target() == G.NextStop())
end
ns.GuideCommand("next")
G.SetArrow(false); G.SetTracker(false); G.SetTracker(true)
check("the box doesn't turn the arrow back on", not T.arrow)
G.SetArrow(true)

-- the class page
ns.GuideCommand("class")
check("without the game's word on talents, the whole order", Texts(win.leftWell.list):find("The game didn't say", 1, true))
T.ranks = { [ns.Talents.Find("PALADIN", 3, "Benediction")[1]] = 3 }
ns.GuideRefresh()
local left
left, right = Texts(win.leftWell.list), Texts(win.rightWell.list)
check("the class page: talents and spells", left:find("^Your next talents\nBenediction 5/5\nConviction 3/3") and Row(win.leftWell.list, "Benediction").side.text == "now" and right:find("In a fight, first things first", 1, true) and right:find("Spell20271", 1, true))
check("spells of later levels are listed as coming up", right:find("Coming up", 1, true) and Row(win.rightWell.list, "Spell7294").side.text == "level 16")
win.specs.buttons[2].scripts.OnClick(win.specs.buttons[2])
check("another spec can be read, and is remembered", Texts(win.rightWell.list):find("Spell1311649", 1, true) and G.Mine().page == "protection")

-- the game's own talent window: the next talents are marked there
do
  local ranks, level = T.ranks, T.me.level
  local function Def(tree, name) return ns.Talents.Find("PALADIN", tree, name)[1] end
  local fired, clicked = {}, 0
  EventRegistry = { RegisterCallback = function(_, e, fn, owner) fired[e] = function(...) fn(owner, ...) end end }
  T.nodes = {}
  local f = CreateFrame("Frame")
  f.ButtonsParent, f.buttons = CreateFrame("Frame"), {}
  for _, tree in ipairs(ns.TREES.PALADIN) do for _, t in ipairs(tree) do
    T.nodes[t[1]] = true
    local b = CreateFrame("Button")
    b.GetNodeID = function() return t[1] end
    f.buttons[b] = true
  end end
  f.EnumerateAllTalentButtons = function(s) return pairs(s.buttons) end
  f.GetConfigID, f.IsInspecting = function() return 1 end, function() return T.inspect end
  PlayerSpellsFrame = { TalentsFrame = f }
  local frames, make = {}, CreateFrame
  CreateFrame = function(kind, name, parent) local x = make(kind, name); x.kind, x.parent = kind, parent; frames[#frames + 1] = x; return x end
  T.Fire("PLAYER_LOGIN"); T.Settle()
  local function Marks()
    local out, bar = {}, nil
    for _, x in ipairs(frames) do
      if x.tag and x.shown then out[#out + 1] = x.text.text end
      if x.pick and x.shown then bar = x end
    end
    table.sort(out)
    return table.concat(out, "|"), bar
  end
  local function Open(have, free) T.ranks, T.free = have, free; fired["TalentFrameBase.ButtonsUpdated"](); T.Settle(); return Marks() end
  G.Mine().page = "retribution"
  local got, bar = Open({ [Def(3, "Benediction")] = 3 }, 3)
  check("talents to take now are marked on the game's window", got == "Take|Take 2", got)
  check("with a line that says it in words", bar.text.text == "Take now: Benediction x2, Conviction" and bar.pick.text == "Guide: Retribution", bar.text.text)
  local b
  for x in pairs(f.buttons) do if x:GetNodeID() == Def(3, "Benediction") then b = x end end
  local said
  fired["TalentDisplay.TooltipCreated"](b, { AddLine = function(_, t) said = t end, Show = function() end })
  check("and in the talent's tooltip", said and said:find("take 2 points here now", 1, true), said)
  got, bar = Open({ [Def(3, "Benediction")] = 5 }, 0)
  check("without a point it shows the next one and its level", got == "Level 15" and bar.text.text == "Next, at level 15: Conviction", got .. bar.text.text)
  got = Open({ [Def(3, "Benediction")] = 2, [Def(1, "Divine Strength")] = 5 }, 5)
  check("nothing is marked that the game doesn't allow yet", got == "Take 2|Take 3", got)
  do                                                                     -- level 60: 51 points, no 61 to come
    local all, other = {}, { [Def(2, "Divine Intellect")] = 5, [Def(1, "Divine Strength")] = 5 }
    for _, p in ipairs(ns.Talents.Next("PALADIN", ns.CLASSES.PALADIN.retribution.talents, {}, 99)) do all[#all + 1] = p.level end
    check("no point comes after the one at level 60", #all == 51 and all[51] == 60, #all .. " " .. all[#all])
    local n = 10
    for _, t in ipairs(ns.TREES.PALADIN[2]) do if not other[t[1]] and n < 51 then other[t[1]] = math.min(t[2], 51 - n); n = n + other[t[1]] end end
    for _, t in ipairs(ns.TREES.PALADIN[1]) do if not other[t[1]] and n < 51 then other[t[1]] = math.min(t[2], 51 - n); n = n + other[t[1]] end end
    local was = T.me.level
    T.me.level = 60
    got, bar = Open(other, 0)
    check("with other talents at 60, nothing is marked for 61", got == "" and bar.text.text == "All your talent points are spent.", got .. bar.text.text)
    check("nor on the class page", #G.ClassPage().talents == 0)
    got = Open({ [Def(3, "Benediction")] = 3 }, 48)
    check("points left over at 60 are still marked", got:find("Take"), got)
    T.me.level = was
  end
  do                                                                     -- an order the player took from a guide
    local function Order(list) IdiotLeveling_Talents = { format = 1, orders = { ["PALADIN/retribution"] = { title = "Some Guide", url = "https://guide.test/x", talents = list } } } end
    Order({ { 1, "Divine Strength", 2 }, { 3, "Benediction", 1 } })
    got, bar = Open({}, 2)
    check("the player's own order is marked instead", bar.text.text:find("^Take now: Divine Strength x2  .*%(Some Guide%)"), bar.text.text)
    check("and the class page says where it's from", G.ClassPage("retribution").from.url == "https://guide.test/x" and G.ClassPage("retribution").talents[3].name == "Benediction")
    check("the other builds keep theirs", not G.ClassPage("holy").from)
    for what, bad in pairs({ name = { { 1, "Nonsense", 1 } }, tree = { { 9, "Benediction", 1 } }, points = { { 3, "Benediction", 6 } }, kind = { "x" }, none = {} }) do
      Order(bad)
      check("an order that doesn't fit isn't used: " .. what, not G.ClassPage("retribution").from)
    end
    IdiotLeveling_Talents = nil
  end
  got = Open({ [Def(3, "Benediction")] = 2, [Def(1, "Divine Strength")] = 5 }, 5)
  bar.pick.scripts.OnClick(bar.pick)
  got, bar = Marks()
  check("a click changes the build, here and in the guide", bar.pick.text == "Guide: Protection" and G.Mine().page == "protection")
  T.inspect = true
  check("nothing is drawn on someone else's talents", Open(T.ranks, 1) == "")
  T.inspect = nil
  ns.TurnOnGuide(false)
  check("nor with the guide off", Open(T.ranks, 1) == "")
  ns.TurnOnGuide(true)
  f:Hide(); fired["PlayerSpellsFrame.TalentTab.Hide"](); T.Settle()
  G.Mine().page = nil
  T.ranks, T.free, T.nodes, T.me.level, CreateFrame, PlayerSpellsFrame, EventRegistry = ranks, nil, nil, level, make, nil, nil
  win:Show()
  T.Settle()
end
for level = 1, 60 do
  T.me.level = level
  for i = 1, 3 do win.specs.buttons[i].scripts.OnClick(win.specs.buttons[i]) end
end
check("it works at every level", win.empty.text == "")
local thin
for class, c in pairs(ns.CLASSES) do
  T.me.class = class
  for _, key in ipairs(c.order) do
    for level = 1, 60 do
      T.me.level = level
      local page = G.ClassPage(key)
      if #page.now == 0 or (level < 60 and #page.talents == 0) then thin = class .. " " .. key .. " " .. level end
    end
  end
end
check("every class has something to cast and talents to take at every level", not thin, thin)
-- how much of a zone is done
do
  local done = {}
  for k, v in pairs(T.done) do done[k] = v end
  local a, all = ns.Route.Progress(G.plan, 10)
  T.done[1] = true
  Q(9, 10, { rank = 1 })                                                 -- a group quest doesn't count
  T.done[9] = true
  G.plan.sorted = nil
  local b, all2 = ns.Route.Progress(G.plan, 10)
  check("a quest handed in counts for its zone, a group quest doesn't", b == a + (done[1] and 0 or 1) and all2 == all and all >= 5, b .. " of " .. all2)
  G.plan.skip = { [2] = true }
  check("a skipped quest doesn't hold the zone back", select(2, ns.Route.Progress(G.plan, 10)) == all - (T.done[2] and 0 or 1))
  G.plan.skip = nil
  T.done, T.quests[9] = done, nil
  G.plan.sorted = nil
end

-- kills are spread over a place: an area on the minimap, no dot; people keep a small dot
do
  local made, make, mm = {}, CreateFrame, CreateFrame("Frame")
  local tt, add, target, here = TomTom, nil, G.Target, ns.Route.Here
  T.npcs[1001].all = { { 40, 40 }, { 41, 40 }, { 40, 41 }, { 41, 42 }, { 90, 90 } }        -- the last one is far off
  local a = ns.Route.Place(10, { 40, 40 })
  local q = { id = 1, name = "Quest 1", work = { { kind = "kill", mob = 1001, name = "Beast 1", kills = 8, count = 8, factor = 1, spots = { a }, src = { T.lib.Npc, { 1001 } } } }, finish = {}, start = {} }
  local function Stop(work) return { zone = 10, area = 10, mx = 40, my = 40, c = a.c, x = a.x, y = a.y, start = {}, work = work and { { kind = "work", q = q, i = 1, at = a } } or {}, finish = work and {} or { { kind = "finish", q = q, at = a } } } end
  local stop, at = Stop(true), { c = a.c, x = a.x - 1000, y = a.y }
  Minimap = mm; mm:SetSize(200, 200)
  CreateFrame = function(k, n, p) local f = make(k, n); f.parent = p; f.CreateTexture = function() local t = make("Frame"); t.SetPoint = function(s, _, _, _, x, y) s.x, s.y = x, y end; made[#made + 1] = t; return t end; made.frame = f; return f end
  TomTom = { AddWaypoint = function(_, map, x, y, o) add = o; add.x, add.y = x, y; return {} end, RemoveWaypoint = function() end }
  G.Target = function() return stop end
  ns.Route.Here = function() return at end
  G.Point()
  local area = ns.Route.Areas(stop)[1]
  check("mobs all over a place are an area, without the straggler", area and area.r > 40 and area.r < 90 and math.abs(area.mx - 40.5) < 0.6, area and area.r)
  check("no dot there, and the arrow says when you're in it", add.minimap == false and add.arrivaldistance == math.floor(area.r) and add.cleardistance == 0 and math.abs(add.x * 100 - area.mx) < 0.01)
  local rim, fill, dot = made[1], made[2], made[3]
  check("too far for the minimap: a small dot at the rim, north", dot.shown and not rim.shown and dot.y > 80 and math.abs(dot.x) < 10)
  at = { c = area.c, x = area.x, y = area.y + 50 }                                -- west of it: the game's y grows to the west
  made.frame.scripts.OnUpdate(made.frame, 1)
  check("close by the area itself is there", rim.shown and fill.shown and not dot.shown and rim.mask and rim.x > 0 and math.abs(rim.y) < 0.01 and math.abs(rim.w - 2 * area.r * 100 / 233) < 0.1)
  GetPlayerFacing = function() return math.pi / 2 end                    -- facing west, on a minimap that turns
  local cvar, read = GetCVar, ns.Read
  ns.Read = function(fn) return fn() end
  GetCVar = function(k) return k == "rotateMinimap" and "1" or nil end
  made.frame.scripts.OnUpdate(made.frame, 1)
  check("on a turning minimap what lies east is behind you", math.abs(rim.x) < 0.01 and rim.y < 0, rim.y)
  GetCVar, GetPlayerFacing, ns.Read = cvar, nil, read
  stop = Stop(false)
  G.Point()
  check("a hand-in has a small dot and no area", add.minimap == true and add.minimap_icon_size == 12 and not made.frame.shown)
  CreateFrame, TomTom, G.Target, ns.Route.Here, Minimap, T.npcs[1001].all = make, tt, target, here, nil, nil
  G.Point()
end

T.me.level, T.me.class, T.me.id = 15, "ROGUE", 4
local rogue = ns.CLASSES.ROGUE
ns.CLASSES.ROGUE = nil
ns.GuideRefresh()
ns.CLASSES.ROGUE = rogue
check("a class without a page says so", win.empty.text:find("no page for rogues", 1, true) and not win.leftWell.shown)
T.me.class, T.me.id = "PALADIN", 2

-- off, and no database
ns.TurnOnGuide(false)
check("off: window and arrow are gone", not win.shown and not T.arrow)
G.plan = nil
ns.GuideCommand("guide")
T.Fire("PLAYER_LOGIN"); T.Fire("QUEST_ACCEPTED"); T.Settle()
check("and nothing is worked out", T.off and not win.shown and not G.plan)
ns.TurnOnGuide(true); T.Settle()
check("on again: the next stop is back", T.arrow and G.plan)
local lib = T.lib
T.lib, G.plan, G.base = nil, nil, nil
ns.GuideCommand("guide"); T.Settle()
check("without QuestieDB it says what is needed", win.empty.text:find("Install and enable QuestieDB", 1, true))
ns.GuideCommand("class")
check("but the class page still works", win.empty.text == "" and win.leftWell.shown)
T.lib, T.me.level = lib, 60
ns.GuideCommand("guide"); T.Settle()
check("level 60 has nowhere to go", win.empty.text:find("highest level", 1, true))
T.End()
