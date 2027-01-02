-- Gear you can craft that is better than what you wear: now, and in your next levels. The recipes come from here, the
-- comparison from Idiot Gear with Pawn's scales (IdiotSuiteButton.upgrades). Shown as a mark on each recipe in the
-- profession window, a button on the line at that window (Strip.lua), and a list beside it or on its own.
--
-- Which recipes count: the ones you know, and the ones you can get and will have the skill for soon. "Soon" is as many
-- levels as the player picked, at five skill points a level, the pace that ends at level 60 with skill 300.
local _, ns = ...

local W, TALL, PAD, ICON = 300, 480, 12, 28
local PACE, MOST, USUAL = 5, 20, 5
local SLICE = 4          -- milliseconds of work per frame
local NOW, LEARN, SOON = 1, 2, 3

local function Say(color, text) return IdiotSuiteStyle.text[color] .. text .. "|r" end
local function Gear() return IdiotSuiteButton and IdiotSuiteButton.upgrades end
local function State() local g = Gear(); return g and g.State() or "gear" end
function ns.UpgradesOn() local s = State(); return s == "on" or s == "wait" end
function ns.LookAhead() return IdiotStashDB.upgradeLevels or USUAL end

---------------------------------------------------------------------------------------------- finding them

local found, waiting = nil, false    -- { [recipe] = entry }, and whether the game or Pawn still owes some answers

-- Something else for the same slot is as good, and no harder to get
local function Beats(a, b)
    if a.kind > b.kind or a.wait > b.wait or a.short > b.short then return false end
    local x, y = a.more, b.more
    if a.scale == b.scale and a.score and b.score then x, y = a.score, b.score end
    if x == y then
        -- two that are both "much better" for different scales can't be told apart
        if a.scale ~= b.scale and a.more >= 1 then return false end
        return a.kind < b.kind or a.wait < b.wait or a.short < b.short or a.id < b.id
    end
    return x > y
end

-- { [recipe] = { id, item, line, prof, recipe, kind = NOW / LEARN / SOON, need = level, wait = levels to go,
--   short = skill points to go, more, scale, score, slot, equip, empty, learn = see Route.lua, best = true } }
local function Find(pause)
    local gear, out, slots = Gear(), {}, {}
    local level, ahead = UnitLevel("player"), ns.LookAhead()
    local late, world = false, ns.NewWorld()
    for _, p in ipairs(ns.MyProfessions()) do
        local _, rank = ns.Skill(p.line)
        for _, r in ipairs(rank and ns.RecipesOf(p.line) or {}) do
            pause()
            local known = r.item and world.Known(r.id)
            if r.item and (known or r.skill <= rank + PACE * ahead) then
                local learn, can = nil, known
                if not known then can, learn = ns.CanLearn(world, r) end
                local u
                if can then u = gear.For(r.item, level + ahead) end
                if can and u == nil then late = true end
                if u then
                    local e = { id = r.id, item = r.item, line = p.line, prof = p.name, recipe = r, need = u.need, learn = learn,
                                more = u.more, scale = u.scale, score = u.score, slot = u.slot, equip = u.equip, empty = u.empty, both = u.both,
                                wait = math.max(u.need - level, 0), short = math.max(r.skill - rank, 0) }
                    e.kind = (e.wait > 0 or e.short > 0) and SOON or learn and LEARN or NOW
                    out[r.id] = e
                    slots[u.slot] = slots[u.slot] or {}
                    table.insert(slots[u.slot], e)
                end
            end
        end
    end
    for _, list in pairs(slots) do
        for _, e in ipairs(list) do
            e.best = true
            for _, o in ipairs(list) do if o ~= e and Beats(o, e) then e.best = false; break end end
        end
    end
    return out, late
end

-- What to show, for one profession or all of them: only the best for each slot, the soonest and biggest first
function ns.UpgradeList(line)
    local out = {}
    for _, e in pairs(found or {}) do
        if e.best and (not line or e.line == line) then out[#out + 1] = e end
    end
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return a.kind < b.kind end
        if a.wait ~= b.wait then return a.wait < b.wait end
        if a.short ~= b.short then return a.short < b.short end
        if a.more ~= b.more then return a.more > b.more end
        return a.id < b.id
    end)
    return out
end

---------------------------------------------------------------------------------------------- what to show

local function Better(e)
    if e.empty then return "nothing worn there now" end
    return e.more < 1 and ("%d%% better"):format(math.max(math.floor(e.more * 100 + 0.5), 1)) or "much better"
end

local function Has(e) return (C_Item.GetItemCount(e.item, true) or 0) > 0 end

local function Missing(r)
    local out = {}
    for _, m in ipairs(r.mats) do
        local bags, bank = ns.Mine(m.id)
        if m.need > bags + bank then out[#out + 1] = (m.need - bags - bank) .. " " .. ns.ItemName(m.id) end
    end
    return out
end

-- The lines under an upgrade's name
function ns.UpgradeLines(e)
    local where = _G[e.equip] or ""
    local lines = { (where ~= "" and where .. ", " or "") .. Say("good", Better(e)) }
    if e.both then lines[2] = e.both end                  -- one hand against two: what with, and against what
    local wait = {}
    if e.wait > 0 then wait[1] = "level " .. e.need end
    if e.short > 0 then wait[#wait + 1] = ("%s %d (you have %d)"):format(e.prof, e.recipe.skill, e.recipe.skill - e.short) end
    if #wait > 0 then lines[#lines + 1] = Say("need", "Needs:") .. " " .. table.concat(wait, ", ") end
    if e.learn then lines[#lines + 1] = Say("need", "Learn first:") .. " " .. ns.LearnText({ id = e.id, learn = e.learn }) end
    if Has(e) then
        lines[#lines + 1] = Say("good", "You already have one")
        return lines
    end
    local missing = Missing(e.recipe)
    if #missing == 0 then
        lines[#lines + 1] = Say("good", "You have the materials")
    else
        lines[#lines + 1] = Say("need", "Missing:") .. " " .. table.concat(missing, ", ", 1, math.min(#missing, 3))
            .. (#missing > 3 and (" +%d more"):format(#missing - 3) or "")
    end
    return lines
end

local function Levels(n) return n == 1 and "next level" or ("next %d levels"):format(n) end

-- Cooking or alchemy: nothing to wear
local wearable = {}
local function MakesGear(line)
    if wearable[line] == nil then
        wearable[line] = false
        for _, r in ipairs(ns.RecipesOf(line)) do
            local class = r.item and select(6, C_Item.GetItemInfoInstant(r.item))
            if class == 2 or class == 4 then wearable[line] = true; break end
        end
    end
    return wearable[line]
end

-- The text on the button at the profession window; nil: no button
function ns.UpgradeButton(line)
    if not ns.UpgradesOn() or not MakesGear(line) then return nil end
    local now, all = 0, ns.UpgradeList(line)
    for _, e in ipairs(all) do if e.kind == NOW then now = now + 1 end end
    if #all == 0 then return "Gear upgrades" end
    if now == #all then return ("Gear upgrades: %d now"):format(now) end
    return now > 0 and ("Upgrades: %d now, %d soon"):format(now, #all - now) or ("Gear upgrades: %d soon"):format(#all)
end

---------------------------------------------------------------------------------------------- the list

local docked, free       -- beside the profession window, and as a window of its own
local HEADS = { [NOW] = "Craft and wear now", [LEARN] = "Now, once you learn the recipe" }

local Show

-- Puts one on the shopping plan, with the recipe itself if that has to be bought or mailed
local function Plan(e)
    local learn = e.learn and e.learn.how ~= "trainer" and e.learn.item or nil
    ns.StartPlan(e.id, 1, ns.ItemName(e.item), learn)
end

local function Planning() return IdiotStashDB.shopPlan ~= false end

-- What "Plan all for now" adds
local function Plannable(list)
    local out = {}
    for _, e in ipairs(list) do if e.kind == NOW and not Has(e) and not ns.PlanFor(e.id) then out[#out + 1] = e end end
    return out
end

local function Step(win, label, by, tip)
    local S = IdiotSuiteStyle
    local b = S.Button(win.body, label, 22, 22)
    b:SetScript("OnClick", function()
        local n = ns.LookAhead() + by * (IsShiftKeyDown() and 5 or 1)
        IdiotStashDB.upgradeLevels = math.min(math.max(n, 0), MOST)
        ns.FindUpgrades()
    end)
    S.Tip(b, tip, "Shift-click: 5 at a time.")
    return b
end

local function Row(win, i)
    local r = win.rows[i]
    if r then r:Show(); return r end
    local S = IdiotSuiteStyle
    r = S.Row(CreateFrame("Button", nil, win.scroll.child))
    S.Line(r, "BOTTOM")
    r.icon = S.Icon(r, ICON)
    r.icon:SetPoint("TOPLEFT", PAD, -8)
    r.name = S.Text(r, "normal", S.color.white)
    r.name:SetWordWrap(false)
    r.detail = S.Text(r)
    r.detail:SetSpacing(3)
    r.go = S.Text(r, "small", S.color.accent)
    r.go:SetPoint("TOPRIGHT", -8, -28)
    r.go:Hide()
    r.plan = S.Button(r, "Plan", 62, 18)
    r.plan:SetPoint("TOPRIGHT", -8, -6)
    r.plan:SetScript("OnClick", function()
        local p = ns.PlanFor(r.entry.id)
        if p then ns.EndPlan(p) else Plan(r.entry) end
        Show()
    end)
    S.Tip(r.plan, "Shopping plan", function()
        return r.entry and ns.PlanFor(r.entry.id) and "On your shopping plan. Click to take it off."
            or "Adds what this takes to your shopping plan: what to buy and for how much, and what your other characters send."
    end)
    r:SetScript("OnClick", function(self)
        if self.entry then ns.ShowRecipe(self.entry.id) end
    end)
    r:SetScript("OnEnter", function(self)
        if not self.entry then return end
        self:Hover(true)
        self.go:SetShown(true)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.entry.item)
        GameTooltip:AddLine("Compared with: " .. (self.entry.scale or "Pawn"), 0.6, 0.6, 0.6)
        GameTooltip:AddLine(self.entry.learn and "Click for where to learn it" or "Click to show this recipe", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(self) self:Hover(false); self.go:Hide(); GameTooltip:Hide() end)
    win.rows[i] = r
    return r
end

local function DrawRow(r, e, i, full)
    r.entry = e.id and e or nil
    r.icon:SetShown(e.id ~= nil)
    local left = e.id and PAD + ICON + 10 or PAD
    r.name:ClearAllPoints()
    r.name:SetPoint("TOPLEFT", left, -8)
    local plan = e.id and Planning() and (ns.PlanFor(e.id) or not Has(e)) or false
    r.plan:SetShown(plan)
    if plan then
        local on = ns.PlanFor(e.id) ~= nil
        r.plan:SetText(on and "Planned" or "Plan")
        r.plan:SetSelected(on)
    end
    r.name:SetPoint("TOPRIGHT", plan and -76 or -8, -8)
    r.name:SetText(e.id and ns.ItemName(e.item) or e.head)
    r.go:SetText(e.id and (e.learn and "Where to learn" or "Show recipe") or "")
    r.detail:ClearAllPoints()
    r.detail:SetPoint("TOPLEFT", left, -25)
    r.detail:SetWidth(full - left - 8)
    r.detail:SetText(e.id and table.concat(ns.UpgradeLines(e), "\n") or "")
    local h = 27
    if e.id then
        r:Look(i)
        r.icon:SetItem(e.item)
        h = math.max(25 + r.detail:GetStringHeight() + 8, ICON + 16)
    else
        r:LookGroup()
    end
    r:SetHeight(h)
    return h
end

local WHY = {
    off = "Turned off. Turn on \"Gear Upgrades You Can Craft\" under Options > AddOns > Idiot Suite.",
    gear = "This needs the Idiot Gear addon, which compares items with what you wear.",
    pawn = "This needs the Pawn addon, which says what each stat is worth to you.",
}

local function Draw(win)
    local wide = IdiotSuiteStyle.Wide(win.body, W)
    local ahead, list, state = ns.LookAhead(), ns.UpgradeList(win == docked and ns.OpenLine() or nil), State()
    win.count:SetText(ahead == 0 and "Only what I can wear now" or "Look ahead: " .. Levels(ahead))
    win.less:SetEnabled(ahead > 0)
    win.more:SetEnabled(ahead < MOST)
    local entries, kind = {}, nil
    for _, e in ipairs(WHY[state] and {} or list) do
        if e.kind ~= kind then
            kind = e.kind
            entries[#entries + 1] = { head = HEADS[kind] or "In your " .. Levels(ahead) }
        end
        entries[#entries + 1] = e
    end
    local usable = not WHY[state] and Planning()
    win.all.list = Plannable(list)
    win.all:SetShown(usable)
    win.all:SetEnabled(#win.all.list > 0)
    win.open:SetShown(usable)
    local planned, me = 0, UnitGUID("player")
    for _, p in ipairs(IdiotStashDB.plans) do if p.guid == me then planned = planned + 1 end end
    win.open:SetText(planned > 0 and ("Shopping plan (%d)"):format(planned) or "Shopping plan")
    win.note:SetWidth(wide - 2 * PAD)
    win.note:SetText(WHY[state] or (waiting or not found) and "Still comparing..."
        or #list == 0 and "Nothing you can craft here beats what you wear. Try looking further ahead."
        or "Only the best for each slot. Smaller upgrades are marked in the recipe list too.")
    win.scroll:SetPoint("TOPLEFT", 1, -(40 + win.note:GetStringHeight() + 10))
    local y = 0
    for i, e in ipairs(entries) do
        local r = Row(win, i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("RIGHT")
        y = y + DrawRow(r, e, i, wide - 14)
    end
    for i = #entries + 1, #win.rows do win.rows[i]:Hide() end
    win.scroll.child:SetHeight(math.max(y, 10))
    win.scroll:Fit()
end

local function Build(parent)
    local S = IdiotSuiteStyle
    local win = S.Window({ name = parent and "IdiotStashUpgradesPanel" or "IdiotStashUpgrades", parent = parent, w = W, h = TALL,
                           title = "Gear upgrades you can craft", footer = true, fixed = parent ~= nil,
                           min = not parent and { 290, 260 } or nil, sizes = ns.WindowSizes(), resized = function(f) Draw(f) end })
    win.rows = {}
    win.all = S.Button(win.footer, "Plan all for now", 120, 24)
    win.all:SetPoint("LEFT", PAD - 3, 0)
    win.all:SetScript("OnClick", function()
        for _, e in ipairs(win.all.list) do Plan(e) end
        Show()
    end)
    S.Tip(win.all, "Plan all for now", "Puts everything under \"Craft and wear now\" on your shopping plan, one of each.")
    win.open = S.Button(win.footer, "Shopping plan", 130, 24, true)
    win.open:SetPoint("RIGHT", -9, 0)
    win.open:SetScript("OnClick", function() ns.TogglePlan() end)
    S.Tip(win.open, "Shopping plan", "What is still to buy and what it costs, and what each of your characters should send.")
    win.less = Step(win, "-", -1, "Fewer levels")
    win.less:SetPoint("TOPLEFT", PAD, -10)
    win.more = Step(win, "+", 1, "More levels")
    win.more:SetPoint("LEFT", win.less, "RIGHT", 4, 0)
    win.count = S.Text(win.body, "normal", S.color.white)
    win.count:SetPoint("LEFT", win.more, "RIGHT", 10, 0)
    win.note = S.Text(win.body, "small", S.color.dim)
    win.note:SetPoint("TOPLEFT", PAD, -40)
    win.scroll = S.Scroll(win.body)
    win.scroll:SetPoint("BOTTOMRIGHT", -13, 0)
    win.scroll.child:SetWidth(W - 14)
    if parent then
        win.close:SetScript("OnClick", ns.CloseUpgrades)
        win:SetScript("OnUpdate", function(self, elapsed)  -- the profession window can be dragged while this is open
            self.wait = (self.wait or 0) + elapsed
            if self.wait < 0.2 then return end
            self.wait = 0
            if not ns.Dock(self, W) then self:Hide() end
        end)
    end
    return win
end

---------------------------------------------------------------------------------------------- marks in the recipe list

local marks = {}         -- [the game's row] = our text on it

local function Mark(row, node)
    local data = node and node.GetData and node:GetData()
    local info = data and data.recipeInfo
    local e = info and ns.UpgradesOn() and found and found[info.recipeID]
    local m = marks[row]
    if not e then
        if m then m:Hide() end
        return
    end
    if not m then
        m = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        m:SetPoint("RIGHT", -20, 0)                        -- left of the lock some recipes have
        marks[row] = m
    end
    local text = e.more < 1 and ("+%d%%"):format(math.max(math.floor(e.more * 100 + 0.5), 1)) or "upgrade"
    if e.wait > 0 then text = "level " .. e.need end
    m:SetText(Say(e.kind == NOW and "good" or "need", text))
    m:Show()
    -- a long name ends before the mark
    local label, room = row.Label, (row:GetWidth() or 0) - (m:GetStringWidth() or 0) - 70
    if label and room > 50 and label:GetWidth() > room then label:SetWidth(room) end
end

local list
local function MarkAll()
    if list and list:IsVisible() then list:ForEachFrame(function(row, node) pcall(Mark, row, node) end) end
end

function ns.HookRecipeList()
    local rows = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RecipeList
    if list or not (rows and rows.ScrollBox and rows.ScrollBox.ForEachFrame and ScrollUtil and ScrollUtil.AddInitializedFrameCallback) then return end
    list = rows.ScrollBox
    ScrollUtil.AddInitializedFrameCallback(list, function(_, row, node) pcall(Mark, row, node) end, marks)
end

---------------------------------------------------------------------------------------------- keeping it up to date

local function Watched()
    return free and free:IsShown() or ProfessionsFrame and ProfessionsFrame:IsVisible() or false
end

function Show()
    if docked and docked:IsVisible() then Draw(docked) end
    if free and free:IsShown() then Draw(free) end
    MarkAll()
    ns.StripUpgrades()
end

local job, again
local function Work()
    if not job then return end
    if InCombatLockdown() then C_Timer.After(2, Work) return end
    job.start = debugprofilestop()
    local ok, out, late = coroutine.resume(job.co)
    if ok and coroutine.status(job.co) ~= "dead" then C_Timer.After(0, Work) return end
    job = nil
    if ok then found, waiting = out, late or State() == "wait" end
    Show()
    if again then again = false; ns.FindUpgrades() end
end

local function Listen()
    local g = Gear()
    if not g or g == ns.heard then return end
    ns.heard = g
    g.listeners[#g.listeners + 1] = function() ns.FindUpgrades() end
end

-- Compares again, a bit per frame. Only while somebody can see it.
function ns.FindUpgrades()
    Listen()
    if not Watched() then return end
    if not ns.UpgradesOn() then
        found = nil
        return Show()
    end
    if job then again = true; return end
    local j = {}
    j.co = coroutine.create(function()
        return Find(function() if debugprofilestop() - j.start > SLICE then coroutine.yield() end end)
    end)
    job = j
    Work()
end
ns.OnUpdate(function() ns.FindUpgrades() end)

---------------------------------------------------------------------------------------------- opening and closing

-- Beside the profession window, in place of the recipe panel. False if there's no room
function ns.DockUpgrades(parent)
    docked = docked or Build(parent)
    ns.upgradesPanel = docked
    if not ns.Dock(docked, W) then
        docked:Hide()
        return false
    end
    docked:Show()
    Draw(docked)
    return true
end

function ns.CloseUpgrades()
    ns.upgrading = false
    if docked then docked:Hide() end
    if free then free:Hide() end
    ns.RefreshRecipe()
    ns.RefreshStrip()
end

function ns.UpgradesShown() return (docked and docked:IsVisible() or free and free:IsShown()) and true or false end

-- A window of its own, with all your professions
function ns.ToggleUpgrades()
    free = free or Build()
    ns.upgrades = free
    free:SetShown(not free:IsShown())
    if not free:IsShown() then return end
    Draw(free)
    ns.FindUpgrades()
end

-- From the profession window: beside it if there's room. Again closes it
function ns.OpenUpgrades()
    if ns.UpgradesShown() then return ns.CloseUpgrades() end
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if page and page:IsVisible() and ns.DockUpgrades(page) then
        ns.upgrading, ns.planning = true, false
        ns.RefreshRecipe()
        ns.RefreshStrip()
    else
        ns.ToggleUpgrades()
        ns.StripUpgrades()
    end
end
