-- Options > AddOns > Idiot Check - Gear: status, save now, and showing the scale in Pawn.
local _, ns = ...

local panel = CreateFrame("Frame")
panel.name = "Idiot Check - Gear"

local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("Idiot Check - Gear")

local sub = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
sub:SetWidth(560)
sub:SetJustifyH("LEFT")
sub:SetText("Stat weights simmed on your own gear by the Idiot Suite Companion, shown in Pawn as the " ..
    "\"Idiot Check\" scale. Your gear and talents are saved out of combat; after you log out or /reload, the " ..
    "companion sims them, and the weights load at your next login.")

local status = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
status:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -16)
status:SetWidth(560)
status:SetJustifyH("LEFT")

local save = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
save:SetSize(180, 24)
save:SetText("Save my gear now")

local pawnBox = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
local pawnLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
pawnLabel:SetPoint("LEFT", pawnBox, "RIGHT", 4, 0)
pawnLabel:SetText("Show the \"Idiot Check\" scale in Pawn's tooltips")

local function WeaponBox(text)
    local box = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    local label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", box, "RIGHT", 4, 0)
    label:SetText(text)
    return box
end
local oneHand = WeaponBox("Show upgrades for one-handed weapons, shields and off-hands")
local twoHand = WeaponBox("Show upgrades for two-handed weapons")
local setsBox = WeaponBox("Show set bonuses you'd gain or lose in item tooltips, scored with your weights")

local weights = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
weights:SetWidth(560)
weights:SetJustifyH("LEFT")

local function PawnScaleName()
    return PawnGetProviderScaleName and PawnGetProviderScaleName("IdiotSuite", "simmed-" .. (ns.CharKey() or "player"))
end

local function PawnScaleExists()
    local full = PawnScaleName()
    return full and PawnCommon and PawnCommon.Scales and PawnCommon.Scales[full] ~= nil
end

local function Refresh()
    local key = ns.CharKey()
    local snap = IdiotCheckGearDB and IdiotCheckGearDB.chars and IdiotCheckGearDB.chars[key]
    local lines = {}
    if snap then
        local n = 0
        for _, g in ipairs(snap.gear or {}) do if g then n = n + 1 end end
        lines[#lines + 1] = ("Saved for the companion: level %d, %d items, talents %s (%s)."):format(
            snap.level or 0, n, (snap.talents and snap.talents ~= "") and snap.talents or "none",
            date("%b %d %H:%M", snap.time or 0))
    else
        lines[#lines + 1] = "Nothing saved yet for this character."
    end
    local w = IdiotCheckGear_Weights and IdiotCheckGear_Weights.chars and IdiotCheckGear_Weights.chars[key]
    local wl = {}
    if w and w.scale then
        local values, merged = ns.BuildValues(w)
        lines[#lines + 1] = ("Simmed weights loaded: %s, simmed %s."):format(w.specName or "?", w.generated or "?")
        lines[#lines + 1] = merged and "Merged with Pawn's starter scale for your spec: the simmed stats replace Pawn's, the rest keep Pawn's values."
            or "Pawn's starter scale for your spec wasn't found, so only the simmed stats are used."
        local list = {}
        for k, v in pairs(values) do if type(v) == "number" and v > 0 and k ~= ns.SET_STAT then list[#list + 1] = { k, v } end end
        table.sort(list, function(a, b) return a[2] > b[2] end)
        for _, kv in ipairs(list) do wl[#wl + 1] = ("%s %.3g"):format(kv[1], kv[2]) end
        if w.note and w.note ~= "" then wl[#wl + 1] = "\n" .. w.note end
    else
        lines[#lines + 1] = "No simmed weights yet. Log out (or /reload) with the companion running, then log back in."
    end
    if not PawnAddPluginScaleProvider then
        lines[#lines + 1] = "|cffff8800Pawn isn't loaded, so the weights can't show in tooltips. Install or enable Pawn.|r"
    end
    status:SetText(table.concat(lines, "\n"))
    weights:SetText(#wl > 0 and ("Weights in Pawn: " .. table.concat(wl, ", ")) or "")
    local exists = PawnScaleExists()
    pawnBox:SetEnabled(exists and true or false)
    pawnBox:SetChecked(exists and PawnIsScaleVisible and PawnIsScaleVisible(PawnScaleName()) or false)
    local canWeapons = exists and PawnGetShowUpgradesForWeapons and PawnSetShowUpgradesForWeapons and true or false
    for set, box in ipairs({ oneHand, twoHand }) do
        box:SetEnabled(canWeapons)
        box:SetChecked(canWeapons and PawnGetShowUpgradesForWeapons(PawnScaleName(), set) or false)
    end
end

save:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -16)
save:SetScript("OnClick", function()
    local ok = ns.Snapshot("options")
    ns.Print(ns.pending and "In combat: will save when combat ends."
        or ok and "Saved your gear and talents for the companion."
        or "Couldn't read your gear yet. Try again in a moment.")
    Refresh()
end)
pawnBox:SetPoint("TOPLEFT", save, "BOTTOMLEFT", -4, -12)
pawnBox:SetScript("OnClick", function(self)
    local full = PawnScaleName()
    if full and PawnScaleExists() and PawnSetScaleVisible then
        PawnSetScaleVisible(full, self:GetChecked() and true or false)
    end
    Refresh()
end)
for set, box in ipairs({ oneHand, twoHand }) do
    box:SetPoint("TOPLEFT", set == 1 and pawnBox or oneHand, "BOTTOMLEFT", 0, -4)
    box:SetScript("OnClick", function(self)
        if PawnScaleExists() and PawnSetShowUpgradesForWeapons then
            PawnSetShowUpgradesForWeapons(PawnScaleName(), set, self:GetChecked() and true or false)
        end
        Refresh()
    end)
end
setsBox:SetPoint("TOPLEFT", twoHand, "BOTTOMLEFT", 0, -4)
setsBox:SetScript("OnClick", function(self)
    IdiotCheckGearDB.setBonuses = self:GetChecked() and true or false
    if ns.SetBonusGearChanged then ns.SetBonusGearChanged() end
end)
weights:SetPoint("TOPLEFT", setsBox, "BOTTOMLEFT", 4, -12)
panel:SetScript("OnShow", Refresh)

if Settings and Settings.RegisterCanvasLayoutCategory then
    local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

-- /icgear options opens this panel
function ns.OpenOptions()
    if Settings and Settings.OpenToCategory and ns.settingsCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    end
end
