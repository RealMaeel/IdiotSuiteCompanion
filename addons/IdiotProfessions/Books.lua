-- Which of your characters can still learn from a recipe, pattern, plan, schematic or formula. Idiot Gear shows it on the
-- items in your bags and bank, through IdiotSuiteButton.materials.Book.
--
-- The game tells which recipes a character knows only while its profession window is open (IdiotStashDB.chars[GUID].known,
-- see Route.lua). Until then nobody can say that a character has no use for one, unless its skill is still too low for it.
local _, ns = ...

local RECIPE = 9                 -- the game's item class, and its kinds as skill lines
local KINDS = { 165, 197, 202, 164, 185, 171, 129, 333, 356 }

-- books[itemID] = { { line, skill, spell } or { line, skill, max = skill cap it gives }, ... }
local books
local function Read()
    books = {}
    local function Put(item, e) books[item] = books[item] or {}; table.insert(books[item], e) end
    for line, list in pairs(ns.RecipeData) do
        for spell in pairs(list) do
            local _, skill, item = ns.RecipeFacts(spell)
            if item then Put(item, { line = line, skill = skill, spell = spell }) end
        end
    end
    for line, tiers in pairs(ns.Tiers) do
        for _, t in ipairs(tiers) do if t.item then Put(t.item, { line = line, skill = t.skill, max = t.max }) end end
    end
end

-- The tooltip says "Already known" for the character you're on, profession window or not
local function Told(item)
    local ok, yes = pcall(function()
        for _, l in ipairs(C_TooltipInfo.GetItemByID(item).lines) do
            if not ns.issecret(l.leftText) and l.leftText == ITEM_SPELL_KNOWN then return true end
        end
    end)
    return ok and ITEM_SPELL_KNOWN ~= nil and yes or false
end

-- Could this character (w) learn it? "yes", "no" or "maybe". Second: it has the profession.
local function Wants(w, b, item)
    local l = w.c.leveling[b.line]
    if not l then return "no", false end
    local rank, cap = l.rank, nil
    if w.me then
        local _, r, c = ns.Skill(b.line)
        rank, cap = r or rank, c
        if Told(item) then return "no", true end
    end
    if b.max then return (cap or rank > b.max - 75 and b.max or 0) < b.max and "yes" or "no", true, rank end
    local known = w.c.known and w.c.known[b.line]
    if known and b.spell and known[b.spell] then return "no", true end
    if w.me or rank < (b.skill or 0) then return "yes", true, rank end
    if not known or not b.spell or not (ns.SkillData[b.line] and ns.SkillData[b.line][b.spell]) then return "maybe", true, rank end
    return "yes", true, rank
end

local function Has(w, item)
    local c = w.c
    return math.max((c.bags and c.bags[item] or 0) + (c.bank and c.bank[item] or 0), c.own and c.own[item] or 0) + (c.mail and c.mail[item] or 0)
end

-- nil: not a recipe. Else what M.For in Needs.lua returns, for one copy per character, with
-- book = true, none = why nobody needs it, unsure = why that can't be said
function ns.needs.Book(item)
    if not IdiotStashDB or not IdiotStashDB.chars then return nil end
    if not books then Read() end
    local list = books[item]
    if not list then
        local _, _, _, _, _, class, sub = C_Item.GetItemInfoInstant(item)
        if class ~= RECIPE or not KINDS[sub] then return nil end
        list = { { line = KINDS[sub] } }                   -- new in Forever, or not in the list
    end
    local out = { book = true, mine = 0, others = {}, laterOthers = {}, seen = {} }
    local unseen, closed, knows = {}, {}, {}
    local ready = false
    for _, w in ipairs(ns.Crew()) do
        if not w.c.leveling then
            if not w.me then unseen[#unseen + 1] = w.name end
        else
            ready = ready or w.me
            out.seen[#out.seen + 1] = w.name
            local best, why, has, rank, line, now = "no", nil, false, 0, nil, nil
            for _, b in ipairs(list) do
                local want, prof, r = Wants(w, b, item)
                has = has or prof
                if want == "yes" or want == "maybe" and best == "no" then
                    local name = w.c.leveling[b.line].name
                    best, rank, line, now = want, r or 0, name, (b.skill or 0) <= (r or 0)
                    why = (b.skill or 0) > rank and ("%s %d, now %d"):format(name, b.skill, rank) or ("%s, now %d"):format(name, rank)
                end
                if best == "yes" then break end
            end
            if best == "yes" then
                if w.me then out.mine, out.why = 1, why
                elseif Has(w, item) < 1 then out.others[#out.others + 1] = { name = w.name, n = 1, why = why, now = now }
                else knows[#knows + 1] = w.name .. " has one" end
            elseif best == "maybe" then closed[#closed + 1] = ("%s on %s"):format(line, w.name)
            elseif has then knows[#knows + 1] = w.name .. " knows it" end
        end
    end
    table.sort(out.others, function(a, b)                  -- who can learn it today comes first
        if a.now ~= b.now then return a.now end
        return a.name < b.name
    end)
    out.ready = ready                                      -- sure about the character you're on
    out.none = knows[1] and table.concat(knows, ", ") .. "." or "None of your characters has the profession."
    if not ns.GuideOn() then
        out.unsure = "The Profession Leveling Guide is off, so nobody checked who can learn this."
    elseif not ready then
        out.unsure = "Still working out who can learn this."
    elseif unseen[1] then
        out.unsure = ("Log in once with %s to see if they can learn this. Deleted? /iprof forget and the name."):format(table.concat(unseen, ", "))
    elseif closed[1] then
        out.unsure = ("Open %s once to see if they know this."):format(table.concat(closed, ", "))
    end
    return out
end

-- Learned without the profession window: remember it, so nobody is told to send another
local f = CreateFrame("Frame")
f:RegisterEvent("NEW_RECIPE_LEARNED")
f:SetScript("OnEvent", function(_, _, spell)
    local me = IdiotStashDB and IdiotStashDB.chars and IdiotStashDB.chars[UnitGUID("player")]
    if not me or not me.known or type(spell) ~= "number" then return end
    for line, known in pairs(me.known) do
        if ns.RecipeData[line] and ns.RecipeData[line][spell] then known[spell] = true end
    end
end)
