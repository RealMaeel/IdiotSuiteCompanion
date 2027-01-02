-- Leveling guide: keeps the plan for this character, the next stop, and the arrow to it. The calculation is in
-- Route.lua and the windows are in GuideWindow.lua.
local _, ns = ...
local G = {}
ns.Guide = G

local function Guid() return UnitGUID("player") or "?" end

function G.On() return IdiotPrepDB and IdiotPrepDB.guide ~= false end

-- what is remembered for this character: zone (being quested in), started (a quest was handed in there), picked (by the player), skip, tracker,
-- arrow, page, x, y
function G.Mine()
    IdiotPrepDB.guides = IdiotPrepDB.guides or {}
    local id = Guid()
    IdiotPrepDB.guides[id] = IdiotPrepDB.guides[id] or {}
    return IdiotPrepDB.guides[id]
end

function G.ZoneName(zone) return zone and C_Map.GetAreaInfo(zone) or "Where you are" end

---------------------------------------------------------------------------------------------- why a zone

local WORDS = { immune = "is immune to your %s", resists = "often resists your %s", ["may resist"] = "may resist your %s",
                ["killed you"] = "has killed you before", ["hits hard"] = "cost you a lot of health before",
                silence = "silences or interrupts you", drain = "drains your mana", disarm = "disarms you",
                thorns = "hurts you when you hit it", flee = "runs away at low health", root = "holds you in place" }

-- The facts that speak for or against a zone: { { key, text, good } }. The local AI chooses from the same list by key,
-- so what it says is always something that was worked out here.
function G.Reasons(plan, stay)
    local out = {}
    local function Add(key, text, good) out[#out + 1] = { key = key, text = text, good = good } end
    if stay.grind then return { { key = "grind", text = "Few good quests at this level: kill mobs near your level on the way.", good = true } } end
    local best, fast = plan.options and plan.options[1], 0
    for _, o in ipairs(plan.options or {}) do fast = math.max(fast, o.rate) end
    if best and stay.rate >= fast * 0.95 then Add("xp", "About the most XP for your time.", true) end
    if (stay.levels or 0) >= 1.5 then
        Add("long", ("Enough quests for about %.1f levels, so less traveling."):format(stay.levels or 0), true)
    end
    if stay.travel < 60 then Add("near", "You're already there.", true)
    elseif stay.travel < 300 then Add("near", "A short trip.", true)
    elseif stay.travel >= 700 then Add("far", "A long trip to get there.", false) end
    if #stay.rewards > 0 then
        Add("rewards", ("%d quest reward%s better than what you wear."):format(#stay.rewards, #stay.rewards == 1 and " that is" or "s that are"), true)
    end
    local bad = stay.killSecs > 0 and stay.badSecs / stay.killSecs or 0
    if bad >= 0.15 then Add("hard", ("About %.0f%% of the fighting is against mobs that are bad for you."):format(bad * 100), false)
    elseif stay.killSecs > 0 then Add("easy", "No mobs known to be bad for your class are in the way.", true) end
    return out
end

-- { "Harvest Golem is immune to your fire", ... }, worst first
function G.Warnings(plan, stay)
    local list, out = {}, {}
    for _, w in pairs(stay.warnings) do list[#list + 1] = w end
    table.sort(list, function(a, b) if a.factor ~= b.factor then return a.factor > b.factor end return a.name < b.name end)
    for i, w in ipairs(list) do
        if i > 3 then break end
        local school = plan.me.school == "physical" and "attacks" or plan.me.school .. " spells"
        out[#out + 1] = w.name .. " " .. (WORDS[w.why] or "takes you longer"):format(school) .. "."
    end
    return out
end

---------------------------------------------------------------------------------------------- the companion's pick

-- The local AI's choice, if it still fits: made not long ago, and a zone that is good by our own calculation too
function G.AiPick(options)
    local file = IdiotLeveling_Picks
    local all = type(file) == "table" and file.format == 1 and type(file.chars) == "table" and file.chars
    local pick = all and all[Guid()]
    if type(pick) ~= "table" or type(pick.zone) ~= "number" or type(pick.level) ~= "number" then return nil end
    if math.abs(UnitLevel("player") - pick.level) > 3 then return nil end
    for _, o in ipairs(options or {}) do
        if o.zone == pick.zone then return o.score >= options[1].score * ns.Route.GOOD and pick or nil end
    end
end

-- Why the first zone was chosen: the AI's reasons that are true right now, or all of ours. Second value: true for the AI's
function G.Why(plan, stay)
    local all = G.Reasons(plan, stay)
    local pick = G.AiPick(plan.options)
    if not pick or G.Mine().picked or pick.zone ~= stay.zone or type(pick.why) ~= "table" then return all, false end
    local out, rest = {}, {}
    for _, key in ipairs(pick.why) do
        for _, r in ipairs(all) do if r.key == key and r.good then out[#out + 1] = r; r.ai = true end end
    end
    if #out == 0 then return all, true end
    for _, r in ipairs(all) do if not r.good then rest[#rest + 1] = r end end
    for _, r in ipairs(rest) do out[#out + 1] = r end                   -- what speaks against it is never left out
    return out, true
end

-- What the companion needs to let the AI choose: only numbers and names worked out here
local function Save(plan)
    local mine, me = G.Mine(), plan.me
    mine.name, mine.class, mine.style, mine.school, mine.level = UnitName("player"), me.classFile, me.style, me.school, UnitLevel("player")
    mine.at, mine.options = time(), {}
    for i, o in ipairs(plan.options or {}) do
        if i > 5 or o.score < plan.options[1].score * ns.Route.GOOD then break end
        local row = { zone = o.zone, name = G.ZoneName(o.zone), score = math.floor(o.score), xp = math.floor(o.rate), quests = o.quests,
                      levels = math.floor(o.levels * 10 + 0.5) / 10, trip = math.floor(o.travel / 60 + 0.5), upgrades = {}, reasons = {},
                      bad = math.floor(100 * (o.killSecs > 0 and o.badSecs / o.killSecs or 0) + 0.5) }
        for _, r in ipairs(o.rewards) do
            row.upgrades[#row.upgrades + 1] = ("%s (%s, %.0f%%)"):format(r.name, ns.Rewards.SLOT_NAMES[r.slot] or "?", math.max(r.gain * 100, 1))
        end
        for _, r in ipairs(G.Reasons(plan, o)) do row.reasons[#row.reasons + 1] = r.key end
        mine.options[i] = row
    end
end

---------------------------------------------------------------------------------------------- the plan

local notes = {}          -- what the box says besides the steps, kept for a few seconds
local function Changed() if ns.GuideRefresh then ns.GuideRefresh() end end

-- What the route is for: nil for leveling, or { show = "important" or "dungeon", key = a quest, "all" or a dungeon }. Without a key
-- nothing is picked yet and the leveling route goes on.
function G.Choice()
    local goal = ns.Goals and G.On() and G.Mine().goal
    return type(goal) == "table" and goal or nil
end
function G.Choose(show, key)
    G.Mine().goal = show and { show = show, key = key } or nil
    G.Replan()
end

-- goes through the important and the dungeon quests, once the route is there: it takes a few seconds
local function Collect(plan)
    if not ns.Goals or plan.goals then return end
    ns.Route.Run("goals", function(breathe) ns.Goals.Collect(plan, breathe) end, function(err)
        if err then
            if not G.said then G.said = true; ns.Print("important quests: " .. tostring(err)) end
            return
        end
        if plan ~= G.plan then return end
        notes = {}
        local first = plan.stays[1]
        if first and not first.goal and next(plan.goals.marks) then G.Update() end
        Changed()
    end)
end

-- zone: also go there first, because the player says so
function G.Replan(zone)
    if not G.On() then return end
    local lib = ns.Library()
    if not lib then Changed() return end
    G.busy, G.err = true, nil
    local plan
    ns.Route.Run("guide", function(breathe)
        local level = UnitLevel("player")
        if G.base and G.base.level == level and not G.base.stale then
            plan = G.base.plan
            plan.me = ns.Route.Me(lib)                                  -- gear and talents may have changed
        else
            plan = ns.Route.Gather(lib, breathe)
            G.base = { plan = plan, level = level }
        end
        local mine = G.Mine()
        if zone then mine.goal = nil end
        if zone then mine.picked, mine.zone, mine.started = zone, zone, nil end
        mine.skip = mine.skip or {}
        plan.skip = mine.skip
        if ns.Learn then ns.Learn.Apply(plan) end                       -- what play has shown to be wrong. A new file: not there before WoW restarts
        local choice = G.Choice()
        if choice and choice.key then
            local s = ns.Route.Start(plan)                              -- also reads what is in the quest log
            ns.Goals.Collect(plan, breathe)
            local goal = ns.Goals.Goal(plan, choice)
            if goal then
                local path = ns.Goals.Path(plan, goal, breathe)
                path.choice = choice
                plan.stays, plan.options, plan.picked = { path }, {}, nil
                G.from, G.inside, G.plan = s.pos, ns.Route.HereZone(plan), plan
                return
            end
            choice.key = nil                                            -- not there any more
        end
        ns.Route.Plan(plan, breathe, mine.zone, mine.picked == mine.zone)
        G.from, G.inside = ns.Route.Here(), ns.Route.HereZone(plan)
        if not plan.picked then mine.picked, mine.zone, mine.started = nil, nil, nil end      -- that zone is done
        -- the AI's pick, unless the player chose or is in the middle of a zone
        local ai = not mine.picked and not mine.started and G.AiPick(plan.options)
        if ai and not (plan.stays[1] and plan.stays[1].zone == ai.zone) then ns.Route.Plan(plan, breathe, ai.zone) end
        local first = plan.stays[1]
        local now = first and not first.grind and first.zone or nil
        if now ~= mine.zone then mine.zone, mine.started = now, nil end
        G.plan = plan
        Save(plan)
    end, function(err)
        G.busy = false
        if err then
            G.err = err
            if not G.said then G.said = true; ns.Print("leveling guide: " .. tostring(err)) end
        end
        G.Point()
        Changed()
        if not err and ns.Learn then ns.Learn.ReadNotes() end
        if not err then Collect(plan) end
        -- rewards the game was still fetching: once more when they are in
        if plan and (plan.waiting or 0) > 0 and (G.again or 0) < 3 then
            G.again = (G.again or 0) + 1
            G.base.stale = true
            C_Timer.After(4, function() G.Replan() end)
        end
    end)
    Changed()
end

-- After a quest was taken, moved on or handed in, or you've moved: only the zone is gone through again, from where you stand
function G.Update()
    local plan = G.plan
    local first = plan and plan.stays and plan.stays[1]
    if not G.On() or not first or G.busy then return end
    if first.grind then G.Replan() return end
    local stay
    if first.goal then
        ns.Route.Run("stay", function(breathe)
            G.from, G.inside = ns.Route.Start(plan).pos, ns.Route.HereZone(plan)
            stay = ns.Goals.Path(plan, ns.Goals.Goal(plan, first.choice), breathe)
            stay.choice = first.choice
        end, function(err)
            if err or G.plan ~= plan or G.busy or plan.stays[1] ~= first then return end
            plan.stays[1] = stay
            G.Point()
            Changed()
        end)
        return
    end
    ns.Route.Run("stay", function(breathe)
        local s = ns.Route.Start(plan)
        G.from, G.inside = s.pos, ns.Route.HereZone(plan)
        if G.inside ~= first.zone then ns.Route.Arrive(s, first.zone) end
        s.way = first.way
        s.aim = first.stops[1]                                          -- what you're on your way to
        stay = ns.Route.BestStay(plan, s, first.zone, breathe)
    end, function(err)
        if err or G.plan ~= plan or G.busy then return end              -- the whole route is being worked out anew
        if not stay then G.Replan() return end                          -- this zone is done
        -- travel and XP an hour stay as they were when the zone was chosen
        stay.travel = G.inside == first.zone and 0 or first.travel
        stay.rate, stay.levels, stay.score = first.rate, stay.xp / ns.Route.XpForLevel(stay.from), first.score
        plan.stays[1] = stay
        G.Point()
        Changed()
    end)
end

function G.UpdateSoon()
    if G.queued or not G.plan then return end
    G.queued = true
    C_Timer.After(1, function()
        G.queued = false
        G.Update()
    end)
end

local pin          -- the point the arrow is on: { key, wide = radius of an area, tomtom = waypoint, own = true, lost = true }

-- Keeps the route with you: worked out anew once you've gone some way, and in another zone also which zone comes next
local MOVED = 100
-- Is something ready to be handed in closer by now than the next stop?
local function Passing(stay, here)
    local next = stay.stops[1]
    if not next or next.trip or next.c ~= here.c then return false end
    local far = ns.Route.Closer(ns.Route.Dist(here, next))
    for i, stop in ipairs(stay.stops) do
        if i > 1 and not stop.trip and stop.c == here.c and ns.Route.Dist(here, stop) < far then
            for _, a in ipairs(stop.finish) do if stay.ready and stay.ready[a.q.id] then return true end end
        end
    end
    return false
end

function G.Follow()
    local plan = G.plan
    if not plan or not plan.stays[1] or G.busy or not G.On() then return end
    if UnitOnTaxi and UnitOnTaxi("player") or InCombatLockdown and InCombatLockdown() then return end
    local here, zone = ns.Route.Here(), ns.Route.HereZone(plan)
    if not here then return end
    if zone ~= G.inside and zone ~= plan.stays[1].zone and not plan.stays[1].goal and not G.OnTrip(zone) then G.Replan() return end
    if pin and (pin.lost or pin.key ~= G.PinKey(G.Target())) then G.Point() end
    if zone ~= G.inside or not G.from or G.from.c ~= here.c or ns.Route.Dist(G.from, here) >= MOVED
        or ns.Route.Dist(G.from, here) >= 15 and Passing(plan.stays[1], here) then G.Update() end
end

-- Is this a zone the route only goes to for handing something in?
function G.OnTrip(zone)
    local first = G.plan and G.plan.stays and G.plan.stays[1]
    for _, stop in ipairs(first and first.stops or {}) do if stop.trip and stop.zone == zone then return true end end
    return false
end

-- Questing in another zone than the guide said: it goes on there, while that zone is good enough
local function Working()
    local plan, mine = G.plan, G.Mine()
    if not plan or not G.On() or plan.stays[1] and plan.stays[1].goal then return end
    local zone = ns.Route.HereZone(plan)
    if not zone or zone == mine.zone or mine.picked or G.OnTrip(zone) then return end
    for _, o in ipairs(plan.options or {}) do
        if o.zone == zone then mine.zone, mine.started = zone, nil; C_Timer.After(1, function() G.Replan() end) return end
    end
end

-- Leaves out every quest of the next stop from now on, for one that can't be done or isn't wanted
function G.Skip()
    local stop = G.Target()
    if not stop then return end
    local mine = G.Mine()
    mine.skip = mine.skip or {}
    for _, list in ipairs({ stop.finish, stop.start, stop.work }) do for _, a in ipairs(list) do mine.skip[a.q.id] = true end end
    G.plan.skip = mine.skip
    G.Update()
end

function G.Unskip()
    G.Mine().skip = {}
    if ns.Learn then ns.Learn.TakeBack() end
    G.Replan()
end

---------------------------------------------------------------------------------------------- the next stop

function G.NextStop()
    local first = G.plan and G.plan.stays and G.plan.stays[1]
    return first and first.stops[1], first
end

-- How far a piece of work is by the quest log, such as "1/3"; nil when the quest isn't taken yet or has nothing to count
local function Progress(q, i)
    local o = q.work[i].kind ~= "go" and C_QuestLog.IsOnQuest(q.id) and ns.Route.Objective(q, i)
    local want = o and o.numRequired or 0
    if want < 1 then return nil end
    return ("%d/%d"):format(math.min(o.finished and want or o.numFulfilled or 0, want), want)
end

-- what kind of work it is, at a glance: the same signs as on nameplates. The words say it as well.
local ICONS = {}
for kind, file in pairs(ns.SIGNS) do ICONS[kind] = "|T" .. file .. ":14:14:0:0:64:64:5:59:5:59|t " end

-- a quest that is only in the route because of a world buff says so
local function Buffed(q) return q.buff and (" (OK with %s)"):format(q.buff) or "" end

-- What to do at a stop: { { kind = "finish" | "start" | "work", text, count = "1/3", icon } }
-- counting: with a count, the text leaves out how many ("1/3" already says it)
function G.StopLines(stop, counting)
    local out = {}
    local new = {}
    for _, a in ipairs(stop.start) do new[a.q.id] = true end
    for _, a in ipairs(stop.finish) do
        if not new[a.q.id] then out[#out + 1] = { kind = "finish", tag = a.q.must, text = a.q.name, who = a.at.who, q = a.q, at = a.at } end
    end
    for _, a in ipairs(stop.start) do
        local item = a.at.item                                          -- it starts with an item, which someone gives you or a mob drops
        out[#out + 1] = { kind = "start", tag = a.q.must, text = a.q.name .. (item and (" (starts with the %s, %s %s)"):format(item, a.at.drops and "dropped by" or "from", a.at.who) or "") .. (a.to and (" (for %s)"):format(G.ZoneName(a.to)) or "") .. Buffed(a.q), who = a.at.who, q = a.q, at = a.at }
    end
    for _, a in ipairs(stop.finish) do                                  -- taken a few steps away
        if new[a.q.id] then out[#out + 1] = { kind = "finish", tag = a.q.must, text = a.q.name, who = a.at.who, q = a.q, at = a.at } end
    end
    for _, a in ipairs(stop.work) do
        local w, text = a.q.work[a.i], nil
        local count = Progress(a.q, a.i)
        local n = not (counting and count) and w.count and w.count > 1 and w.count .. " " or ""
        if w.kind == "kill" then
            text = w.itemName and ("Loot %s%s from %s"):format(n, w.itemName, w.from or w.name) or "Kill " .. n .. w.name
        elseif w.kind == "gather" then
            text = "Pick up " .. n .. (w.itemName or "?") .. " from " .. (w.from and w.from ~= w.itemName and w.from or "the ground")
        elseif w.say then text = w.say
        elseif w.kind == "go" then text = (w.slow and "Follow the quest: " or "Go here for ") .. a.q.name
        else text = "Use " .. n .. w.name end
        text = text .. Buffed(a.q)
        if a.at.learned then text = text .. " (where you found it before)" end
        out[#out + 1] = { kind = "work", tag = a.q.must, group = w.elite and not stop.inside, text = text, quest = a.q.name, count = count, q = a.q, i = a.i, at = a.at, icon = ICONS[w.kind == "kill" and w.itemName and "loot" or w.kind == "go" and w.slow and "escort" or w.kind] }
    end
    return out
end

-- Why quests of a zone aren't in the route: { { text, { quest, ... } }, ... }
local OUT = { { "skipped", "You skipped" }, { "hard", "Too hard at this level, you said" }, { "buffs", "Fine with world buffs, you said" }, { "long", "Take too long, you said" }, { "where", "Not where the guide thought, you said" },
              { "learned", "You dropped them before" }, { "refused", "Not offered to you when you were there (reputation or another quest may be missing)" }, { "rep", "Need reputation" }, { "after", "Open after other quests" }, { "later", "Too high for you now" },
              { "handin", "Ready to hand in, when you're in that zone" }, { "away", "Lead to another zone" }, { "slow", "Slower than killing mobs" }, { "low", "Too low, hardly any XP" },
              { "item", "Start from an item a mob may drop" }, { "odd", "Need things to buy, make or find" }, { "group", "Only with a group" } }
function G.LeftOut(plan, stay)
    local by, out = ns.Route.LeftOut(plan, stay), {}
    for _, o in ipairs(OUT) do
        local list = by[o[1]]
        if list and o[1] == "rep" then                                  -- a line for each reputation
            local at = {}
            for _, q in ipairs(list) do
                if not at[q.lacks] then at[q.lacks] = {}; out[#out + 1] = { "Need " .. q.lacks, at[q.lacks] } end
                table.insert(at[q.lacks], q.name)
            end
        elseif list then
            local names = {}
            for i, q in ipairs(list) do names[i] = q.name .. (o[1] == "handin" and " (" .. G.ZoneName(q.finish[1].zone) .. ")" or o[1] == "later" and (" (from level %d)"):format(q.fromLevel)
                or (o[1] == "hard" or o[1] == "buffs") and q.back and (" (from level %d)"):format(q.back) or "") end
            out[#out + 1] = { o[2], names }
        end
    end
    return out
end

-- How to get to a stop that isn't in the zone you're in: the flight master to go to first (or nil), and the words for it
function G.Way(stop)
    if not G.plan or UnitOnTaxi and UnitOnTaxi("player") then return nil end
    local here = ns.Route.Here()
    if not here or stop.inside and IsInInstance and IsInInstance() then return nil end
    local zone, inside = G.ZoneName(stop.zone), ns.Route.HereZone(G.plan)
    if here.c ~= stop.c then
        if type(here.c) == "string" or type(stop.c) == "string" then return nil, "Go to " .. zone end
        return nil, "Go to " .. zone .. ", on the other continent (ship or zeppelin)"
    end
    local master, land = ns.Route.Flight(here, stop, UnitLevel("player"))
    if master then return master, ("Fly to %s: talk to %s"):format(land.place or G.ZoneName(land.zone), master.who) end
    if inside ~= stop.zone then return nil, "Go to " .. zone end
end

-- What can be handed in elsewhere but isn't the next stop: { "Quest in Zone", ... }
function G.Later(stop, stay)
    local out, now = {}, {}
    for _, a in ipairs(stop and stop.finish or {}) do now[a.q.id] = true end
    for _, q in ipairs(stay and not stay.grind and ns.Route.Later(G.plan, stay.zone) or {}) do
        if not now[q.id] then out[#out + 1] = q.name .. ", in " .. G.ZoneName(q.finish[1].zone) end
    end
    return out
end

-- What stands in the way in the quest log: { text, ... }
function G.LogTrouble(stay)
    local out, s = {}, ns.Route.Start(G.plan, true)
    for _, q in pairs(s.failed) do
        if not (G.plan.skip and G.plan.skip[q.id]) then out[#out + 1] = q.name .. " failed: abandon it, then take it again" end
    end
    table.sort(out)
    local n, drop = s.other, nil
    for _ in pairs(s.log) do n = n + 1 end
    if n >= ns.Route.LogSize() then
        local use = {}
        for _, stop in ipairs(stay and stay.stops or {}) do
            for _, list in ipairs({ stop.work, stop.finish }) do for _, a in ipairs(list) do use[a.q.id] = not a.q.group or stay.ready and stay.ready[a.q.id] or false end end
        end
        for _, q in ipairs(ns.Route.Later(G.plan, 0)) do use[q.id] = true end   -- done already: a waste to drop
        for id in pairs(s.log) do
            local q = G.plan.quests[id]
            if not use[id] and (not drop or q.level < drop.level or q.level == drop.level and id < drop.id) then drop = q end
        end
        out[#out + 1] = "Quest log full" .. (drop and (": drop " .. drop.name .. (drop.group and ", it takes a group" or ", it isn't on your route")) or ": hand something in first")
    end
    return out
end

function G.StopTitle(stop)
    local lines = G.StopLines(stop)
    local first = lines[1]
    if not first then return "Next stop" end
    if first.kind ~= "work" then return first.who or "Quest giver" end
    return first.text
end

-- what is special about a line's quest: only said in the leveling route, where it stands among others
function G.Tag(line, stay)
    local T = IdiotSuiteStyle.text
    return (line.group and T.need .. " (bring a group)|r" or "") .. (line.tag and not stay.goal and ns.Goals and T.accent .. " (" .. ns.Goals.About(G.plan, line.q) .. ")|r" or "")
end

-- an important quest to go for that the route here doesn't have
function G.Tip(stay)
    if stay.goal or not (ns.Goals and G.plan.goals) then return nil end
    local has = {}
    for _, stop in ipairs(stay.stops) do
        for _, list in ipairs({ stop.start, stop.work, stop.finish }) do for _, a in ipairs(list) do has[a.q.id] = true end end
    end
    for _, t in ipairs(ns.Goals.First(G.plan)) do
        local inside = has[t.q.id]
        for _, p in ipairs(ns.Goals.Before(G.plan, t.q) or {}) do inside = inside or has[p.id] end
        if not inside then return t end
    end
end

-- What other quests in the log need and can be had right here; the quests of this stop say so themselves
function G.ItemsHere(stop)
    if not ns.Sources then return {} end                                     -- updated with only a /reload
    local skip = {}
    for _, a in ipairs(stop.work) do skip[a.q.id] = true end
    local ok, lines = pcall(ns.Sources.Here, skip)
    return ok and lines or {}
end

-- What the box says about a stop, line by line: { { text, step = a line of G.StopLines, or nil } }. Asked again twice a second, so the counts move as you loot and kill.
function G.BoxLines(stop, stay)
    local T, after = IdiotSuiteStyle.text, stay.stops[1] == stop and stay.stops[2] or stay.stops[1]
    local lines, out, _, way = G.StopLines(stop, true), {}, G.Way(stop)
    if notes.stay ~= stay or notes.stop ~= stop or GetTime() - notes.at > 5 then
        notes = { stay = stay, at = GetTime(), trouble = G.LogTrouble(stay), later = stay.goal and {} or G.Later(stop, stay), tip = G.Tip(stay), stop = stop, also = stay.goal and {} or ns.Route.Also(G.plan, stop, stay), here = G.ItemsHere(stop) }
    end
    for _, text in ipairs(notes.trouble) do out[#out + 1] = { T.need .. text .. "|r" } end
    if way then out[#out + 1] = { T.accent .. way .. "|r" } end
    if stop.inside then out[#out + 1] = { T.accent .. "Inside " .. stop.inside.name .. ", with a group|r" } end
    for i, l in ipairs(lines) do
        if i > 6 then out[#out + 1] = { T.dim .. ("and %d more|r"):format(#lines - 6) } break end
        out[#out + 1] = { step = G.plan.quests[l.q.id] and l or nil, (l.kind == "finish" and T.gold .. "Hand in|r " or l.kind == "start" and T.gold .. "Take|r " or "")
            .. (l.icon or "") .. (l.count and T.accent .. l.count .. "|r  " or "") .. l.text
            .. (l.who and l.who ~= lines[1].who and T.dim .. (l.kind == "finish" and " to " or " from ") .. l.who .. "|r" or "") .. G.Tag(l, stay) }
    end
    if after then out[#out + 1] = { T.dim .. "Then: " .. G.StopTitle(after) .. (after.zone ~= stop.zone and ", in " .. G.ZoneName(after.zone) or "") .. "|r" } end
    for _, text in ipairs(notes.here) do out[#out + 1] = { text } end
    if stay.putoff and stay.stops[1] == stop then
        out[#out + 1] = { T.dim .. ("Wait with %s: more quests open for that area first"):format(stay.putoff[1].name) .. "|r" }
    end
    for i, q in ipairs(notes.also) do
        if i <= 2 then out[#out + 1] = { T.gold .. "With a group, also take|r " .. q.name .. T.dim .. " from " .. (q.start[1].who or "?") .. ": it's on your way|r" } end
    end
    local tip = not stay.goal and notes.tip
    if tip then out[#out + 1] = { T.dim .. "Open to you: " .. tip.q.name .. " (" .. ns.Goals.What(G.plan, tip) .. ")|r" } end
    local later = notes.later
    if later[1] and not (after and after.trip) then
        out[#out + 1] = { T.dim .. "Hand in later: " .. later[1] .. (#later > 1 and (" and %d more"):format(#later - 1) or "") .. "|r" }
    end
    return out
end

-- the quest, when all there is to do is work for one: the lines below say what
function G.BoxHead(stop)
    local lines, quest = G.StopLines(stop), nil
    for _, l in ipairs(lines) do
        if l.kind ~= "work" or quest and l.quest ~= quest then return G.StopTitle(stop) end
        quest = l.quest
    end
    return quest or G.StopTitle(stop)
end

function G.Yards(stop)
    local here = ns.Route.Here()
    local to = G.Way(stop) or stop
    if not here or here.c ~= to.c then return nil end
    return ns.Route.Dist(here, to)
end

-- The arrow: TomTom's when it is installed, otherwise the game's own map pin. It has its own option, apart from the box.
local aim
local function Key(stop) return ("%d:%.1f:%.1f"):format(stop.area, stop.mx, stop.my) end

-- what the arrow points to for a stop: the stop, or the flight master to go to first
function G.PinKey(stop)
    if not stop then return nil end
    local master = G.Way(stop)
    return Key(stop) .. (master and " by " .. master.id or ""), master
end

-- Another addon that keeps taking TomTom's arrow. It has its own switch, so the player decides.
function G.Rival()
    local a = G.HasTomTom() and G.Mine().arrow and QuestieAutomaticArrow
    return a and a.SetAutoEnabled and type(QuestieAutomaticArrowDB) == "table" and QuestieAutomaticArrowDB.enabled and "Questie Automatic Arrow" or nil
end
function G.StopRival()
    if G.Rival() then pcall(QuestieAutomaticArrow.SetAutoEnabled, QuestieAutomaticArrow, false, "Idiot Leveling") end
    if pin then pin.lost = true end
    G.Point()
    if ns.GuideRefresh then ns.GuideRefresh() end
end

-- When the arrow jumped elsewhere by itself (TomTom goes on to the closest point it knows), it is fetched back. A point that the
-- player or another addon set is left alone until the next stop changes.
local watching
local function Watch()
    if watching or not TomTom.RegisterCallback then return end
    watching = pcall(TomTom.RegisterCallback, G, "ArrowTargetChanged", function(_, uid)
        if not pin or not pin.tomtom then return end
        local from = type(uid) == "table" and uid.from
        pin.lost = uid ~= pin.tomtom and (not uid or from == "TomTom/poi") or nil
    end)
end

function G.HasTomTom() return TomTom and TomTom.AddWaypoint and true or false end

-- The stop the box and the arrow show: the one that was clicked, as long as there is something to do there and you don't walk
-- away from it, else the next one
local AWAY = 150
function G.Target()
    local stop, stay = G.NextStop()
    for _, s in ipairs(aim and stay and stay.stops or {}) do
        if Key(s) == aim.key then
            local here = ns.Route.Here()
            local far = here and here.c == s.c and ns.Route.Dist(here, s)
            if far then aim.near = math.min(aim.near or far, far) end
            if not far or far <= aim.near + AWAY or s == stop then return s, stay end
        end
    end
    aim = nil
    return stop, stay
end

function G.SetArrow(on)
    G.Mine().arrow = on and true or false
    if not on then aim = nil end
    if on and G.On() and not G.plan and not G.busy then G.Replan() end
    G.Point()
    if ns.GuideRefresh then ns.GuideRefresh() end
end

function G.PointTo(stop)
    aim = { key = Key(stop) }
    G.SetArrow(true)
end

-- The area to be in, on the minimap: mobs and things to pick up are all over a place, a dot would say "exactly here". Beyond the
-- minimap's rim a small dot shows the way.
local DISC, RIM, FILL = "Interface\\CharacterFrame\\TempPortraitAlphaMask", 0.35, 0.18
local ZOOM = { [0] = 233, 200, 167, 133, 100, 67 }                       -- yards from the middle to the rim, for clients that don't say
local shade
local function Disc(alpha, sub)
    local t = shade:CreateTexture(nil, "ARTWORK", nil, sub)
    t:SetTexture(DISC)
    t:SetVertexColor(0.25, 0.65, 1, alpha)
    return t
end

local function Draw()
    local here = ns.Route.Here()
    local reach = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius() or ZOOM[Minimap:GetZoom()]
    local turn = GetCVar and GetCVar("rotateMinimap") == "1" and ns.Read(GetPlayerFacing) or 0
    local half = Minimap:GetWidth() / 2
    local px, sin, cos = half / (reach or 233), math.sin(turn), math.cos(turn)
    for i, d in ipairs(shade.discs) do
        local a = shade.areas[i]
        local on = a and here and here.c == a.c
        d.rim:SetShown(on or false); d.fill:SetShown(on or false); d.dot:SetShown(false)
        if on then
            local east, north = (here.y - a.y) * px, (a.x - here.x) * px    -- the game's x goes north, its y goes west
            local x, y = east * cos + north * sin, north * cos - east * sin
            local far = math.sqrt(x * x + y * y)
            if far - a.r * px > half * 0.92 then
                d.rim:Hide(); d.fill:Hide()
                if i == 1 then
                    d.dot:Show()
                    d.dot:SetPoint("CENTER", Minimap, "CENTER", x / far * half * 0.92, y / far * half * 0.92)
                end
            else
                local size = math.max(a.r * px * 2, 10)
                d.rim:SetSize(size, size); d.fill:SetSize(math.max(size - 5, 4), math.max(size - 5, 4))
                d.rim:SetPoint("CENTER", Minimap, "CENTER", x, y); d.fill:SetPoint("CENTER", Minimap, "CENTER", x, y)
            end
        end
    end
end

function G.Shade(areas)
    if not Minimap or not (areas[1] or shade) then return end
    if not shade then
        shade = CreateFrame("Frame", nil, Minimap)
        shade:SetAllPoints(Minimap)
        shade:SetFrameLevel(Minimap:GetFrameLevel() + 1)
        shade:SetClipsChildren(true)
        shade.discs, shade.wait = {}, 0
        shade.mask = shade:CreateMaskTexture()
        shade.mask:SetTexture(DISC, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        shade.mask:SetAllPoints(Minimap)
        shade:SetScript("OnUpdate", function(self, passed)
            self.wait = self.wait - passed
            if self.wait > 0 then return end
            local ok = pcall(Draw)                                       -- the game may keep your position to itself for a while
            self.wait = ok and 0.03 or 2
            self:SetAlpha(ok and 1 or 0)
        end)
    end
    shade.areas = areas
    for i = #shade.discs + 1, #areas do
        local d = { rim = Disc(RIM, 1), fill = Disc(FILL, 2), dot = Disc(1, 3) }
        d.dot:SetSize(8, 8)
        shade.discs[i] = d
        if not GetMinimapShape or GetMinimapShape() == "ROUND" then d.rim:AddMaskTexture(shade.mask); d.fill:AddMaskTexture(shade.mask) end
    end
    shade:SetShown(areas[1] ~= nil)
    shade.wait = 0
    if areas[1] then pcall(Draw) end
end

function G.Point()
    local stop = G.On() and G.Mine().arrow and G.Target() or nil
    local key, master = G.PinKey(stop)
    local areas = stop and not master and not stop.inside and ns.Route.Areas(stop) or {}
    G.Shade(areas)
    -- people to talk to in the same stop keep their dot; what is spread out is an area, and the arrow says when you're in it
    local area = stop and #stop.start + #stop.finish == 0 and areas[1] or nil
    if pin and pin.key == key and pin.wide == (area and area.r) then
        -- TomTom takes a waypoint away on arrival: put it back once you've wandered off with work left there
        local gone = pin.tomtom and TomTom.IsValidWaypoint and not TomTom:IsValidWaypoint(pin.tomtom)
        if gone and (G.Yards(stop) or 0) < math.max(100, area and area.r or 0) or not gone and not pin.lost then return end
    end
    if pin then
        if pin.tomtom and TomTom and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, pin.tomtom) end
        if pin.own and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
        pin = nil
    end
    local to = master or area or stop
    local map = to and ns.Route.Transform(to.area).map
    if not map then return false end
    pin = { key = key, wide = area and area.r }
    if G.HasTomTom() then
        Watch()
        local ok, id = pcall(TomTom.AddWaypoint, TomTom, map, to.mx / 100, to.my / 100,
            { title = master and select(2, G.Way(stop)) or G.StopTitle(stop), from = "Idiot Leveling", persistent = false, minimap = not area, minimap_icon_size = 12, world = true, crazy = true,
              cleardistance = area and 0 or nil, arrivaldistance = area and math.floor(area.r) or nil })
        pin.tomtom = ok and id or nil
    elseif C_Map.SetUserWaypoint and UiMapPoint then
        pin.own = pcall(function()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, to.mx / 100, to.my / 100))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
        end)
    end
    return (pin.tomtom or pin.own) and true or false
end

---------------------------------------------------------------------------------------------- the class page

-- What the class page shows, or nil and why not. page: a spec of the class
function G.ClassPage(page)
    local _, class = UnitClass("player")
    local c = ns.CLASSES[class]
    if not c then return nil, class end
    local key = page or G.Mine()[ns.Talents.PageKey()] or c.pages[ns.TalentTree()] or c.order[1]
    local spec, level = c[key], UnitLevel("player")
    if not spec then key, spec = c.order[1], c[c.order[1]] end
    local out = { key = key, spec = spec, class = c, level = level, now = {}, later = {}, before = {}, always = {}, notes = {} }
    local function Add(list, to)
        for _, e in ipairs(list) do
            if level < e[2] then
                out.later[#out.later + 1] = e
            elseif not e["until"] or level < e["until"] then
                to[#to + 1] = e
            end
        end
    end
    Add(spec.before, out.before)
    Add(spec.fight, out.now)
    Add(c.always, out.always)
    table.sort(out.later, function(a, b) if a[2] ~= b[2] then return a[2] < b[2] end return a[1] < b[1] end)
    for _, n in ipairs(spec.notes) do if level >= n[1] - 1 then out.notes[#out.notes + 1] = n[2] end end
    local ok, ranks, _, tree = pcall(ns.Talents.Ranks)
    out.ranks = ok and ranks or nil
    local order, from = ns.Talents.Order(class, key)
    out.from = from
    if out.ranks then
        out.talents = ns.Talents.Next(class, order, out.ranks, 14)
        if level >= ns.Route.MAX and ns.Talents.Free(nil, tree) == 0 then out.talents = {} end     -- no more points to come
    else
        out.talents = ns.Talents.Next(class, order, {}, 51)          -- unknown: the whole order
        for i = #out.talents, 1, -1 do if out.talents[i].level <= level then table.remove(out.talents, i) end end
    end
    return out
end

function G.SpellName(e)
    return C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(e[1]) or "Spell " .. e[1]
end

---------------------------------------------------------------------------------------------- events

ns.On("PLAYER_LOGIN", function()
    if G.On() and (G.Mine().tracker or G.Mine().arrow) then C_Timer.After(5, function() G.Replan() end) end
    if C_Timer.NewTicker then C_Timer.NewTicker(3, G.Follow) end
end)
for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_WATCH_UPDATE", "UNIT_QUEST_LOG_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
    ns.On(e, function(unit)
        if e == "UNIT_QUEST_LOG_CHANGED" and unit ~= "player" then return end
        G.UpdateSoon()
    end)
end
ns.On("QUEST_ACCEPTED", Working)
ns.On("QUEST_TURNED_IN", function()
    Working()
    if G.plan and G.On() and ns.Route.HereZone(G.plan) == G.Mine().zone then G.Mine().started = true end
end)
-- Reputation that was missing and is there now, or the other way round: the quests are gone through again
local asked = false
local function Reputation()
    asked = false
    local plan, lib = G.plan, ns.lib
    if not plan or not lib or not G.On() then return end
    if G.busy then return G.RepSoon() end
    local open, changed = 0, false
    for id, was in pairs(plan.repOf or {}) do
        local lacks = ns.Lacks(lib, id) ~= nil
        if lacks ~= was then
            plan.repOf[id], changed = lacks, true
            if was then for _, r in ipairs(plan.rep) do if r == id then open = open + 1 end end end
        end
    end
    if not changed then return end
    if open > 0 then ns.Print(("your reputation opened %d quest%s the guide can use."):format(open, open == 1 and "" or "s")) end
    G.refused = {}
    if G.base then G.base.stale = true end
    G.Replan()
end
function G.RepSoon()
    if asked or not G.plan then return end
    asked = true
    C_Timer.After(3, Reputation)
end
ns.On("UPDATE_FACTION", G.RepSoon)

-- Someone the route goes to was talked to, and doesn't offer the quest: QuestieDB doesn't know every reputation or condition.
-- The route goes on without it until the next level or a change in reputation.
G.refused = {}
local handed = -99         -- a follow-up can take a moment after a hand-in
ns.On("QUEST_TURNED_IN", function() handed = GetTime() end)
ns.On("QUEST_ACCEPTED", function(...) G.refused[select("#", ...) > 0 and select(select("#", ...), ...) or 0] = nil end)
local function Talked(offered)
    if GetTime() - handed < 10 then return end
    local npc, plan = ns.NpcIdFromGUID(ns.Read(UnitGUID, "npc")), G.plan
    local stay = plan and plan.stays and plan.stays[1]
    if not npc or not stay or not G.On() or not ns.lib then return end
    local names, back, seen = {}, false, {}
    for id in pairs(offered) do if G.refused[id] then G.refused[id] = nil; back = true end end
    for _, stop in ipairs(stay.stops) do
        for _, a in ipairs(stop.start) do
            local q, here = a.q, false
            for _, who in ipairs((ns.lib.Quest.startedBy(q.id) or {})[1] or {}) do here = here or who == npc end
            if here and not seen[q.id] and not offered[q.id] and not G.refused[q.id] and q.need <= UnitLevel("player") and not C_QuestLog.IsOnQuest(q.id)
                and not C_QuestLog.IsQuestFlaggedCompleted(q.id) and not ns.Earlier(ns.lib, q.id) then
                seen[q.id], G.refused[q.id] = true, true
                names[#names + 1] = q.name
            end
        end
    end
    if #names > 0 then
        ns.Print(("%s isn't offered to you here yet. It may take reputation or another quest first, so the route goes on without it."):format(table.concat(names, ", ")))
    end
    if #names > 0 or back then G.Replan() end
end
ns.On("GOSSIP_SHOW", function()
    local I, offered = C_GossipInfo, {}
    if not (I and I.GetAvailableQuests and I.GetActiveQuests) then return end
    for _, get in ipairs({ I.GetAvailableQuests, I.GetActiveQuests }) do
        local list = ns.Read(get)
        if type(list) ~= "table" then return end                        -- it doesn't say: nothing to conclude
        for _, q in ipairs(list) do if q.questID then offered[q.questID] = true end end
    end
    Talked(offered)
end)
ns.On("QUEST_GREETING", function()
    if not (GetNumAvailableQuests and GetAvailableQuestInfo and GetNumActiveQuests and GetActiveQuestID) then return end
    local offered = {}
    for i = 1, GetNumAvailableQuests() do
        local id = select(5, GetAvailableQuestInfo(i))
        if not id then return end
        offered[id] = true
    end
    for i = 1, GetNumActiveQuests() do offered[GetActiveQuestID(i) or 0] = true end
    Talked(offered)
end)
ns.On("PLAYER_LEVEL_UP", function() G.refused = {} end)
ns.On("PLAYER_LEVEL_UP", function() if G.plan and G.On() then C_Timer.After(2, function() G.Replan() end) end end)
