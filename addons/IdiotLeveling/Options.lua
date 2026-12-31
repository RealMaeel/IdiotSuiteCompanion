-- Options > AddOns > Idiot Leveling: quest icons and nameplate bars. The shopping list has its own ticks in the window.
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
    Check("questIcons", "Quest Icons on Nameplates",
        "A small sign on mobs your quests still need: crossed swords for a kill, a bag for something they drop. It goes away once that part of the quest is done. Questie's nameplate icon is hidden while this one shows. A character you escort gets a shield; friendly NPC nameplates are on for as long as that takes. Nameplates are shown from as far away as the game allows while this is on. Needs enemy nameplates (V), and doesn't work inside instances.")
    Slider("questIconSize", "Quest Icon Size", "The game's skull and cross marks are 22.", 8, 32, 1)
    if Settings.CreateDropdown and Settings.CreateControlTextContainer then
        local setting = Settings.RegisterProxySetting(category, "IDIOTLEVELING_HIDEBARS", VT.String or "string", "Nameplate Bars", ns.MARKS.hideBars,
            function() return s.hideBars end, function(v) ns.Plates.SetBars(v) end)
        Settings.CreateDropdown(category, setting, function()
            local c = Settings.CreateControlTextContainer()
            c:Add("combat", "Only in Combat")
            c:Add("crowd", "Hide in Crowds")
            c:Add("always", "Always Hide")
            c:Add("show", "Always Show")
            return c:GetData()
        end, "Keeps mobs' health bars from blocking the view; quest icons stay. Only in Combat shows a health bar once you fight that mob, and names stay. The two ways of hiding take the names away too. Your target, mobs fighting you, players and raid marks always show, and nothing is hidden inside instances. /ilevel bars switches it.")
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
