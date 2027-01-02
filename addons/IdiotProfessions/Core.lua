-- Idiot Professions: what each of your characters carries and has in the bank, so you can find it again.
-- Bags are saved as they change, the bank whenever you open it. Only things that can be mailed are kept: nothing
-- soulbound. Forever only allows mail between characters of the same realm and faction, so only those are shown.
--
-- IdiotStashDB.chars[GUID] = { name, realm, faction, seen = time, bags = { [itemID] = count },
--                              bank = { [itemID] = count } or nil if never opened, bankSeen = time,
--                              mail = see Mail.lua, own = see Plan.lua, leveling = see Needs.lua }
local ADDON, ns = ...

ns.version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version") or "?"
local issecret = issecretvalue or function() return false end
ns.issecret = issecret

local DEFAULTS = { tooltip = true, vendors = true, panel = true }

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33cc99Idiot Professions:|r " .. msg)
end

ns.listeners = {}
function ns.OnUpdate(fn) ns.listeners[#ns.listeners + 1] = fn end
function ns.NotifySoon()
    if ns.notifyQueued then return end
    ns.notifyQueued = true
    C_Timer.After(0.2, function()
        ns.notifyQueued = false
        for _, fn in ipairs(ns.listeners) do fn() end
    end)
end

---------------------------------------------------------------------------------------------- recording

-- Adds up what can be mailed in these bags. nil if the game won't say right now, or hasn't loaded one of them yet
-- (mustHave: every one of them has room, so none may look missing).
local function Count(bags, mustHave)
    local have = {}
    for _, bag in ipairs(bags) do
        local slots = C_Container.GetContainerNumSlots(bag)
        if issecret(slots) or (mustHave and (slots or 0) == 0) then return nil end
        for slot = 1, slots or 0 do
            local it = C_Container.GetContainerItemInfo(bag, slot)
            if issecret(it) then return nil end
            if it then
                local id, n, bound = it.itemID, it.stackCount, it.isBound
                if issecret(id) or issecret(n) or issecret(bound) then return nil end
                if id and not bound then
                    have[id] = (have[id] or 0) + (n or 1)
                    if it.itemName and not issecret(it.itemName) then IdiotStashDB.names[id] = it.itemName end
                end
            end
        end
    end
    return have
end

-- The character being played. Forever gives the last name where other clients give the realm.
local function Me()
    local guid = UnitGUID("player")
    if not guid or issecret(guid) then return nil end
    local me = IdiotStashDB.chars[guid]
    if not me then
        me = { bags = {} }
        IdiotStashDB.chars[guid] = me
    end
    local first, last = UnitName("player")
    if first and not issecret(first) and not issecret(last) then
        me.name = last and last ~= "" and not first:find("[%s%-]") and first .. " " .. last or first
    end
    me.realm, me.faction = GetRealmName(), (UnitFactionGroup("player"))
    return me, guid
end

function ns.RecordBags()
    local me = Me()
    if not me then return end
    local bags = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0) do bags[#bags + 1] = bag end
    local have = Count(bags)
    if have then me.bags, me.seen = have, time() end
end

function ns.RecordBank()
    if not ns.bankOpen or not (C_Bank and C_Bank.FetchPurchasedBankTabIDs) then return end
    local me = Me()
    local tabs = C_Bank.FetchPurchasedBankTabIDs(Enum.BankType.Character)
    if not me or not tabs or #tabs == 0 then return end
    -- the bags in bank slots 2 and up may be missing, the first tab never is
    local have = Count({ tabs[1] }, true) and Count(tabs)
    if have then me.bank, me.bankSeen = have, time() end
end

---------------------------------------------------------------------------------------------- finding

-- Your other characters that could mail this, most first: { { name, bags, bank, mail, total, seen }, ... }
function ns.Others(item)
    local mine, out = UnitGUID("player"), {}
    local realm, faction = GetRealmName(), (UnitFactionGroup("player"))
    for guid, c in pairs(IdiotStashDB.chars) do
        if guid ~= mine and c.realm == realm and c.faction == faction then
            local bags, bank = c.bags[item] or 0, c.bank and c.bank[item] or 0
            local mail = c.mail and c.mail[item] or 0
            if bags + bank + mail > 0 then
                -- the older of the two, as far as they count
                local seen = bags > 0 and c.seen or c.bankSeen
                if bank > 0 and (c.bankSeen or 0) < (seen or 0) then seen = c.bankSeen end
                out[#out + 1] = { name = c.name or "?", bags = bags, bank = bank, mail = mail,
                                  total = bags + bank + mail, seen = seen }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.name < b.name
    end)
    return out
end

-- What you hold yourself: bags, bank
function ns.Mine(item)
    local bags = C_Item.GetItemCount(item) or 0
    return bags, math.max((C_Item.GetItemCount(item, true) or 0) - bags, 0)
end

-- " (3 days ago)" once it's old enough to have changed, else ""
function ns.Ago(when)
    local days = when and math.floor((time() - when) / 86400) or 0
    if days < 1 then return "" end
    return days == 1 and " (yesterday)" or (" (%d days ago)"):format(days)
end

-- "12 in bags, 8 in bank"
function ns.Split(c)
    local out = {}
    for _, place in ipairs({ "bags", "bank", "mail" }) do
        if (c[place] or 0) > 0 then out[#out + 1] = c[place] .. " in " .. place end
    end
    return table.concat(out, ", ")
end

local asked = {}
function ns.ItemName(item)
    local name = C_Item.GetItemNameByID(item) or IdiotStashDB.names[item]
    if not name and not asked[item] then
        asked[item] = true                                -- once: an unknown item would be asked for forever
        C_Item.RequestLoadItemDataByID(item)
    end
    return name or ("Item " .. item)
end

---------------------------------------------------------------------------------------------- tooltips

function ns.AddTooltip(tooltip, data)
    if not (IdiotStashDB and (tooltip == GameTooltip or tooltip == ItemRefTooltip)) then return end
    local item = data and data.id
    if not item or issecret(item) then return end
    if IdiotStashDB.tooltip then
        for _, c in ipairs(ns.Others(item)) do
            tooltip:AddDoubleLine(c.name, ns.Split(c) .. ns.Ago(c.seen), 0.2, 0.8, 0.6, 1, 1, 1)
        end
    end
    -- at a vendor you already know where to buy
    if IdiotStashDB.vendors and not ns.listingVendors and not (MerchantFrame and MerchantFrame:IsShown()) then
        local text = ns.VendorText(ns.Sellers(item))
        if text then tooltip:AddLine("Sold by " .. text, 0.6, 0.8, 0.6, true) end
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        pcall(ns.AddTooltip, tooltip, data)
    end)
end

---------------------------------------------------------------------------------------------- events

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, event, a)
    if event == "ADDON_LOADED" then
        if a == "Blizzard_Professions" and IdiotStashDB then ns.HookRecipes() end
        if a ~= ADDON then return end
        IdiotStashDB = IdiotStashDB or {}
        ns.TakeSynced(IdiotStashDB, IdiotProfessions_Synced)
        for k, v in pairs(DEFAULTS) do
            if IdiotStashDB[k] == nil then IdiotStashDB[k] = v end
        end
        IdiotStashDB.chars = IdiotStashDB.chars or {}
        for guid, c in pairs(IdiotStashDB.chars) do        -- one forgotten on another computer can be half gone
            if not (c.name or c.realm) then IdiotStashDB.chars[guid] = nil else c.bags = c.bags or {} end
        end
        IdiotStashDB.plans = IdiotStashDB.plans or {}
        IdiotStashDB.names = IdiotStashDB.names or {}     -- [itemID] = name, so the search needn't ask the game
        for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
                             "PLAYER_REGEN_ENABLED", "SKILL_LINES_CHANGED", "ITEM_DATA_LOAD_RESULT",
                             "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED" }) do
            pcall(f.RegisterEvent, f, e)
        end
        if C_AddOns.IsAddOnLoaded("Blizzard_Professions") then ns.HookRecipes() end
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- bags fill up in the first moments after a login
        C_Timer.After(2, function() ns.ready = true; ns.RecordBags(); ns.NotifySoon() end)
        return
    elseif event == "BANKFRAME_OPENED" then
        ns.bankOpen = true
        ns.RecordBank()
        C_Timer.After(1, ns.RecordBank)                   -- the last items can arrive a moment later
    elseif event == "BANKFRAME_CLOSED" then
        ns.bankOpen = false                               -- too late to read it: what was saved while open stays
    elseif event ~= "ITEM_DATA_LOAD_RESULT" and event ~= "TRADE_SKILL_LIST_UPDATE" and ns.ready then
        ns.RecordBags()
        ns.RecordBank()
    end
    ns.NotifySoon()
end)
