-- Idiot Combat - Range: slash commands
local ns = select(2, ...).Range

local function Help()
    ns.Print("v" .. ns.version .. " commands:")
    print("  /icrange                 - open the settings window")
    print("  /icrange test            - preview the reach bars and reminders for 12 seconds")
    print("  /icrange move | lock     - unlock / lock the frames for dragging")
    print("  /icrange check           - what this client lets the addon read (copyable window)")
    print("  /icrange reset           - reset positions")
    print("  /icrange width N         - width of the reach bars")
    print("  /icrange reach on|off|bars|icons|list|auto|add <spell>|remove <spell>|height N|size N")
    print("  /icrange tint on|off|alpha 0-1|size N  (screen-edge tint)")
    print("  /icrange remind on|off|missing")
end

-- A window with the report as plain text: click in it, Ctrl+A, Ctrl+C to copy
local reportFrame
function ns.ShowReport(lines)
    if not reportFrame then
        local f = CreateFrame("Frame", "IdiotCheckRangeReport", UIParent, "BackdropTemplate")
        f:SetSize(620, 420); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
        f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
        if f.SetBackdrop then
            f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                            edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
            f:SetBackdropColor(0.05, 0.06, 0.09, 0.95); f:SetBackdropBorderColor(0.6, 0.5, 0.25, 1)
        end
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Idiot Combat - Range report: click the text, Ctrl+A, Ctrl+C")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        local ok, sf = pcall(CreateFrame, "ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        if not ok then sf = CreateFrame("ScrollFrame", nil, f) end
        sf:SetPoint("TOPLEFT", 12, -32); sf:SetPoint("BOTTOMRIGHT", -30, 12)
        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true); eb:SetAutoFocus(false); eb:SetFontObject(ChatFontNormal)
        eb:SetWidth(570)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        sf:SetScrollChild(eb)
        f.eb = eb
        tinsert(UISpecialFrames, "IdiotCheckRangeReport")
        reportFrame = f
    end
    local plain = {}
    for _, l in ipairs(lines) do
        l = l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")   -- strip colour codes for copying
        plain[#plain + 1] = l
    end
    reportFrame.eb:SetText(table.concat(plain, "\n"))
    reportFrame:Show()
    reportFrame.eb:SetFocus()
    reportFrame.eb:HighlightText()
    ns.Print("report opened (" .. #lines .. " lines). Ctrl+C copies it.")
end

local function YesNo(v) return v and "|cff63ff63yes|r" or "|cffff6060no|r" end

local function Check()
    local out = {}
    local function line(s) out[#out + 1] = s end
    line("Idiot Combat - Range " .. ns.version .. " client check" .. (InCombatLockdown() and " (in combat)" or " (out of combat)"))
    local function Part(label, fn)
        local ok, err = pcall(fn)
        if not ok then line("  " .. label .. " failed: " .. tostring(err)) end
    end
    Part("client", function()
        line("  Interface: " .. tostring(select(4, GetBuildInfo())) .. "   in combat: " .. YesNo(InCombatLockdown()))
        line("  Auras hidden right now: " .. YesNo(ns.AurasSecret()) .. "  (run this again in combat)")
        line("  Settings saved last session: " .. YesNo(ns.loadedSaved))
        line("  Class: " .. tostring(ns.class))
    end)
    Part("reach", function()
        line("  Range check: " .. ns.modules.range:ProbeSecret() .. "  (have a target)")
        line("  Reach spells ([x] = tracked):")
        for _, l in ipairs(ns.modules.range:List()) do line("    " .. l) end
    end)
    Part("reminders", function()
        local M = ns.modules.reminders
        if M.Missing then
            local miss = M:Missing()
            if not miss then line("  Buff reminders: buffs can't be read right now (in combat?)") return end
            local names = {}
            for _, m in ipairs(miss) do names[#names + 1] = m.text end
            line("  Buff reminders now: " .. (#names > 0 and table.concat(names, ", ") or "nothing missing"))
        end
    end)
    if ns.stats.errors > 0 then line("  Errors caught: " .. ns.stats.errors) end
    ns.ShowReport(out)
end

local TESTABLE = { "range", "reminders" }
local testTimer
local function Test()
    if testTimer then testTimer:Cancel() end
    for _, k in ipairs(TESTABLE) do ns.modules[k]:Test(true) end
    ns.Print("test mode for 12 seconds")
    testTimer = C_Timer.NewTimer(12, function()
        for _, k in ipairs(TESTABLE) do ns.modules[k]:Test(false) end
        testTimer = nil
    end)
end

local function RefreshAll()
    for _, mod in pairs(ns.modules) do if mod.Refresh then mod:Refresh() end end
end

SLASH_IDIOTCHECKRANGE1 = "/icrange"
SLASH_IDIOTCHECKRANGE2 = "/rcheck"
SlashCmdList.IDIOTCHECKRANGE = function(msg)
    if not ns.db then return end
    local args = {}
    for w in (msg or ""):gmatch("%S+") do args[#args + 1] = w end
    local cmd = (args[1] or ""):lower()
    local sub = (args[2] or ""):lower()
    local num = tonumber(args[3] or args[2] or "")
    local rest = table.concat(args, " ", 3)
    local db = ns.db

    if cmd == "" or cmd == "options" or cmd == "config" or cmd == "settings" then ns.modules.options:Open()
    elseif cmd == "help" then Help()
    elseif cmd == "test" then Test()
    elseif cmd == "move" or cmd == "unlock" then ns.SetLocked(false); ns.Print("unlocked: drag the frames, then /icrange lock")
    elseif cmd == "lock" then ns.SetLocked(true); ns.Print("locked")
    elseif cmd == "check" or cmd == "status" then Check()
    elseif cmd == "reset" then wipe(db.pos); for k in pairs(ns.movers) do ns.ApplyPos(k) end; ns.Print("positions reset")
    elseif cmd == "width" and num then db.plate.width = num; RefreshAll()

    elseif cmd == "reach" then
        local R = ns.modules.range
        if sub == "on" or sub == "off" then db.range.enabled = (sub == "on")
        elseif sub == "size" and num then db.range.iconSize = num
        elseif sub == "height" and num then db.range.rowHeight = num
        elseif sub == "bars" or sub == "icons" then db.range.style = sub
        elseif sub == "list" then
            ns.Print("reach spells ([x] = tracked):")
            for _, l in ipairs(R:List()) do print("  " .. l) end
        elseif sub == "add" and rest ~= "" then R:SetTracked(rest, true); ns.Print("tracking " .. rest)
        elseif sub == "remove" and rest ~= "" then R:SetTracked(rest, false); ns.Print("stopped tracking " .. rest)
        elseif sub == "auto" then R:ResetAuto(); ns.Print("reach bars back to automatic picks")
        else Help() end
        RefreshAll()

    elseif cmd == "tint" then
        if sub == "on" or sub == "off" then db.range.mode = (sub == "on") and "edges" or "off"
        elseif sub == "alpha" and num then db.range.alpha = math.max(0, math.min(1, num))
        elseif sub == "size" and num then db.range.thickness = num
        else Help() end
        RefreshAll()

    elseif cmd == "remind" then
        if sub == "on" or sub == "off" then db.reminders.enabled = (sub == "on")
        elseif sub == "missing" then Check()
        else Help() end
        RefreshAll()
    else
        Help()
    end
end
