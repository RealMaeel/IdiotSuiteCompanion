-- Idiot Combat - Mob Stats: which consumables you carry, and since when. The combat log only shows what you use, so
-- this is how the companion knows about a potion that stayed in your bags. Saved at logout or /reload like all
-- addon data; nothing is shown in game.
--
-- IdiotCheckMobStatsDB.bags[your GUID] is a list of lines, oldest first:
--   "2026-12-29 10:35:40=118:5 1251:12"   everything you carry (item ID:count), once per login or /reload
--   "2026-12-29 10:54:17 118:4 929:0"     only what changed
-- Item 0 is your level, because potions need one and the log doesn't have it.
--   "2026-12-29 12:01:09."                what follows isn't known: logout, /reload, or the game hid the counts
local ns = select(2, ...).MobStats
local B = {}
ns.Bags = B

local KEEP_DAYS, KEEP_LINES = 7, 3000
local CONSUMABLE = 0  -- item class

local function Stamp(ago)
  return date("%Y-%m-%d %H:%M:%S", time() - (ago or 0))
end

-- { [itemID] = count } of the consumables in your bags, or nil if the game won't say right now
function B.Scan()
  local C, info = C_Container, C_Item and C_Item.GetItemInfoInstant
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo and info) then return nil end
  local have = {}
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local slots = C.GetContainerNumSlots(bag)
    if ns.issecret(slots) then return nil end
    for slot = 1, slots or 0 do
      local it = C.GetContainerItemInfo(bag, slot)
      if ns.issecret(it) then return nil end
      if it then
        local id, n = it.itemID, it.stackCount
        if ns.issecret(id) or ns.issecret(n) then return nil end
        if id and select(6, info(id)) == CONSUMABLE then have[id] = (have[id] or 0) + (n or 1) end
      end
    end
  end
  return have
end

local function Line(sep, counts)
  local ids = {}
  for id in pairs(counts) do ids[#ids + 1] = id end
  table.sort(ids)
  for i, id in ipairs(ids) do ids[i] = id .. ":" .. counts[id] end
  return Stamp() .. sep .. table.concat(ids, " ")
end

-- drop lines older than a week, and the oldest ones of a very long list
local function Trim(list)
  local cutoff, first = Stamp(KEEP_DAYS * 86400), math.max(1, #list - KEEP_LINES + 1)
  while list[first] and list[first] < cutoff do first = first + 1 end
  local out = {}
  for i = first, #list do out[#out + 1] = list[i] end
  return out
end

function B.Record()
  if not ns.db.settings.recordBags then B.last = nil; return end
  local me = ns.Read(UnitGUID, "player")
  local now = me and B.Scan()
  if not now then return end
  now[0] = ns.Read(UnitLevel, "player") or B.last and B.last[0]
  ns.db.bags = ns.db.bags or {}
  if not B.last then
    -- characters not played for a week have nothing left to look up
    for guid, old in pairs(ns.db.bags) do if guid ~= me and #Trim(old) == 0 then ns.db.bags[guid] = nil end end
    local list = Trim(ns.db.bags[me] or {})
    list[#list + 1] = Line("=", now)
    ns.db.bags[me] = list
  else
    local changed = {}
    for id, n in pairs(now) do if B.last[id] ~= n then changed[id] = n end end
    for id in pairs(B.last) do if not now[id] then changed[id] = 0 end end
    if not next(changed) then return end
    local list = ns.db.bags[me]
    list[#list + 1] = Line(" ", changed)
  end
  B.last = now
end

-- the setting was changed: start with a full line, or forget everything
function B.Toggled(on)
  B.last = nil
  if on then B.Record() else ns.db.bags = nil end
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if B.ready then return end
  -- bags fill up in the first moments after a login
  C_Timer.After(2, function() B.ready = true; B.Record() end)
end)
local function Close()
  local list = B.last and ns.db.bags and ns.db.bags[ns.Read(UnitGUID, "player")]
  if list then list[#list + 1] = Stamp() .. "." end
  B.last = nil
  return list
end
local function Changed() if B.ready then B.Record() end end
ns.On("BAG_UPDATE_DELAYED", function()
  -- something changed but the game won't say what: what we have is out of date until it does
  if B.last and not B.Scan() then Close() else Changed() end
end)
ns.On("PLAYER_LEVEL_UP", function() C_Timer.After(1, Changed) end)
ns.On("PLAYER_LOGOUT", function()
  local list = Close()
  if list then ns.db.bags[ns.Read(UnitGUID, "player")] = Trim(list) end
end)
ns.On("PLAYER_REGEN_ENABLED", Changed)  -- in case the game kept the counts secret during the fight
