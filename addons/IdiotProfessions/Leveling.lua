-- What your other characters hold that your professions' leveling route still needs. The route comes from the player's
-- own ItemTree addon, through its public API (nothing is copied from it); it doesn't count other characters itself.
local _, ns = ...

local VERSION = 1        -- the ItemTree API this was written against
local listening

local function Api()
    local api = rawget(_G, "ItemTreeAPI")
    if type(api) ~= "table" or api.version ~= VERSION or type(api.GetItemFacts) ~= "function" then return nil end
    if not listening then
        listening = true
        -- only while the list is open: these also run for things that have nothing to do with it
        local function Changed() if ns.leveling and ns.win and ns.win:IsShown() then ns.NotifySoon() end end
        if api.RegisterReadyCallback then api.RegisterReadyCallback(Changed) end
        if api.RegisterChangeCallback then api.RegisterChangeCallback(Changed) end
    end
    return api
end

-- In your bags, bank and, where ItemTree has seen it, mailbox
local function Held(api, item)
    if api.GetHeldCounts then
        local bags, bank, mail = api.GetHeldCounts(item)
        if bags then return bags + (bank or 0) + (mail or 0) end
    end
    local bags, bank = ns.Mine(item)
    return bags + bank
end

-- { { id, name, total, who, need, profession }, ... } by name, need being what you're short of (nil if the route
-- doesn't say how many). nil and why if there is no route to go by.
function ns.ForLeveling(text)
    local api = Api()
    if not api then return nil, "This needs the ItemTree addon, which works out the leveling route." end
    if not api.IsReady() and not api.RequestData() then return nil, "ItemTree is still loading its data." end
    text = text:lower():match("^%s*(.-)%s*$")
    local ids, out, asked, route = {}, {}, false, false
    local mine, realm, faction = UnitGUID("player"), GetRealmName(), (UnitFactionGroup("player"))
    for guid, c in pairs(IdiotStashDB.chars) do
        if guid ~= mine and c.realm == realm and c.faction == faction then
            for id in pairs(c.bags) do ids[id] = true end
            for id in pairs(c.bank or {}) do ids[id] = true end
        end
    end
    for id in pairs(ids) do
        local facts = api.GetItemFacts(id)
        local r = facts and facts.route
        asked, route = asked or facts ~= nil, route or r ~= nil
        local short = r and r.need and r.need - Held(api, id)
        if r and r.needed and (not short or short > 0) then
            local name = ns.ItemName(id)
            if name:lower():find(text, 1, true) then
                local who, total = {}, 0
                for _, c in ipairs(ns.Others(id)) do
                    who[#who + 1], total = c.name .. " " .. c.total, total + c.total
                end
                out[#out + 1] = { id = id, name = name, total = total, who = table.concat(who, ", "),
                                  need = short and math.ceil(short), profession = r.profession }
            end
        end
    end
    if asked and not route then return nil, "Turn on the Professions tab in ItemTree's settings to use this." end
    table.sort(out, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return out
end
