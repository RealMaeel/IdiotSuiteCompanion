-- Idiot Combat - Range: reach bars (below the target's nameplate / under the target frame)
-- One bar per tracked spell: icon, name and range; green when that spell can
-- reach your target, red when it can't. Optional compact style: icons only. The game answers the question
-- (C_Spell.IsSpellInRange), so talents and other range bonuses are included.
-- Works for every class:
--   ranged attacks   -> checked on hostile targets
--   melee abilities  -> shown as "Melee", checked on hostile targets
--   heals and buffs  -> checked on friendly targets (so healers see who they can reach)
-- Pick the spells in the options panel (/icrange) or with /icrange reach.
local ns = select(2, ...).Range
local R = {}
ns.RegisterModule("range", R)

local GRAY = { 0.35, 0.35, 0.38 }
local available = {}    -- every spell with a range in the current spec (attacks, melee, heals/buffs)
local rows = {}         -- row widgets, reused
local tracked = {}      -- resolved { id, name, icon, range, inRange }
local slot
local edgeFrame, edges
local cur = { 0, 0, 0, 0 }

------------------------------------------------------------------------
-- Spellbook scan
------------------------------------------------------------------------
-- Melee abilities report a range of 0. The game still answers "in range?" for them,
-- so they're kept as "Melee" bars. SpellHasRange tells them apart from self-only spells;
-- this list is a fallback for clients without it.
local MELEE_FALLBACK = {
    ["Heroic Strike"] = true, ["Mortal Strike"] = true, ["Bloodthirst"] = true, ["Shield Slam"] = true,
    ["Sunder Armor"] = true, ["Rend"] = true, ["Hamstring"] = true, ["Overpower"] = true, ["Revenge"] = true,
    ["Sinister Strike"] = true, ["Backstab"] = true, ["Eviscerate"] = true, ["Hemorrhage"] = true, ["Gouge"] = true,
    ["Kick"] = true, ["Claw"] = true, ["Shred"] = true, ["Rake"] = true, ["Maul"] = true, ["Swipe"] = true,
    ["Crusader Strike"] = true, ["Seal of Command"] = false, ["Raptor Strike"] = true, ["Mongoose Bite"] = true,
    ["Wing Clip"] = true, ["Stormstrike"] = true, ["Pummel"] = true, ["Shield Bash"] = true,
}
local MELEE_YARDS = 5

local function Bool(fn, id)
    if not fn then return nil end
    local ok, v = pcall(fn, id)
    if not ok or ns.issecret(v) then return nil end
    return v and true or false
end

-- kind: "harm" (attacks, incl. melee) or "help" (heals, buffs). anyKind: added by hand, accept either.
local function SpellEntry(id, anyKind)
    if not id then return nil end
    local harmful = Bool(C_Spell.IsSpellHarmful, id)
    local helpful = Bool(C_Spell.IsSpellHelpful, id)
    local kind = harmful and "harm" or helpful and "help" or nil
    if not kind then
        if not anyKind then return nil end
        kind = "harm"
    end
    local okI, info = pcall(C_Spell.GetSpellInfo, id)
    if not okI or not info or ns.issecret(info) then return nil end
    local name, maxRange, iconID = info.name, info.maxRange, info.iconID
    if ns.issecret(name) or ns.issecret(maxRange) then return nil end
    if maxRange and maxRange > 0 then
        return { id = id, name = name, range = maxRange, icon = iconID, kind = kind }
    end
    -- range 0: a melee ability, or a self-only spell (skipped)
    if kind == "harm" then
        local hasRange = Bool(C_Spell.SpellHasRange, id)
        if hasRange or (hasRange == nil and MELEE_FALLBACK[name]) then
            return { id = id, name = name, range = MELEE_YARDS, icon = iconID, kind = kind, melee = true }
        end
    end
    return nil
end
ns.RangeSpellEntry = SpellEntry

-- classes that heal: they also get a heal-range bar for friendly targets
local HEALERS = { PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true }
local HEAL_WORDS = { "Heal", "Healing", "Renew", "Regrowth", "Rejuvenation", "Holy Light", "Flash of Light",
    "Chain Heal", "Lesser Heal", "Greater Heal", "Prayer of" }

-- the longest-range helpful spell that looks like a heal (else any helpful spell)
local function BestHeal()
    local best, any
    for _, e in ipairs(available) do
        if e.kind == "help" then
            any = any or e
            for _, w in ipairs(HEAL_WORDS) do
                if e.name:find(w, 1, true) and (not best or e.range > best.range) then best = e end
            end
        end
    end
    return (best or any) and (best or any).name or nil
end

function R:Scan()
    wipe(available)
    local seen = {}
    local SB = C_SpellBook
    if SB and SB.GetNumSpellBookSkillLines then
        local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        local spellType = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
        for line = 1, SB.GetNumSpellBookSkillLines() do
            local li = SB.GetSpellBookSkillLineInfo(line)
            if li and not li.shouldHide and not li.offSpecID then
                for i = li.itemIndexOffset + 1, li.itemIndexOffset + li.numSpellBookItems do
                    local item = SB.GetSpellBookItemInfo(i, bank)
                    if item and item.spellID and not item.isPassive and not item.isOffSpec
                        and (not spellType or item.itemType == spellType) then
                        local e = SpellEntry(item.spellID)
                        if e and not seen[e.name] then   -- ranks share a name
                            seen[e.name] = true
                            available[#available + 1] = e
                        end
                    end
                end
            end
        end
    end
    table.sort(available, function(a, b)
        if a.kind ~= b.kind then return a.kind == "harm" end   -- attacks first, then heals/buffs
        if a.range ~= b.range then return a.range > b.range end
        return a.name < b.name
    end)

    -- Automatic picks, redone after every talent change until you pick spells yourself:
    --   attacks: up to 3 with different ranges (longest, middle, shortest; melee counts as one)
    --   healing classes: plus the longest-range heal, checked on friendly targets
    local db = ns.db.range
    if not db.custom and #available > 0 then
        local picks, ranges = {}, {}
        for _, e in ipairs(available) do
            if e.kind == "harm" and not ranges[e.range] then ranges[e.range] = true; picks[#picks + 1] = e.name end
        end
        local chosen = {}
        if #picks <= 3 then chosen = picks
        else chosen = { picks[1], picks[math.ceil(#picks / 2)], picks[#picks] } end
        if HEALERS[ns.class] then
            local heal = BestHeal()
            if heal then chosen[#chosen + 1] = heal end
        end
        db.tracked = chosen
        db.initialized = true
    end
    self:Rebuild()
end

function R:Available() return available end

function R:IsTracked(name)
    for _, n in ipairs(ns.db.range.tracked) do if n == name then return true end end
    return false
end

function R:SetTracked(name, on)
    local list = ns.db.range.tracked
    for i = #list, 1, -1 do if list[i] == name then table.remove(list, i) end end
    if on then list[#list + 1] = name end
    ns.db.range.initialized = true
    ns.db.range.custom = true
    self:Rebuild()
end

function R:ResetAuto()
    ns.db.range.custom = false
    self:Scan()
end

------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------
local function MakeRow(i)
    local r = CreateFrame("Frame", nil, slot)
    -- icon (used in both styles)
    r.border = r:CreateTexture(nil, "BACKGROUND")
    r.border:SetColorTexture(0, 0, 0, 1)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- bar style: a bar beside the icon with the spell name and range
    r.box = ns.MakeBar(r)
    r.box.bar:SetValue(1)
    r.label = r.box.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.label:SetPoint("LEFT", r.box.bar, "LEFT", 3, 0)
    r.label:SetShadowOffset(1, -1)
    r.yd = r.box.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.yd:SetPoint("RIGHT", r.box.bar, "RIGHT", -3, 0)
    r.yd:SetShadowOffset(1, -1)
    rows[i] = r
    return r
end

local function Bars() return (ns.db.range.style or "bars") == "bars" end

function R:Rebuild()
    wipe(tracked)
    local byName = {}
    for _, e in ipairs(available) do byName[e.name] = e end
    for _, name in ipairs(ns.db.range.tracked) do
        local e = byName[name]
        if not e then
            e = SpellEntry(ns.Spell(name), true)   -- added by hand: any spell with a range
        end
        if e then tracked[#tracked + 1] = { id = e.id, name = e.name, icon = e.icon, range = e.range, kind = e.kind, melee = e.melee } end
    end
    if not slot then return end
    for i, t in ipairs(tracked) do
        local r = rows[i] or MakeRow(i)
        r.icon:SetTexture(t.icon or 134400)
        r.label:SetText(t.name)
        r.yd:SetText(t.melee and "Melee" or (t.range .. " yd" .. (t.kind == "help" and " +" or "")))
        r:Show()
    end
    for i = #tracked + 1, #rows do rows[i]:Hide() end
    slot.enabled = ns.db.range.enabled and #tracked > 0
    if Bars() then
        local h = ns.db.range.rowHeight + 2
        slot.h = math.max(1, #tracked * (h + 2) - 2)
    else
        slot.h = ns.db.range.iconSize
    end
    ns.LayoutPlate()
end

local function LayoutRows(_, w)
    local n = #tracked
    if Bars() then
        local h = ns.db.range.rowHeight + 2
        for i = 1, n do
            local r = rows[i]
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, -(i - 1) * (h + 2))
            r:SetSize(w, h)
            r.border:ClearAllPoints(); r.border:SetPoint("LEFT", r, "LEFT", 0, 0); r.border:SetSize(h, h)
            r.icon:ClearAllPoints(); r.icon:SetPoint("TOPLEFT", r.border, "TOPLEFT", 1, -1); r.icon:SetPoint("BOTTOMRIGHT", r.border, "BOTTOMRIGHT", -1, 1)
            r.box:ClearAllPoints(); r.box:SetPoint("LEFT", r, "LEFT", h + 3, 0); r.box:SetSize(w - h - 3, h)
            r.box:Show()
        end
    else
        local s, gap = ns.db.range.iconSize, 3
        local total = n * s + (n - 1) * gap
        for i = 1, n do
            local r = rows[i]
            r:ClearAllPoints()
            r:SetSize(s, s)
            r:SetPoint("TOPLEFT", slot, "TOP", -total / 2 + (i - 1) * (s + gap), 0)
            r.border:ClearAllPoints(); r.border:SetAllPoints(r)
            r.icon:ClearAllPoints(); r.icon:SetPoint("TOPLEFT", 2, -2); r.icon:SetPoint("BOTTOMRIGHT", -2, 2)
            r.box:Hide()
        end
    end
end

------------------------------------------------------------------------
-- Optional screen-edge tint (off by default): red none / amber some / green all
------------------------------------------------------------------------
local function BuildEdges()
    edgeFrame = CreateFrame("Frame", "IdiotCheckRangeRangeTint", UIParent)
    edgeFrame:SetAllPoints(UIParent)
    edgeFrame:SetFrameStrata("BACKGROUND")
    edgeFrame:EnableMouse(false)
    edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = edgeFrame:CreateTexture(nil, "BACKGROUND")
        t:SetTexture("Interface\\Buttons\\WHITE8X8")
        edges[side] = t
    end
    edgeFrame:Hide()
end

local function LayoutEdges()
    local th, e = ns.db.range.thickness, edges
    e.TOP:ClearAllPoints();    e.TOP:SetPoint("TOPLEFT");       e.TOP:SetPoint("TOPRIGHT");       e.TOP:SetHeight(th)
    e.BOTTOM:ClearAllPoints(); e.BOTTOM:SetPoint("BOTTOMLEFT"); e.BOTTOM:SetPoint("BOTTOMRIGHT"); e.BOTTOM:SetHeight(th)
    e.LEFT:ClearAllPoints();   e.LEFT:SetPoint("TOPLEFT");      e.LEFT:SetPoint("BOTTOMLEFT");    e.LEFT:SetWidth(th)
    e.RIGHT:ClearAllPoints();  e.RIGHT:SetPoint("TOPRIGHT");    e.RIGHT:SetPoint("BOTTOMRIGHT");  e.RIGHT:SetWidth(th)
end

local BAND = { red = ns.RED, amber = { 0.94, 0.62, 0.15 }, green = ns.GREEN }

local function PaintEdges(dt, band)
    if ns.db.range.mode ~= "edges" then edgeFrame:Hide() return end
    local goal = band and BAND[band]
    local g = goal and { goal[1], goal[2], goal[3], ns.db.range.alpha } or { cur[1], cur[2], cur[3], 0 }
    local k = math.min(1, dt * 8)
    for i = 1, 4 do cur[i] = cur[i] + (g[i] - cur[i]) * k end
    if cur[4] < 0.005 then edgeFrame:Hide() return end
    edgeFrame:Show()
    local solid, clear = CreateColor(cur[1], cur[2], cur[3], cur[4]), CreateColor(cur[1], cur[2], cur[3], 0)
    edges.TOP:SetGradient("VERTICAL", clear, solid)
    edges.BOTTOM:SetGradient("VERTICAL", solid, clear)
    edges.LEFT:SetGradient("HORIZONTAL", solid, clear)
    edges.RIGHT:SetGradient("HORIZONTAL", clear, solid)
end

------------------------------------------------------------------------
function R:Init()
    slot = ns.PlateSlot("reach", 2)
    slot.OnLayout = LayoutRows
    BuildEdges()
    LayoutEdges()
    ns.OnTalentsChanged(function() R:Scan() end)
    self:Scan()
end

function R:Refresh()
    if not slot then return end
    LayoutEdges()
    self:Rebuild()
end

function R:Tick(dt)
    if not slot then return end
    local hostile = ns.HostileTarget()
    local friendly = not hostile and ns.FriendlyTarget()
    local inN, total = 0, 0
    local helpTracked = false
    for i, t in ipairs(tracked) do
        local r = rows[i]
        local state
        if t.kind == "help" then helpTracked = true end
        -- attacks only answer for hostile targets, heals/buffs only for friendly ones;
        -- the other kind stays gray
        local applies = (t.kind == "help" and friendly) or (t.kind ~= "help" and hostile)
        if R.testing then
            state = (i + math.floor(GetTime() / 2)) % 3 ~= 0
        elseif applies then
            local ok, v = pcall(C_Spell.IsSpellInRange, t.id, "target")
            if ok and not ns.issecret(v) and v ~= nil then state = v and true or false end
        end
        t.inRange = state
        local c = state == true and ns.GREEN or state == false and ns.RED or { 0.35, 0.35, 0.38 }
        if Bars() then
            r.box.bar:GetStatusBarTexture():SetVertexColor(c[1], c[2], c[3])
            r.border:SetColorTexture(0, 0, 0, 1)
            r.icon:SetDesaturated(false); r.icon:SetAlpha(1)
        elseif state == true then
            r.border:SetColorTexture(c[1], c[2], c[3], 1)
            r.icon:SetDesaturated(false); r.icon:SetAlpha(1)
        elseif state == false then
            r.border:SetColorTexture(c[1], c[2], c[3], 1)
            r.icon:SetDesaturated(true); r.icon:SetAlpha(0.55)
        else
            r.border:SetColorTexture(0, 0, 0, 1)
            r.icon:SetDesaturated(true); r.icon:SetAlpha(0.4)
        end
        if state ~= nil then
            total = total + 1
            if state then inN = inN + 1 end
        end
    end
    local show = R.testing or hostile or (friendly and helpTracked) or not ns.db.locked
    slot:SetAlpha(show and 1 or 0)
    local band
    if total > 0 then band = (inN == total) and "green" or (inN > 0 and "amber" or "red") end
    PaintEdges(dt, ns.db.range.enabled and band or nil)
end

function R:Test(on) R.testing = on end

function R:List()
    local out = {}
    for _, e in ipairs(available) do
        local mark = R:IsTracked(e.name) and "|cff63ff63[x]|r" or "[ ]"
        out[#out + 1] = string.format("%s %s (%s)", mark, e.name,
            e.melee and "melee" or (e.range .. " yd" .. (e.kind == "help" and ", friendly" or "")))
    end
    return out
end

function R:ProbeSecret()
    local t = tracked[1] or available[1]
    if not t then return "no spells" end
    local ok, v = pcall(C_Spell.IsSpellInRange, t.id, "target")
    if not ok then return "error" end
    if ns.issecret(v) then return "|cffff6060hidden|r" end
    return "|cff63ff63readable|r (" .. tostring(v) .. ")"
end
