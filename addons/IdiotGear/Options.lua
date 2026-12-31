-- Options > AddOns > Idiot Gear: status, save now, and showing the scale in Pawn.
local _, ns = ...

local S = IdiotSuiteStyle
local panel = CreateFrame("Frame")
panel.name = "Idiot Gear"

local title = S.Text(panel, "large", S.color.white)
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("Idiot Gear")

local sub = S.Text(panel, "small", S.color.dim)
sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
sub:SetWidth(560)
sub:SetJustifyH("LEFT")
sub:SetText("Stat weights simmed on your own gear by the Idiot Suite Companion, shown in Pawn as the " ..
    "\"Idiot Gear\" scale. Your gear and talents are saved out of combat; after you log out or /reload, the " ..
    "companion sims them, and the weights load at your next login.")

local status = S.Text(panel, "normal")
status:SetPoint("TOPLEFT", sub, "BOTTOMLEFT", 0, -16)
status:SetWidth(560)
status:SetJustifyH("LEFT")

local save = S.Button(panel, "Save my gear now", 180, 24, true)

local function WeaponBox(text) return S.Check(panel, text) end
local pawnBox = WeaponBox("Show the \"Idiot Gear\" scale in Pawn's tooltips")
local oneHand = WeaponBox("Show upgrades for one-handed weapons, shields and off-hands")
local twoHand = WeaponBox("Show upgrades for two-handed weapons")
local setsBox = WeaponBox("Show set bonuses you'd gain or lose in item tooltips, scored with your weights")

local fullBox = WeaponBox("When your bags are full, offer to delete the least valuable thing marked for the vendor")
local limitText = S.Text(panel)
local limit = S.Slider(panel, 220, 1, #ns.Bags.LIMITS, 1)

local weights = S.Text(panel, "small", S.color.dim)
weights:SetWidth(560)
weights:SetJustifyH("LEFT")

local function PawnScaleName()
    return PawnGetProviderScaleName and PawnGetProviderScaleName("IdiotSuite", "simmed-" .. (ns.CharKey() or "player"))
end

local function PawnScaleExists()
    local full = PawnScaleName()
    return full and PawnCommon and PawnCommon.Scales and PawnCommon.Scales[full] ~= nil
end

local function ShowLimit()
    limitText:SetText("Selling tips: auction it if that pays at least " .. ns.Bags.Money(ns.Bags.Limit()) .. " more than a vendor")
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
        lines[#lines + 1] = "|cffffb84dPawn isn't loaded, so the weights can't show in tooltips. Install or enable Pawn.|r"
    end
    status:SetText(table.concat(lines, "\n"))
    weights:SetText(#wl > 0 and ("Weights in Pawn: " .. table.concat(wl, ", ")) or "")
    local exists = PawnScaleExists()
    pawnBox:SetEnabled(exists and true or false)
    pawnBox:SetChecked(exists and PawnIsScaleVisible and PawnIsScaleVisible(PawnScaleName()) or false)
    local canWeapons = exists and PawnGetShowUpgradesForWeapons and PawnSetShowUpgradesForWeapons and true or false
    fullBox:SetChecked(ns.Bags.AsksWhenFull())
    local at = 1
    for i, copper in ipairs(ns.Bags.LIMITS) do if ns.Bags.Limit() >= copper then at = i end end
    limit:SetValue(at)
    ShowLimit()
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
pawnBox:SetPoint("TOPLEFT", save, "BOTTOMLEFT", 0, -16)
pawnBox:SetScript("OnClick", function(self)
    local full = PawnScaleName()
    if full and PawnScaleExists() and PawnSetScaleVisible then
        PawnSetScaleVisible(full, self:GetChecked() and true or false)
    end
    Refresh()
end)
for set, box in ipairs({ oneHand, twoHand }) do
    box:SetPoint("TOPLEFT", set == 1 and pawnBox or oneHand, "BOTTOMLEFT", 0, -10)
    box:SetScript("OnClick", function(self)
        if PawnScaleExists() and PawnSetShowUpgradesForWeapons then
            PawnSetShowUpgradesForWeapons(PawnScaleName(), set, self:GetChecked() and true or false)
        end
        Refresh()
    end)
end
setsBox:SetPoint("TOPLEFT", twoHand, "BOTTOMLEFT", 0, -10)
setsBox:SetScript("OnClick", function(self)
    IdiotCheckGearDB.setBonuses = self:GetChecked() and true or false
    if ns.SetBonusGearChanged then ns.SetBonusGearChanged() end
end)
fullBox:SetPoint("TOPLEFT", setsBox, "BOTTOMLEFT", 0, -10)
fullBox:SetScript("OnClick", function(self) ns.Bags.SetFull(self:GetChecked()) end)
limitText:SetPoint("TOPLEFT", fullBox, "BOTTOMLEFT", 0, -14)
limit:SetPoint("TOPLEFT", limitText, "BOTTOMLEFT", 0, -6)
limit:SetScript("OnValueChanged", function(_, i)
    local copper = ns.Bags.LIMITS[math.floor(i + 0.5)]
    if not copper or copper == ns.Bags.Limit() then return end
    ns.Bags.SetLimit(copper)
    ShowLimit()
end)
weights:SetPoint("TOPLEFT", limit, "BOTTOMLEFT", 0, -16)
panel:SetScript("OnShow", Refresh)

if Settings and Settings.RegisterCanvasLayoutCategory then
    local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

-- /igear options opens this panel
function ns.OpenOptions()
    if Settings and Settings.OpenToCategory and ns.settingsCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    end
end
