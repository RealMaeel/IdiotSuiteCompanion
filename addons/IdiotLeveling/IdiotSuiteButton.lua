-- Idiot Suite minimap button. Every Idiot Suite addon carries this same file; the newest copy wins and
-- only ONE button is made, whichever addons you have. Click: a menu for each installed suite addon.
-- Drag: move it around the minimap. "Hide minimap button" in the menu, or /isuite, hides or shows it.
-- Its position and visibility are saved in IdiotSuiteButtonDB (listed in each suite addon's .toc).
--
-- It also makes the page Options > AddOns > Idiot Suite, where every part of every suite addon is turned on or off.
-- The addons say which parts they have (Parts.lua), so this file comes first in each .toc.
local VERSION = 5

if IdiotSuiteButton and (IdiotSuiteButton.version or 0) >= VERSION then return end
local B = IdiotSuiteButton or {}
IdiotSuiteButton = B
B.version = VERSION
B.parts = B.parts or {}

local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"

-- what each suite addon offers, through its own slash command; the fourth value is the part it belongs to
B.ENTRIES = {
    { addon = "IdiotChat", name = "Idiot Chat", slash = "/if, /pnotes", items = {
        { "Chat filter", "IDIOTFILTER", "", "filter" }, { "Player notes", "IDIOTFILTERNOTES", "", "notes" },
        { "Filter options", "IDIOTFILTER", "options", "filter" } } },
    { addon = "IdiotCombat", name = "Idiot Combat", slash = "/icmob, /icrange", items = {
        { "What it knows about my target", "ICMOBSTATS", "", "mobstats" }, { "Range bars and reminders", "IDIOTCHECKRANGE", "options" },
        { "Mob Stats options", "ICMOBSTATS", "settings", "mobstats" } } },
    { addon = "IdiotGear", name = "Idiot Gear", slash = "/igear", items = {
        { "What's saved for the companion", "IDIOTCHECKGEAR", "" }, { "Options", "IDIOTCHECKGEAR", "options" } } },
    { addon = "IdiotLeveling", name = "Idiot Leveling", slash = "/ilevel", items = {
        { "Leveling guide", "IDIOTPREP", "guide", "guide" }, { "Talents and spells", "IDIOTPREP", "class", "guide" },
        { "Shopping lists by zone", "IDIOTPREP", "", "shopping" }, { "Quest icon options", "IDIOTPREP", "options" } } },
    { addon = "IdiotProfessions", name = "Idiot Professions", slash = "/iprof", items = {
        { "Open window", "IDIOTSTASH", "" }, { "Shopping plan", "IDIOTSTASH", "plan", "plan" },
        { "Profession leveling guide", "IDIOTSTASH", "level", "guide" } } },
}

local function Loaded(name)
    if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
    if IsAddOnLoaded then return IsAddOnLoaded(name) end
    return false
end

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33cc99Idiot Suite:|r " .. msg)
end

local function Run(slash, arg)
    local fn = SlashCmdList and SlashCmdList[slash]
    if fn then fn(arg) end
end

---------------------------------------------------------------- parts
-- p: { addon = its folder, key, name, tip, get = function() return on end, set = function(on) ... end }
-- A part that is off shows nothing and does nothing. What it has saved stays.
function B.AddPart(p)
    for i, old in ipairs(B.parts) do
        if old.addon == p.addon and old.key == p.key then B.parts[i] = p; return end
    end
    B.parts[#B.parts + 1] = p
end

function B.IsOn(addon, key)
    for _, p in ipairs(B.parts) do
        if p.addon == addon and p.key == key then
            local ok, on = pcall(p.get)
            return not ok or on and true or false
        end
    end
    return true
end

-- for the command of a part that is off
function B.SayOff(name)
    Print(name .. " is turned off. Turn it on under Options > AddOns > Idiot Suite, or type /isuite options.")
end

function B.OpenParts()
    local c = B.category
    if c and Settings.OpenToCategory then Settings.OpenToCategory(c.GetID and c:GetID() or c.ID) end
end

local function MakePage()
    if B.category or #B.parts == 0 then return end
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
    local category, layout = Settings.RegisterVerticalLayoutCategory("Idiot Suite")
    local BOOL = Settings.VarType and Settings.VarType.Boolean or "boolean"
    for _, e in ipairs(B.ENTRIES) do
        local headed = false
        for _, p in ipairs(B.parts) do
            if p.addon == e.addon then
                if not headed and layout and CreateSettingsListSectionHeaderInitializer then
                    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(e.name))
                end
                headed = true
                local setting = Settings.RegisterProxySetting(category, "IDIOTSUITE_" .. p.addon:upper() .. "_" .. p.key:upper(),
                    BOOL, p.name, true, function() return B.IsOn(p.addon, p.key) end,
                    function(v) p.set(v and true or false) end)
                Settings.CreateCheckbox(category, setting, p.tip)
            end
        end
    end
    Settings.RegisterAddOnCategory(category)
    B.category = category
end

---------------------------------------------------------------- the menu
function B.InstalledEntries()
    local list = {}
    for _, e in ipairs(B.ENTRIES) do
        if Loaded(e.addon) and SlashCmdList and SlashCmdList[e.items[1][2]] then list[#list + 1] = e end
    end
    return list
end

function B.SetShown(show)
    IdiotSuiteButtonDB.hide = not show
    if B.button then B.button:SetShown(show) end
end

function B.OpenMenu(owner)
    local entries = B.InstalledEntries()
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        for _, e in ipairs(entries) do Print(e.name .. ": " .. e.slash) end
        return
    end
    MenuUtil.CreateContextMenu(owner or B.button, function(_, root)
        root:CreateTitle("Idiot Suite")
        for _, e in ipairs(entries) do
            local sub
            for _, item in ipairs(e.items) do
                if not item[4] or B.IsOn(e.addon, item[4]) then
                    sub = sub or root:CreateButton(e.name)
                    sub:CreateButton(item[1], function() Run(item[2], item[3]) end)
                end
            end
        end
        root:CreateDivider()
        if B.category then root:CreateButton("Turn parts on or off", B.OpenParts) end
        if IdiotSuiteButtonDB.hide then
            root:CreateButton("Show minimap button", function() B.SetShown(true) end)
        else
            root:CreateButton("Hide minimap button", function()
                B.SetShown(false)
                Print("minimap button hidden. Type /isuite to show it again.")
            end)
        end
    end)
end

local function UpdatePosition()
    local b = B.button
    local angle = math.rad(IdiotSuiteButtonDB.angle or 200)
    local r = (Minimap:GetWidth() / 2) + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function B.Create()
    if B.created then return end
    B.created = true
    IdiotSuiteButtonDB = IdiotSuiteButtonDB or {}
    if IdiotSuiteButtonDB.angle == nil then IdiotSuiteButtonDB.angle = 200 end

    local b = CreateFrame("Button", "IdiotSuiteMinimapButton", Minimap)
    B.button = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("AnyUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(self) B.OpenMenu(self) end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cx, cy = GetCursorPosition()
            cx, cy = cx / scale, cy / scale
            IdiotSuiteButtonDB.angle = math.deg(math.atan2(cy - my, cx - mx)) % 360
            UpdatePosition()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Idiot Suite")
        for _, e in ipairs(B.InstalledEntries()) do GameTooltip:AddLine(e.name, 1, 1, 1) end
        GameTooltip:AddLine("Click: menu.  Drag: move.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    UpdatePosition()
    b:SetShown(not IdiotSuiteButtonDB.hide)

    -- also in the minimap's addon menu, so the suite stays reachable while the button is hidden
    if AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon then
        pcall(AddonCompartmentFrame.RegisterAddon, AddonCompartmentFrame, {
            text = "Idiot Suite", icon = ICON, notCheckable = true,
            func = function() B.OpenMenu(AddonCompartmentFrame) end,
        })
    end

    pcall(MakePage)

    SLASH_IDIOTSUITE1 = "/isuite"
    SlashCmdList.IDIOTSUITE = function(msg)
        if (msg or ""):lower():find("option", 1, true) then return B.OpenParts() end
        B.SetShown(IdiotSuiteButtonDB.hide)
        Print(IdiotSuiteButtonDB.hide and "minimap button hidden. /isuite shows it again."
            or "minimap button shown.")
    end
end

if not B.frame then
    B.frame = CreateFrame("Frame")
    B.frame:RegisterEvent("PLAYER_LOGIN")
    B.frame:SetScript("OnEvent", function() IdiotSuiteButton.Create() end)
end
