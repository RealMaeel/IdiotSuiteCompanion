-- Idiot Leveling: which quest items can you buy or gather before you go to a zone, and which mobs do your quests
-- still need (Plates.lua)?
-- Quest and item facts are read from the player's own QuestieDB addon (nothing is copied from it), and the game
-- itself says which items can be traded and how many a quest wants.
local ADDON, ns = ...

ns.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
ns.CONTRACT = 8          -- the QuestieDB contract this was written against

local DEFAULTS = { ahead = 5, instantOnly = true, chains = true, hideCollected = false, skipVendor = true }

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33cc99Idiot Leveling:|r " .. msg)
end

-- The quest database, or nil and why not
function ns.Library()
    if ns.lib then return ns.lib end
    if not GetLibQuestieDB then return nil, "missing" end
    local ok, lib = pcall(GetLibQuestieDB, ns.CONTRACT, ADDON)
    if not ok or not lib then return nil, "old" end
    ns.lib = lib
    return lib
end

---------------------------------------------------------------- helpers for Plates.lua
-- In combat the game keeps many values "secret": addons may not look at them.
local issecret = issecretvalue or function() return false end
ns.issecret = issecret

function ns.Plain(v)
    if v == nil or issecret(v) then return nil end
    return v
end

-- call fn(...) and return its first result only if it's readable
function ns.Read(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or issecret(v) then return nil end
    return v
end

-- "Creature-0-1234-48-567-3632-0000ABCDEF" -> 3632  (also Vehicle-)
function ns.NpcIdFromGUID(guid)
    if type(guid) ~= "string" or issecret(guid) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
    return nil
end

local ev, handlers = CreateFrame("Frame"), {}
function ns.On(event, fn)
    if not handlers[event] then
        if not pcall(ev.RegisterEvent, ev, event) then return false end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end
ev:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok and not ns.errShown then ns.errShown = true; ns.Print("error: " .. tostring(err)) end
    end
end)
ns.MarkEvents = ev

-- one picture per kind of work, the same on nameplates and in the guide. No "!" or "?": those are the game's quest givers.
ns.SIGNS = {
    kill = "Interface\\Icons\\Ability_DualWield",
    loot = "Interface\\Icons\\INV_Misc_Bag_10",
    escort = "Interface\\Icons\\INV_Shield_06",
    gather = "Interface\\Icons\\INV_Box_01",          -- pick up from the ground or an object
    use = "Interface\\Icons\\INV_Misc_Gear_01",
    go = "Interface\\Icons\\Ability_Tracking",       -- a place to go to
}

ns.MARKS = {
    questIcons = true,     -- a small icon on the nameplates of mobs your quests still need
    questIconSize = 20,    -- the game's own raid marks are 22
    hideBars = "combat",   -- nameplate bars: "combat" (only on mobs you fight, names stay), "crowd" (hide in a crowd), "always" (hide) or "show"
    crowdSize = 6,         -- this many mobs in view is a crowd
}

ns.On("PLAYER_LOGIN", function()
    local marks = IdiotPrepDB.marks
    if not marks then
        marks = {}
        -- these were part of Mob Stats before: take over what was chosen there
        local old = type(IdiotCheckMobStatsDB) == "table" and IdiotCheckMobStatsDB.settings
        if type(old) == "table" then
            for _, k in ipairs({ "questIcons", "questIconSize", "hideBars", "crowdSize", "lastHide" }) do marks[k] = old[k] end
            if old.enabled == false then marks.questIcons, marks.hideBars = false, "show" end
        end
        IdiotPrepDB.marks = marks
    end
    -- hiding was off at first and the icon small (14), saved like choices: who left them alone gets the new start, once
    if not marks.barsAsked then
        marks.barsAsked = true
        if marks.questIconSize == 14 then marks.questIconSize = nil end
        if marks.hideBars == "show" and not marks.lastHide and marks.questIcons ~= false then marks.hideBars = nil end
    end
    -- "only in combat" came later than "crowd", and keeps mobs' bars away in a crowd as well: moves over, once
    if marks.barsAsked ~= "combat" then
        marks.barsAsked = "combat"
        if marks.hideBars == "crowd" then marks.hideBars, marks.lastHide = "combat", "combat" end
    end
    for k, v in pairs(ns.MARKS) do if marks[k] == nil then marks[k] = v end end
    ns.Plates.Init()
    ns.InitOptions()
end)

ns.listeners = {}
function ns.OnUpdate(fn) ns.listeners[#ns.listeners + 1] = fn end
function ns.Notify()
    for _, fn in ipairs(ns.listeners) do fn() end
end

-- many item and quest answers arrive one by one: redraw once for a bunch of them
function ns.NotifySoon()
    if ns.notifyQueued then return end
    ns.notifyQueued = true
    C_Timer.After(0.3, function()
        ns.notifyQueued = false
        ns.Notify()
    end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, a, b)
    if event == "ADDON_LOADED" then
        if a ~= ADDON then return end
        IdiotPrepDB = IdiotPrepDB or {}
        if ns.Learn then ns.Learn.Tidy(IdiotPrepDB) end
        ns.TakeSynced(IdiotPrepDB, IdiotLeveling_Synced)
        if ns.Learn then ns.Learn.Tidy(IdiotPrepDB) end
        for k, v in pairs(DEFAULTS) do
            if IdiotPrepDB[k] == nil then IdiotPrepDB[k] = v end
        end
        IdiotPrepDB.off = IdiotPrepDB.off or {}      -- quests the player unticked: [questID] = true
        for _, e in ipairs({ "ITEM_DATA_LOAD_RESULT", "QUEST_DATA_LOAD_RESULT", "BAG_UPDATE_DELAYED",
                             "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED" }) do
            pcall(f.RegisterEvent, f, e)
        end
    elseif event == "ITEM_DATA_LOAD_RESULT" then
        ns.ItemLoaded(a, b)
    elseif event == "QUEST_DATA_LOAD_RESULT" then
        ns.QuestLoaded(a, b)
    elseif event == "BAG_UPDATE_DELAYED" then
        if ns.scanned then ns.NotifySoon() end
    else
        -- level or quest log changed: what fits has to be worked out again
        ns.stale = true
        if ns.scanned then ns.NotifySoon() end
    end
end)
