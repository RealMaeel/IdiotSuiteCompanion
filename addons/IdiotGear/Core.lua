-- Idiot Gear: saves your class, level, talents and equipped gear (out of combat) so the
-- Idiot Suite Companion can sim stat weights for exactly your character, then shows them in Pawn.
local addonName, ns = ...

local SLOTS = { -- the sim's slot order
    INVSLOT_HEAD, INVSLOT_NECK, INVSLOT_SHOULDER, INVSLOT_BACK, INVSLOT_CHEST, INVSLOT_WRIST,
    INVSLOT_HAND, INVSLOT_WAIST, INVSLOT_LEGS, INVSLOT_FEET, INVSLOT_FINGER1, INVSLOT_FINGER2,
    INVSLOT_TRINKET1, INVSLOT_TRINKET2, INVSLOT_MAINHAND, INVSLOT_OFFHAND, INVSLOT_RANGED,
}

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33cc99Idiot Gear:|r " .. tostring(msg))
end
ns.Print = Print

function ns.CharKey()
    return (UnitName("player"))
end

local function ItemSpec(slot)
    local link = GetInventoryItemLink("player", slot)
    if not link then return false end
    local itemString = link:match("item:[%-%d:]*")
    if not itemString then return false end
    local _, id, enchant, _, _, _, _, suffix = strsplit(":", itemString)
    local spec = { id = tonumber(id) }
    if tonumber(enchant) and tonumber(enchant) ~= 0 then spec.enchant = tonumber(enchant) end
    if tonumber(suffix) and tonumber(suffix) ~= 0 then spec.random_suffix = tonumber(suffix) end
    if not spec.id then return false end
    spec.name = link:match("%[(.-)%]") -- the sim's item list doesn't know every item by name
    return spec
end

-- The tree with the most points decides the spec, the same way WowSimsExporter does it.
local function MainTree()
    local counts = ns.CountForeverPointsPerTree and ns.CountForeverPointsPerTree() or { 0, 0, 0 }
    local best, idx = -1, 0
    for i = 1, 3 do
        if (counts[i] or 0) > best then best, idx = counts[i] or 0, i end
    end
    return idx, counts
end

-- Your professions as skill line numbers (165 = Leatherworking, ...), or nil if the game doesn't say. The companion
-- uses them to leave out crafted gear only the crafter can wear.
local function Professions()
    if not GetProfessions or not GetProfessionInfo then return nil end
    local out = {}
    for _, index in pairs({ GetProfessions() }) do
        local line = select(7, GetProfessionInfo(index))
        if type(line) == "number" then out[#out + 1] = line end
    end
    return out
end

-- Returns true if it saved. An empty read never replaces a good snapshot: at logout (and for a moment
-- after login) WoW reports no gear and no talents, so those reads are skipped and retried.
function ns.Snapshot(reason)
    if InCombatLockdown() then
        ns.pending = true -- stats can be secret in combat; try again when it ends
        return false
    end
    ns.pending = nil
    local gear, items = {}, 0
    for i, slot in ipairs(SLOTS) do
        gear[i] = ItemSpec(slot)
        if gear[i] then items = items + 1 end
    end
    if items == 0 then return false end
    local tree, counts = MainTree()
    local talents = ns.CreateForeverTalentString and ns.CreateForeverTalentString() or ""
    local level = UnitLevel("player")
    local old = IdiotCheckGearDB.chars[ns.CharKey()]
    if talents == "" and level >= 10 and old and old.talents and old.talents ~= "" and old.level == level then
        talents, tree, counts = old.talents, old.tree, old.points -- talents not loaded yet: keep the last good read
    end
    local _, classToken = UnitClass("player")
    local _, raceToken = UnitRace("player")
    local okProf, professions = pcall(Professions)
    IdiotCheckGearDB.chars[ns.CharKey()] = {
        name = UnitName("player"),
        class = classToken,
        race = raceToken,
        level = level,
        talents = talents,
        tree = tree,
        points = counts,
        gear = gear,
        professions = okProf and professions or nil,
        time = time(),
        reason = reason,
    }
    return true
end

local timer
local function SnapshotSoon(reason, delay, tries)
    if timer then timer:Cancel() end
    tries = tries or 5
    timer = C_Timer.NewTimer(delay or 1, function()
        timer = nil
        if not ns.Snapshot(reason) and not ns.pending and tries > 1 then
            SnapshotSoon(reason, 3, tries - 1) -- gear not loaded yet: try again shortly
        end
    end)
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        IdiotCheckGearDB = IdiotCheckGearDB or {}
        ns.TakeSynced(IdiotCheckGearDB, IdiotGear_Synced)
        IdiotCheckGearDB.chars = IdiotCheckGearDB.chars or {}
        IdiotCheckGearDB.pawnShown = IdiotCheckGearDB.pawnShown or {}
        for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
                              "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
                              "ACTIVE_COMBAT_CONFIG_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT" }) do
            pcall(self.RegisterEvent, self, ev)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if ns.pending then SnapshotSoon("after combat") end
    elseif event == "PLAYER_LOGOUT" then
        if not InCombatLockdown() then ns.Snapshot("logout") end -- skipped if WoW already unloaded the gear
    elseif event == "PLAYER_ENTERING_WORLD" then
        SnapshotSoon(event, 3)
    else
        SnapshotSoon(event)
    end
    if event == "PLAYER_ENTERING_WORLD" and ns.OnEnteringWorld then ns.OnEnteringWorld() end
end)

-- /igear: what the addon has saved and which weights are loaded; /igear next: what to get next
SLASH_IDIOTCHECKGEAR1, SLASH_IDIOTCHECKGEAR2 = "/igear", "/icgear"
SlashCmdList.IDIOTCHECKGEAR = function(msg)
    msg = strlower(strtrim(msg or ""))
    if msg == "options" or msg == "config" then
        if ns.OpenOptions then ns.OpenOptions() end
        return
    end
    if msg == "next" then
        ns.PrintPicks()
        return
    end
    if msg == "sets" then
        IdiotCheckGearDB.setBonuses = IdiotCheckGearDB.setBonuses == false
        if ns.SetBonusGearChanged then ns.SetBonusGearChanged() end
        Print("Set bonuses in item tooltips and the Idiot Gear score: " .. (IdiotCheckGearDB.setBonuses and "on" or "off") .. ".")
        return
    end
    if msg == "save" then
        local ok = ns.Snapshot("manual")
        Print(ns.pending and "In combat: will save when combat ends."
            or ok and "Saved your gear and talents for the companion."
            or "Couldn't read your gear yet. Try again in a moment.")
        return
    end
    local snap = IdiotCheckGearDB.chars[ns.CharKey()]
    if snap then
        local n = 0
        for _, g in ipairs(snap.gear or {}) do if g then n = n + 1 end end
        Print(("Saved: level %d %s, talents %s, %d items (%s)."):format(snap.level or 0, snap.class or "?",
            snap.talents ~= "" and snap.talents or "none", n, date("%b %d %H:%M", snap.time or 0)))
    else
        Print("Nothing saved yet. Type /igear save.")
    end
    local w = IdiotCheckGear_Weights and IdiotCheckGear_Weights.chars and IdiotCheckGear_Weights.chars[ns.CharKey()]
    if w then
        Print(("Weights simmed %s for %s: see the \"Idiot Gear\" scale in Pawn."):format(w.generated or "?", w.specName or "your spec"))
        if w.note then Print(w.note) end
    else
        Print("No simmed weights yet. Log out so the companion can sim your gear, then log back in.")
    end
end
