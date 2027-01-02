-- Idiot Combat - Range: crowd control window
-- One bar per crowd control spell you know (Polymorph, Shackle Undead, Fear...), with the mob it's on and the time
-- left. Clicking a bar casts that spell on that mob again, whatever you have targeted.
--
-- What Forever allows decides how this works:
-- * Addons can't read a mob's debuffs in combat. The game's own aura container can, so it draws the time bar; this file
--   only knows which mob you cast on.
-- * A click can't aim at a nameplate (the game ignores it). It can aim at your focus, so the first click makes the mob
--   your focus and later clicks stay on it.
-- * What a click does can only change out of combat. A cast that starts a fight still starts outside it, and that is
--   when a bar gets aimed at a mob you controlled from your action bar.
local ns = select(2, ...).Range
local M = {}
ns.RegisterModule("control", M)

-- ids in rank order with the seconds each lasts (only used while no unit shows the mob; the game's bar has the real time).
-- single: only one of yours can be up, so a new cast ends the old one
local CLASS = {
    MAGE = { { key = "polymorph", single = true, ids = { 118, 12824, 12825, 12826, 28271, 28272, 28270 }, secs = { 20, 30, 40, 50, 50, 50, 50 } } },
    PRIEST = { { key = "shackle", single = true, ids = { 9484, 9485, 10955 }, secs = { 30, 40, 50 } } },
    DRUID = {
        { key = "hibernate", single = true, ids = { 2637, 18657, 18658 }, secs = { 20, 30, 40 } },
        { key = "roots", ids = { 339, 1062, 5195, 5196, 9852, 9853 }, secs = { 12, 15, 18, 21, 24, 27 } },
    },
    WARLOCK = {
        { key = "fear", ids = { 5782, 6213, 6215 }, secs = { 10, 15, 20 } },
        { key = "banish", ids = { 710, 18647 }, secs = { 20, 30 } },
    },
    PALADIN = {
        { key = "turnundead", ids = { 2878, 5627, 10326 }, secs = { 10, 15, 20 } },
        { key = "repentance", single = true, ids = { 20066 }, secs = { 6 } },
    },
    ROGUE = {
        { key = "sap", single = true, ids = { 6770, 2070, 11297 }, secs = { 25, 35, 45 } },
        { key = "blind", single = true, ids = { 2094 }, secs = { 10 } },
    },
    HUNTER = {
        { key = "scarebeast", ids = { 1513, 14326, 14327 }, secs = { 10, 15, 20 } },
        { key = "wyvern", single = true, ids = { 19386, 24132, 24133, 24335 }, secs = { 12, 12, 12, 12 } },
    },
}

local PLATES = 40
local OTHERS = 3            -- bars for more mobs under the same spell (time only)
local ROW, GAP, ICON = 34, 4, 28
local GRIP = 16
local LINGER = 20       -- seconds the bars stay after a fight, until they have been moved once: in a fight they can't be
local lingering
local SETTLE = 0.7          -- after a cast lands, before an empty bar means it isn't controlled
local LINGER = 8            -- a mob that isn't your focus is forgotten this long after its time is up
local MACRO_MAX = 255       -- the game cuts longer ones
-- with an enemy targeted, in a fight, or with an enemy as focus
local VISIBLE = "[@focus,harm,nodead][combat][harm,nodead] show; hide"

-- names in the game's Keybindings list (Bindings.xml)
BINDING_HEADER_IDIOTCOMBAT = "Idiot Combat"
_G["BINDING_NAME_CLICK IdiotCombatControl1:LeftButton"] = "Crowd control: cast your first spell again"
_G["BINDING_NAME_CLICK IdiotCombatControl2:LeftButton"] = "Crowd control: cast your second spell again"

local holder
local rows, others = {}, {}  -- rows: one per spell, clickable. others: plain bars
M.rows, M.others = rows, others
local casts = {}             -- castGUID -> what it was sent at
local clicked                -- when one of our bars was last pressed: that cast goes to the focus

local issecret = ns.issecret

-- fn's result if it can be read; nil if it's hidden or the call fails
local function Read(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or issecret(v) then return nil end
    return v
end

---------------------------------------------------------------- mobs

local function Name(unit) return (Read(UnitName, unit)) end

-- a hidden answer counts as alive and hostile: a cast that went out had a target the game accepted
local function Alive(unit) return Read(UnitExists, unit) and not Read(UnitIsDead, unit) end
local function Enemy(unit)
    if not Alive(unit) then return false end
    local ok, v = pcall(UnitCanAttack, "player", unit)
    return ok and (issecret(v) or v) and true or false
end

local function PlateOf(unit)
    local plate = Read(C_NamePlate and C_NamePlate.GetNamePlateForUnit, unit)
    local token = plate and plate.namePlateUnitToken
    if token and not issecret(token) then return token end
end

-- who a unit is, as far as the game tells: its GUID (hidden in dungeons), and the nameplate it has now
local function Mob(unit)
    return { guid = Read(UnitGUID, unit), plate = PlateOf(unit), unit = unit, name = Name(unit), sent = GetTime() }
end

local function IsMob(mob, unit)
    if not Read(UnitExists, unit) then return false end
    local guid = Read(UnitGUID, unit)
    if mob.guid and guid then return mob.guid == guid end
    local plate = PlateOf(unit)
    if mob.plate and plate then return mob.plate == plate end
    return mob.unit == unit
end

-- a unit that shows this mob now
local function UnitFor(mob)
    if IsMob(mob, "focus") then return "focus" end
    if IsMob(mob, "target") then return "target" end
    if mob.plate and Read(UnitExists, mob.plate) then return mob.plate end
    if mob.guid then
        for i = 1, PLATES do
            local unit = "nameplate" .. i
            if Read(UnitGUID, unit) == mob.guid then
                mob.plate = unit
                return unit
            end
        end
    end
end

-- how many nameplates have this name
local function SameName(name)
    local n = 0
    for i = 1, PLATES do
        if Name("nameplate" .. i) == name then n = n + 1 end
    end
    return n
end

---------------------------------------------------------------- what a click does

-- nothing tracked: your focus if that's a living enemy, else your target, which becomes the focus
local function AimAny(spell)
    return "/focus [@focus,noharm][@focus,dead] target\n/cast [@focus,harm,nodead] " .. spell
end
-- right-click or Shift-click: always your target
local function AimTarget(spell)
    return "/focus [harm,nodead] target\n/cast [@focus,harm,nodead] " .. spell
end
local function AimFocus(spell)
    return "/cast [@focus,harm,nodead] " .. spell
end
-- the mob was controlled from the action bar, so it isn't the focus yet: find it by name, make it the focus and give
-- the target back. Nil when the name can't go in a macro.
local function AimName(spell, name)
    if not name or name:find("[%[%];\n]") then return nil end
    local text = AimFocus(spell) .. "\n/stopmacro [@focus,harm,nodead]\n/cleartarget\n/targetexact " .. name ..
        "\n/focus [harm,nodead] target\n/targetlasttarget\n" .. AimFocus(spell)
    if #text <= MACRO_MAX then return text end
end

-- Never on another mob than the bar says: with a second mob of that name around, or a name the game hides, the bar
-- waits for a right-click.
local function Aim(row)
    if InCombatLockdown() then return end       -- Build does it when the fight ends
    local mob, spell = row.mob or row.pending, row.spellName
    local text, aim
    if not mob then
        text, aim = AimAny(spell), "any"
    elseif IsMob(mob, "focus") then
        text, aim = AimAny(spell), "any"      -- once it's dead, the next click takes your target
    elseif not Enemy("focus") and mob.name and SameName(mob.name) == 1 then
        text = AimName(spell, mob.name)
        aim = text and "name"
    end
    if not text then text, aim = AimFocus(spell), "focus" end
    row.aim = aim
    if row.aimText == text then return end
    row.aimText = text
    row:SetAttribute("macrotext1", text)
    row:SetAttribute("macrotext2", AimTarget(spell))
    row:SetAttribute("shift-macrotext1", AimTarget(spell))
end

---------------------------------------------------------------- drawing

local function Color(c) return c[1], c[2], c[3], c[4] or 1 end

-- the game's own bar: shown by the game while the debuff is on the unit, over our text
local function MakeContainer(f, def)
    if C_AddOns and C_AddOns.LoadAddOn then pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer") end
    local ok, box = pcall(CreateFrame, "AuraContainer", nil, f, "CustomAuraContainerTemplate")
    if not ok or not box then return nil end
    local ids = {}
    for _, id in ipairs(def.ids) do ids[id] = true end
    local S = IdiotSuiteStyle
    ok = pcall(function()
        box:SetPoint("TOPLEFT")
        box:SetSize(1, 1)
        box:AddAuraSlot("control", "HARMFUL|PLAYER", { candidateFilters = { includeSpellIDs = ids },
            initializeFrame = function(b)
                -- only here may an addon touch these pieces; afterwards they are the game's
                b:ClearAllPoints()
                b:SetAllPoints(f.well)
                b:SetMouseClickEnabled(false)
                b:SetMouseMotionEnabled(false)
                S.Fill(b, S.color.well, "BACKGROUND"):SetAllPoints()
                local bar = CreateFrame("StatusBar", nil, b)
                bar:SetAllPoints()
                bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
                bar:SetStatusBarColor(Color(S.color.primary))
                local time = S.Text(bar, "small", S.color.white)
                time:SetPoint("RIGHT", -4, 0)
                local way = Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime
                b:SetDurationBar(bar, { direction = way })
                b:SetDurationText(time, {})
            end })
    end)
    if not ok then box:Hide() return nil end
    return box
end

local function Dress(f, def)
    local S = IdiotSuiteStyle
    S.Box(f, { 0.078, 0.094, 0.114, 0.92 }, S.color.border)
    f.icon = S.Icon(f, ICON)
    f.icon:SetPoint("LEFT", 3, 0)
    f.name = S.Text(f, "small", S.color.white)
    f.name:SetPoint("TOPLEFT", ICON + 9, -4)
    f.name:SetPoint("RIGHT", -6, 0)
    f.name:SetWordWrap(false)
    f.well = CreateFrame("Frame", nil, f)
    f.well:SetPoint("BOTTOMLEFT", ICON + 9, 4)
    f.well:SetPoint("BOTTOMRIGHT", -5, 4)
    f.well:SetHeight(13)
    S.Fill(f.well, S.color.well):SetAllPoints()
    f.say = S.Text(f.well, "small", S.color.dim)
    f.say:SetPoint("LEFT", 4, 0)
    f.def = def
end

local function Watch(f, unit)
    unit = unit or "none"
    if f.watching == unit then return end
    f.watching = unit
    if f.box then pcall(f.box.SetUnit, f.box, unit) end
end

local function Left(mob)
    local left = mob.ends - GetTime()
    return left > 0 and left or nil
end

-- the text under the game's bar: only seen while that bar isn't there
local function Say(f, text, color)
    f.say:SetText(text)
    f.say:SetTextColor(Color(IdiotSuiteStyle.color[color or "dim"]))
end

local function Edge(f, mob)
    local S, left = IdiotSuiteStyle, mob and Left(mob)
    f:SetBox(nil, left and left < 5 and S.color.tick or S.color.border)
end

-- reach: a click on this bar lands on this mob
local function DrawMob(f, mob, again, reach)
    local unit = UnitFor(mob)
    Watch(f, unit)
    f.name:SetTextColor(Color(IdiotSuiteStyle.color[reach and "white" or "dim"]))
    if mob.name then f.name:SetText(mob.name .. (reach and "" or IdiotSuiteStyle.text.need .. "  not your focus|r"))
    elseif unit then pcall(function() f.name:SetText((UnitName(unit))) end)   -- a hidden name can still be shown
    else f.name:SetText("") end
    Edge(f, mob)
    local left = Left(mob)
    if (not unit or not f.box) and left then Say(f, string.format("about %d s", math.ceil(left)))
    elseif GetTime() - mob.at < SETTLE then Say(f, "")
    else Say(f, again, "tick") end
end

local function DrawRow(row)
    local mob = row.mob
    if mob then
        local onClick = IsMob(mob, "focus") or (row.aim == "name" and not Enemy("focus"))
        DrawMob(row, mob, onClick and "Not controlled: click" or "Target it, right-click", onClick)
        return
    end
    Edge(row)
    row.name:SetTextColor(Color(IdiotSuiteStyle.color.white))
    if Enemy("focus") then
        Watch(row, "focus")
        pcall(function() row.name:SetText((UnitName("focus"))) end)
        Say(row, "Click: cast on your focus")
    else
        Watch(row)
        row.name:SetText(row.spellName)
        Say(row, row.aim == "any" and "Click: cast on your target" or "Right-click: your target")
    end
end

local function DrawAll()
    for _, row in ipairs(rows) do if row.used then DrawRow(row) end end
    local y = holder:GetHeight() + GAP
    for _, f in ipairs(others) do
        if f.mob then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
            y = y + ROW + GAP
            f.icon:SetIcon(f.iconID)
            DrawMob(f, f.mob, "Not controlled")
        end
        f:SetShown(f.mob ~= nil)
    end
end

---------------------------------------------------------------- casts

local function RowFor(spellID)
    if not spellID or issecret(spellID) then return nil end
    for _, row in ipairs(rows) do
        if row.used then
            for i, id in ipairs(row.def.ids) do
                if id == spellID then return row, row.def.secs[i] end
            end
        end
    end
end

local function Same(a, b)
    if a.guid and b.guid then return a.guid == b.guid end
    return a.plate ~= nil and a.plate == b.plate
end

local function DropOther(row, mob)
    for _, f in ipairs(others) do
        if f.mob and f.row == row and (not mob or Same(f.mob, mob)) then f.mob = nil end
    end
end

-- a second mob under the same spell: the emptiest plain bar, else the one closest to its end
local function PutOther(row, mob)
    DropOther(row, mob)
    local best
    for _, f in ipairs(others) do
        if f.def == row.def then
            if not f.mob then best = f break end
            if not best or f.mob.ends < best.mob.ends then best = f end
        end
    end
    if best then best.mob, best.row, best.iconID = mob, row, row.iconID end
end

local function Landed(row, mob, secs)
    mob.at, mob.ends = GetTime(), GetTime() + secs
    local old = row.mob
    if old and not Same(old, mob) and not row.def.single then
        -- the clickable bar belongs to the focus
        if IsMob(old, "focus") then PutOther(row, mob) return end
        PutOther(row, old)
    end
    DropOther(row, mob)
    row.mob = mob
end

-- the unit a cast went to. The game gives its name, or nothing readable in a dungeon
local function SentAt(name)
    local ours = clicked and GetTime() - clicked < 0.5
    clicked = nil
    if ours and Enemy("focus") then return "focus" end
    if name and not issecret(name) and name ~= "" then
        for _, unit in ipairs({ "target", "focus", "mouseover" }) do
            if Name(unit) == name and Enemy(unit) then return unit end
        end
    end
    if Enemy("target") then return "target" end
end

local function OnSent(unit, name, castGUID, spellID)
    if unit ~= "player" or issecret(castGUID) then return end
    local row = RowFor(spellID)
    local at = row and SentAt(name)
    if not at then return end
    local mob = Mob(at)
    casts[castGUID] = mob
    row.pending = mob
    Aim(row)          -- a pull: the last moment the game still allows it
end

local function OnDone(unit, castGUID, spellID)
    if unit ~= "player" or issecret(castGUID) then return end
    local row, secs = RowFor(spellID)
    local mob = casts[castGUID]
    casts[castGUID] = nil
    if not row or not mob then return end
    row.pending = nil
    Landed(row, mob, secs)
    if not InCombatLockdown() then Aim(row) end
    DrawAll()
end

local function OnFailed(unit, castGUID, spellID)
    if unit ~= "player" or issecret(castGUID) or not casts[castGUID] then return end
    casts[castGUID] = nil
    local row = RowFor(spellID)
    if not row then return end
    row.pending = nil
    Aim(row)
end

-- died, or its time is long over and it isn't the one you keep controlled
local function Over(mob)
    local unit = UnitFor(mob)
    if unit and Read(UnitIsDead, unit) then return true end
    if unit == "focus" and InCombatLockdown() then return false end
    return GetTime() > mob.ends + LINGER
end

local function Tidy()
    for _, row in ipairs(rows) do
        if row.mob and Over(row.mob) then
            row.mob = nil
            Aim(row)
        end
    end
    for _, f in ipairs(others) do
        if f.mob and Over(f.mob) then f.mob = nil end
    end
end

-- a nameplate that goes may come back for another mob
local function PlateGone(unit)
    if issecret(unit) then return end
    local function Forget(mob) if mob and mob.plate == unit then mob.plate = nil end end
    for _, row in ipairs(rows) do Forget(row.mob) Forget(row.pending) end
    for _, f in ipairs(others) do Forget(f.mob) end
    for _, mob in pairs(casts) do Forget(mob) end
end

-- "target" and "focus" only stand for a mob until they change
local function UnitChanged(unit)
    -- (not the cast that just made it your focus: the game may tell about the change after the cast)
    local function Forget(mob) if mob and mob.unit == unit and GetTime() - mob.sent > 0.3 then mob.unit = nil end end
    for _, row in ipairs(rows) do Forget(row.mob) Forget(row.pending) end
    for _, f in ipairs(others) do Forget(f.mob) end
    for _, mob in pairs(casts) do Forget(mob) end
end

---------------------------------------------------------------- frames

local function Tip(row)
    if not ns.db.locked then return end
    local T = IdiotSuiteStyle.text
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(row.spellName, 1, 1, 1)
    GameTooltip:AddLine("Click: cast it on your focus again, whatever you have targeted. Without a focus, your target becomes the focus.", 0.87, 0.89, 0.91, true)
    GameTooltip:AddLine("Right-click or Shift-click: switch to your target.", 0.87, 0.89, 0.91, true)
    GameTooltip:AddLine(T.dim .. "A key for it: Options > Keybindings > AddOns.|r", 1, 1, 1, true)
    GameTooltip:Show()
end

local function MakeRow(i, def)
    local row = CreateFrame("Button", "IdiotCombatControl" .. i, holder, "SecureActionButtonTemplate")
    row:RegisterForClicks("AnyUp", "AnyDown")
    row:SetAttribute("useOnKeyDown", false)
    row:SetAttribute("type1", "macro")
    row:SetAttribute("type2", "macro")
    Dress(row, def)
    row.box = MakeContainer(row, def)
    row:SetScript("OnEnter", Tip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("PreClick", function() clicked = GetTime() end)
    rows[i] = row
    if not def.single then
        for _ = 1, OTHERS do
            local f = CreateFrame("Frame", nil, holder)
            Dress(f, def)
            f.box = MakeContainer(f, def)
            f:Hide()
            others[#others + 1] = f
        end
    end
    return row
end

-- A grip above the bars to drag them by, there whenever they can be moved: the game keeps clickable windows in place during
-- a fight. Not the bars themselves, or a click with a small mouse movement would drag instead of cast.
local function MakeGrip()
    local S = IdiotSuiteStyle
    local g = CreateFrame("Frame", nil, holder)
    g:SetPoint("BOTTOMLEFT", holder, "TOPLEFT", 0, 0)
    g:SetPoint("BOTTOMRIGHT", holder, "TOPRIGHT", 0, 0)
    g:SetHeight(GRIP)
    S.Box(g, S.color.title, S.color.border)
    local text = S.Text(g, "small", S.color.dim)
    text:SetPoint("CENTER")
    text:SetText("Crowd control: drag to move")
    g:EnableMouse(true)
    g:RegisterForDrag("LeftButton")
    g:SetScript("OnDragStart", function()
        if InCombatLockdown() then return end
        g.moving = true
        holder:StartMoving()
    end)
    g:SetScript("OnDragStop", M.Drop)
    g:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then ns.modules.options:Open() end end)
    g:SetScript("OnEnter", function()
        GameTooltip:SetOwner(g, "ANCHOR_TOP")
        GameTooltip:AddLine("Crowd control bars", 1, 1, 1)
        GameTooltip:AddLine("Drag to move them. Right-click: settings. Hidden in a fight.", 0.87, 0.89, 0.91, true)
        GameTooltip:Show()
    end)
    g:SetScript("OnLeave", function() GameTooltip:Hide() end)
    holder:SetClampRectInsets(0, 0, GRIP, 0)
    M.grip = g
end

-- let go, and remember the place
function M.Drop()
    if not (M.grip and M.grip.moving) then return end
    M.grip.moving = nil
    holder:GetScript("OnDragStop")(holder)
    M:Refresh()
end

-- which spells you know, where the bars go, and when they show. Only out of combat.
local function Build()
    if InCombatLockdown() then return end       -- runs again when the fight ends
    local defs, db = CLASS[ns.class], ns.db.control
    if not defs then return end
    if not holder then
        holder = CreateFrame("Frame", "IdiotCombatControl", UIParent, "SecureHandlerStateTemplate")
        holder:SetFrameStrata("MEDIUM")
        holder:SetSize(db.width, ROW)
        ns.MakeMovable(holder, "control", "Crowd control", "CENTER", 260, -60)
        ns.movers.control.secure = true
        holder:EnableMouse(not ns.db.locked)
        MakeGrip()
    end
    M.grip:Show()
    local y = 0
    for i, def in ipairs(defs) do
        local row = rows[i] or MakeRow(i, def)
        local name = ns.SpellName(def.ids[1])
        local id, _, icon = ns.Spell(name)        -- by name: only answers for a spell you know
        row.used = (id or M.testing) and name and true or false
        row:SetShown(row.used)
        if row.used then
            row.spellName, row.iconID = name, icon or ns.SpellIcon(def.ids[1])
            row.icon:SetIcon(row.iconID)
            row:SetSize(db.width, ROW)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, -y)
            row:EnableMouse(ns.db.locked)         -- unlocked: a drag moves the window
            y = y + ROW + GAP
            Aim(row)
        end
    end
    holder:SetSize(db.width, math.max(ROW, y - GAP))
    for _, f in ipairs(others) do
        f:SetSize(db.width, ROW)
        f:EnableMouse(false)
    end
    local show = db.enabled and y > 0
    UnregisterStateDriver(holder, "visibility")
    RegisterStateDriver(holder, "visibility", not show and "hide" or (M.testing or lingering or not ns.db.locked) and "show" or VISIBLE)
    DrawAll()
end

function M:Init()
    Build()
    ns.OnTalentsChanged(Build)
    ns.On("UNIT_SPELLCAST_SENT", OnSent)
    ns.On("UNIT_SPELLCAST_SUCCEEDED", OnDone)
    for _, e in ipairs({ "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_INTERRUPTED" }) do ns.On(e, OnFailed) end
    ns.On("NAME_PLATE_UNIT_REMOVED", PlateGone)
    for event, unit in pairs({ PLAYER_TARGET_CHANGED = "target", PLAYER_FOCUS_CHANGED = "focus" }) do
        ns.On(event, function()
            UnitChanged(unit)
            if not InCombatLockdown() then for _, row in ipairs(rows) do if row.used then Aim(row) end end end
            DrawAll()
        end)
    end
    ns.On("PLAYER_REGEN_DISABLED", function()      -- the last moment a drag can end
        if not holder then return end
        M.Drop()
        if not ns.db.locked then holder:GetScript("OnDragStop")(holder) end
        M.grip:Hide()
    end)
    ns.On("PLAYER_REGEN_ENABLED", function()
        wipe(casts)
        for _, row in ipairs(rows) do row.pending = nil end
        if not ns.db.pos.control then
            local this = {}
            lingering = this
            C_Timer.After(LINGER, function()
                if lingering ~= this then return end      -- another fight since
                lingering = nil
                if not M.grip or not M.grip.moving then Build() end
            end)
        end
        Build()
    end)
end

function M:Refresh() Build() end

local acc = 0
function M:Tick(dt)
    if not holder or M.testing then return end
    acc = acc + dt
    if acc < 0.2 then return end
    acc = 0
    if not holder:IsVisible() then return end
    Tidy()
    DrawAll()
end

local SAMPLE = { { "Defias Conjurer", 31, 50 }, { "Skeletal Warder", 12, 20 } }
function M:Test(on)
    if InCombatLockdown() then return end
    M.testing = on or nil
    Build()
    if not holder then return end
    for i, row in ipairs(rows) do
        if on and row.used then
            local S, sample = IdiotSuiteStyle, SAMPLE[i]
            if not row.sample then
                row.sample = CreateFrame("StatusBar", nil, row.well)
                row.sample:SetAllPoints()
                row.sample:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
                row.sample:SetStatusBarColor(Color(S.color.primary))
                row.sample.time = S.Text(row.sample, "small", S.color.white)
                row.sample.time:SetPoint("RIGHT", -4, 0)
            end
            row.name:SetText(sample[1])
            row.say:SetText("")
            row.sample:SetMinMaxValues(0, sample[3])
            row.sample:SetValue(sample[2])
            row.sample.time:SetText(sample[2] .. " s")
            row.sample:Show()
        elseif row.sample then
            row.sample:Hide()
        end
    end
end

-- for /icrange check
function M:Report()
    if not holder then return "no crowd control spells for your class, or none learned yet" end
    local out = {}
    for _, row in ipairs(rows) do
        if row.used then
            out[#out + 1] = row.spellName .. (row.box and "" or " (the game's time bar is missing: times are estimates)")
        end
    end
    return #out > 0 and table.concat(out, ", ") or "none learned yet"
end
