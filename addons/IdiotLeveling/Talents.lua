-- Leveling guide: the talents this character has, and which to take next. The trees come from TalentTrees.lua, the
-- order from Classes.lua, and what is already learned from the game.
local _, ns = ...
local T = {}
ns.Talents = T
T.FIRST = 10             -- the level that gives the first point

-- { [definition ID] = rank }, or nil while the game can't say
function T.Ranks()
    if not (C_Traits and C_Traits.GetConfigInfo) then return nil end
    local config = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
    if not config and C_SpecializationInfo and C_SpecializationInfo.GetCombatConfigIDForSpecGroup then
        config = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(
            C_SpecializationInfo.GetActiveSpecGroup and C_SpecializationInfo.GetActiveSpecGroup() or 1)
    end
    local info = config and C_Traits.GetConfigInfo(config)
    if not info or not info.treeIDs then return nil end
    local ranks = {}
    for _, tree in ipairs(info.treeIDs) do
        for _, id in ipairs(C_Traits.GetTreeNodes(tree)) do
            local node = C_Traits.GetNodeInfo(config, id)
            local rank = node and (node.currentRank or node.ranksPurchased) or 0
            local entry = rank > 0 and node.activeEntry and C_Traits.GetEntryInfo(config, node.activeEntry.entryID)
            if entry and entry.definitionID then ranks[entry.definitionID] = rank end
        end
    end
    return ranks
end

-- points per tree: { 5, 0, 12 }
function T.Points(class, ranks)
    local out = { 0, 0, 0 }
    for i, tree in ipairs(ns.TREES[class] or {}) do
        for _, t in ipairs(tree) do out[i] = out[i] + (ranks and ranks[t[1]] or 0) end
    end
    return out
end

-- the tree with the most points, 0 without any
function ns.TalentTree()
    local _, class = UnitClass("player")
    local ok, ranks = pcall(T.Ranks)
    local most, tree = 0, 0
    for i, n in ipairs(T.Points(class, ok and ranks or nil)) do if n > most then most, tree = n, i end end
    return tree
end

function T.Find(class, tree, name)
    for i, t in ipairs(ns.TREES[class][tree]) do if t[6] == name then return t, i end end
end

-- The points still to take, in order: { { talent, tree, rank (after taking it), level } }. A point spent somewhere
-- else is counted, so the list stays right for a character that did it differently.
function T.Next(class, order, ranks, count)
    local spent, have, out = 0, {}, {}
    for _, n in ipairs(T.Points(class, ranks)) do spent = spent + n end
    for _, step in ipairs(order) do
        local tree, name, points = step[1], step[2], step[3]
        local t = T.Find(class, tree, name)
        have[t] = have[t] or { rank = ranks[t[1]] or 0, planned = 0 }
        for _ = 1, points do
            have[t].planned = have[t].planned + 1
            if have[t].planned > have[t].rank then
                spent = spent + 1
                out[#out + 1] = { talent = t, tree = tree, name = name, rank = have[t].planned, level = T.FIRST - 1 + spent }
                if count and #out >= count then return out end
            end
        end
    end
    return out
end
