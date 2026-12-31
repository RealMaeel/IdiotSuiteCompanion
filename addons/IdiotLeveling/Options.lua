-- Options > AddOns > Idiot Leveling: the leveling guide, quest icons and nameplate bars. The shopping list has its own ticks in the window.
local _, ns = ...

local function Register()
    if not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterProxySetting) then return end
    local s = IdiotPrepDB.marks
    local VT = Settings.VarType or {}
    local BOOL, NUM = VT.Boolean or "boolean", VT.Number or "number"
    local category = Settings.RegisterVerticalLayoutCategory("Idiot Leveling")
    local function Check(key, name, tip)
        local setting = Settings.RegisterProxySetting(category, "IDIOTLEVELING_" .. key:upper(), BOOL, name, ns.MARKS[key],
            function() return s[key] and true or false end,
            function(v) s[key] = v and true or false; ns.Plates.Refresh() end)
        Settings.CreateCheckbox(category, setting, tip)
    end
    local function Slider(key, name, tip, min, max, step)
        local setting = Settings.RegisterProxySetting(category, "IDIOTLEVELING_" .. key:upper(), NUM, name, ns.MARKS[key],
            function() return s[key] end, function(v) s[key] = math.floor(v + 0.5); ns.Plates.Refresh() end)
        local opts = Settings.CreateSliderOptions(min, max, step)
        if opts.SetLabelFormatter and MinimalSliderWithSteppersMixin then
            opts:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, function(v) return tostring(math.floor(v + 0.5)) end)
        end
        Settings.CreateSlider(category, setting, opts, tip)
    end
    local guide = Settings.RegisterProxySetting(category, "IDIOTLEVELING_GUIDE", BOOL, "Leveling Guide", true, ns.Guide.On, ns.Guide.Set)
    Settings.CreateCheckbox(category, guide, "Where to quest next, the next stop on your screen, and talents and spells for your class. Open it with /ilevel guide.")
    Check("questIcons", "Quest Icons on Nameplates",
        "A small icon on mobs your quests still need, for the kill or for something they drop. It goes away once that part of the quest is done. Questie's nameplate icon is hidden while this one shows. Needs enemy nameplates (V), and doesn't work inside instances.")
    Slider("questIconSize", "Quest Icon Size", "The game's skull and cross marks are 22.", 8, 32, 1)
    if Settings.CreateDropdown and Settings.CreateControlTextContainer then
        local setting = Settings.RegisterProxySetting(category, "IDIOTLEVELING_HIDEBARS", VT.String or "string", "Nameplate Bars", ns.MARKS.hideBars,
            function() return s.hideBars end, function(v) ns.Plates.SetBars(v) end)
        Settings.CreateDropdown(category, setting, function()
            local c = Settings.CreateControlTextContainer()
            c:Add("show", "Always Show")
            c:Add("crowd", "Hide in Crowds")
            c:Add("always", "Always Hide")
            return c:GetData()
        end, "Hide mobs' health bars and names so they don't block the view; quest icons stay. Your target, mobs fighting you, players and raid marks always show, and nothing is hidden inside instances. /ilevel bars switches it.")
    end
    Slider("crowdSize", "Mobs in a Crowd", "For Hide in Crowds: hide the bars when at least this many mobs' nameplates are in view.", 3, 20, 1)
    Settings.RegisterAddOnCategory(category)
    ns.category = category
end

function ns.InitOptions()
    local ok, err = pcall(Register)
    if not ok then ns.Print("settings panel unavailable (" .. tostring(err) .. "); use /ilevel bars.") end
end

function ns.OpenOptions()
    local c = ns.category
    if c and Settings.OpenToCategory then pcall(Settings.OpenToCategory, c.GetID and c:GetID() or c.ID) end
end
