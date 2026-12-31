-- Learns from play where the leveling guide was wrong. It notes where quests really moved on, and which quests were done although
-- the guide left them out, or dropped although it sent you there. What is certain is put right here, for this character and
-- your others. Whether a quest dropped once is a bad one, the companion's local AI may say from its text (GuideFixes.lua).
local _, ns = ...
local L = {}
ns.Learn = L
local Forget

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

-- did the player say something about it?
function L.Said(rec) return rec.hard or rec.long or rec.bad or rec.did end

-- why the guide doesn't have this quest in the zone it is in now; nil when it has it, or when the zone isn't the guide's
local function LeftOut(plan, id)
    local stay = plan.stays and plan.stays[1]
    if not stay or stay.grind or stay.goal or ns.Route.HereZone(plan) ~= stay.zone then return nil end
    for why, list in pairs(ns.Route.LeftOut(plan, stay)) do
        for _, q in ipairs(list) do if q.id == id then return why end end
    end
end

---------------------------------------------------------------------------------------------- watching

local counts = {}         -- [questID] = { [work] = how many so far }

-- where the player stands: zone, its map's coordinates (0 to 100), and the place in the world
local function Standing(plan)
    local zone, here = ns.Route.HereZone(plan), ns.Route.Here()
    local map = C_Map.GetBestMapForUnit("player")
    local at = zone and here and map and C_Map.GetPlayerMapPosition(map, "player")
    if not at then return nil end
    local x, y = at:GetXY()
    return zone, x * 100, y * 100, here
end

-- Something of a quest moved on here: is this one of the places the guide knows?
local function Moved(plan, q, i, whole)
    local zone, x, y, here = Standing(plan)
    if not zone then return end
    for _, s in ipairs(q.work[i].spots) do
        if not s.learned and ns.Route.Dist(s, here) < FAR then return end
    end
    local rec = Note(q)
    rec.spots = rec.spots or {}
    local was = rec.spots[i]
    local old = was and ns.Route.Place(was.zone, { was.mx, was.my })
    if old and ns.Route.Dist(old, here) < SAME then
        was.mx, was.my, was.n = (was.mx * was.n + x) / (was.n + 1), (was.my * was.n + y) / (was.n + 1), was.n + 1
    elseif not old or was.n < 2 then
        rec.spots[i] = { zone = zone, mx = x, my = y, n = 1 }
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
    if not rec.out and not rec.spots and not L.Said(rec) then mine[id] = nil return end      -- the guide had it right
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
        elseif rec and (rec.spots or L.Said(rec)) then rec.out = nil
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

-- Takes places away where the player didn't find anything. side: "start", "finish" or which piece of work
function Forget(q, side, places)
    local spots = q[side] or q.work[side] and q.work[side].spots
    for i = #(spots or {}), 1, -1 do
        for _, b in ipairs(places) do
            local at = ns.Route.Place(b.zone, { b.mx, b.my })
            if at and not spots[i].learned and ns.Route.Dist(at, spots[i]) < SAME and (#spots > 1 or not q[side]) then table.remove(spots, i) break end
        end
    end
end

-- Changes what was read from the quest data. Every correction has to fit that data, or it isn't used.
function L.Apply(plan)
    local did, left, slow, long = {}, {}, 0, {}
    for _, q in pairs(plan.quests) do q.aside, q.did = nil, nil end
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
            if q then
                -- what the player said about it
                if rec.hard and UnitLevel("player") < rec.hard + L.STRONGER then q.aside = "hard" end
                if rec.long then long[id] = guid == me and "me" or long[id] or "other" end
                if guid == me then q.did = rec.did end
                for side, places in pairs(rec.bad or {}) do Forget(q, side, places) end
            end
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
        -- a quest that opens others is only left out for the character that said so
        if long[id] and (long[id] == "me" or not before[id]) then q.aside = q.aside or "long" end
        for _, w in ipairs(q.work) do if #w.spots == 0 and not q.odd then q.aside = "where" end end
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

---------------------------------------------------------------------------------------------- what the player says

L.STRONGER = 2            -- a quest that was too hard comes back this many levels later
L.WORDS = { where = "It isn't here", here = "It's here, where I stand", hard = "Too hard alone", long = "Takes too long", done = "Already done", skip = "Leave it out" }
local ORDER = { "where", "here", "hard", "long", "done", "skip" }
local ANSWER = { where = "the guide won't send you to that place for it again", here = "the guide knows this place now",
                 hard = "it comes back in 2 levels", long = "the guide leaves it out", done = "the guide goes on without it",
                 skip = "the guide leaves it out" }

-- what can be said about a line of a stop
function L.Choices(line)
    local out = {}
    for _, kind in ipairs(ORDER) do
        if not ((kind == "here" or kind == "hard" or kind == "long") and line.kind ~= "work") then out[#out + 1] = kind end
    end
    return out
end

-- Takes note of what the player says about a step and corrects it at once. about: { id, side, zone, mx, my = where the guide sent the
-- player, here = { zone, mx, my } where the player stood }
function L.Say(kind, about)
    local plan = Plan()
    local q = plan and plan.quests and plan.quests[about.id]
    if not q or not ANSWER[kind] then return false end
    local mine, rec, undo = ns.Guide.Mine(), nil, { id = about.id, kind = kind, name = q.name, side = about.side }
    local w = q.work[about.side]
    if kind == "where" and about.learned then                            -- a place from play that isn't right after all
        for _, list in pairs(IdiotPrepDB.learn) do if list[q.id] and list[q.id].spots then list[q.id].spots[about.side] = nil end end
        ns.Print(q.name .. ": " .. ANSWER.where .. ".")
        if ns.Guide.base then ns.Guide.base.stale = true end
        ns.Guide.Replan()
        return true
    end
    if kind == "here" and not (w and about.here) then return false end
    -- the only giver there is, or something that's no work at all: all that's left is to leave it out
    local only = kind == "where" and not w and #(q[about.side] or {}) <= 1 or (kind == "hard" or kind == "long" or kind == "done") and not w
    if kind == "skip" or only then
        mine.skip = mine.skip or {}
        mine.skip[q.id], undo.skip = true, true
        plan.skip = mine.skip
    else
        rec = Note(q)
        if kind == "hard" then rec.hard = UnitLevel("player")
        elseif kind == "long" then rec.long = true
        elseif kind == "done" then rec.did = rec.did or {}; rec.did[about.side] = true
        elseif kind == "here" then
            rec.spots = rec.spots or {}
            rec.spots[about.side] = { zone = about.here.zone, mx = about.here.mx, my = about.here.my, n = 1, whole = true }
        else
            rec.bad = rec.bad or {}
            rec.bad[about.side] = rec.bad[about.side] or {}
            table.insert(rec.bad[about.side], { zone = about.zone, mx = about.mx, my = about.my })
        end
        L.Apply(plan)
    end
    L.last = undo
    ns.Print(q.name .. ": " .. (only and ANSWER.skip or ANSWER[kind]) .. ". You can undo this in the menu of any step.")
    ns.Guide.Update()
    return true
end

function L.Undo()
    local u = L.last
    if not u then return end
    L.last = nil
    local rec = L.Mine()[u.id]
    if u.skip then ns.Guide.Mine().skip[u.id] = nil
    elseif rec then
        local key = ({ where = "bad", here = "spots", done = "did" })[u.kind]
        if key and rec[key] then
            if u.kind == "where" and #(rec.bad[u.side] or {}) > 1 then table.remove(rec.bad[u.side]) else rec[key][u.side] = nil end
            if not next(rec[key]) then rec[key] = nil end
        else rec[u.kind] = nil end
        if not (L.Said(rec) or rec.spots or rec.out or rec.dropped) then L.Mine()[u.id] = nil end
    end
    if ns.Guide.base then ns.Guide.base.stale = true end                 -- places that were taken away have to be read again
    ns.Guide.Replan()
end

-- Takes back all this character said
function L.HowMany() local n = 0; for _, rec in pairs(L.Mine()) do if L.Said(rec) then n = n + 1 end end return n end
function L.TakeBack()
    if L.HowMany() == 0 then return end
    for id, rec in pairs(L.Mine()) do
        rec.hard, rec.long, rec.bad, rec.did = nil, nil, nil, nil
        if not (rec.spots or rec.out or rec.dropped) then L.Mine()[id] = nil end
    end
    L.last = nil
    if ns.Guide.base then ns.Guide.base.stale = true end
end

-- A note in the player's own words waits for the companion's local AI, which says which of the words above it means.
local NOTES = 30
function L.Write(text, about, step)
    text = text:gsub("%s+", " "):match("^ ?(.-) ?$"):sub(1, 200)
    if text == "" then return false end
    IdiotPrepDB.notes = IdiotPrepDB.notes or {}
    local list = IdiotPrepDB.notes
    list[#list + 1] = { key = time() .. ":" .. about.id .. ":" .. #list, who = UnitGUID("player"), said = text, step = step, about = about }
    if #list > NOTES then table.remove(list, 1) end
    ns.Print("noted. Your local AI reads it after a /reload, and the guide uses it from the /reload after that.")
    return true
end

-- What the AI made of this character's notes. Called when there is a plan to correct.
function L.ReadNotes()
    local file, list = IdiotLeveling_Fixes, IdiotPrepDB.notes
    local all = type(file) == "table" and file.format == 1 and type(file.notes) == "table" and file.notes
    if not all or not list then return end
    for i = #list, 1, -1 do
        local n = list[i]
        local kind = n.who == UnitGUID("player") and all[n.key]
        if kind then
            table.remove(list, i)
            if L.WORDS[kind] and ns.Guide.plan.quests[n.about.id] then
                ns.Print(('your note "%s" was read as: %s.'):format(n.said, L.WORDS[kind]))
                L.Say(kind, n.about)
            elseif kind == "other" then
                ns.Print(('your note "%s" didn\'t tell the guide what to change.'):format(n.said))
            end
        end
    end
end

-- what a line of a stop is about, for L.Say and L.Write
function L.About(line)
    local plan = Plan()
    local zone, x, y = nil, nil, nil
    if plan then zone, x, y = Standing(plan) end
    return { id = line.q.id, side = line.kind == "work" and line.i or line.kind, zone = line.at.area, mx = line.at.mx, my = line.at.my, learned = line.at.learned,
             here = zone and { zone = zone, mx = x, my = y } or nil }
end

ns.On("QUEST_ACCEPTED", Accepted)
ns.On("QUEST_TURNED_IN", HandedIn)
ns.On("QUEST_REMOVED", Removed)
ns.On("QUEST_WATCH_UPDATE", Count)
ns.On("UNIT_QUEST_LOG_CHANGED", function(unit) if unit == "player" then Count() end end)
