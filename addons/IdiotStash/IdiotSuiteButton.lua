-- Idiot Suite minimap button. Every Idiot Suite addon carries this same file; the newest copy wins and
-- only ONE button is made, whichever addons you have. Click: a menu for each installed suite addon.
-- Drag: move it around the minimap. "Hide minimap button" in the menu, or /isuite, hides or shows it.
-- Its position and visibility are saved in IdiotSuiteButtonDB (listed in each suite addon's .toc).
local VERSION = 3

if IdiotSuiteButton and (IdiotSuiteButton.version or 0) >= VERSION then return end
local B = IdiotSuiteButton or {}
IdiotSuiteButton = B
B.version = VERSION

local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"

-- what each suite addon offers, through its own slash command
B.ENTRIES = {
    { addon = "IdiotFilter", name = "Idiot Filter", slash = "/if", items = {
        { "Open window", "IDIOTFILTER", "" }, { "Options", "IDIOTFILTER", "options" } } },
    { addon = "IdiotFilter_Notes", name = "Idiot Filter Notes", slash = "/pnotes", items = {
        { "Open notes", "IDIOTFILTERNOTES", "" } } },
    { addon = "IdiotCheck_Range", name = "Idiot Check - Range", slash = "/icrange", items = {
        { "Options", "IDIOTCHECKRANGE", "options" } } },
    { addon = "IdiotCheck_MobStats", name = "Idiot Check - Mob Stats", slash = "/icmob", items = {
        { "What it knows about my target", "ICMOBSTATS", "" }, { "Options", "ICMOBSTATS", "settings" } } },
    { addon = "IdiotCheck_Gear", name = "Idiot Check - Gear", slash = "/icgear", items = {
        { "What's saved for the companion", "IDIOTCHECKGEAR", "" }, { "Options", "IDIOTCHECKGEAR", "options" } } },
    { addon = "IdiotPrep", name = "Idiot Prep", slash = "/iprep", items = {
        { "Open window", "IDIOTPREP", "" } } },
    { addon = "IdiotStash", name = "Idiot Stash", slash = "/istash", items = {
        { "Open window", "IDIOTSTASH", "" } } },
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
            local sub = root:CreateButton(e.name)
            for _, item in ipairs(e.items) do
                sub:CreateButton(item[1], function() Run(item[2], item[3]) end)
            end
        end
        root:CreateDivider()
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

    SLASH_IDIOTSUITE1 = "/isuite"
    SlashCmdList.IDIOTSUITE = function()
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
