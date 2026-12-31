-- Idiot Combat - Mob Stats: learning what each mob resists.
-- Two sources, added together:
--   1. live: your own attacks in the combat log, where this client still lets addons read it
--   2. the companion: reads Logs\WoWCombatLog.txt after you play and writes MobStatsLearned.lua
-- When a new companion file loads, live counts for the mobs it covers are dropped, so the
-- same fights are never counted twice.
local ns = select(2, ...).MobStats
local L = {}
ns.Learn = L

-- tally fields per school: n = attempts, h = hits, r = full resists, p = partial resists, i = immune
-- physical also: d = dodge, a = parry, b = block, m = miss
local function NewTally() return { n = 0, h = 0, r = 0, p = 0, i = 0, d = 0, a = 0, b = 0, m = 0 } end

local function MobRecord(id, name)
  local m = ns.db.mobs[id]
  if not m then
    m = { live = {} }
    ns.db.mobs[id] = m
  end
  m.live = m.live or {}
  if name and not ns.issecret(name) then m.name = name end
  return m
end
L.MobRecord = MobRecord

local function Add(id, name, school, field)
  local m = MobRecord(id, name)
  local t = m.live[school]
  if not t then t = NewTally(); m.live[school] = t end
  t.n = t.n + 1
  if field then t[field] = (t[field] or 0) + 1 end
  m.seen = time()
end
L.Add = Add

---------------------------------------------------------------- merged view
local imported -- IdiotCheckMobStats_Learned.mobs

function L.Init()
  local f = IdiotCheckMobStats_Learned
  if type(f) == "table" and type(f.mobs) == "table" then
    imported = f.mobs
    local stamp = tostring(f.generated or "")
    if stamp ~= "" and stamp ~= ns.db.lastImport then
      -- the companion has now counted these fights: drop live counts for the mobs it covers
      for id in pairs(imported) do
        local m = ns.db.mobs[tonumber(id) or id]
        if m then m.live = {}; m.liveAb = {} end
      end
      ns.db.lastImport = stamp
    end
  end
end

-- combined tally for one mob and school (companion + live)
function L.Tally(id, school)
  local out = NewTally()
  local function addFrom(t)
    if type(t) ~= "table" then return end
    for k, v in pairs(t) do if type(v) == "number" then out[k] = (out[k] or 0) + v end end
  end
  local imp = imported and (imported[id] or imported[tostring(id)])
  if imp and imp.s then addFrom(imp.s[school]) end
  local m = ns.db.mobs[id]
  if m and m.live then addFrom(m.live[school]) end
  return out
end

function L.MobName(id)
  local m = ns.db.mobs[id]
  if m and m.name then return m.name end
  local imp = imported and (imported[id] or imported[tostring(id)])
  return imp and imp.name or nil
end

---------------------------------------------------------------- danger: what this kind of mob cost you before
-- Only from the companion, for the character you're playing, over your last fights with it (it only writes the
-- dangerous ones): n = fights, k = deaths it had a part in, avg / worst = percent of your health lost per
-- fight, by = what did the most damage
local FAR_BELOW = 8 -- levels under yours: it was dangerous once, not now

function L.Danger(id)
  local f = IdiotCheckMobStats_Learned
  local all = type(f) == "table" and type(f.danger) == "table" and f.danger
  local me = all and id and ns.Read(UnitGUID, "player")
  local d = me and all[me] and all[me][id]
  if type(d) ~= "table" then return nil end
  local mine, its = ns.Read(UnitLevel, "player"), ns.Read(UnitLevel, "target")
  if mine and its and its > 0 and mine - its >= FAR_BELOW then return nil end
  return d
end

---------------------------------------------------------------- verdicts
-- state: "immune", "high", "resists", "low" (seen, fine), or nil (not enough data)
function L.Verdict(id, school)
  local t = L.Tally(id, school)
  local min = ns.db.settings.minSamples or 3
  if t.n < min then return nil, t end
  if t.i >= 2 and t.i / t.n >= 0.6 then return "immune", t end
  local bad
  if school == "physical" then
    -- mobs dodge/parry/block a little anyway; flag only when it's clearly a lot
    bad = (t.d + t.a + t.b + t.m + t.i + t.r) / t.n
    if bad >= 0.5 then return "high", t elseif bad >= 0.3 then return "resists", t end
  else
    bad = (t.r + t.i + 0.5 * t.p) / t.n
    if bad >= 0.5 then return "high", t elseif bad >= 0.25 then return "resists", t end
  end
  return "low", t
end

---------------------------------------------------------------- name-based guesses (until real data exists)
local GUESS = {
  { school = "fire", words = { "fire", "flame", "blaze", "magma", "lava", "infernal", "ember", "cinder", "scorch", "burning", "molten" },
    types = { Elemental = true, Demon = true } },
  { school = "frost", words = { "frost", "ice", "snow", "glacial", "water", "tide", "wave", "sea spray" },
    types = { Elemental = true } },
  { school = "shadow", words = { "shadow", "void" }, types = { Elemental = true, Demon = true } },
  { school = "arcane", words = { "arcane", "mana " }, types = { Elemental = true } },
}

-- schools a mob probably resists, from its name and creature type
function L.Guesses(name, creatureType)
  local out = {}
  if type(name) ~= "string" or ns.issecret(name) then return out end
  local lower = " " .. name:lower() .. " "
  for _, g in ipairs(GUESS) do
    if not creatureType or g.types[creatureType] then
      for _, w in ipairs(g.words) do
        if lower:find(w, 1, true) then out[g.school] = true; break end
      end
    end
  end
  return out
end

---------------------------------------------------------------- live learning from the combat log (if allowed)
local MINE = 0x00000001 -- COMBATLOG_OBJECT_AFFILIATION_MINE (you and your pet)
local band = (bit and bit.band) or function(a, b)
  local r, p = 0, 1
  while a > 0 and b > 0 do
    if a % 2 == 1 and b % 2 == 1 then r = r + p end
    a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
  end
  return r
end

local MISS_FIELD = { RESIST = "r", IMMUNE = "i", DODGE = "d", PARRY = "a", BLOCK = "b", MISS = "m", DEFLECT = "a" }
local recent = {} -- "dstGUID:spellId" -> time, so one cast isn't counted twice (damage + debuff)

local function counted(dst, spell, ts)
  local k = tostring(dst) .. ":" .. tostring(spell)
  local last = recent[k]
  recent[k] = ts
  return last and ts - last < 0.3
end

function L.OnCombatEvent(...)
  local ts, sub, _, srcGUID, _, srcFlags, _, dstGUID, dstName = ...
  if ns.issecret(sub) or ns.issecret(srcFlags) or ns.issecret(dstGUID) then
    L.liveSecret = true -- hidden here (e.g. in a dungeon); the companion covers it
    return
  end
  -- spells mobs use (fear, stun...): the mob is the source
  if ns.Abilities and not ns.issecret(srcGUID) then
    local srcName, dstFlags = select(5, ...), select(10, ...)
    local sid, sname, sschool, aura = select(12, ...)
    if not (ns.issecret(sid) or ns.issecret(dstFlags))
        and ns.Abilities.OnMobEvent(ts, sub, srcGUID, srcName, dstGUID, dstFlags, sid, sname, sschool, aura,
          not ns.issecret(srcFlags) and srcFlags or nil) then
      L.liveWorks = true
      return
    end
  end
  if type(srcFlags) ~= "number" or band(srcFlags, MINE) == 0 then return end
  local id = ns.NpcIdFromGUID(dstGUID)
  if not id then return end
  L.liveWorks = true
  local a12, a13, a14, a15, a16, a17, a18 = select(12, ...)
  if sub == "SWING_DAMAGE" then
    Add(id, dstName, "physical", "h")
  elseif sub == "SWING_MISSED" then
    if a12 == "EVADE" then return end
    Add(id, dstName, "physical", MISS_FIELD[a12])
  elseif sub == "SPELL_DAMAGE" or sub == "RANGE_DAMAGE" then
    if counted(dstGUID, a12, ts) then return end
    local resisted = ns.Plain(a18)
    for _, school in ipairs(ns.SchoolsOf(a14)) do
      Add(id, dstName, school, (type(resisted) == "number" and resisted > 0) and "p" or "h")
    end
  elseif sub == "SPELL_MISSED" or sub == "RANGE_MISSED" then
    if a15 == "EVADE" or counted(dstGUID, a12, ts) then return end
    for _, school in ipairs(ns.SchoolsOf(a14)) do Add(id, dstName, school, MISS_FIELD[a15]) end
  elseif sub == "SPELL_AURA_APPLIED" and a15 == "DEBUFF" then
    if counted(dstGUID, a12, ts) then return end
    for _, school in ipairs(ns.SchoolsOf(a14)) do Add(id, dstName, school, "h") end
  end
end

-- register lazily; if the client blocks it, the companion still covers everything
local liveFrame = CreateFrame("Frame")
local okReg = pcall(liveFrame.RegisterEvent, liveFrame, "COMBAT_LOG_EVENT_UNFILTERED")
L.liveRegistered = okReg
liveFrame:SetScript("OnEvent", function()
  if not ns.db or not ns.db.settings.enabled or L.liveBlocked then return end
  if not CombatLogGetCurrentEventInfo then L.liveBlocked = true; return end
  local ok, err = pcall(function() L.OnCombatEvent(CombatLogGetCurrentEventInfo()) end)
  if not ok then L.liveBlocked = true end
end)
