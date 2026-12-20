-- Idiot Check - Range: buff reminders (out of combat)
-- Lists your class buffs (and any you add) that are missing or about to run out.
-- Works out of combat, when Forever lets addons read your buffs; hidden in combat.
local _, ns = ...
local M = {}
ns.RegisterModule("reminders", M)

-- label: what the reminder says; any: buff names that satisfy it (yours or from
-- others); cast: spells you might know to apply it (reminder only if you know one)
-- weapon = true: checks for a temporary weapon enchant (poison, shaman weapon)
local CLASS = {
    MAGE = {
        { label = "Arcane Intellect", any = { "Arcane Intellect", "Arcane Brilliance" }, cast = { "Arcane Intellect", "Arcane Brilliance" } },
        { label = "Armor", any = { "Frost Armor", "Ice Armor", "Mage Armor", "Molten Armor" }, cast = { "Molten Armor", "Mage Armor", "Ice Armor", "Frost Armor" } },
    },
    PRIEST = {
        { label = "Power Word: Fortitude", any = { "Power Word: Fortitude", "Prayer of Fortitude" }, cast = { "Power Word: Fortitude", "Prayer of Fortitude" } },
        { label = "Inner Fire", any = { "Inner Fire" }, cast = { "Inner Fire" } },
    },
    DRUID = {
        { label = "Mark of the Wild", any = { "Mark of the Wild", "Gift of the Wild" }, cast = { "Mark of the Wild", "Gift of the Wild" } },
        { label = "Omen of Clarity", any = { "Omen of Clarity" }, cast = { "Omen of Clarity" } },
    },
    WARRIOR = {
        { label = "Battle Shout", any = { "Battle Shout" }, cast = { "Battle Shout" } },
    },
    PALADIN = {
        { label = "Blessing", prefix = { "Blessing of", "Greater Blessing of" }, cast = { "Blessing of Might", "Blessing of Wisdom", "Blessing of Kings", "Blessing of Sanctuary" } },
        { label = "Aura", suffix = { " Aura" }, cast = { "Devotion Aura", "Retribution Aura", "Concentration Aura" } },
    },
    WARLOCK = {
        { label = "Demon Armor", any = { "Demon Armor", "Demon Skin", "Fel Armor" }, cast = { "Fel Armor", "Demon Armor", "Demon Skin" } },
    },
    HUNTER = {
        { label = "Aspect", prefix = { "Aspect of" }, cast = { "Aspect of the Hawk", "Aspect of the Monkey", "Aspect of the Cheetah" } },
        { label = "Trueshot Aura", any = { "Trueshot Aura" }, cast = { "Trueshot Aura" } },
    },
    SHAMAN = {
        { label = "Lightning Shield", any = { "Lightning Shield", "Water Shield", "Earth Shield" }, cast = { "Lightning Shield", "Water Shield" } },
        { label = "Weapon enchant", weapon = true, cast = { "Rockbiter Weapon", "Flametongue Weapon", "Frostbrand Weapon", "Windfury Weapon" } },
    },
    ROGUE = {
        { label = "Poison on your weapon", weapon = true, minLevel = 20 },
    },
}

-- Optional consumables (each off until ticked). Buff names are Classic's; anything
-- with "Flask of" / "Elixir" in its name also counts, to catch Forever's new ones.
local CONSUMABLES = {
    { key = "food", label = "Food buff", item = 13928,
      any = { "Well Fed", "Increased Stamina", "Increased Intellect", "Increased Agility", "Increased Spirit",
              "Mana Regeneration", "Rumsey Rum Black Label", "Gordok Green Grog", "Spirit of Zanza" } },
    { key = "flask", label = "Flask", item = 13510, prefix = { "Flask of" },
      any = { "Flask of the Titans", "Distilled Wisdom", "Supreme Power", "Chromatic Resistance", "Petrification" } },
    { key = "elixir", label = "Elixir", item = 13452, contains = { "Elixir" },
      any = { "Elixir of the Mongoose", "Greater Agility", "Elixir of the Giants", "Elixir of Brute Force",
              "Greater Arcane Elixir", "Arcane Elixir", "Shadow Power", "Greater Firepower", "Frost Power",
              "Greater Armor", "Health II", "Regeneration", "Mana Regeneration", "Greater Intellect" } },
    { key = "weapon", label = "Weapon oil or sharpening stone", item = 20749, weapon = true },
}
M.CONSUMABLES = CONSUMABLES

-- Buffs other classes give you (each off until ticked)
local GROUP = {
    { key = "motw", label = "Mark of the Wild", spell = "Mark of the Wild", any = { "Mark of the Wild", "Gift of the Wild" } },
    { key = "ai", label = "Arcane Intellect", spell = "Arcane Intellect", any = { "Arcane Intellect", "Arcane Brilliance" } },
    { key = "fort", label = "Power Word: Fortitude", spell = "Power Word: Fortitude", any = { "Power Word: Fortitude", "Prayer of Fortitude" } },
    { key = "spirit", label = "Divine Spirit", spell = "Divine Spirit", any = { "Divine Spirit", "Prayer of Spirit" } },
    { key = "blessing", label = "A Paladin Blessing", spell = "Blessing of Might", prefix = { "Blessing of", "Greater Blessing of" } },
    { key = "shout", label = "Battle Shout", spell = "Battle Shout", any = { "Battle Shout" } },
    { key = "thorns", label = "Thorns", spell = "Thorns", any = { "Thorns" } },
}
M.GROUP = GROUP

local list = {}        -- resolved reminders: { label, icon, any, prefix, suffix, weapon, key }
local frame, rows = nil, {}
local wasShowing = false

------------------------------------------------------------------------
local function KnownCast(names)
    if not names then return nil end
    for _, n in ipairs(names) do
        local id, _, icon = ns.Spell(n)
        if id then return id, icon end
    end
end

function M:Resolve()
    wipe(list)
    local db = ns.db.reminders
    for _, r in ipairs(CLASS[ns.class] or {}) do
        local ok = true
        local icon
        if r.cast then
            local id, ic = KnownCast(r.cast)
            ok, icon = id ~= nil, ic
        end
        if r.minLevel and UnitLevel("player") < r.minLevel then ok = false end
        local shown = r.label
        if ok and r.cast and #r.cast > 1 and not r.prefix and not r.suffix then
            -- say which one you can cast, e.g. "Frost Armor" instead of "Armor"
            local id = KnownCast(r.cast)
            shown = ns.SpellName(id) or r.label
        end
        if ok and not db.off[r.label] then
            list[#list + 1] = { label = shown, icon = icon or 136243, any = r.any, prefix = r.prefix,
                                suffix = r.suffix, weapon = r.weapon, key = r.label }
        end
    end
    for _, c in ipairs(db.custom) do
        local any = {}
        for part in c:gmatch("[^,]+") do any[#any + 1] = strtrim(part) end
        if #any > 0 then
            local _, _, ic = ns.Spell(any[1])
            list[#list + 1] = { label = any[1], icon = ic or 136243, any = any, key = "custom:" .. c }
        end
    end
end

function M:ClassList() return CLASS[ns.class] or {} end

------------------------------------------------------------------------
-- Checking (only while buffs are readable)
------------------------------------------------------------------------
local function FindAura(auras, r)
    for name, a in pairs(auras) do
        if r.any then
            for _, n in ipairs(r.any) do if name == n then return a end end
        end
        if r.prefix then
            for _, p in ipairs(r.prefix) do if name:sub(1, #p) == p then return a end end
        end
        if r.contains then
            for _, c in ipairs(r.contains) do if name:find(c, 1, true) then return a end end
        end
        if r.suffix then
            for _, s in ipairs(r.suffix) do if #name > #s and name:sub(-#s) == s then return a end end
        end
    end
end

local function WeaponTime()
    if not GetWeaponEnchantInfo then return nil end
    local ok, has, expMs = pcall(GetWeaponEnchantInfo)
    if not ok or ns.issecret(has) or ns.issecret(expMs) then return nil end
    if has then return (expMs or 0) / 1000 end
    return false
end

local function ItemIcon(id)
    if C_Item and C_Item.GetItemIconByID then
        local ok, ic = pcall(C_Item.GetItemIconByID, id)
        if ok and ic and not ns.issecret(ic) then return ic end
    end
    return 134400
end

-- The consumables to check right now (ticked, and in an instance if asked)
local function ActiveConsumables()
    local db = ns.db.reminders
    local out = {}
    if db.instanceOnly then
        local ok, inInstance = pcall(IsInInstance)
        if not ok or ns.issecret(inInstance) or not inInstance then return out end
    end
    local classWeapon = false
    for _, r in ipairs(list) do if r.weapon then classWeapon = true end end
    for _, c in ipairs(CONSUMABLES) do
        if db.consumables[c.key] and not (c.weapon and classWeapon) then
            c.icon = c.icon or ItemIcon(c.item)
            out[#out + 1] = c
        end
    end
    return out
end

-- Ticked group buffs (skipping any your own class already reminds you about)
local function ActiveGroup()
    local db = ns.db.reminders
    local out = {}
    if db.groupInstanceOnly then
        local ok, inInstance = pcall(IsInInstance)
        if not ok or ns.issecret(inInstance) or not inInstance then return out end
    end
    local own = {}
    for _, r in ipairs(list) do own[r.label] = true end
    for _, g in ipairs(GROUP) do
        if db.group[g.key] and not own[g.label] and not (g.key == "blessing" and own["Blessing"]) then
            if not g.icon then
                local okI, ic = pcall(C_Spell.GetSpellTexture, g.spell)
                g.icon = (okI and ic and not ns.issecret(ic)) and ic or 136243
            end
            out[#out + 1] = g
        end
    end
    return out
end

function M:Missing()
    local auras = ns.ReadPlayerAuras()
    if not auras then return nil end
    local warn = ns.db.reminders.warnSeconds or 60
    local out = {}
    local now = GetTime()
    local all = {}
    for _, r in ipairs(list) do all[#all + 1] = r end
    for _, r in ipairs(ActiveConsumables()) do all[#all + 1] = r end
    for _, r in ipairs(ActiveGroup()) do all[#all + 1] = r end
    for _, r in ipairs(all) do
        if r.weapon then
            local left = WeaponTime()
            if left == false then out[#out + 1] = { r = r, text = "Missing: " .. r.label, missing = true }
            elseif left and warn > 0 and left < warn then out[#out + 1] = { r = r, text = string.format("%s: %ds", r.label, left) } end
        else
            local a = FindAura(auras, r)
            if not a then
                out[#out + 1] = { r = r, text = "Missing: " .. r.label, missing = true }
            else
                local exp = ns.Plain(a.expirationTime)
                if exp and exp > 0 and warn > 0 and exp - now < warn then
                    out[#out + 1] = { r = r, text = string.format("%s: %ds", r.label, math.max(0, exp - now)) }
                end
            end
        end
    end
    return out
end

------------------------------------------------------------------------
-- Display
------------------------------------------------------------------------
local panel
local function Size() return ns.db.reminders.size or 36 end

local function Row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, frame)
    r.edge = r:CreateTexture(nil, "BACKGROUND")
    r.edge:SetColorTexture(0, 0, 0, 1)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.text = r:CreateFontString(nil, "OVERLAY")
    r.pulse = r.icon:CreateAnimationGroup()
    r.pulse:SetLooping("BOUNCE")
    local a = r.pulse:CreateAnimation("Alpha")
    a:SetFromAlpha(1); a:SetToAlpha(0.45); a:SetDuration(0.7)
    rows[i] = r
    return r
end

local function Show(items)
    local s = Size()
    local fontSize = math.floor(s * 0.5 + 0.5)
    local maxW = 0
    for i, it in ipairs(items) do
        local r = Row(i)
        r.icon:SetSize(s, s)
        r.icon:ClearAllPoints(); r.icon:SetPoint("LEFT", 2, 0)
        r.edge:ClearAllPoints(); r.edge:SetPoint("TOPLEFT", r.icon, -2, 2); r.edge:SetPoint("BOTTOMRIGHT", r.icon, 2, -2)
        r.text:SetFont(STANDARD_TEXT_FONT, fontSize, "OUTLINE")
        r.text:ClearAllPoints(); r.text:SetPoint("LEFT", r.icon, "RIGHT", 10, 0)
        r.icon:SetTexture(it.r.icon)
        r.text:SetText(it.text)
        if it.missing then r.text:SetTextColor(1, 0.35, 0.3) else r.text:SetTextColor(1, 0.78, 0.25) end
        r:SetSize(s + 14 + r.text:GetStringWidth(), s + 6)
        maxW = math.max(maxW, r:GetWidth())
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8 - (i - 1) * (s + 8))
        r:Show()
        if not r.pulse:IsPlaying() then r.pulse:Play() end
    end
    for i = #items + 1, #rows do rows[i]:Hide(); rows[i].pulse:Stop() end
    if #items > 0 then
        frame:SetSize(maxW + 22, #items * (s + 8) + 10)
        if not panel:IsShown() then
            panel:Show()
            frame.pop:Play()
        end
    else
        panel:Hide()
    end
end

function M:Init()
    frame = CreateFrame("Frame", "IdiotCheckRangeReminders", UIParent, "BackdropTemplate")
    frame:SetSize(240, 50)
    frame:SetFrameStrata("MEDIUM")
    -- dark panel with a gold border so the list stands out in busy places
    panel = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    panel:SetAllPoints()
    panel:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
    if panel.SetBackdrop then
        panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        panel:SetBackdropColor(0.05, 0.05, 0.08, 0.75)
        panel:SetBackdropBorderColor(1, 0.8, 0.2, 0.9)
    end
    panel:Hide()
    frame.pop = frame:CreateAnimationGroup()
    local sc = frame.pop:CreateAnimation("Scale")
    sc:SetScaleFrom(0.8, 0.8); sc:SetScaleTo(1, 1); sc:SetDuration(0.15)
    ns.MakeMovable(frame, "reminders", "Buff reminders", "TOP", 0, -140)
    ns.OnTalentsChanged(function() M:Resolve() end)
    ns.On("PLAYER_REGEN_DISABLED", function() Show({}) end)
    self:Resolve()
end

function M:Refresh()
    if frame then self:Resolve() end
end

local acc = 0
function M:Tick(dt)
    if not frame then return end
    acc = acc + dt
    if acc < 1 and not M.testing then return end
    acc = 0
    local db = ns.db.reminders
    if M.testing then
        Show({ { r = { icon = 135932 }, text = "Missing: Arcane Intellect", missing = true }, { r = { icon = 135843 }, text = "Frost Armor: 42s" } })
        return
    end
    local hide = not db.enabled or InCombatLockdown() or UnitIsDeadOrGhost("player")
        or (UnitOnTaxi and UnitOnTaxi("player")) or (db.hideResting and IsResting())
    local items = (not hide) and self:Missing() or {}
    if not items then return end          -- buffs not readable right now: leave as is
    if not ns.db.locked and #items == 0 then
        items = { { r = { icon = 136243 }, text = "Buff reminders (drag me)" } }
    end
    Show(items)
    local showing = #items > 0
    if showing and not wasShowing and db.sound and ns.db.locked then
        pcall(PlaySoundFile, ns.MEDIA .. "Sounds\\ding.ogg", "Master")
    end
    wasShowing = showing
end

function M:Test(on) M.testing = on; if not on then Show({}) end end
