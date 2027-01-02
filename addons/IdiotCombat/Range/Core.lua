-- Idiot Combat - Range: core, settings, safe helpers for WoW Forever's secret values
local ADDON, suite = ...
suite.Range = suite.Range or {}   -- each part of this addon has a table of its own
local ns = suite.Range
ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\"
IdiotCheckRange = ns

ns.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
ns.modules = {}
ns.movers = {}
ns.stats = { errors = 0 }

------------------------------------------------------------------------
-- Secret-value helpers
-- On Forever (Midnight rules) many values are "secret" in combat. Addon code
-- may pass them to some Blizzard widgets but must never compare, test or do
-- maths on them, so every read goes through these helpers first.
------------------------------------------------------------------------
local issecret = issecretvalue or function() return false end
ns.issecret = issecret

-- Returns the value if readable, or nil plus true if it is secret.
function ns.Plain(v)
    if issecret(v) then return nil, true end
    return v, false
end

function ns.AurasSecret()
    if C_Secrets and C_Secrets.ShouldAurasBeSecret then
        local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
        if not ok or issecret(v) then return true end
        return v and true or false
    end
    return false
end

-- Resolve a spell name (or id) to the player's known spell id, plus name/icon
function ns.Spell(nameOrID)
    if not nameOrID then return nil end
    local ok, info = pcall(C_Spell.GetSpellInfo, nameOrID)
    if not ok or not info or issecret(info) then return nil end
    local id = info.spellID
    if issecret(id) then return nil end
    return id, info.name, info.iconID
end

function ns.SpellName(id)
    if not id or issecret(id) then return nil end
    local ok, name = pcall(C_Spell.GetSpellName, id)
    if ok and not issecret(name) then return name end
end

function ns.SpellIcon(id)
    if not id or issecret(id) then return nil end
    local ok, tex = pcall(C_Spell.GetSpellTexture, id)
    if ok and not issecret(tex) then return tex end
end

-- Read the player's helpful auras by name (only works while auras are not secret)
function ns.ReadPlayerAuras()
    if ns.AurasSecret() then return nil end
    local list = {}
    for i = 1, 40 do
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or not a or issecret(a) then break end
        local name = a.name
        if issecret(name) then return nil end
        list[name] = a
    end
    return list
end

------------------------------------------------------------------------
-- Messages and error throttling (the client stops reporting after 100 errors)
------------------------------------------------------------------------
local seenErrors = {}
function ns.Print(...)
    print("|cff66ccffIdiot Combat - Range|r:", ...)
end
function ns.Error(err)
    ns.stats.errors = ns.stats.errors + 1
    err = tostring(err)
    if seenErrors[err] then return end
    seenErrors[err] = true
    ns.Print("|cffff7070error|r " .. err)
end

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------
ns.defaults = {
    locked = true,
    pos = {},
    plate = { width = 140, offset = 4, followNameplate = true },
    range = { enabled = true, style = "bars", rowHeight = 10, iconSize = 18, tracked = {}, initialized = false, custom = false,
              mode = "off", thickness = 90, alpha = 0.35 },
    control = { enabled = true, width = 200 },
    reminders = { enabled = true, hideResting = false, warnSeconds = 60, sound = false, off = {}, custom = {}, size = 36,
                  consumables = { food = false, flask = false, elixir = false, weapon = false }, instanceOnly = true,
                  group = { motw = false, ai = false, fort = false, spirit = false, blessing = false, shout = false, thorns = false },
                  groupInstanceOnly = true },
}

-- Colours
ns.GREEN  = { 0.39, 0.75, 0.20 }
ns.YELLOW = { 0.95, 0.80, 0.15 }
ns.RED    = { 0.89, 0.25, 0.25 }

function ns.HostileTarget()
    local okE, exists = pcall(UnitExists, "target")
    if not okE or ns.issecret(exists) or not exists then return false end
    local okA, attack = pcall(UnitCanAttack, "player", "target")
    if not okA or ns.issecret(attack) or not attack then return false end
    local okD, dead = pcall(UnitIsDeadOrGhost, "target")
    if okD and not ns.issecret(dead) and dead then return false end
    return true
end

-- A living friendly target other than yourself (for heal/buff range bars)
function ns.FriendlyTarget()
    local okE, exists = pcall(UnitExists, "target")
    if not okE or ns.issecret(exists) or not exists then return false end
    local okA, attack = pcall(UnitCanAttack, "player", "target")
    if not okA or ns.issecret(attack) or attack then return false end
    local okS, isMe = pcall(UnitIsUnit, "target", "player")
    if okS and not ns.issecret(isMe) and isMe then return false end
    local okF, friend = pcall(UnitIsFriend, "player", "target")
    if not okF or ns.issecret(friend) or not friend then return false end
    local okD, dead = pcall(UnitIsDeadOrGhost, "target")
    if okD and not ns.issecret(dead) and dead then return false end
    return true
end

-- A bar with a dark background and 1px black edge, used by every plate row
function ns.MakeBar(parent)
    local holder = CreateFrame("Frame", nil, parent)
    local edge = holder:CreateTexture(nil, "BACKGROUND", nil, -1)
    edge:SetPoint("TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", 1, -1)
    edge:SetColorTexture(0, 0, 0, 1)
    local bg = holder:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.06, 0.08, 0.9)
    local bar = CreateFrame("StatusBar", nil, holder)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMRIGHT", -1, 1)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    holder.bar = bar
    return holder
end

------------------------------------------------------------------------
-- Reach bars: attached under the target's nameplate, or under the target
-- frame (below target-of-target) when there is no nameplate to attach to.
------------------------------------------------------------------------
function ns.Plate()
    if ns.plate then return ns.plate end
    local p = CreateFrame("Frame", "IdiotCheckRangeTargetInfo", UIParent)
    p:SetSize(ns.db.plate.width, 10)
    p:SetFrameStrata("MEDIUM")
    p.slots = {}
    ns.plate = p
    return p
end

local function TargetNameplate()
    if not ns.db.plate.followNameplate then return nil end
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, np = pcall(C_NamePlate.GetNamePlateForUnit, "target")
    if not ok or not np or ns.issecret(np) then return nil end
    local okS, shown = pcall(np.IsVisible, np)
    if not okS or ns.issecret(shown) or not shown then return nil end
    return np
end

-- Called every tick (cheap: only re-anchors when something changed).
-- With a nameplate: below it. Without one: under the target frame.
function ns.AnchorPlate(force)
    local p = ns.Plate()
    local db = ns.db.plate
    local np = TargetNameplate()
    local where = np or TargetFrame or UIParent
    -- Blizzard's target-of-target frame hangs under the target frame: go below it
    local tot = 0
    if not np and where == TargetFrame and TargetFrameToT then
        local okS, shown = pcall(TargetFrameToT.IsVisible, TargetFrameToT)
        if okS and not ns.issecret(shown) and shown then
            local okT, totB = pcall(TargetFrameToT.GetBottom, TargetFrameToT)
            local okF, tfB = pcall(TargetFrame.GetBottom, TargetFrame)
            if okT and okF and totB and tfB and not ns.issecret(totB) and not ns.issecret(tfB) then
                local sT = TargetFrameToT:GetEffectiveScale() / UIParent:GetEffectiveScale()
                local sF = TargetFrame:GetEffectiveScale() / UIParent:GetEffectiveScale()
                tot = math.max(0, tfB * sF - totB * sT)
            end
        end
    end
    local key = tostring(where) .. ":" .. (db.offset or 4) .. ":" .. math.floor(tot)
    if not force and p.anchorKey == key then return end
    p.anchorKey = key
    p.onNameplate = (np ~= nil)
    local byKey = p.byKey or {}
    p:ClearAllPoints()
    if np then
        p:SetPoint("TOP", np, "BOTTOM", 0, 0)
        local reach = byKey.reach
        if reach then
            reach:ClearAllPoints()
            reach:SetPoint("TOP", np, "BOTTOM", 0, -(db.offset or 4))
        end
    else
        if where == UIParent then
            p:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
        else
            p:SetPoint("TOP", where, "BOTTOM", 0, -((db.offset or 4) + tot))   -- offsets are in our (UIParent) units
        end
        local y = 0
        for _, s in ipairs(p.slots) do
            if s.enabled then
                s:ClearAllPoints()
                s:SetPoint("TOP", p, "TOP", 0, -y)
                y = y + s.h + 4
            end
        end
    end
end

function ns.PlateSlot(key, order)
    local p = ns.Plate()
    local s = CreateFrame("Frame", nil, p)
    s.key, s.order, s.h, s.enabled = key, order, 10, true
    p.slots[#p.slots + 1] = s
    p.byKey = p.byKey or {}
    p.byKey[key] = s
    return s
end

-- Enabled rows keep their space even while faded out, so nothing jumps around
function ns.LayoutPlate()
    local p = ns.Plate()
    table.sort(p.slots, function(a, b) return a.order < b.order end)
    local w, y = ns.db.plate.width, 0
    for _, s in ipairs(p.slots) do
        if s.enabled then
            s:ClearAllPoints()
            s:SetPoint("TOP", p, "TOP", 0, -y)
            s:SetSize(w, s.h)
            s:Show()
            if s.OnLayout then s:OnLayout(w) end
            y = y + s.h + 4
        else
            s:Hide()
        end
    end
    p:SetSize(w, math.max(10, y - 4))
    ns.AnchorPlate(true)       -- under the nameplate if there is one
end

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

------------------------------------------------------------------------
-- Events (registration wrapped in pcall: unknown events abort files on Forever)
------------------------------------------------------------------------
local ev = CreateFrame("Frame")
local handlers = {}

function ns.On(event, fn)
    if not handlers[event] then
        local ok = pcall(ev.RegisterEvent, ev, event)
        if not ok then return false end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end

ev:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then ns.Error(err) end
    end
end)

-- Talent / spell changes: many events can fire at once (learning a talent fires
-- several), so they are merged into one call half a second after the last one.
local talentFns, talentPending = {}, false
local function FireTalents()
    talentPending = false
    for _, fn in ipairs(talentFns) do
        local ok, err = pcall(fn)
        if not ok then ns.Error(err) end
    end
end
local function QueueTalents()
    if talentPending then return end
    talentPending = true
    C_Timer.After(0.5, FireTalents)
end
function ns.OnTalentsChanged(fn)
    if #talentFns == 0 then
        for _, e in ipairs({ "SPELLS_CHANGED", "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE",
                             "CHARACTER_POINTS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED",
                             "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_SKILL_LINE" }) do
            ns.On(e, QueueTalents)
        end
    end
    talentFns[#talentFns + 1] = fn
end

function ns.RegisterModule(name, mod)
    ns.modules[name] = mod
    mod.name = name
end

------------------------------------------------------------------------
-- Movable frames
------------------------------------------------------------------------
function ns.ApplyPos(key)
    local m = ns.movers[key]
    if not m or (m.secure and InCombatLockdown()) then return end   -- clickable windows can't be changed in combat
    local p = ns.db.pos[key] or m.def
    m.frame:ClearAllPoints()
    m.frame:SetPoint(p[1], UIParent, p[1], p[2], p[3])
end

function ns.MakeMovable(frame, key, label, point, x, y)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(f)
        if not ns.db.locked and not (f:IsProtected() and InCombatLockdown()) then f:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(f)
        if f:IsProtected() and InCombatLockdown() then return end
        f:StopMovingOrSizing()
        local p, _, _, px, py = f:GetPoint()
        ns.db.pos[key] = { p, px, py }
    end)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
    bg:SetColorTexture(0.2, 0.6, 1, 0.35)
    local txt = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("BOTTOM", frame, "TOP", 0, 2)
    txt:SetText(label)
    bg:Hide(); txt:Hide()
    ns.movers[key] = { frame = frame, def = { point, x, y }, bg = bg, txt = txt }
    ns.ApplyPos(key)
end

function ns.SetLocked(locked)
    ns.db.locked = locked
    for _, m in pairs(ns.movers) do
        m.bg:SetShown(not locked)
        m.txt:SetShown(not locked)
        if not (m.secure and InCombatLockdown()) then
            m.frame:EnableMouse(not locked)
            if not locked then m.frame:Show() end
        end
    end
    for _, mod in pairs(ns.modules) do
        if mod.Refresh then mod:Refresh() end
    end
end

------------------------------------------------------------------------
-- Startup
------------------------------------------------------------------------
ns.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    IdiotCheckRangeDB = IdiotCheckRangeDB or {}
    suite.TakeSynced(IdiotCheckRangeDB, IdiotCombat_SyncedRange)
    ns.loadedSaved = type(IdiotCheckRangeDB) == "table" and IdiotCheckRangeDB.pos ~= nil
    -- each spell entry now records whether it's an attack or a heal: rescan instead of trusting old picks
    if type(IdiotCheckRangeDB) == "table" and IdiotCheckRangeDB.range and not IdiotCheckRangeDB.range.v2 then
        IdiotCheckRangeDB.range.v2 = true
        if not IdiotCheckRangeDB.range.custom then IdiotCheckRangeDB.range.tracked = {} end
    end
    IdiotCheckRangeDB = IdiotCheckRangeDB or {}
    CopyDefaults(ns.defaults, IdiotCheckRangeDB)
    ns.db = IdiotCheckRangeDB
end)

ns.On("PLAYER_LOGIN", function()
    if not ns.db then
        IdiotCheckRangeDB = IdiotCheckRangeDB or {}
        CopyDefaults(ns.defaults, IdiotCheckRangeDB)
        ns.db = IdiotCheckRangeDB
    end
    ns.class = select(2, UnitClass("player"))
    for name, mod in pairs(ns.modules) do
        if mod.Init then
            local ok, err = pcall(mod.Init, mod)
            if not ok then ns.Error(name .. ": " .. tostring(err)) end
        end
    end
    ns.SetLocked(ns.db.locked)
end)

-- Shared ticker: modules that poll get one throttled OnUpdate
local tick = CreateFrame("Frame")
local acc = 0
tick:SetScript("OnUpdate", function(_, elapsed)
    acc = acc + elapsed
    if acc < 0.1 then return end
    local dt = acc
    acc = 0
    if not ns.db then return end
    if ns.plate then ns.AnchorPlate() end
    for name, mod in pairs(ns.modules) do
        if mod.Tick then
            local ok, err = pcall(mod.Tick, mod, dt)
            if not ok then ns.Error(name .. ": " .. tostring(err)) end
        end
    end
end)
