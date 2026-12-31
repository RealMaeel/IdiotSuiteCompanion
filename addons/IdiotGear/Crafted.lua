-- Answers Idiot Professions, which knows the recipes: is this item better than what you wear? It asks through
-- IdiotSuiteButton.upgrades, so either addon works without the other.
local _, ns = ...
local B = ns.Bags

local known, upTo = {}, nil     -- [itemID] = the answer, up to this level

local U = { listeners = {} }

-- "off", "pawn" (it's missing), "wait" (not ready yet), or "on"
function U.State()
    if not IdiotCheckGearDB or IdiotCheckGearDB.crafted == false then return "off" end
    if not PawnGetItemData then return "pawn" end
    return PawnIsReady and PawnIsReady() and B.Ready() and "on" or "wait"
end

-- What B.Versus says, remembered until your gear, level or Pawn's scales change
function U.For(item, most)
    if most ~= upTo then wipe(known); upTo = most end
    if known[item] == nil then known[item] = B.Versus(item, most) end
    return known[item]
end

function ns.CraftedChanged()
    wipe(known)
    for _, fn in ipairs(U.listeners) do pcall(fn) end
end
hooksecurefunc(B, "Reset", ns.CraftedChanged)

if IdiotSuiteButton then IdiotSuiteButton.upgrades = U end
