-- What your own crafts teach the leveling guide: how often a recipe really gives a skill point. Every craft is counted
-- with the skill it was made at, for all characters together. The guide starts from its own estimate and moves away from
-- it as results add up, so a few lucky or unlucky crafts change little.
-- IdiotStashDB.skillups = { [recipe] = { [skill] = { crafts, points } } }
-- IdiotProfessions_OtherCrafts is the same from your other computers (SyncedCrafts.lua), counted along but never saved here.
local _, ns = ...

local TRUST = 10         -- the estimate counts as much as this many skill points that went exactly as expected
local LATE = 2           -- seconds the game gets to raise the skill after a craft
local MOST = 5           -- more points than this at once came from something else
local COLORS = { [0] = "orange", "yellow", "green" }
local seen               -- by color: { all = { points, expected }, [recipe] = { points, expected, crafts } }

local function Base(r, skill)
    if skill < r.yellow then return 1 end
    if skill >= r.gray then return 0 end
    return (r.gray - skill) / math.max(r.gray - r.yellow, 1)
end

---------------------------------------------------------------------------------------------- counting

local function Note(id, skill, points)
    local all = IdiotStashDB.skillups or {}
    IdiotStashDB.skillups = all
    all[id] = all[id] or {}
    local at = all[id][skill] or { 0, 0 }
    all[id][skill] = at
    at[1], at[2] = at[1] + 1, at[2] + points
    seen = nil
end

local craft              -- the one being made: { id, line, skill, done, counted }

local function Settle(c)
    if not c or not c.done or c.counted then return end
    c.counted = true
    local _, rank = ns.Skill(c.line)
    local points = rank and rank - c.skill
    if not points or points < 0 or points > MOST then return end
    Note(c.id, c.skill, points)
    ns.NotifySoon()
end

local function Begin(id, cast)
    Settle(craft)
    craft = nil
    local r, line = ns.FindRecipe(id)
    if not r then return end
    local _, rank, cap = ns.Skill(line)
    -- at the cap, or gray, there's nothing to learn from it
    if rank and rank < cap and rank < r.gray then craft = { id = id, line = line, skill = rank, cast = cast } end
end

local f = CreateFrame("Frame")
ns.skillEvents = f
for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED" }) do pcall(f.RegisterUnitEvent, f, e, "player") end
f:SetScript("OnEvent", function(_, event, unit, cast, id)
    if not IdiotStashDB or not ns.GuideOn() or unit ~= "player" or ns.issecret(cast) or ns.issecret(id) then return end
    if event == "UNIT_SPELLCAST_START" then return Begin(id, cast) end
    -- only a craft that was seen starting: without that, the skill may have gone up already
    if not craft or craft.id ~= id or craft.cast ~= cast or craft.done then return end
    craft.done = true
    local c = craft
    C_Timer.After(LATE, function() Settle(c) end)
end)

---------------------------------------------------------------------------------------------- what it means

local function Tally()
    if seen then return seen end
    seen = { crafts = 0 }
    for c = 0, 2 do seen[c] = { all = { 0, 0 } } end
    for _, all in ipairs({ IdiotStashDB and IdiotStashDB.skillups or {}, type(IdiotProfessions_OtherCrafts) == "table" and IdiotProfessions_OtherCrafts or {} }) do
        for id, skills in pairs(all) do
            local r = ns.FindRecipe(id)
            for skill, n in pairs(r and skills or {}) do
                local group = seen[ns.SkillColor(r, skill)]
                if group then
                    local mine = group[id] or { 0, 0, 0 }
                    group[id] = mine
                    local expected = n[1] * Base(r, skill)
                    mine[1], mine[2], mine[3] = mine[1] + n[2], mine[2] + expected, mine[3] + n[1]
                    group.all[1], group.all[2] = group.all[1] + n[2], group.all[2] + expected
                    seen.crafts = seen.crafts + n[1]
                end
            end
        end
    end
    return seen
end

-- Skill points one craft gives on average: the estimate, corrected by what other recipes of the same color did, and
-- that by what this recipe did
function ns.Chance(r, skill)
    local base = Base(r, skill)
    if base == 0 then return 0 end
    local color = ns.SkillColor(r, skill)
    local group = Tally()[color]
    if not group then return base end
    local mine = group[r.id] or { 0, 0 }
    local others = (group.all[1] - mine[1] + TRUST) / (group.all[2] - mine[2] + TRUST)
    local own = (mine[1] + TRUST * others) / (mine[2] + TRUST)
    return math.min(base * own, color == 0 and MOST or 1)
end

-- Counts again: where recipes change color was corrected
function ns.ForgetResults() seen = nil end

-- How many crafts the guide has learned from
function ns.CraftsSeen() return Tally().crafts end

-- This recipe in the color it has at a skill: crafts, points, color; nil if it wasn't made then
function ns.Results(r, skill)
    local color = ns.SkillColor(r, skill)
    local mine = Tally()[color] and Tally()[color][r.id]
    if mine then return mine[3], mine[1], COLORS[color] end
end
