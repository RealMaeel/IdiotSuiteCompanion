-- What the guide can be for besides leveling: quests that give something you keep (class quests, mounts, keys), and the quests of one
-- dungeon with everything that has to be done before them, whatever their level. Which quests these are is read from the player's
-- QuestieDB; only what a key opens is written down here.
local _, ns = ...
local O = {}
ns.Goals = O

-- What you get to with a quest's reward, in the game as it has always been. Krol'dok is new in Forever: its key says so itself.
O.OPENS = {
    [3201] = "the gate between Loch Modan and Searing Gorge",
    [3802] = "the locked parts of Blackrock Depths",
    [4743] = "the upper part of Blackrock Spire",
    [5505] = "Scholomance", [5511] = "Scholomance",
    [6502] = "Onyxia's Lair", [6602] = "Onyxia's Lair",
    [7046] = "the inner part of Maraudon, right from its entrance",
    [7761] = "Blackwing Lair",
    [7848] = "Molten Core, straight from Blackrock Mountain",
    [9121] = "Naxxramas", [9122] = "Naxxramas", [9123] = "Naxxramas",
    [94974] = "Krol'dok Stronghold", [94981] = "Krol'dok Stronghold",
}
-- not dungeons, although the zone list has them among those: battlegrounds, the tram and the player halls
local NOT = { [3358] = true, [2597] = true, [3277] = true, [2257] = true, [2917] = true, [2918] = true }

O.KINDS = { { "class", "Class quests" }, { "mount", "Mounts" }, { "key", "Keys and access" } }
O.WORDS = { class = "class quest", mount = "mount", key = "opens a place" }

local function Done(id) return C_QuestLog.IsQuestFlaggedCompleted(math.abs(id)) and true or false end
local function On(id) return C_QuestLog.IsOnQuest(math.abs(id)) and true or false end

---------------------------------------------------------------------------------------------- which quests

-- area -> the dungeon it belongs to. The wings of one dungeon count as one.
local function Dungeons(lib)
    local zones = lib.Support.Get("ZoneDB")
    local list, by, first = zones and zones.private and zones.private.dungeons or {}, {}, {}
    local ids = {}
    for id in pairs(list) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local d = list[id]
        if not NOT[id] and type(d) == "table" and type(d[1]) == "string" then
            local dungeon = first[d[1]]
            if not dungeon then
                dungeon = { id = id, name = d[1], quests = {} }
                for _, at in ipairs(d[4] or {}) do dungeon.at = dungeon.at or ns.Route.Place(at[1], { at[2], at[3] }) end
                first[d[1]] = dungeon
            end
            by[id] = dungeon
            for _, other in ipairs(d[2] or {}) do by[other] = by[other] or dungeon end
        end
    end
    return by
end

-- the dungeon that something of this quest can only be done in
local function Inside(lib, by, id)
    local Q = lib.Quest
    local sort = Q.zoneOrSort(id) or 0
    if by[sort] then return by[sort] end
    local function Only(entity, who)                                    -- where all of these stand
        local found
        for _, one in ipairs(who or {}) do
            for area in pairs(entity.spawns(one) or {}) do
                if not by[area] or found and found ~= by[area] then return nil end
                found = by[area]
            end
        end
        return found
    end
    local o = Q.objectives(id) or {}
    for _, e in ipairs(o[1] or {}) do local d = Only(lib.Npc, { e[1] }) if d then return d end end
    for _, e in ipairs(o[2] or {}) do local d = Only(lib.Object, { e[1] }) if d then return d end end
    for _, e in ipairs(o[5] or {}) do local d = Only(lib.Npc, e[1]) if d then return d end end
    for _, e in ipairs(o[3] or {}) do
        local mobs, things = lib.Item.npcDrops(e[1]), lib.Item.objectDrops(e[1])
        local a, b = mobs and #mobs <= 60 and Only(lib.Npc, mobs), things and Only(lib.Object, things)
        if a and (not things or b == a) then return a end
        if b and not mobs then return b end
    end
    for area in pairs((Q.triggerEnd(id) or {})[2] or {}) do if by[area] then return by[area] end end
    local to = Q.finishedBy(id) or {}                                   -- it ends with someone in there
    return to[1] and Only(lib.Npc, to[1]) or to[2] and Only(lib.Object, to[2]) or nil
end

-- the way into a dungeon, as a place for what is inside
local function At(dungeon)
    local p = { n = 1, inside = dungeon }
    for k, v in pairs(dungeon.at) do p[k] = v end
    return p
end

-- Where the item is that a quest starts with: with someone who hands it out for another quest, or on a mob or an object.
local function ItemStart(plan, id)
    local lib, out = ns.lib, {}
    for _, item in ipairs((lib.Quest.startedBy(id) or {})[3] or {}) do
        local function Add(entity, ids, word)
            for n, one in ipairs(ids or {}) do
                if n > 20 or #out >= 20 then break end
                local friends = entity.friendlyToFaction and entity.friendlyToFaction(one)
                if word or not friends or friends:find((UnitFactionGroup("player") or ""):sub(1, 1), 1, true) then
                    for area, list in pairs(entity.spawns(one) or {}) do
                        local d, p = plan.within and plan.within[area], ns.Route.Place(area, list[1])
                        if d and d.at then p = At(d) end
                        if p then p.n, p.who, p.item, p.drops = #list, entity.name(one) or "?", lib.Item.name(item), word; out[#out + 1] = p end
                    end
                end
            end
        end
        for _, other in ipairs(lib.Item.questRewards(item) or {}) do
            local by = lib.Quest.startedBy(other) or {}
            Add(lib.Npc, by[1]) Add(lib.Object, by[2])
        end
        if #out == 0 then Add(lib.Npc, lib.Item.npcDrops(item), true) Add(lib.Object, lib.Item.objectDrops(item), true) end
    end
    return #out > 0 and out or nil
end

-- Who gives or takes a quest inside a dungeon: at its entrance, as far as the map goes
local function Within(plan, people)
    local lib, by = ns.lib, plan.within or {}
    for kind, entity in ipairs({ lib.Npc, lib.Object }) do
        for _, who in ipairs(people and people[kind] or {}) do
            for area in pairs(entity.spawns(who) or {}) do
                local d = by[area]
                if d and d.at then
                    local p = At(d)
                    p.who = entity.name(who) or "?"
                    return { p }
                end
            end
        end
    end
end

-- a quest as the route knows it, also one the leveling route has no use for
local function Quest(plan, id)
    id = math.abs(id)
    if plan.quests[id] then return plan.quests[id] end
    plan.more = plan.more or {}
    if plan.more[id] == nil then
        local Q = ns.lib.Quest
        local from, to = Q.startedBy(id), Q.finishedBy(id)
        plan.more[id] = ns.Route.Read(ns.lib, plan.me, id, Within(plan, from) or ItemStart(plan, id), Within(plan, to)) or false
    end
    return plan.more[id] or nil
end

-- can this character ever do it? At any level, so nothing is too low
local function Ours(plan, id)
    plan.wide = plan.wide or setmetatable({ trivial = 99 }, { __index = plan.me })
    local fits, note = ns.Fits(ns.lib, id, plan.wide, 99)
    return fits and not note and Quest(plan, id) ~= nil
end

-- What has to be done before a quest, first things first: { quest, ... }, or nil and what stands in the way
local function Before(plan, q, out, seen, deep)
    if deep > 40 then return nil, "its chain is too long to follow" end
    local function Add(id)
        id = math.abs(id)
        if Done(id) or seen[id] then return true end
        local p = Quest(plan, id)
        if not p or not (On(id) or Ours(plan, id)) then return nil, ("\"%s\" has to come first, and the guide can't tell how you get that"):format(ns.lib.Quest.name(id) or "?") end
        if plan.skip and plan.skip[id] then return nil, ("you skipped \"%s\", which comes first"):format(p.name) end
        seen[id] = true
        if not On(id) then
            local ok, why = Before(plan, p, out, seen, deep + 1)
            if not ok then return nil, why end
        end
        out[#out + 1] = p
        return true
    end
    if q.single then
        local any, best, why = false, nil, nil
        for _, id in ipairs(q.single) do any = any or Done(id) or seen[math.abs(id)] or On(id) and Add(id) end
        if not any then                                                 -- one of these is enough: the one with the least before it
            for _, id in ipairs(q.single) do
                local list, known = {}, {}
                for k in pairs(seen) do known[k] = true end
                local was, had = out, seen
                out, seen = list, known
                local ok, no = Add(id)
                out, seen = was, had
                why = why or no
                if ok and (not best or #list < #best) then best = list end
            end
            if not best then return nil, why end
            for _, p in ipairs(best) do if not seen[p.id] then seen[p.id] = true; out[#out + 1] = p end end
        end
    end
    for _, id in ipairs(q.all or {}) do
        local other = Quest(plan, id)
        local ok, why = false, nil
        for _, x in ipairs(other and other.exclusive or {}) do ok = ok or Done(x) end
        if not ok then ok, why = Add(id) end
        if not ok then return nil, why end
    end
    for _, id in ipairs({ q.from or 0, q.parent or 0 }) do
        if id ~= 0 then
            local ok, why = Add(id)
            if not ok then return nil, why end
        end
    end
    return true
end
function O.Before(plan, q)
    local out = {}
    local ok, why = Before(plan, q, out, { [q.id] = true }, 1)
    return ok and out or nil, why
end

-- Goes through all quests once: plan.goals = { class = { target, ... }, mount, key, dungeons = { dungeon, ... }, marks = { [questID] = kind } }
-- target: { q = the last quest of a chain, kind, done, opens }. dungeon: { id, name, at, quests = { q, ... }, done, from, to }
function O.Collect(plan, breathe)
    if plan.goals then return plan.goals end
    local lib, gone = ns.lib, ns.NotInGame()
    local Q, by = lib.Quest, Dungeons(lib)
    plan.within = by
    local sort = lib.Enum and lib.Enum.sortKeys and lib.Enum.sortKeys[plan.me.classFile]
    local xp = lib.Support.Get("QuestXP")
    xp = xp and xp.db or {}
    local goals, found, used = { class = {}, mount = {}, key = {}, dungeons = {}, marks = {} }, {}, {}
    for _, id in ipairs(Q.GetAllIds()) do
        breathe()
        local name = Q.name(id) or ""
        -- some of QuestieDB's quests are from another season: only those seen in Forever
        local other = id > 70000 and id < 90000 and not xp[id]
        if not gone(id) and not other and (Q.specialFlags(id) or 0) % 2 == 0 and not name:find("NYI", 1, true) then
            local text, kind = nil, nil
            if O.OPENS[id] then kind = "key"
            elseif sort and Q.zoneOrSort(id) == sort then kind = (Q.questLevel(id) or 0) > 1 and "class" or nil   -- not the letters a new character gets
            else
                text = table.concat(Q.objectivesText(id) or {}, " ")
                if text:find("first mount", 1, true) or text:find("epic mount", 1, true) or text:find("Riding skill", 1, true) then kind = "mount" end
            end
            local dungeon = Inside(lib, by, id)
            if kind or dungeon then
                local did = Done(id)
                if did or Ours(plan, id) then
                    local q = Quest(plan, id)
                    if q and kind then found[id] = { q = q, kind = kind, done = did, opens = O.OPENS[id] }; goals.marks[id] = kind end
                    if q and dungeon then
                        q.dungeon = dungeon
                        dungeon.quests[#dungeon.quests + 1] = q
                        if not used[dungeon] then used[dungeon] = true; goals.dungeons[#goals.dungeons + 1] = dungeon end
                    end
                end
            end
        end
    end
    -- of a chain only its last quest is a target; the others come on the way there
    local inner = {}
    for id, t in pairs(found) do
        breathe()
        local q = t.q
        for _, list in ipairs({ q.single or {}, q.all or {}, { q.from }, { q.parent } }) do
            for _, p in pairs(list) do if found[math.abs(p)] and found[math.abs(p)].kind == t.kind then inner[math.abs(p)] = true end end
        end
        local next = Q.nextQuestInChain(id) or 0
        if found[next] and found[next].kind == t.kind then inner[id] = true end
    end
    -- the same thing can often be had in several cities: only the shortest way to it
    local same = {}
    for id, t in pairs(found) do
        if not inner[id] then
            breathe()
            t.steps = t.done and 0 or #(O.Before(plan, t.q) or { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 }) + 1
            t.new = not t.done and id > 90000 and not xp[id] or nil      -- one of Forever's own that nobody was seen handing in yet
            local key = t.kind .. t.q.name .. t.q.need
            local other = same[key]
            if not other or t.steps < other.steps or t.steps == other.steps and id < other.q.id then same[key] = t end
        end
    end
    for _, t in pairs(same) do table.insert(goals[t.kind], t) end
    for _, kind in ipairs({ "class", "mount", "key" }) do
        table.sort(goals[kind], function(a, b) if a.q.need ~= b.q.need then return a.q.need < b.q.need end return a.q.id < b.q.id end)
    end
    for _, kind in ipairs({ "mount", "key" }) do                         -- what leads to a mount or a key matters as much as its last quest
        for _, t in ipairs(goals[kind]) do
            for _, p in ipairs(not t.done and O.Before(plan, t.q) or {}) do goals.marks[p.id] = goals.marks[p.id] or kind end
        end
    end
    for _, d in ipairs(goals.dungeons) do
        table.sort(d.quests, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.id < b.id end)
        for _, q in ipairs(d.quests) do
            if q.level > 0 then d.from, d.to = math.min(d.from or 99, q.level), math.max(d.to or 0, q.level) end
        end
    end
    table.sort(goals.dungeons, function(a, b)
        if (a.from or 0) ~= (b.from or 0) then return (a.from or 0) < (b.from or 0) end
        return a.name < b.name
    end)
    plan.goals = goals
    for id, kind in pairs(goals.marks) do if plan.quests[id] then plan.quests[id].must = kind end end
    return goals
end

-- how many of these quests are done, and how many there are
function O.Count(quests)
    local n, all = 0, 0
    for _, q in ipairs(quests) do
        local other = false
        for _, x in ipairs(q.exclusive or {}) do other = other or Done(x) end
        if Done(q.id) then n, all = n + 1, all + 1 elseif not other then all = all + 1 end
    end
    return n, all
end

-- The important quests this character could go for now, those with the least before them first
function O.Now(plan)
    local out, level = {}, UnitLevel("player")
    for _, kind in ipairs({ "class", "mount", "key" }) do
        for _, t in ipairs(plan.goals and plan.goals[kind] or {}) do
            if not Done(t.q.id) and not (plan.skip and plan.skip[t.q.id]) and t.q.need <= level
                and t.q.level <= level + 3 then
                local before = Ours(plan, t.q.id) and O.Before(plan, t.q)
                local ready = before and true
                for _, p in ipairs(before or {}) do ready = ready and p.need <= level end
                if ready then out[#out + 1] = t end
            end
        end
    end
    return out
end

-- The same, newest first and only a few: what to suggest while leveling. Kept for a few seconds, as it's asked for at every redraw.
function O.First(plan)
    local kept = plan.first
    if not kept or GetTime() - kept.at > 5 then
        kept = { at = GetTime() }
        local all = O.Now(plan)
        table.sort(all, function(a, b) if a.q.need ~= b.q.need then return a.q.need > b.q.need end return a.q.id < b.q.id end)
        for i = 1, math.min(#all, 3) do kept[i] = all[i] end
        plan.first = kept
    end
    return kept
end

---------------------------------------------------------------------------------------------- the way there

local HERE, AREA = 60, 220

local function Nearest(spots, pos, level)
    local best, far
    for _, s in ipairs(spots or {}) do
        local d = pos and ns.Route.Travel(pos, s, level) or 0
        if not best or d < far then best, far = s, d end
    end
    return best, far or 0
end

-- The stops to do these quests and all that comes before them, in any zone. Always the closest thing next, and a dungeon only when
-- nothing else is left, so that all its quests are in the log by then. Looks like a stay of the leveling route.
-- goal: { name, quests, part = { done, all } }
function O.Path(plan, goal, breathe)
    local set, view, blocked = {}, setmetatable({ quests = {} }, { __index = plan }), {}
    for _, q in ipairs(goal.quests) do
        breathe()
        if not Done(q.id) then
            if plan.skip and plan.skip[q.id] then blocked[q.id] = "you skipped it"
            elseif On(q.id) or Ours(plan, q.id) then
                local before, why = O.Before(plan, q)
                if On(q.id) then before = {} end
                if before then
                    for _, p in ipairs(before) do set[p.id] = p end
                    set[q.id] = q
                else blocked[q.id] = why end
            else blocked[q.id] = "not open to you" end
        end
    end
    for id, q in pairs(set) do view.quests[id] = q end
    local s = ns.Route.Start(view, true)
    local level = UnitLevel("player")
    local stay = { goal = goal, name = goal.name, from = level, to = level, stops = {}, quests = 0, xp = 0, secs = 0, walk = 0, rewards = {}, killSecs = 0, badSecs = 0,
                   warnings = {}, gain = 0, travel = 0, rate = 0, levels = 0, score = 0, blocked = blocked, waits = {} }
    local todo = {}
    for id, q in pairs(set) do
        todo[id] = {}
        for i in ipairs(q.work) do if not (s.log[id] and s.log[id].done and s.log[id].done[i]) then todo[id][i] = true end end
    end
    local taken = {}
    local function Open(q)
        local list = {}
        if q.need > level then stay.waits[q.id] = q.need return false end
        for _, x in ipairs(q.exclusive or {}) do if s.done[x] or s.log[x] or Done(x) then return false end end
        local function Did(id) return s.done[math.abs(id)] or Done(id) end
        if q.parent and not (s.log[q.parent] or taken[q.parent]) then return false end
        if q.from and not Did(q.from) and not s.log[q.from] then return false end
        local any = not q.single
        for _, id in ipairs(q.single or {}) do any = any or Did(id) end
        for _, id in ipairs(q.all or {}) do
            local ok = Did(id)
            for _, x in ipairs(not ok and Quest(plan, id) and Quest(plan, id).exclusive or {}) do ok = ok or Did(x) end
            any = any and ok
        end
        return any and list and true
    end
    while #stay.stops < 150 do
        breathe()
        local acts, last = {}, {}
        for id, q in pairs(set) do
            if s.log[id] then
                local left = false
                for i in pairs(todo[id]) do
                    local w = q.work[i]
                    local at = Nearest(w.spots, s.pos, level)
                    if at then left = true; acts[#acts + 1] = { kind = "work", q = q, i = i, at = at }
                    elseif w.inside and q.dungeon and q.dungeon.at then left = true; last[#last + 1] = { kind = "work", q = q, i = i, at = q.dungeon.at, inside = q.dungeon }
                    end
                end
                if not left then
                    local at = Nearest(q.finish, s.pos, level)
                    table.insert(at and at.inside and last or acts, { kind = "finish", q = q, at = at, inside = at and at.inside })
                end
            elseif not s.done[id] and Open(q) then
                local at = Nearest(q.start, s.pos, level)
                table.insert(at and at.inside and last or acts, { kind = "start", q = q, at = at, inside = at and at.inside })
            end
        end
        local stops, still = stay.stops, {}
        local within = stops[#stops] and stops[#stops].inside           -- once inside, all of it before going out again
        for _, a in ipairs(within and last or {}) do if a.inside == within then still[#still + 1] = a end end
        if #still > 0 then acts = still elseif #acts == 0 then acts = last end
        local best, near
        for _, a in ipairs(acts) do
            if a.at then
                local d = s.pos and ns.Route.Travel(s.pos, a.at, level) or 0
                if not best or d < near or d == near and a.q.id < best.q.id then best, near = a, d end
            end
        end
        if not best then break end
        local at = best.at
        local stop = { zone = at.zone, area = at.area, mx = at.mx, my = at.my, c = at.c, x = at.x, y = at.y, start = {}, work = {}, finish = {}, who = at.who,
                       inside = best.inside, secs = near, walk = s.pos and s.pos.c == at.c and ns.Route.Dist(s.pos, at) or 0 }
        table.sort(acts, function(a, b) if a.q.id ~= b.q.id then return a.q.id < b.q.id end return (a.i or 0) < (b.i or 0) end)
        for _, a in ipairs(acts) do
            if a.at and (a == best or a.at.c == at.c and a.inside == best.inside and ns.Route.Dist(at, a.at) <= (a.kind == "work" and AREA or HERE)) then
                local id = a.q.id
                table.insert(stop[a.kind], a)
                if a.kind == "start" then s.log[id], taken[id] = {}, true
                elseif a.kind == "work" then todo[id][a.i] = nil
                    stop.secs = stop.secs + (a.q.work[a.i].each or 30) * (a.q.work[a.i].count or a.q.work[a.i].kills or 1)
                else s.log[id], s.done[id] = nil, true; stay.quests = stay.quests + 1 end
            end
        end
        local again = true                                              -- the next one from the same people, open now that the last is handed in
        while again and #stop.finish > 0 do
            again = false
            for id, q in pairs(set) do
                local from = not s.log[id] and not s.done[id] and Open(q) and Nearest(q.start, at, level)
                if from and from.c == at.c and from.inside == best.inside and ns.Route.Dist(from, at) <= HERE then
                    table.insert(stop.start, { kind = "start", q = q, at = from, inside = from.inside })
                    s.log[id], taken[id] = {}, true
                    again = true
                end
            end
        end
        s.pos = at
        stay.stops[#stay.stops + 1] = stop
        stay.walk, stay.secs = stay.walk + stop.walk, stay.secs + stop.secs
    end
    stay.zone = stay.stops[1] and stay.stops[1].zone or 0
    return stay
end

-- what the player chose: { show = "important" or "dungeon", key = a quest, a dungeon or "all" }, or nil for leveling
function O.Goal(plan, choice)
    local goals = plan.goals
    if not goals or not choice then return nil end
    if choice.show == "dungeon" then
        for _, d in ipairs(goals.dungeons) do if d.id == choice.key then return { name = d.name, quests = d.quests, dungeon = d } end end
        return nil
    end
    local all = {}
    for _, kind in ipairs({ "class", "mount", "key" }) do
        for _, t in ipairs(goals[kind]) do if t.q.id == choice.key then return { name = t.q.name, quests = { t.q }, target = t } end end
    end
    for _, t in ipairs(O.Now(plan)) do all[#all + 1] = t.q end
    return { name = "Important quests", quests = all, all = true }
end

-- Where a quest is to be had: "from Dalar Dawnweaver, Silverpine Forest (44, 40)"
function O.Where(q)
    local at = q.start[1]
    if not at then return nil end
    local by = at.item and ("starts with the %s, %s %s"):format(at.item, at.drops and "dropped by" or "from", at.who or "?") or "from " .. (at.who or "?")
    if at.inside then return by .. ", inside " .. at.inside.name end
    return ("%s, %s (%.0f, %.0f)"):format(by, ns.Guide.ZoneName(at.zone), at.mx, at.my)
end

-- How a quest of a goal stands: a short text, and "done", "ready", "log" or "wait"
function O.State(plan, stay, q)
    if Done(q.id) then return "done", "done" end
    if On(q.id) then return "in your log", "log" end
    if stay and stay.blocked[q.id] then return stay.blocked[q.id], "wait" end
    local before, why = O.Before(plan, q)
    if not before then return why, "wait" end
    local need = q.need
    for _, p in ipairs(before) do need = math.max(need, p.need) end
    local text = #before == 0 and (O.Where(q) or "")
        or ("%d %s before it"):format(#before, #before == 1 and "quest" or "quests")
    if need > UnitLevel("player") then return "from level " .. need .. (#before > 0 and ", " .. text or ""), "wait" end
    return text, #before == 0 and "ready" or "wait"
end
