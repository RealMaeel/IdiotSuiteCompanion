-- Learns from play where the leveling guide was wrong. It notes where quests really moved on, and which quests were done although
-- the guide left them out, or dropped although it sent you there. What is certain is put right here, for this character and
-- your others. Whether a quest dropped once is a bad one, the companion's local AI may say from its text (GuideFixes.lua).
local _, ns = ...
local L = {}
ns.Learn = L

local FAR = 400           -- yards from every place the guide knows: then it's a new one
local SAME = 300          -- yards around a new place that still count as the same
local KEEP = 200          -- quests remembered per character

-- { [questID] = { name, text, level, at, out = why the guide left it out, spots = { [work] = { zone, mx, my, n } }, done = minutes,
--   others = quests handed in meanwhile, xp, dropped } }
function L.Mine()
    IdiotPrepDB.learn = IdiotPrepDB.learn or {}
    local id = UnitGUID("player") or "?"
    IdiotPrepDB.learn[id] = IdiotPrepDB.learn[id] or {}
    return IdiotPrepDB.learn[id]
end

-- How it went so far, so that "nothing to correct" can be told from "nothing was seen":
-- { took, left = taken although left out, moved = steps of progress, handed, pace = { time a kill took next to the guess, ... } }
function L.Tally()
    IdiotPrepDB.learnTally = IdiotPrepDB.learnTally or {}
    local id = UnitGUID("player") or "?"
    local t = IdiotPrepDB.learnTally[id] or { took = 0, left = 0, moved = 0, handed = 0, pace = {} }
    IdiotPrepDB.learnTally[id] = t
    return t
end
local function Tick(key) local t = L.Tally(); t[key] = t[key] + 1 end

local function Plan() return ns.Guide.On() and ns.Guide.plan or nil end

local function Note(q)
    local mine = L.Mine()
    local rec = mine[q.id]
    if not rec then
        local n, old = 0, nil
        for id, r in pairs(mine) do n = n + 1; if not old or (r.at or 0) < (mine[old].at or 0) then old = id end end
        if n >= KEEP then mine[old] = nil end
        rec = { name = q.name, text = table.concat(ns.lib.Quest.objectivesText(q.id) or {}, " "), level = UnitLevel("player"), at = time() }
        mine[q.id] = rec
    end
    return rec
end

-- why the guide doesn't have this quest in the zone it is in now; nil when it has it, or when the zone isn't the guide's
local function LeftOut(plan, id)
    local stay = plan.stays and plan.stays[1]
    if not stay or stay.grind or ns.Route.HereZone(plan) ~= stay.zone then return nil end
    for why, list in pairs(ns.Route.LeftOut(plan, stay)) do
        for _, q in ipairs(list) do if q.id == id then return why end end
    end
end

---------------------------------------------------------------------------------------------- watching

local counts = {}         -- [questID] = { [work] = how many so far }

-- Something of a quest moved on here: is this one of the places the guide knows?
local function Moved(plan, q, i, whole)
    local zone, here = ns.Route.HereZone(plan), ns.Route.Here()
    local map = C_Map.GetBestMapForUnit("player")
    local at = zone and here and map and C_Map.GetPlayerMapPosition(map, "player")
    if not at then return end
    for _, s in ipairs(q.work[i].spots) do
        if not s.learned and ns.Route.Dist(s, here) < FAR then return end
    end
    local x, y = at:GetXY()
    local rec = Note(q)
    rec.spots = rec.spots or {}
    local was = rec.spots[i]
    local old = was and ns.Route.Place(was.zone, { was.mx, was.my })
    if old and ns.Route.Dist(old, here) < SAME then
        was.mx, was.my, was.n = (was.mx * was.n + x * 100) / (was.n + 1), (was.my * was.n + y * 100) / (was.n + 1), was.n + 1
    elseif not old or was.n < 2 then
        rec.spots[i] = { zone = zone, mx = x * 100, my = y * 100, n = 1 }
    end
    local now = rec.spots[i]
    if whole then now.whole = true end                                   -- all there was to do: once is enough
    if now.n == 2 or whole then L.Apply(plan) end
end

-- From one kill for a quest to the next, rest and the search for it included. The last 40 tell how fast this character is.
local PACE_MIN, PACE_KEEP, lastKill = 15, 40, {}
local function Killed(plan, q, i)
    local w, key, now = q.work[i], q.id .. ":" .. i, GetTime()
    local gap = lastKill[key] and now - lastKill[key]
    lastKill[key] = now
    if not gap or gap < 3 or gap > 180 or IsInGroup and IsInGroup() then return end
    local me = plan.me
    local usual = { level = me.level, pace = me.usualPace or me.pace }
    local list = L.Tally().pace
    list[#list + 1] = math.floor(100 * gap / (ns.Route.KillSeconds(usual, UnitLevel("player"), w.level > 0 and w.level or nil) * w.factor) + 0.5) / 100
    if #list > PACE_KEEP then table.remove(list, 1) end
end

-- how long a kill takes this character next to what is usual for the class; nil until enough was seen
function L.Pace()
    local list = {}
    for _, v in ipairs(L.Tally().pace) do list[#list + 1] = v end
    if #list < PACE_MIN then return nil end
    table.sort(list)
    return math.min(math.max(list[math.ceil(#list / 2)], 0.6), 1.7)
end

local function Count()
    local plan = Plan()
    if not plan or not plan.quests then return end
    for id, q in pairs(plan.quests) do
        if C_QuestLog.IsOnQuest(id) then
            local first = not counts[id]
            counts[id] = counts[id] or {}
            for i in ipairs(q.work) do
                local o = ns.Route.Objective(q, i)
                local n = o and (o.finished and math.max(o.numRequired or 1, 1) or o.numFulfilled) or 0
                if not first and n > (counts[id][i] or 0) and not (UnitOnTaxi and UnitOnTaxi("player")) then
                    Tick("moved")
                    if q.work[i].kind == "kill" and not q.work[i].itemName and n == (counts[id][i] or 0) + 1 then Killed(plan, q, i) end
                    Moved(plan, q, i, (o.numRequired or 1) <= 1)
                end
                counts[id][i] = n
            end
        else
            counts[id] = nil
        end
    end
end

local function Accepted(...)
    local n, plan = select("#", ...), Plan()
    local id = n > 0 and select(n, ...)                                  -- some clients put the place in the log first
    local q = plan and plan.quests and plan.quests[id]
    if not q then return end
    local why = LeftOut(plan, id)
    Tick("took")
    if why then Tick("left") end
    local rec = L.Mine()[id]
    if why or rec then
        rec = rec or Note(q)
        rec.out, rec.at, rec.dropped, rec.done = why, time(), nil, nil
    end
    counts[id] = nil
    Count()
end

local function HandedIn(id, xp)
    if not id then return end
    local mine, plan = L.Mine(), Plan()
    for other, r in pairs(mine) do if other ~= id and not r.done and not r.dropped then r.others = (r.others or 0) + 1 end end
    local rec, q = mine[id], plan and plan.quests and plan.quests[id]
    counts[id] = nil
    if q then Tick("handed") end
    if not rec then return end
    if not rec.out and not rec.spots then mine[id] = nil return end      -- the guide had it right
    rec.done, rec.dropped = math.max(math.floor((time() - (rec.at or time())) / 60 + 0.5), 1), nil
    rec.xp = tonumber(xp) or q and math.floor(q.xp) or 0
    rec.pays = math.floor(ns.Route.GrindRate(plan and plan.me or ns.Route.Me(ns.lib), UnitLevel("player")) * 60 + 0.5)  -- XP a minute for killing mobs
end

local function Removed(id)
    local plan = Plan()
    local q = plan and plan.quests and plan.quests[id]
    if not q then return end
    local stay, on = plan.stays and plan.stays[1], false
    for _, stop in ipairs(stay and stay.stops or {}) do
        for _, list in ipairs({ stop.work, stop.finish }) do for _, a in ipairs(list) do on = on or a.q.id == id end end
    end
    -- handing in removes it from the log as well
    C_Timer.After(3, function()
        if C_QuestLog.IsOnQuest(id) or C_QuestLog.IsQuestFlaggedCompleted(id) then return end
        local rec = L.Mine()[id]
        if on then Note(q).dropped = true
        elseif rec and rec.spots then rec.out = nil
        elseif rec then L.Mine()[id] = nil end                          -- the guide had left it out, and so did you
    end)
end

---------------------------------------------------------------------------------------------- putting it right

L.SLOW_DONE = 3           -- this many quests done that the guide found too slow: slower ones stay in for this character
L.SLACK = 0.35            -- how good a quest then has to be next to killing mobs (0.6 is usual)

local function AiLeaves(id)
    local file = IdiotLeveling_Fixes
    local v = type(file) == "table" and file.format == 1 and type(file.quests) == "table" and file.quests[id]
    return v == "leave"
end

-- Changes what was read from the quest data. Every correction has to fit that data, or it isn't used.
function L.Apply(plan)
    local did, left, slow = {}, {}, 0
    local me = UnitGUID("player") or "?"
    for guid, list in pairs(IdiotPrepDB.learn or {}) do
        for id, rec in pairs(list) do
            local q = plan.quests[id]
            if rec.out == "slow" and rec.done then
                did[id] = (did[id] or 0) + 1
                -- it paid as well as a quest that is in the route: the guess was wrong
                if (rec.pays or 0) > 0 and (rec.xp or 0) >= 0.6 * rec.pays * rec.done then did[id] = did[id] + 1 end
                if guid == me then slow = slow + 1 end
            end
            if rec.dropped then left[id] = (left[id] or 0) + 1 end
            for i, s in pairs(q and rec.spots or {}) do
                local w = q.work[i]
                local at = w and (s.n >= 2 or s.whole) and s.mx > 0 and s.mx < 100 and s.my > 0 and s.my < 100 and ns.Route.Place(s.zone, { s.mx, s.my })
                local known = not at
                for _, o in ipairs(w and w.spots or {}) do known = known or ns.Route.Dist(o, at) < SAME end
                if not known then
                    at.n, at.learned = s.n, true
                    w.spots[#w.spots + 1] = at
                end
            end
        end
    end
    local before = {}         -- quests that open others are never left out
    for _, q in pairs(plan.quests) do
        for _, ids in ipairs({ q.single or {}, q.all or {}, { q.from }, { q.parent } }) do for _, id in ipairs(ids) do before[math.abs(id)] = true end end
    end
    for id, q in pairs(plan.quests) do
        q.keep = (did[id] or 0) >= 2 or nil
        q.leave = not q.keep and not before[id] and ((left[id] or 0) >= 2 or left[id] and AiLeaves(id)) or nil
        -- it was left out because nobody knew where: now it's known
        if q.lost and not q.needs then
            local all = true
            for _, w in ipairs(q.work) do all = all and #w.spots > 0 end
            if all then q.lost, q.odd = nil, nil end
        end
    end
    plan.me.usualPace = plan.me.usualPace or plan.me.pace
    plan.me.pace = plan.me.usualPace * (L.Pace() or 1)
    plan.slack = slow >= L.SLOW_DONE and L.SLACK or nil
end

ns.On("QUEST_ACCEPTED", Accepted)
ns.On("QUEST_TURNED_IN", HandedIn)
ns.On("QUEST_REMOVED", Removed)
ns.On("QUEST_WATCH_UPDATE", Count)
ns.On("UNIT_QUEST_LOG_CHANGED", function(unit) if unit == "player" then Count() end end)
