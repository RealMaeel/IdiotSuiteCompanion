-- Idiot Prep: which quest items can you buy or gather before you go to a zone?
-- Quest and item facts are read from the player's own QuestieDB addon (nothing is copied from it), and the game
-- itself says which items can be traded and how many a quest wants.
local ADDON, ns = ...

ns.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
ns.CONTRACT = 8          -- the QuestieDB contract this was written against

local DEFAULTS = { ahead = 5, instantOnly = true, chains = true, hideCollected = false, skipVendor = true }

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33cc99Idiot Prep:|r " .. msg)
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
