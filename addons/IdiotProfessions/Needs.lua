-- Which of your characters needs a material, and how many: for the leveling route of each profession (Route.lua) and for
-- shopping plans (Plan.lua). Idiot Gear shows it on the items in your bags, through IdiotSuiteButton.materials.
--
-- A route takes the character's own skill and recipes, so each character works out its own while you play it, and the
-- others read what it saved: IdiotStashDB.chars[GUID].leveling = { [skill line] = { name, rank, needs = { [itemID] = { count, from } } } }
-- (from = the skill at which it is first needed). No leveling table: that character wasn't seen yet.
--
-- The route is one way to 300 of many, and it changes. So what any other recipe ahead takes, known or not, counts as
-- needed later: nobody can say how many, but it isn't spare.
local _, ns = ...

local EVERY = 15         -- seconds between two calculations while things change
local SLICE = 4          -- milliseconds of work per frame
local SMELTING = 186
-- where one thing becomes another without much else: bars, bolts of cloth, leather, stones, powders
local TURNS = { [SMELTING] = true, [164] = true, [165] = true, [197] = true, [202] = true }
local DEEP = 3

---------------------------------------------------------------------------------------------- saving this character's needs

local function Add(needs, item, n, from)
    local e = needs[item]
    if e then e[1], e[2] = e[1] + n, math.min(e[2], from) else needs[item] = { n, from } end
end

-- What a route takes in all: what you have, what others have and what is still to be bought
local function Sum(steps)
    local needs = {}
    for _, s in ipairs(steps) do
        if s.id then
            for _, part in ipairs({ s.own, s.buy }) do
                for item, n in pairs(part) do Add(needs, item, n, s.from) end
            end
            for _, items in pairs(s.mail) do
                for item, n in pairs(items) do Add(needs, item, n, s.from) end
            end
            if s.learn and s.learn.item and s.learn.how ~= "trainer" then Add(needs, s.learn.item, 1, s.from) end
        end
    end
    for _, e in pairs(needs) do e[1] = math.ceil(e[1] - 0.001) end
    return needs
end

local function Work(pause)
    local out = {}
    for _, p in ipairs(ns.MyProfessions()) do
        local _, rank, cap = ns.Skill(p.line)
        if rank then
            local steps = ns.HasRoute(p.line) and rank < 300 and ns.KeptRoute(p.line, rank, cap, pause) or {}
            out[p.line] = { name = p.name, rank = rank, needs = Sum(steps) }
        end
    end
    return out
end

local M = { listeners = {} }
ns.needs = M
local planned              -- what plans need further down, kept until something changes: [itemID] = { [guid] = n }
local function Tell()
    planned = nil
    for _, fn in ipairs(M.listeners) do pcall(fn) end
end

-- What a character needs to make something for a plan: the ore for the bars
local function Planned(item)
    if not planned then
        planned = {}
        for _, e in ipairs(ns.ShareOut()) do
            for _, it in ipairs(e.items) do
                if it.depth > 0 then
                    planned[it.id] = planned[it.id] or {}
                    planned[it.id][it.owner] = (planned[it.id][it.owner] or 0) + it.need
                end
            end
        end
    end
    return planned[item] or {}
end

local job, last, queued
local function Step()
    if not job then return end
    if InCombatLockdown() then C_Timer.After(2, Step) return end
    job.start = debugprofilestop()
    local ok, out = coroutine.resume(job.co)
    if ok and coroutine.status(job.co) ~= "dead" then C_Timer.After(0, Step) return end
    local me = IdiotStashDB.chars[job.guid]
    job = nil
    if ok and me then me.leveling = out end
    Tell()
end

local function Start()
    queued = false
    if job or not ns.ready or not ns.GuideOn() or not C_SkillInfo then return end
    last = GetTime()
    local j = { guid = UnitGUID("player") }
    j.co = coroutine.create(function()
        return Work(function() if debugprofilestop() - j.start > SLICE then coroutine.yield() end end)
    end)
    job = j
    Step()
end

-- Bags, skills, recipes or prices may have changed. The first time soon, then at most every few seconds.
function M.Later()
    if queued or not ns.ready then return end
    queued = true
    C_Timer.After(last and math.max(EVERY - (GetTime() - last), 1) or 3, Start)
end

---------------------------------------------------------------------------------------------- who needs it

-- materials[itemID] = true for everything a recipe takes; turns[itemID] = { { line, skill, item, need, makes }, ... }
local materials, turns
local function Read()
    materials, turns = {}, {}
    for line, list in pairs(ns.SkillData) do
        for id, text in pairs(list) do
            local item, makes, mats = text:match("^(%d+) (%d+) %d+ %d+ %d+ (.+)$")
            local all = {}
            for m, n in (mats or ""):gmatch("(%d+):(%d+)") do
                all[#all + 1] = { tonumber(m), tonumber(n) }
                materials[tonumber(m)] = true
            end
            if TURNS[line] and item ~= "0" and (line == SMELTING or #all == 1) then
                local _, skill, book, _, ways = ns.RecipeFacts(id)
                if ways == "" and not book then skill = 1 end   -- comes with the profession
                for _, m in ipairs(all) do
                    turns[m[1]] = turns[m[1]] or {}
                    table.insert(turns[m[1]], { line = line, skill = skill or 1, item = tonumber(item), need = m[2],
                                                makes = math.max(tonumber(makes), 1) })
                end
            end
        end
    end
end

-- Your characters that can mail each other, you first
local function Crew()
    local out, mine, realm, faction = {}, UnitGUID("player"), GetRealmName(), (UnitFactionGroup("player"))
    for guid, c in pairs(IdiotStashDB.chars) do
        if c.realm == realm and c.faction == faction then
            out[#out + 1] = { guid = guid, c = c, me = guid == mine, name = c.name or "?" }
        end
    end
    table.sort(out, function(a, b)
        if a.me ~= b.me then return a.me end
        return a.name < b.name
    end)
    return out
end

ns.Crew = Crew

-- Set aside already: in bags, bank and mailbox
local function Has(w, item)
    local mail = w.c.mail and w.c.mail[item] or 0
    if w.me then
        local bags, bank = ns.Mine(item)
        return bags + bank + mail
    end
    local own = w.c.own and w.c.own[item] or 0             -- counts soulbound ones too
    return math.max((w.c.bags[item] or 0) + (w.c.bank and w.c.bank[item] or 0), own) + mail
end

local function Can(w, t)
    local l = w.c.leveling and w.c.leveling[t.line]
    -- a smelter has to be able to do it now; the others learn it on their route
    return l and (t.line ~= SMELTING or l.rank >= t.skill)
end

-- { [guid] = { n = needed in all, why = { "leveling Blacksmithing (40)", ... } } }
local function Needed(crew, item, depth)
    local out = {}
    local function Want(w, n, why)
        local e = out[w.guid] or { n = 0, why = {} }
        out[w.guid] = e
        e.n, e.why[#e.why + 1] = e.n + n, why
    end
    for _, w in ipairs(crew) do
        for _, p in ipairs(IdiotStashDB.plans) do
            if p.guid == w.guid then
                local n = 0
                for _, m in ipairs(p.mats) do if m.id == item then n = n + ns.PlanNeed(p, m) end end
                if n > 0 then Want(w, n, ("the plan for %s (%d)"):format(p.name, n)) end
            end
        end
        local lines = {}
        for _, l in pairs(ns.GuideOn() and w.c.leveling or {}) do lines[#lines + 1] = l end
        table.sort(lines, function(a, b) return a.name < b.name end)
        for _, l in ipairs(lines) do
            local e = l.needs[item]
            if e and e[1] > 0 then
                Want(w, e[1], ("leveling %s (%d%s)"):format(l.name, e[1], e[2] > l.rank and ", from skill " .. e[2] or ""))
            end
        end
    end
    -- ore for the bars somebody needs, cloth for the bolts...
    for _, t in ipairs(depth < DEEP and turns[item] or {}) do
        local wanted = Needed(crew, t.item, depth + 1)
        for _, w in ipairs(crew) do
            local short = wanted[w.guid] and wanted[w.guid].n - Has(w, t.item) or 0
            if short > 0 then
                local maker = Can(w, t) and w
                if not maker and t.line == SMELTING then
                    for _, o in ipairs(crew) do if not maker and Can(o, t) then maker = o end end
                end
                if maker then
                    local n = math.ceil(short / t.makes) * t.need
                    Want(maker, n, ("making %s%s (%d)"):format(ns.ItemName(t.item), maker ~= w and " for " .. w.name or "", n))
                end
            end
        end
    end
    return out
end

-- What recipes that still give skill at this rank take, learned or not, and the parts for them:
-- { [itemID] = { first = the recipe with the lowest skill, n = how many recipes } }
local ahead = {}
local function Ahead(line, rank)
    local key = line .. ":" .. rank
    if ahead[key] then return ahead[key] end
    local out, makers, todo, list = {}, {}, {}, ns.SkillData[line] and ns.RecipesOf(line) or {}
    local function Takes(r, top)
        for _, m in ipairs(r.mats) do
            local e = out[m.id]
            if not e then
                e = { first = top, by = {}, n = 0 }
                out[m.id] = e
            end
            if not e.by[top.id] then
                e.by[top.id], e.n = true, e.n + 1
                if top.skill < e.first.skill then e.first = top end
                todo[#todo + 1] = { m.id, top }
            end
        end
    end
    for _, r in ipairs(list) do
        if r.item then makers[r.item] = makers[r.item] or {}; table.insert(makers[r.item], r) end
    end
    for _, r in ipairs(list) do if r.gray > rank then Takes(r, r) end end
    while #todo > 0 do
        local t = table.remove(todo)
        for _, r in ipairs(makers[t[1]] or {}) do Takes(r, t[2]) end
    end
    ahead[key] = out
    return out
end

-- Who can use an item later: { [guid] = { "Alchemy: Elixir of Agility (skill 185) and 3 more", ... } }
local function Later(crew, item, depth)
    local out = {}
    local function Note(w, text) out[w.guid] = out[w.guid] or {}; table.insert(out[w.guid], text) end
    for _, w in ipairs(crew) do
        local lines = {}
        for line, l in pairs(ns.GuideOn() and w.c.leveling or {}) do lines[#lines + 1] = { line = line, l = l } end
        table.sort(lines, function(a, b) return a.l.name < b.l.name end)
        for _, x in ipairs(lines) do
            local e = Ahead(x.line, x.l.rank)[item]
            if e then
                Note(w, ("%s: %s%s%s"):format(x.l.name, ns.RecipeName(e.first.id),
                    e.first.skill > x.l.rank and " (skill " .. e.first.skill .. ")" or "", e.n > 1 and " and " .. e.n - 1 .. " more" or ""))
            end
        end
    end
    -- ore, for bars; a low miner learns to smelt it in time
    for _, t in ipairs(depth < DEEP and turns[item] or {}) do
        if t.line == SMELTING then
            local wanted = Later(crew, t.item, depth + 1)
            for _, w in ipairs(crew) do
                if wanted[w.guid] then
                    local miner = w.c.leveling and w.c.leveling[SMELTING] and w
                    for _, o in ipairs(crew) do if not miner and o.c.leveling and o.c.leveling[SMELTING] then miner = o end end
                    if miner then
                        Note(miner, ("%s%s, %s"):format(ns.ItemName(t.item), miner ~= w and " for " .. w.name or "", wanted[w.guid][1]))
                    end
                end
            end
        end
    end
    return out
end

-- What Idiot Gear asks for an item. nil: not a material, and nobody needs it.
-- { mine = how many this character needs, why = text or nil, others = { { name, n = still short, why }, ... },
--   later = what this character can use it for some day, or nil, laterOthers = { { name, why }, ... }: no amounts, all of it is worth keeping,
--   vendor = true if one sells it, unsure = why it can't say that nobody needs it, or nil, seen = { names } }
function M.For(item)
    if not IdiotStashDB or not IdiotStashDB.chars then return nil end
    if not materials then Read() end
    local crew = Crew()
    local needed = Needed(crew, item, 0)
    for guid, n in pairs(Planned(item)) do
        local e = needed[guid]
        if e then e.n = math.max(e.n, n) else needed[guid] = { n = n, why = { ("making parts for a plan (%d)"):format(n) } } end
    end
    if not materials[item] and not next(needed) then return nil end
    local out = { mine = 0, others = {}, laterOthers = {}, seen = {}, vendor = #ns.Sellers(item) > 0 }
    local later = Later(crew, item, 0)
    local unseen = {}
    for _, w in ipairs(crew) do
        local e = needed[w.guid]
        if w.me then
            if e then out.mine, out.why = e.n, table.concat(e.why, ", ") end
        elseif e and e.n > Has(w, item) then
            out.others[#out.others + 1] = { name = w.name, n = e.n - Has(w, item), why = table.concat(e.why, ", ") }
        end
        local some = later[w.guid] and table.concat(later[w.guid], "; ")
        if some and w.me then out.later = some elseif some then out.laterOthers[#out.laterOthers + 1] = { name = w.name, why = some } end
        if w.c.leveling then out.seen[#out.seen + 1] = w.name
        elseif not w.me then unseen[#unseen + 1] = w.name end
    end
    if not ns.GuideOn() then
        out.unsure = "The Profession Leveling Guide is off, so nobody checked who needs this."
    elseif not crew[1] or not crew[1].me or not crew[1].c.leveling then
        out.unsure = "Still working out what your professions need."
    elseif unseen[1] then
        out.unsure = ("Log in once with %s to see if they need it. Deleted? /iprof forget and the name."):format(table.concat(unseen, ", "))
    end
    return out
end

if IdiotSuiteButton then IdiotSuiteButton.materials = M end

ns.OnUpdate(function()
    Tell()                                                 -- counts, plans and mail are read fresh
    M.Later()
end)
