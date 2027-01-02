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
-- { took, left = taken although left out, moved = steps of progress, watched = times the game said that a quest moved on, handed, pace = { time a kill took next to the guess, ... } }
function L.Tally()
    IdiotPrepDB.learnTally = IdiotPrepDB.learnTally or {}
    local id = UnitGUID("player") or "?"
    local t = IdiotPrepDB.learnTally[id] or { took = 0, left = 0, moved = 0, handed = 0, pace = {} }
    IdiotPrepDB.learnTally[id] = t
    return t
end
local function Tick(key) local t = L.Tally(); t[key] = (t[key] or 0) + 1 end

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

-- A wrong place is kept under where it is, so that what two computers know about a quest can be put together
local function PlaceKey(p) return ("%d:%d:%d"):format(p.zone or 0, math.floor((p.mx or 0) * 10 + 0.5), math.floor((p.my or 0) * 10 + 0.5)) end

-- Puts what was learned in order: before your other computers' part is added (saved data from before 2.5 had lists of wrong
-- places), and after it (what is left of a quest may say nothing any more).
function L.Tidy(db)
    for _, list in pairs(db.learn or {}) do
        for id, rec in pairs(list) do
            if rec.hard then rec.style, rec.buffs = rec.style or false, rec.buffs or false end
            for side, places in pairs(rec.bad or {}) do
                local by = {}
                for _, p in pairs(places) do by[PlaceKey(p)] = p end
                rec.bad[side] = next(by) and by or nil
            end
            for _, key in ipairs({ "bad", "spots", "did" }) do if rec[key] and not next(rec[key]) then rec[key] = nil end end
            if rec.done then rec.dropped = nil end                       -- dropped on one computer, but done on the other
            if not (L.Said(rec) or rec.spots or rec.out or rec.dropped) then list[id] = nil end
        end
    end
end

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

-- How long a kill takes this character next to what is usual for the class; nil until enough was seen. The average, not the middle:
-- mobs that die together make many short times and a long one after them.
function L.Pace()
    local other = type(IdiotLeveling_OtherPace) == "table" and IdiotLeveling_OtherPace[UnitGUID("player") or "?"] or {}
    local sum, n = 0, 0
    for _, list in ipairs({ L.Tally().pace, other }) do                  -- here, and on your other computers (SyncedPace.lua)
        for _, v in ipairs(list) do sum, n = sum + math.min(v, 3), n + 1 end                -- one long search doesn't say much
    end
    if n < PACE_MIN then return nil end
    return math.min(math.max(sum / n, 0.6), 1.7)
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
                    local rec = L.Mine()[id]
                    if rec and rec.out == "group" then
                        if IsInGroup and IsInGroup() then rec.helped = true
                        elseif rec.alone ~= "buffed" then rec.alone = L.Buffed() and "buffed" or "plain" end
                    end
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

-- not in the route, but not left out either: what just opened, or is only on its way to being handed in
local USUAL = { refused = true, after = true, handin = true, later = true }

local function Accepted(...)
    local n, plan = select("#", ...), Plan()
    local id = n > 0 and select(n, ...)                                  -- some clients put the place in the log first
    local q = plan and plan.quests and plan.quests[id]
    if not q then return end
    local why = LeftOut(plan, id)
    if USUAL[why] then why = nil end
    Tick("took")
    if why then Tick("left") end
    local rec = L.Mine()[id]
    if why or rec then
        rec = rec or Note(q)
        rec.out, rec.at, rec.dropped, rec.done, rec.alone, rec.helped = why, time(), nil, nil, nil, nil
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
        for _, b in pairs(places) do
            local at = ns.Route.Place(b.zone, { b.mx, b.my })
            if at and not spots[i].learned and ns.Route.Dist(at, spots[i]) < SAME and (#spots > 1 or not q[side]) then table.remove(spots, i) break end
        end
    end
end

-- World buffs, by spell. Their names count too: a buff can come from another spell of the same name.
local WORLD = { { "Rallying Cry of the Dragonslayer", 22888, 355363 }, { "Warchief's Blessing", 16609, 355366 }, { "Might of Stormwind", 460939, 460940 },
                { "Songflower Serenade", 15366 }, { "Spirit of Zandalar", 24425, 355365 }, { "Fengus' Ferocity", 22817 }, { "Mol'dar's Moxie", 22818 },
                { "Slip'kik's Savvy", 22820 }, { nil, 23735, 23736, 23737, 23738, 23766, 23767, 23768, 23769 } }     -- the last: Sayge's fortunes
L.LASTS = 300             -- seconds a world buff has to last, or it's no use for a quest any more
local isWorld, buff, buffed
local had                 -- was there one when the route was made?
local function Secret(v) return issecretvalue and v ~= nil and issecretvalue(v) end

-- The name of a world buff on this character, or nil, and how long it still counts. In combat the game may hide buffs: it stays what it was.
function L.Buff()
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) or InCombatLockdown and InCombatLockdown() then return buff end
    if not isWorld then
        isWorld = {}
        for _, w in ipairs(WORLD) do
            if w[1] then isWorld[w[1]] = true end
            for i = 2, 9 do
                local name = w[i] and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(w[i])
                if w[i] then isWorld[w[i]] = true end
                if name then isWorld[name] = true end
            end
        end
    end
    local found, left, any = nil, 0, false
    for i = 1, 60 do
        local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not a then break end
        if not (Secret(a.name) or Secret(a.spellId) or Secret(a.expirationTime)) and (isWorld[a.name] or isWorld[a.spellId]) then
            any = true
            local lasts = (a.expirationTime or 0) > 0 and a.expirationTime - GetTime() - L.LASTS or 86400
            if lasts > left then found, left = a.name, lasts end
        end
    end
    buff, buffed = found, any
    return found, left
end

-- Is any world buff on, however short it lasts? In combat: was one on when the fight began
function L.Buffed() L.Buff(); return buffed or false end

-- What was said about how hard it is, for the character that plays now: put aside, or fine with the world buff it has
local function TooHard(plan, q, mine, others)
    local level, is, ok = UnitLevel("player"), nil, nil
    local function Counts(rec) return rec.hard and level < rec.hard + L.STRONGER and (not rec.style or rec.style == plan.me.style) end
    if mine and Counts(mine) then others = { mine } end                  -- its own word goes first
    for _, rec in ipairs(others) do
        if Counts(rec) then
            is, q.back = true, math.max(q.back or 0, rec.hard + L.STRONGER)
            ok = ok or rec.buffs and level >= rec.hard
        end
    end
    if not is then return end
    plan.buffed = plan.buffed or ok
    q.buff = ok and L.Buff() or nil
    if ok then had = q.buff and true or false end
    if not q.buff then q.aside = ok and "buffs" or "hard" end
end

-- Changes what was read from the quest data. Every correction has to fit that data, or it isn't used.
function L.Apply(plan)
    local did, left, slow, long, hard, alone = {}, {}, 0, {}, {}, {}
    for _, q in pairs(plan.quests) do q.aside, q.did, q.buff, q.back, q.group = nil, nil, nil, nil, q.group or q.forGroup end
    plan.buffed = nil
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
            -- the guide thought it takes a group, and it was done without one: so can your others from that level on. With world
            -- buffs on it says so only for who has one as well. (2.4.2 didn't look: true)
            if rec.out == "group" and rec.done and rec.alone and not rec.helped and UnitLevel("player") >= (rec.level or 99) and alone[id] ~= "plain" then alone[id] = rec.alone end
            if rec.dropped then left[id] = (left[id] or 0) + 1 end
            if q then
                -- what the player said about it
                if rec.hard then hard[id] = hard[id] or {}; table.insert(hard[id], rec) end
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
    for id, list in pairs(hard) do TooHard(plan, plan.quests[id], (IdiotPrepDB.learn[me] or {})[id], list) end
    local before = {}         -- quests that open others are never left out
    for _, q in pairs(plan.quests) do
        for _, ids in ipairs({ q.single or {}, q.all or {}, { q.from }, { q.parent } }) do for _, id in ipairs(ids) do before[math.abs(id)] = true end end
    end
    for id, q in pairs(plan.quests) do
        if q.group and alone[id] then
            local inside = false
            for _, w in ipairs(q.work) do inside = inside or w.inside end
            local now = alone[id] ~= "plain" and L.Buff()
            if not inside and (now or alone[id] == "plain") then q.group, q.forGroup, q.buff = nil, true, now or q.buff end
            if not inside and alone[id] ~= "plain" then plan.buffed, had = true, now and true or false end
        end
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
    for id in pairs(ns.Guide.refused or {}) do if plan.quests[id] then plan.quests[id].aside = plan.quests[id].aside or "refused" end end
end

---------------------------------------------------------------------------------------------- what the player says

L.STRONGER = 2            -- a quest that was too hard comes back this many levels later
L.WORDS = { where = "It isn't here", here = "It's here, where I stand", hard = "Too hard at this level",
            caster = "Too hard for a caster at this level", melee = "Too hard for melee at this level", buffs = "Fine with world buffs", long = "Takes too long", done = "Already done", skip = "Leave it out" }
L.HARD = { "hard", "caster", "melee", "buffs" }                          -- one entry of the menu, with these behind it
local HARD = { hard = true, caster = true, melee = true, buffs = true }
local ORDER = { "where", "here", "hard", "long", "done", "skip" }
local ANSWER = { where = "the guide won't send you to that place for it again", here = "the guide knows this place now",
                 hard = "it comes back in 2 levels", caster = "your casters get it 2 levels later", melee = "your melee characters get it 2 levels later",
                 buffs = "it's in your route while you have a world buff, or from 2 levels later on", long = "the guide leaves it out", done = "the guide goes on without it",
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
    local only = kind == "where" and not w and #(q[about.side] or {}) <= 1 or (HARD[kind] or kind == "long" or kind == "done") and not w
    if kind == "skip" or only then
        mine.skip = mine.skip or {}
        mine.skip[q.id], undo.skip = true, true
        plan.skip = mine.skip
    else
        rec = Note(q)
        if HARD[kind] then
            undo.was = { rec.hard, rec.style, rec.buffs }
            -- "fine with world buffs" goes with who it was too hard for, if that's this kind of character
            if kind ~= "buffs" then rec.style = kind ~= "hard" and kind or nil elseif rec.style ~= plan.me.style then rec.style = nil end
            rec.hard, rec.buffs = UnitLevel("player"), kind == "buffs"
            rec.style = rec.style or false                               -- said, not unknown: your other computers take it over too
        elseif kind == "long" then rec.long = true
        elseif kind == "done" then rec.did = rec.did or {}; rec.did[about.side] = true
        elseif kind == "here" then
            rec.spots = rec.spots or {}
            rec.spots[about.side] = { zone = about.here.zone, mx = about.here.mx, my = about.here.my, n = 1, whole = true }
        else
            rec.bad = rec.bad or {}
            rec.bad[about.side] = rec.bad[about.side] or {}
            undo.place = PlaceKey(about)
            rec.bad[about.side][undo.place] = { zone = about.zone, mx = about.mx, my = about.my }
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
        if u.was then rec.hard, rec.style, rec.buffs = u.was[1], u.was[2], u.was[3] end
        local key = ({ where = "bad", here = "spots", done = "did" })[u.kind]
        if key and rec[key] then
            local places = u.kind == "where" and rec.bad[u.side]
            if places then places[u.place] = nil end
            if not places or not next(places) then rec[key][u.side] = nil end
            if not next(rec[key]) then rec[key] = nil end
        elseif not u.was then rec[u.kind] = nil end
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
        rec.hard, rec.style, rec.buffs, rec.long, rec.bad, rec.did = nil, nil, nil, nil, nil, nil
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

-- Does the companion have an AI that can read them?
function L.Reads()
    local file = IdiotLeveling_Fixes
    return type(file) == "table" and file.format == 1 and file.reads == true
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

-- A world buff came or went: quests that are only fine with one come into the route, or leave it
local looking, due
local function BuffsChanged()
    looking = false
    local plan = Plan()
    if not plan or not plan.buffed then return end
    if InCombatLockdown and InCombatLockdown() then return end           -- looked at again after the fight
    local now, left = L.Buff()
    if now and not due then due = true; C_Timer.After(left + 1, function() due = false; L.LookSoon() end) end
    if (now and true or false) == had then return end
    had = now and true or false
    if now then ns.Print(now .. ": quests that are fine with world buffs are in your route now.") end
    ns.Guide.Replan()
end
function L.LookSoon()
    if looking then return end
    looking = true
    C_Timer.After(1, BuffsChanged)
end
ns.On("UNIT_AURA", function(unit) if unit == "player" and ns.Guide.plan and ns.Guide.plan.buffed then L.LookSoon() end end)
ns.On("PLAYER_REGEN_DISABLED", function() L.Buff() end)                  -- the last look before the fight
ns.On("PLAYER_REGEN_ENABLED", function() if ns.Guide.plan and ns.Guide.plan.buffed then L.LookSoon() end end)

ns.On("QUEST_ACCEPTED", Accepted)
ns.On("QUEST_TURNED_IN", HandedIn)
ns.On("QUEST_REMOVED", Removed)
-- The game may say that a quest moved on before its own counts are up to date. They are at the next QUEST_LOG_UPDATE: without that
-- the last step would only be seen later, somewhere else.
local stirred
ns.On("QUEST_WATCH_UPDATE", function() stirred = true; Tick("watched"); Count() end)
ns.On("UNIT_QUEST_LOG_CHANGED", function(unit) if unit == "player" then stirred = true; Count() end end)
ns.On("QUEST_LOG_UPDATE", function() if stirred then stirred = false; Count() end end)
