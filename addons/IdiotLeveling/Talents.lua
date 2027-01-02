-- Leveling guide: the talents this character has, and which to take next. The trees come from TalentTrees.lua, the
-- order from Classes.lua, and what is already learned from the game.
local _, ns = ...
local T = {}
ns.Talents = T
T.FIRST = 10             -- the level that gives the first point

-- { [definition ID] = rank }, or nil while the game can't say. Then { [definition ID] = node ID } and the talent tree.
-- config: a set of talents, such as the second one; left out, the one in use. Points that aren't confirmed yet count.
function T.Ranks(config)
    if not (C_Traits and C_Traits.GetConfigInfo) then return nil end
    config = config or C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
    if not config and C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup then
        config = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(
            C_SpecializationInfo.GetActiveSpecGroup and C_SpecializationInfo.GetActiveSpecGroup() or 1)
    end
    local info = config and C_Traits.GetConfigInfo(config)
    if not info or not info.treeIDs then return nil end
    local ranks, nodes = {}, {}
    for _, tree in ipairs(info.treeIDs) do
        for _, id in ipairs(C_Traits.GetTreeNodes(tree)) do
            local node = C_Traits.GetNodeInfo(config, id)
            local rank = node and (node.currentRank or node.ranksPurchased) or 0
            local which = node and (rank > 0 and node.activeEntry and node.activeEntry.entryID or node.entryIDs and node.entryIDs[1])
            local entry = which and C_Traits.GetEntryInfo(config, which)
            if entry and entry.definitionID then
                nodes[entry.definitionID] = id
                if rank > 0 then ranks[entry.definitionID] = rank end
            end
        end
    end
    return ranks, nodes, info.treeIDs[1]
end

-- Points not spent yet, or nil while the game can't say. config and tree as Ranks takes and gives them
function T.Free(config, tree)
    config = config or C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
    if not (config and tree and C_Traits.GetTreeCurrencyInfo) then return nil end
    local money = C_Traits.GetTreeCurrencyInfo(config, tree, false)
    return money and money[1] and money[1].quantity or nil
end

-- points per tree: { 5, 0, 12 }
function T.Points(class, ranks)
    local out = { 0, 0, 0 }
    for i, tree in ipairs(ns.TREES[class] or {}) do
        for _, t in ipairs(tree) do out[i] = out[i] + (ranks and ranks[t[1]] or 0) end
    end
    return out
end

-- the tree with the most points, 0 without any
function ns.TalentTree()
    local _, class = UnitClass("player")
    local ok, ranks = pcall(T.Ranks)
    local most, tree = 0, 0
    for i, n in ipairs(T.Points(class, ok and ranks or nil)) do if n > most then most, tree = n, i end end
    return tree
end

function T.Find(class, tree, name)
    for i, t in ipairs(ns.TREES[class][tree]) do if t[6] == name then return t, i end end
end

-- The order for a class page: one the player took from a guide with the companion (GuideTalents.lua), else the one in Classes.lua.
-- Then where it's from: { title, url }, or nil. An order that doesn't fit the trees isn't used at all.
local checked = {}
function T.Order(class, key)
    local spec, file = ns.CLASSES[class][key], IdiotLeveling_Talents
    local own = type(file) == "table" and file.format == 1 and type(file.orders) == "table" and file.orders[class .. "/" .. key]
    if type(own) ~= "table" or type(own.talents) ~= "table" then return spec.talents end
    if checked[own] == nil then
        local sum, all, fits = {}, 0, #own.talents > 0
        for _, step in ipairs(own.talents) do
            local tree, name, n = nil, nil, nil
            if type(step) == "table" then tree, name, n = step[1], step[2], step[3] end
            local t = ns.TREES[class][tree] and type(n) == "number" and n >= 1 and T.Find(class, tree, name)
            if not t then fits = false break end
            sum[t], all = (sum[t] or 0) + n, all + n
            fits = fits and sum[t] <= t[2]
        end
        checked[own] = fits and all <= T.Total()
    end
    if not checked[own] then return spec.talents end
    return own.talents, { title = tostring(own.title or "your guide"), url = tostring(own.url or "") }
end

-- How many points there are at a level, the highest one if none is given
function T.Total(level) return math.max(math.min(level or ns.Route.MAX, ns.Route.MAX) - T.FIRST + 1, 0) end

-- The points still to take, in order, up to the highest level: { { talent, tree, rank (after taking it), level } }. A point spent somewhere
-- else is counted, and one the game doesn't allow yet waits, so the list stays right for a character that did it differently.
function T.Next(class, order, ranks, count)
    local spent, planned, left, out, have = 0, {}, {}, {}, {}
    local points = T.Points(class, ranks)
    for _, n in ipairs(points) do spent = spent + n end
    for _, step in ipairs(order) do
        local t = T.Find(class, step[1], step[2])
        have[t] = ranks[t[1]] or 0
        for _ = 1, step[3] do
            planned[t] = (planned[t] or 0) + 1
            if planned[t] > have[t] then left[#left + 1] = { talent = t, tree = step[1], name = step[2], rank = planned[t] } end
        end
    end
    local function Allowed(p)
        local before = p.talent[5] and ns.TREES[class][p.tree][p.talent[5]]
        return points[p.tree] >= (p.talent[3] - 1) * 5 and (not before or (have[before] or ranks[before[1]] or 0) >= before[2])
    end
    while #left > 0 and #out < (count or 99) and spent < T.Total() do
        local at = 1
        for i, p in ipairs(left) do if Allowed(p) then at = i break end end
        local p = table.remove(left, at)
        have[p.talent], points[p.tree], spent = p.rank, points[p.tree] + 1, spent + 1
        p.level = T.FIRST - 1 + spent
        out[#out + 1] = p
    end
    return out
end

---------------------------------------------------------------------------------------------- marks on the game's talent window

-- The talents to take now, marked where they are taken. It only draws: points are spent by the player. Nothing is written to
-- the game's own frames, and only plain getters of them are called, so its Apply button keeps working.
local CYAN = { 0.35, 0.9, 1, 1 }
local marks, byNode, bar, queued = {}, {}, nil, false

local function Window()
    local f = PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    return f and f:IsVisible() and f or nil
end

-- where the chosen page is remembered: each of the two talent sets has its own
function T.PageKey(config)
    local C = C_SpecializationInfo
    if not (C and C.GetCombatConfigIDForSpecGroup) then return "page" end
    if config then return config == C.GetCombatConfigIDForSpecGroup(2) and "page2" or "page" end
    return C.GetActiveSpecGroup and C.GetActiveSpecGroup() == 2 and "page2" or "page"
end

local function Mark(i)
    if marks[i] then return marks[i] end
    local S = IdiotSuiteStyle
    local m = CreateFrame("Frame", nil, UIParent)
    m.edge = CreateFrame("Frame", nil, m)
    m.edge:SetAllPoints()
    for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", "SetHeight" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "SetHeight" },
                         { "TOPLEFT", "BOTTOMLEFT", "SetWidth" }, { "TOPRIGHT", "BOTTOMRIGHT", "SetWidth" } }) do
        local t = S.Fill(m.edge, CYAN, "OVERLAY")
        t:SetPoint(e[1])
        t:SetPoint(e[2])
        t[e[3]](t, 3)
    end
    m.tag = CreateFrame("Frame", nil, m)
    m.tag:SetPoint("CENTER", m, "TOP", 0, 2)
    S.Box(m.tag, S.color.primary, CYAN)
    m.text = S.Text(m.tag, "small", S.color.white)
    m.text:SetPoint("CENTER")
    m:SetScript("OnUpdate", function(self) self.edge:SetAlpha(self.now and 0.65 + 0.35 * math.sin(GetTime() * 5) or 0.6) end)
    marks[i] = m
    return m
end

local function Bar(f)
    if bar then return bar end
    local S = IdiotSuiteStyle
    bar = CreateFrame("Frame", nil, f)
    bar:SetSize(500, 24)
    bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 7)
    bar:SetFrameLevel(f:GetFrameLevel() + 920)
    bar.pick = S.Button(bar, "", 150, 22)
    bar.pick:SetPoint("LEFT")
    bar.pick:SetScript("OnClick", function()
        local order = bar.class.order
        for i, key in ipairs(order) do
            if key == bar.key then ns.Guide.Mine()[bar.save] = order[i % #order + 1] break end
        end
        T.Mark()
        if ns.GuideRefresh then ns.GuideRefresh() end
    end)
    S.Tip(bar.pick, "Leveling guide", "The build whose next talents are marked here. Click for the next one.")
    bar.text = S.Text(bar, "normal")
    bar.text:SetPoint("LEFT", bar.pick, "RIGHT", 10, 0)
    bar.text:SetWidth(335)
    bar.text:SetWordWrap(false)
    return bar
end

function T.Mark()
    for _, m in ipairs(marks) do m:Hide() end
    byNode = {}
    if bar then bar:Hide() end
    local f = Window()
    if not f or not ns.Guide.On() or f:IsInspecting() then return end
    local _, class = UnitClass("player")
    local c, config = ns.CLASSES[class], f:GetConfigID()
    local ranks, nodes, tree = T.Ranks(config)
    if not c or not ranks then return end
    local save, most, main = T.PageKey(config), 0, 0
    for i, n in ipairs(T.Points(class, ranks)) do if n > most then most, main = n, i end end
    local key = ns.Guide.Mine()[save]
    if not c[key] then key = c.pages[main] or c.order[1] end
    local free = T.Free(config, tree)
    local full = free == 0 and UnitLevel("player") >= ns.Route.MAX       -- no more points to come
    free = free or 0
    local wanted, from = T.Order(class, key)
    local list = T.Next(class, wanted, ranks, math.max(free, 1))
    local b = Bar(f)
    b.class, b.key, b.save = c, key, save
    b.pick:SetText("Guide: " .. c[key].name)
    b:Show()
    if full or #list == 0 then
        b.text:SetText(full and "All your talent points are spent." or "Every talent of this guide is taken.")
        return
    end

    local order, say = {}, {}
    for _, p in ipairs(list) do
        local id = nodes[p.talent[1]]
        local e = id and byNode[id]
        if not e then
            e = { points = 0, name = p.name, level = p.level, now = free > 0 }
            order[#order + 1] = e
            if id then byNode[id] = e end
        end
        e.points = e.points + 1
    end
    for i, e in ipairs(order) do say[i] = e.name .. (e.points > 1 and " x" .. e.points or "") end
    b.text:SetText(free > 0 and "Take now: " .. table.concat(say, ", ") or ("Next, at level %d: %s"):format(list[1].level, list[1].name))
    if from then b.text:SetText(b.text:GetText() .. "  " .. IdiotSuiteStyle.text.dim .. "(" .. from.title .. ")|r") end
    local n = 0
    for button in f:EnumerateAllTalentButtons() do
        local e = byNode[button:GetNodeID()]
        if e and button:IsShown() then
            n = n + 1
            local m = Mark(n)
            m:SetParent(f.ButtonsParent)
            m:ClearAllPoints()
            m:SetPoint("TOPLEFT", button, "TOPLEFT", -5, 5)
            m:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 5, -5)
            m:SetFrameLevel(button:GetFrameLevel() + 20)
            m.now = e.now
            m.text:SetText(not e.now and "Level " .. e.level or e.points > 1 and "Take " .. e.points or "Take")
            m.tag:SetSize((m.text:GetStringWidth() or 30) + 10, 16)
            m:Show()
        end
    end
end

-- the window redraws itself in small steps: draw once after a bunch of them
function T.MarkSoon()
    if queued then return end
    queued = true
    C_Timer.After(0.05, function() queued = false T.Mark() end)
end

ns.On("PLAYER_LOGIN", function()
    if not (EventRegistry and EventRegistry.RegisterCallback) then return end
    for _, e in ipairs({ "TalentFrameBase.ButtonsUpdated", "PlayerSpellsFrame.TalentTab.Show", "PlayerSpellsFrame.TalentTab.Hide" }) do
        EventRegistry:RegisterCallback(e, T.MarkSoon, T)
    end
    EventRegistry:RegisterCallback("TalentDisplay.TooltipCreated", function(_, button, tooltip)
        local e = button.GetNodeID and Window() and byNode[button:GetNodeID()]
        if not e then return end
        tooltip:AddLine(e.now and ("Leveling guide: take %d point%s here now."):format(e.points, e.points == 1 and "" or "s")
            or ("Leveling guide: next, at level %d."):format(e.level), CYAN[1], CYAN[2], CYAN[3])
        tooltip:Show()
    end, T)
end)
for _, e in ipairs({ "TRAIT_NODE_CHANGED_PARTIAL", "TRAIT_CONFIG_UPDATED", "TRAIT_TREE_CURRENCY_INFO_UPDATED" }) do
    ns.On(e, function() if Window() then T.MarkSoon() end end)
end
