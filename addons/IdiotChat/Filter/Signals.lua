-- Idiot Chat: live learning signals and sender reputation
local ns = select(2, ...).Filter
local S = {}
ns.Signals = S

local WAVE_WINDOW = 120   -- seconds to look back for copycat waves
local WAVE_SENDERS = 3    -- different people posting near-identical lines
local WAVE_SIM = 0.5      -- how alike (shared letter chunks) counts as a copy
local WAVE_MAX = 100      -- messages kept for wave matching
local REACT_WINDOW = 30   -- seconds between a message and reactions to it
local HALF_LIFE = 3 * 24 * 3600 -- sender reputation fades by half every 3 days

-- weights per message (Model.AUTO_CAP limits the total any one message can get)
local W_WAVE, W_REPEAT, W_REACTION, W_IGNORE, W_POSITIVE = 1.0, 0.8, 0.5, 2.5, 1.0

local eventSeq = 0
local function newEvent(kind)
  eventSeq = eventSeq + 1
  return kind .. eventSeq
end

local REACTIONS = {
  "stfu", "shut up", "grow up", "reported", "report him", "report her", "nobody cares",
  "no one cares", "get a life", "so cringe", "ignored", "blocked", "take it to whispers",
  "stop spamming", "stop spam",
}

---------------------------------------------------------------- reputation
local function decayed(rec, now)
  local dt = now - (rec.t or now)
  if dt > 0 then
    rec.s = rec.s * 0.5 ^ (dt / HALF_LIFE)
    rec.t = now
  end
  return rec.s
end

function S.AdjustSender(sender, cls, w)
  if not sender then return end
  local db, now = ns.db.senders, time()
  local rec = db[sender] or { s = 0, t = now }
  decayed(rec, now)
  rec.s = rec.s + ((cls == "junk") and w or -w)
  if rec.s > 10 then rec.s = 10 elseif rec.s < -5 then rec.s = -5 end
  if math.abs(rec.s) < 0.05 then db[sender] = nil else db[sender] = rec end
end

-- extra log-odds for a sender's history
function S.SenderBonus(sender)
  local rec = sender and ns.db.senders[sender]
  if not rec then return 0 end
  local b = decayed(rec, time()) * 0.6
  if b > 3 then b = 3 elseif b < -2 then b = -2 end
  return b
end

---------------------------------------------------------------- detectors
local function similarity(a, b)
  local inter, na, nb = 0, 0, 0
  for g in pairs(a) do
    na = na + 1
    if b[g] then inter = inter + 1 end
  end
  for _ in pairs(b) do nb = nb + 1 end
  local union = na + nb - inter
  return union > 0 and inter / union or 0
end

-- Short non-trade messages only, at most WAVE_MAX, dropped after WAVE_WINDOW.
local waveBuf = {}

local function pushWave(e)
  local now = e.t
  -- prune expired entries from the front (oldest first)
  local drop = 0
  for i = 1, #waveBuf do
    if now - waveBuf[i].t > WAVE_WINDOW then drop = i else break end
  end
  if drop > 0 then
    for _ = 1, drop do table.remove(waveBuf, 1) end
  end
  waveBuf[#waveBuf + 1] = e
  while #waveBuf > WAVE_MAX do table.remove(waveBuf, 1) end
end

-- moo chains and other copy-paste waves
local function detectWave(e)
  if e.tradeish or e.hasLink or #e.tokens > 12 or not next(e.grams) then return end
  local cluster, senders, count = { e }, { [e.key or "?"] = true }, 1
  for i = #waveBuf, 1, -1 do
    local o = waveBuf[i]
    if e.t - o.t > WAVE_WINDOW then break end
    if o.ch == e.ch and similarity(e.grams, o.grams) >= WAVE_SIM then
      cluster[#cluster + 1] = o
      local s = o.key or "?"
      if not senders[s] then senders[s] = true; count = count + 1 end
    end
  end
  pushWave(e)
  if count >= WAVE_SENDERS then
    -- one wave = one event, however many messages join it
    local id
    for _, o in ipairs(cluster) do
      if o.waveId then id = o.waveId; break end
    end
    id = id or newEvent("w")
    for _, o in ipairs(cluster) do
      o.waveId = id
      if not o.protected and not o.waveLabeled then
        o.waveLabeled = true -- each message counts once per wave
        ns.Model.Label(o, "junk", W_WAVE, "wave", id)
      end
    end
  end
end

-- the same non-trade line from one person, again and again
local function detectRepeat(e)
  if e.tradeish or e.hasLink then return end
  local n = 0
  for i = #ns.recent - 1, 1, -1 do
    local o = ns.recent[i]
    if e.t - o.t > 600 then break end
    if o.key == e.key and o.text == e.text then n = n + 1 end
  end
  if n >= 2 then ns.Model.Label(e, "junk", W_REPEAT, "repeat", "r:" .. tostring(e.key) .. ":" .. e.text) end
end

-- other players telling someone to knock it off
local function detectReaction(e)
  local text = " " .. e.text .. " "
  local hit = false
  for _, r in ipairs(REACTIONS) do
    if text:find(" " .. r .. " ", 1, true) then hit = true; break end
  end
  if not hit then return end
  local target = e.mentions and ns.lastBySender[e.mentions]
  if not target then
    for i = #ns.recent - 1, 1, -1 do
      local o = ns.recent[i]
      if e.t - o.t > REACT_WINDOW then break end
      if o.ch == e.ch and o.key ~= e.key then target = o; break end
    end
  end
  if target and target ~= e and target.key ~= e.key and not target.protected
     and e.t - target.t <= REACT_WINDOW * 2 then
    if not target.reactionId then -- several people reacting = one event
      target.reactionId = newEvent("x")
      ns.Model.Label(target, "junk", W_REACTION, "reaction", target.reactionId)
    end
  end
end

function S.OnMessage(e)
  detectWave(e)
  detectRepeat(e)
  detectReaction(e)
end

---------------------------------------------------------------- your actions
-- whisper / invite: that person's recent post was useful
function S.Positive(name, src)
  if not ns.db.settings.learnLive then return end
  local key = ns.FindSender(name)
  local e = key and ns.lastBySender[key]
  if e and time() - e.wall <= 600 and not e.protected then
    ns.Model.Label(e, "fine", W_POSITIVE, src)
  end
end

-- /ignore: everything they said recently was junk
function S.OnIgnore(name)
  if type(name) ~= "string" or name == "" then return end
  if C_FriendList and C_FriendList.IsIgnored then
    local ok, r = pcall(C_FriendList.IsIgnored, name)
    if ok and r == false then return end -- that call removed them from ignore
  end
  local key = ns.FindSender(name)
  if not key then return end
  local id = "i:" .. key
  for i = #ns.recent, 1, -1 do
    local e = ns.recent[i]
    if e.key == key then ns.Model.Label(e, "junk", W_IGNORE, "ignore", id) end
  end
  S.AdjustSender(key, "junk", 4)
end

function S.Install()
  if C_PartyInfo and C_PartyInfo.InviteUnit then
    hooksecurefunc(C_PartyInfo, "InviteUnit", function(n) S.Positive(n, "invite") end)
  elseif InviteUnit then
    hooksecurefunc("InviteUnit", function(n) S.Positive(n, "invite") end)
  end
  if C_FriendList then
    if C_FriendList.AddIgnore then hooksecurefunc(C_FriendList, "AddIgnore", S.OnIgnore) end
    if C_FriendList.AddOrDelIgnore then hooksecurefunc(C_FriendList, "AddOrDelIgnore", S.OnIgnore) end
  end
end
