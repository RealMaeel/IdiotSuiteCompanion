-- What to get next: the upgrades the Idiot Suite Companion found and simmed for this character, as a line in item
-- tooltips and as a list in chat (/igear next). The list is in GearWeights.lua, written after you log out.
local _, ns = ...

function ns.MyPicks()
    return IdiotCheckGear_Picks and IdiotCheckGear_Picks[ns.CharKey()]
end

local function Worn(id)
    return C_Item and C_Item.IsEquippedItem and C_Item.IsEquippedItem(id) or false
end

-- step: its place in the companion's path (what to get first, second, ...); extra finds have none
local function Label(p)
    local parts = {}
    if p.gain then parts[#parts + 1] = ("+%.1f DPS for you"):format(p.gain) end
    if p.step then parts[#parts + 1] = "step " .. p.step .. " in /igear next" end
    if p.stage and p.stage ~= "" then parts[#parts + 1] = p.stage .. " pick" end
    return table.concat(parts, ", ")
end

function ns.PickText(itemID)
    for _, p in ipairs(ns.MyPicks() or {}) do
        if p.id == itemID then
            if not p.gain then -- healers and tanks: WoWSims recommends it, but nothing was simmed
                return "Idiot Gear: recommended" .. (p.stage and p.stage ~= "" and " (" .. p.stage .. ")" or "")
            end
            return "Idiot Gear upgrade: " .. Label(p)
        end
    end
end

function ns.PrintPicks()
    local picks = ns.MyPicks()
    if not picks or #picks == 0 then
        ns.Print("No upgrades to show yet. Log out so the companion can check your gear, then log back in.")
        return
    end
    ns.Print("What to get next:")
    local shown, more = 0, 0
    for _, p in ipairs(picks) do
        if not Worn(p.id) then
            if shown < 8 then
                shown = shown + 1
                local label = Label(p)
                DEFAULT_CHAT_FRAME:AddMessage(("  %s: %s%s - %s"):format(p.slot or "?", p.name or "?",
                    label ~= "" and (" (" .. label .. ")") or "", p.from or "?"))
            else
                more = more + 1
            end
        end
    end
    if shown == 0 then DEFAULT_CHAT_FRAME:AddMessage("  You wear all of it. Log out for a fresh check.") end
    if more > 0 then DEFAULT_CHAT_FRAME:AddMessage(("  ...and %d more on the companion's Gear tab."):format(more)) end
end

function ns.AddPickLine(tooltip, data)
    if IdiotCheckGearDB and IdiotCheckGearDB.upgrades == false then return end
    if not tooltip or not tooltip.AddLine then return end
    local id = data and data.id
    if type(id) ~= "number" or (issecretvalue and issecretvalue(id)) then return end
    if Worn(id) then return end
    local text = ns.PickText(id)
    if text then tooltip:AddLine(text, 0.2, 0.8, 0.6) end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        pcall(ns.AddPickLine, tooltip, data)
    end)
end
