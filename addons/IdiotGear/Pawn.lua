-- Hands the companion's simmed weights to Pawn as a plugin scale ("Idiot Gear: <spec>" under "Idiot Gear").
--
-- The scale starts as a copy of Pawn's own starter scale for your class and spec (every stat, plus Pawn's
-- "this class can't use that" item rules), lined up on your main stat. Then only the stats the sim measured
-- are replaced. So Idiot Gear and Pawn's scale agree everywhere except where the sim shows a real difference.
local _, ns = ...

local PROVIDER = "IdiotSuite"
local STARTER_PROVIDER = "Classic" -- Pawn's built-in starter scales on Classic and Forever
local COLOR = "33cc99"
-- the stat the two scales are lined up on: the first of these that both have
local ANCHORS = { "Strength", "Agility", "SpellDamage", "Intellect", "Ap", "Rap", "FeralAp" }
local WEAPON_KEYS = { "MeleeDps", "MainHandDps", "Dps" }

local function ScaleInternalName()
    return "simmed-" .. (ns.CharKey() or "player")
end

function ns.PawnScaleName()
    return PawnGetProviderScaleName and PawnGetProviderScaleName(PROVIDER, ScaleInternalName())
end

function ns.MyWeights()
    local w = IdiotCheckGear_Weights and IdiotCheckGear_Weights.chars
    return w and w[ns.CharKey()]
end

-- Pawn's spec number for a talent tree (druids have Feral split in two, so Restoration is 4)
function ns.PawnSpecID(class, tree)
    if class == "DRUID" and tree == 3 then return 4 end
    return tree
end

function ns.StarterValues(w)
    if not (PawnCommon and PawnCommon.Scales and PawnGetProviderScaleName) then return nil end
    local class = w.class or select(2, UnitClass("player"))
    local spec = ns.PawnSpecID(class, w.tree)
    if not class or not spec then return nil end
    local s = PawnCommon.Scales[PawnGetProviderScaleName(STARTER_PROVIDER, class .. spec)]
    return s and s.Values
end

-- Pawn's starter scale with the sim's measurements put in, on Pawn's own scale.
function ns.MergeScale(starter, raw, survival)
    local final = {}
    for k, v in pairs(starter) do final[k] = v end
    local sim = {}
    for k, v in pairs(raw or {}) do
        if type(v) == "number" and k ~= "MainHandDps" and k ~= "OffHandDps" then sim[k] = v end
    end
    -- weapon DPS goes into the weapon stat Pawn uses for this spec, so it is never counted twice
    if type(raw and raw.MainHandDps) == "number" then
        local target = "MeleeDps"
        for _, k in ipairs(WEAPON_KEYS) do
            if type(starter[k]) == "number" and starter[k] > 0 then target = k; break end
        end
        sim[target] = raw.MainHandDps
    end
    if type(raw and raw.OffHandDps) == "number" and type(starter.OffHandDps) == "number" and starter.OffHandDps > 0 then
        sim.OffHandDps = raw.OffHandDps
    end
    local anchor
    for _, k in ipairs(ANCHORS) do
        if type(starter[k]) == "number" and starter[k] > 0 and (sim[k] or 0) > 0 then anchor = k; break end
    end
    local factor
    if anchor then
        factor = starter[anchor] / sim[anchor]
    else
        local top = 0
        for _, v in pairs(sim) do if v > top then top = v end end
        factor = top > 0 and 1 / top or 0
    end
    for k, v in pairs(sim) do
        final[k] = math.floor(v * factor * 1000 + 0.5) / 1000
    end
    for k, v in pairs(survival or {}) do
        if type(v) == "number" then final[k] = v end
    end
    return final, anchor
end

function ns.BuildValues(w)
    local starter = ns.StarterValues(w)
    if starter and type(w.raw) == "table" then
        local final = ns.MergeScale(starter, w.raw, w.survival)
        return final, true
    end
    -- Pawn's starter scale isn't there (yet): use the companion's own scale
    local values = {}
    for stat, v in pairs(w.scale or {}) do
        if type(v) == "number" and v > 0 then values[stat] = v end
    end
    return values, false
end

-- How many of Pawn's points one point of the companion's own scale is
function ns.ScaleFactor(w)
    local values = ns.BuildValues(w)
    for _, k in ipairs(ANCHORS) do
        local mine, pawns = w.scale and w.scale[k], values[k]
        if type(mine) == "number" and mine > 0 and type(pawns) == "number" and pawns > 0 then return pawns / mine end
    end
    return 1
end

function ns.AddPawnScale()
    local w = ns.MyWeights()
    if not w or not PawnAddPluginScale then return false end
    local values, merged = ns.BuildValues(w)
    if next(values) == nil then return false end
    values[ns.SET_STAT] = 1 -- the set bonus score SetBonus.lua gives items; only this scale counts it
    local label = ("Idiot Gear: %s"):format(w.specName or "my gear")
    -- no normalization (nil), the same as Pawn's own starter scales, so the scores are comparable
    PawnAddPluginScale(PROVIDER, ScaleInternalName(), label, COLOR, values, nil)
    ns.mergedWithStarter = merged
    return merged
end

if PawnAddPluginScaleProvider then
    PawnAddPluginScaleProvider(PROVIDER, "Idiot Gear", function()
        ns.AddPawnScale()
        -- Pawn's starter scales may be added right after ours: build again once they're all in
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                if ns.AddPawnScale() and PawnResetTooltips then PawnResetTooltips() end
            end)
        end
    end)
end

-- Show our scale in tooltips once per character (after that, Pawn's own show/hide setting wins).
function ns.OnEnteringWorld()
    if not PawnAddPluginScaleProvider or not ns.MyWeights() then return end
    C_Timer.After(3, function()
        if not PawnIsInitialized or not PawnSetScaleVisible or not PawnGetProviderScaleName then return end
        if ns.AddPawnScale() and PawnResetTooltips then PawnResetTooltips() end
        local full = PawnGetProviderScaleName(PROVIDER, ScaleInternalName())
        if not (PawnCommon and PawnCommon.Scales and PawnCommon.Scales[full]) then return end
        local key = ns.CharKey()
        if not IdiotCheckGearDB.pawnShown[key] then
            PawnSetScaleVisible(full, true)
            IdiotCheckGearDB.pawnShown[key] = true
            ns.Print("Your simmed weights are now a Pawn scale (\"Idiot Gear\"). Pawn uses them in tooltips.")
        end
    end)
end
