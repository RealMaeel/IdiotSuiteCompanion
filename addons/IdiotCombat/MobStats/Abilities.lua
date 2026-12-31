-- Idiot Combat - Mob Stats: the spells each mob uses, and what kind of trouble they are (fear, stun, sleep...).
-- Learned the same two ways as resists: live from the combat log where the client allows it, and from the
-- companion (MobStatsLearned.lua, "ab" per mob). Kinds are worked out here, from each spell's name and the
-- game's own description of it, so they need no data file and work for any spell.
-- Also: mobs that run away at low health, from their "attempts to run away in fear!" emote.
local ns = select(2, ...).MobStats
local A = {}
ns.Abilities = A

-- kinds, most important first. words: matched in the spell name; desc: matched in its description
A.KINDS = {
  { key = "enrage", label = "ENRAGE", name = "Enrage: hits harder or faster", color = { 1, 0.2, 0.2 },
    words = { "enrage", "frenz", "berserk ", "berserking", "berserker rage", "rage ", "fury ", "bloodlust", "blood lust" },
    sure = { "enrage", "frenz", "berserk ", "berserking", "berserker rage" }, -- these win over the description
    desc = { "enrage", "frenzy" } },
  { key = "charm", label = "CHARM", name = "Mind control / charm", color = { 1, 0.2, 0.8 },
    words = { "mind control", "dominate", "charm", "enslave", "seduc" }, desc = { "takes control", "charms", "controls the mind" } },
  { key = "fear", label = "FEAR", name = "Fear", color = { 0.7, 0.3, 1 },
    words = { "fear", "terrify", "horrify", "scream", "howl", "intimidat", "panic" },
    desc = { "flee in terror", "run in fear", "fleeing", "fear", "horrif" } },
  { key = "sleep", label = "SLEEP", name = "Sleep", color = { 0.4, 0.6, 1 },
    words = { "sleep", "slumber", "hibernate" }, desc = { "asleep", "sleep" } },
  { key = "poly", label = "POLY", name = "Polymorph / hex", color = { 0.4, 0.6, 1 },
    words = { "polymorph", "hex" }, desc = { "polymorph", "sheep" } },
  { key = "stun", label = "STUN", name = "Stun", color = { 1, 0.3, 0.2 },
    words = { "stun", "bash", "stomp", "knockdown", "hammer of justice", "concuss", "pummel", "kidney", "cheap shot" },
    desc = { "stun", "knocks down", "incapacitat" } },
  { key = "silence", label = "SILENCE", name = "Silence / interrupt", color = { 0.3, 0.8, 1 },
    words = { "silence", "kick", "spell lock", "counterspell", "earth shock" }, desc = { "silence", "interrupt" } },
  { key = "root", label = "ROOT", name = "Root / net", color = { 0.2, 0.8, 0.3 },
    words = { "root", "net", "entangl", "frost nova", "web", "freeze", "snare trap" },
    desc = { "immobiliz", "root", "cannot move", "freezes", "in place" } },
  { key = "disarm", label = "DISARM", name = "Disarm", color = { 1, 0.6, 0.2 },
    words = { "disarm" }, desc = { "disarm" } },
  { key = "knock", label = "KNOCK", name = "Knockback", color = { 1, 0.6, 0.2 },
    words = { "knock away", "knockback", "knock back", "shockwave", "wing buffet" }, desc = { "knocks", "knocking" } },
  { key = "explode", label = "EXPLODE", name = "Explodes", color = { 1, 0.5, 0 },
    words = { "explod", "self destruct", "detonat" }, desc = { "explodes", "detonates" } },
  { key = "thrash", label = "THRASH", name = "Extra attacks", color = { 1, 0.4, 0.4 },
    words = { "thrash" }, desc = { "extra attack", "additional attack" } },
  { key = "thorns", label = "THORNS", name = "Hurts attackers / reflects", color = { 0.9, 0.6, 0.3 },
    words = { "thorns", "reflect", "fire shield", "lightning shield" }, desc = { "reflect", "attackers", "the attacker" } },
  { key = "shield", label = "SHIELD", name = "Shields itself", color = { 0.7, 0.9, 1 },
    words = { "divine shield", "mana shield", "ice barrier", "power word shield" }, desc = { "absorb" } },
  { key = "drain", label = "DRAIN", name = "Mana drain / burn", color = { 0.3, 0.5, 1 },
    words = { "mana burn", "drain mana", "mana drain", "siphon mana" }, desc = { "drains mana", "burns mana", "mana burn" } },
  { key = "heal", label = "HEALS", name = "Heals", color = { 0.2, 1, 0.4 },
    words = { "heal", "renew", "mend", "rejuvenat", "regrowth", "holy light", "flash of light" },
    desc = { "heals" } },
  { key = "summon", label = "SUMMON", name = "Summons help", color = { 0.9, 0.9, 0.3 },
    words = { "summon", "call of", "call for", "raise" }, desc = { "summons" } },
  { key = "sunder", label = "SUNDER", name = "Lowers armor", color = { 0.8, 0.8, 0.8 },
    words = { "sunder" }, desc = { "reduces armor", "reducing armor", "reducing its armor", "reducing their armor", "decreases armor" } },
  { key = "cleave", label = "CLEAVE", name = "Hits several players", color = { 0.8, 0.8, 0.8 },
    words = { "cleave", "whirlwind" }, desc = {} },
  { key = "poison", label = "POISON", name = "Poison", color = { 0.4, 0.9, 0.2 },
    words = { "poison", "venom", "sting", "toxic" }, desc = { "poison" } },
  { key = "disease", label = "DISEASE", name = "Disease", color = { 0.8, 0.7, 0.3 },
    words = { "plague", "disease", "fever", "rotting", "infect", "festering" }, desc = { "disease" } },
  { key = "curse", label = "CURSE", name = "Curse", color = { 0.6, 0.2, 0.8 },
    words = { "curse", "hex of" }, desc = { "curse" } },
}
A.KIND_BY_KEY = {}
for i, k in ipairs(A.KINDS) do k.order = i; A.KIND_BY_KEY[k.key] = k end
-- shown as icons; the rest (poison, heals...) still show, after these, and in the tooltip
A.HELP = { key = "help", label = "HELP", name = "Calls for help", color = { 0.9, 0.9, 0.3 } }
A.FLEE = { key = "flee", label = "FLEES", name = "Runs away at low health", color = { 1, 0.85, 0.2 } }

local function Description(spellId)
  local ok, d
  if C_Spell and C_Spell.GetSpellDescription then ok, d = pcall(C_Spell.GetSpellDescription, spellId)
  elseif GetSpellDescription then ok, d = pcall(GetSpellDescription, spellId) end
  if ok and type(d) == "string" and not ns.issecret(d) then return d:lower() end
  return nil
end

-- a mob's buff on itself that makes it hit harder or faster is an enrage, whatever it's called
local function IsPowerUp(d)
  if not d:find("increas", 1, true) or d:find("damage taken", 1, true) then return false end
  return (d:find("attack speed", 1, true) or d:find("damage dealt", 1, true) or d:find("damage done", 1, true)
    or d:find("physical damage", 1, true)) and true or false
end

local cache = {}
local function MatchName(lname)
  for _, k in ipairs(A.KINDS) do
    for _, w in ipairs(k.words) do
      if lname:find(" " .. w, 1, true) then return k end
    end
  end
end
local function MatchDesc(d)
  for _, k in ipairs(A.KINDS) do
    for _, w in ipairs(k.desc) do
      if d:find(w, 1, true) then return k end
    end
  end
end

-- the kind of a spell (a KINDS entry), or nil for plain damage and the like.
-- The game's description says what a spell really does ("Dream Venom" stuns), so it comes first; the name is
-- the fallback while the description isn't loaded or says nothing we know. Except for enrages: those go by name
-- first, because many of their descriptions only list numbers, or mention fear ("immune to fear").
-- selfBuff: the mob was seen putting it on itself.
function A.Classify(spellId, name, selfBuff)
  local key = tostring(spellId) .. "|" .. tostring(name) .. (selfBuff and "|b" or "")
  if cache[key] ~= nil then return cache[key] or nil end
  local d = Description(spellId)
  -- words match at the start of a word: "net" is Net, not Magnetic
  local lname = type(name) == "string" and not ns.issecret(name)
    and ((" " .. name:lower() .. " "):gsub("[^%a ]", " "):gsub(" +", " ")) or ""
  local found
  for _, w in ipairs(A.KIND_BY_KEY.enrage.sure) do
    if lname:find(" " .. w, 1, true) then found = A.KIND_BY_KEY.enrage; break end
  end
  if not found and d and d ~= "" then
    if selfBuff and IsPowerUp(d) then found = A.KIND_BY_KEY.enrage
    elseif d:find("immune to all", 1, true) then found = A.KIND_BY_KEY.shield
    else found = MatchDesc((d:gsub("immun[^%.]*", ""))) end -- "immune to fear" doesn't cause fear
  end
  if not found then found = MatchName(lname) end
  if d then cache[key] = found or false end -- no description yet (still loading): try again next time
  return found
end

---------------------------------------------------------------- learned data
local function Imported(id)
  local f = IdiotCheckMobStats_Learned
  local mobs = type(f) == "table" and f.mobs
  return mobs and (mobs[id] or mobs[tostring(id)])
end

-- every spell a mob has been seen using: { id, name, n = uses, d = debuffs on players, b = self-buffs, kind }
function A.List(id)
  if not id then return {} end
  local merged = {}
  local function addFrom(ab)
    if type(ab) ~= "table" then return end
    for sid, a in pairs(ab) do
      local k = tonumber(sid) or sid
      local e = merged[k] or { id = k, n = 0, d = 0, b = 0 }
      merged[k] = e
      if type(a.name) == "string" and a.name ~= "" then e.name = a.name end
      e.n = e.n + (tonumber(a.n) or 0)
      e.d = e.d + (tonumber(a.d) or 0)
      e.b = e.b + (tonumber(a.b) or 0)
    end
  end
  local imp = Imported(id)
  if imp then addFrom(imp.ab) end
  local m = ns.db and ns.db.mobs[id]
  if m then addFrom(m.liveAb) end
  local out = {}
  for _, e in pairs(merged) do
    e.kind = A.Classify(e.id, e.name, e.b > 0)
    out[#out + 1] = e
  end
  table.sort(out, function(a, b)
    local oa, ob = a.kind and a.kind.order or 99, b.kind and b.kind.order or 99
    if oa ~= ob then return oa < ob end
    return a.n > b.n
  end)
  return out
end

-- the kinds a mob has shown (one entry per kind, with its most used spell), plus what its emotes gave away
function A.Kinds(id)
  local out, seen = {}, {}
  for _, e in ipairs(A.List(id)) do
    if e.kind and not seen[e.kind.key] then
      seen[e.kind.key] = true
      out[#out + 1] = { kind = e.kind, spell = e }
    end
  end
  local m = ns.db and ns.db.mobs[id]
  if m and (m.rage or 0) > 0 and not seen.enrage then table.insert(out, 1, { kind = A.KIND_BY_KEY.enrage }) end
  if m and (m.help or 0) > 0 then out[#out + 1] = { kind = A.HELP } end
  if m and (m.flee or 0) > 0 then out[#out + 1] = { kind = A.FLEE, flee = m.flee } end
  return out
end

---------------------------------------------------------------- live learning
local TYPE_PLAYER = 0x400
local function band(a, b)
  if bit and bit.band then return bit.band(a, b) end
  local r, p = 0, 1
  while a > 0 and b > 0 do
    if a % 2 == 1 and b % 2 == 1 then r = r + p end
    a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
  end
  return r
end
A.MOB_EVENTS = { SPELL_CAST_START = true, SPELL_CAST_SUCCESS = true, SPELL_AURA_APPLIED = true, SPELL_DAMAGE = true,
  SPELL_MISSED = true, SPELL_PERIODIC_DAMAGE = true, SPELL_HEAL = true, SPELL_SUMMON = true, SPELL_INTERRUPT = true }
local lastUse = {} -- "mobGUID:spell" -> time, so cast start + success + hit count as one use
A.nameToId = {}    -- mob name -> npc id, for emotes (they only give a name)

-- a combat event whose source is a mob; returns true if it was handled
function A.OnMobEvent(ts, sub, srcGUID, srcName, dstGUID, dstFlags, spellId, spellName, school, auraType, srcFlags)
  if not A.MOB_EVENTS[sub] then return false end
  -- your totems and guardians are "Creature" too: only enemies (not friendly) count
  if type(srcFlags) == "number" and band(srcFlags, 0x10) > 0 then return false end
  local id = ns.NpcIdFromGUID(srcGUID)
  if not id or type(spellId) ~= "number" then return false end
  local toPlayer = type(dstFlags) == "number" and band(dstFlags, TYPE_PLAYER) > 0
  local field
  if sub == "SPELL_AURA_APPLIED" then
    if auraType == "DEBUFF" and toPlayer then field = "d"
    elseif auraType == "BUFF" and dstGUID == srcGUID then field = "b"
    elseif auraType == "DEBUFF" then return true end
  elseif (sub == "SPELL_DAMAGE" or sub == "SPELL_MISSED" or sub == "SPELL_PERIODIC_DAMAGE" or sub == "SPELL_INTERRUPT")
      and not toPlayer then
    return true
  end
  local m = ns.Learn.MobRecord(id, srcName)
  if type(srcName) == "string" and not ns.issecret(srcName) then A.nameToId[srcName] = id end
  m.liveAb = m.liveAb or {}
  local a = m.liveAb[spellId]
  if not a then a = { n = 0 }; m.liveAb[spellId] = a end
  if type(spellName) == "string" and not ns.issecret(spellName) then a.name = spellName end
  local k = tostring(srcGUID) .. ":" .. spellId
  if not lastUse[k] or math.abs(ts - lastUse[k]) > 2.5 then
    a.n = a.n + 1
    lastUse[k] = ts
  end
  if field then a[field] = (a[field] or 0) + 1 end
  m.seen = time()
  return true
end

-- What a mob says it's doing: "%s attempts to run away in fear!", "%s becomes enraged!", "%s calls for help!"
-- Readable in the open world; hidden from addons in dungeons and raids.
A.EMOTES = {
  { field = "flee", words = { "run away", "runs away", "flee" } },
  { field = "rage", words = { "enrage", "frenzy", "berserk", "into a rage" } },
  { field = "help", words = { "calls for help", "calls for aid", "calls for reinforcements" } },
}
function A.OnEmote(text, monster)
  if ns.issecret(text) or ns.issecret(monster) or type(text) ~= "string" or type(monster) ~= "string" then return end
  local t, field = text:lower(), nil
  for _, e in ipairs(A.EMOTES) do
    for _, w in ipairs(e.words) do
      if t:find(w, 1, true) then field = e.field; break end
    end
    if field then break end
  end
  if not field then return end
  local isTarget = ns.Read(UnitName, "target") == monster
  local id = isTarget and ns.TargetNpcId() or A.nameToId[monster]
  if not id then return end
  local m = ns.Learn.MobRecord(id, monster)
  m[field] = (m[field] or 0) + 1
  if not ns.Display then return end
  if field == "rage" and isTarget then ns.Display.JustEnraged() end
  if ns.Display.currentId == id then ns.Display.Update() end
end

ns.On("CHAT_MSG_MONSTER_EMOTE", function(text, monster) A.OnEmote(text, monster) end)
