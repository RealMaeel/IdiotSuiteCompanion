-- Idiot Chat: core, saved data, chat hook
local ADDON, suite = ...
suite.Filter = suite.Filter or {}   -- each part of this addon has a table of its own
local ns = suite.Filter
_G.IdiotFilter = ns

ns.recent = {}        -- recent watched-channel messages, oldest first
ns.byLine = {}        -- lineID -> entry
ns.lastBySender = {}  -- normalized name key -> latest entry
ns.activeNames = {}   -- lowercase first name -> { key, t }
ns.liveHistory = {}   -- history number -> entry (this session only)
ns.session = { hidden = 0, dimmed = 0, passed = 0, throttled = 0 }
ns.talkedTo = {}      -- people you've whispered this session: their whispers are never filtered

local RECENT_MAX = 400
local HISTORY_MAX = 200
local SETTLED_MIN = 100    -- when the list is full, settled items go first, down to this many
local KNOWN_MAX = 1000     -- exact messages you decided on
local WAIT_DAYS = 2        -- how long a dimmed message waits for the companion before it is yours to review
local PASSED_SAMPLE = 0.05 -- share of passed messages kept for review
local SNAPSHOTS_MAX = 5

local DEFAULTS = {
  enabled = true,
  threshold = 0.95,        -- base hide threshold
  probation = true,        -- dim borderline messages instead of passing them
  protectCategories = true,-- links, LFG, trade, questions are hard to hide
  autoAdjust = true,       -- raise the threshold if you rescue too much
  learnLive = true,
  protectFriends = true,
  protectGuild = true,
  showPill = true,
  autoChatLog = true,      -- turn on /chatlog at login so the companion trainer has fresh chat
  blockRecruitWhispers = true, -- hide guild-recruitment whispers from strangers
  hideAvoid = true,        -- with player notes: hide chat from players on YOUR Avoid list
  throttleRepeats = true,  -- show the same ad from the same player at most once per window
  throttleMinutes = 5,
  channels = { general = true, trade = true, localdefense = false, lookingforgroup = false },
}
ns.DEFAULTS = DEFAULTS

local function copyDefaults(src, dst)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      copyDefaults(v, dst[k])
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

local function deepCopy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = deepCopy(v) end
  return c
end
ns.DeepCopy = deepCopy

function ns.Print(text)
  DEFAULT_CHAT_FRAME:AddMessage("|cffff8040Idiot Chat:|r " .. tostring(text))
end

local function isSecret(v)
  return issecretvalue and v ~= nil and issecretvalue(v)
end

---------------------------------------------------------------- names
-- WoW: Forever names are "First Surname" with no realm. Chat may send them with a
-- space or a dash, and other APIs may differ in case, so every internal lookup
-- (reputation, recent messages, whisper/invite/ignore matching) uses this key.
-- The verbatim author string is kept separately for display.
function ns.Key(name)
  if type(name) ~= "string" or name == "" then return nil end
  local k = name:lower():gsub("[%s%-]+", " ")
  k = k:gsub("^ ", ""):gsub(" $", "")
  if k == "" then return nil end
  return k
end

function ns.FirstName(key)
  return key and key:match("^(%S+)") or nil
end

-- "Bob Stone", "bob-stone" and "bob" (if only one Bob is active) all work.
function ns.FindSender(input)
  local q = ns.Key(input)
  if not q then return nil end
  if ns.lastBySender[q] then return q end
  if not q:find(" ", 1, true) then
    local found
    for key in pairs(ns.lastBySender) do
      if ns.FirstName(key) == q then
        if found then return q end -- more than one match: don't guess
        found = key
      end
    end
    if found then return found end
  end
  return q
end

-- "General - Stormwind City" -> "general", "Trade - City" -> "trade", "MyChannel" -> "mychannel"
function ns.ChannelKey(baseName, channelName)
  local n = baseName
  if type(n) ~= "string" or n == "" then
    n = type(channelName) == "string" and channelName:gsub("^%d+%.%s*", "") or nil
  end
  if not n then return nil end
  n = n:lower():gsub("%s+%-%s+.*$", "")
  n = n:gsub("%s+", "")
  return n
end

function ns.IsProtected(key, guid)
  if guid and guid == ns.myGUID then return true end
  if key and key == ns.myKey then return true end
  local s = ns.db.settings
  if guid then
    if s.protectFriends and C_FriendList and C_FriendList.IsFriend then
      local ok, r = pcall(C_FriendList.IsFriend, guid)
      if ok and r then return true end
    end
    if s.protectGuild and IsGuildMember then
      local ok, r = pcall(IsGuildMember, guid)
      if ok and r then return true end
    end
  end
  return false
end

---------------------------------------------------------------- recent messages
function ns.AddRecent(e)
  local r = ns.recent
  r[#r + 1] = e
  if e.id then ns.byLine[e.id] = e end
  if e.key then
    ns.lastBySender[e.key] = e
    ns.activeNames[ns.FirstName(e.key)] = { key = e.key, t = e.t }
  end
  if #r > RECENT_MAX then
    local old = table.remove(r, 1)
    if old.id and ns.byLine[old.id] == old then ns.byLine[old.id] = nil end
    if old.key and ns.lastBySender[old.key] == old then ns.lastBySender[old.key] = nil end
  end
  if #r % 100 == 0 then
    for k, v in pairs(ns.activeNames) do
      if e.t - v.t > 600 then ns.activeNames[k] = nil end
    end
  end
end

---------------------------------------------------------------- settled messages
-- Exact messages somebody already decided on, so the same message never needs a second look.
-- db.known holds your own decisions (they always win); the companion's are in LearnedModel.lua.
function ns.Remember(msg, cls)
  local k = ns.Model.TextKey(msg)
  if not k then return end
  local known = ns.db.known
  known[k] = { cls = cls, t = time(), msg = msg }
  local n, oldest = 0, nil
  for key, v in pairs(known) do
    n = n + 1
    if key ~= k and (not oldest or v.t < known[oldest].t) then oldest = key end
  end
  if n > KNOWN_MAX and oldest then known[oldest] = nil end
end

-- "junk" / "fine" and who decided ("you" / "llm"), or nil
function ns.KnownVerdict(msg)
  local k = ns.Model.TextKey(msg)
  if not k then return nil end
  local mine = ns.db.known[k]
  if mine then return mine.cls, "you" end
  local L = ns.learned and ns.learned.known
  local v = type(L) == "table" and L[k]
  if v == "junk" or v == "fine" then return v, "llm" end
end

-- Returns true when the message is decided and the model and topics can be skipped.
function ns.ApplyKnown(e)
  local cls, who = ns.KnownVerdict(e.raw)
  if not cls then return false end
  -- the LLM may have settled "getting head" as a joke; next to talk about the buff it isn't one
  if who == "llm" and cls == "junk" and e.plainWords then return false end
  local reasons = { { "known:" .. who, 0 } }
  if cls == "junk" then
    -- the LLM alone never fully hides trade posts, links, group calls or questions; you can
    local careful = who == "llm" and (e.ch == "trade" or (e.cat and ns.db.settings.protectCategories))
    e.p, e.action, e.reasons, e.settled = 1, careful and "dim" or "hide", reasons, true
    if careful then ns.Topics.Apply(e) end
    return true
  end
  e.p, e.action, e.reasons, e.settled = 0, "pass", reasons, true
  if who == "llm" then ns.Topics.Apply(e) end -- fine chat can still be on a topic you filter
  return true
end

-- What a listed decision still needs: "you", "companion" (it will check), or nil (settled).
-- Hides are confident calls, and rules, topics and known messages are your own choices.
function ns.Needs(item)
  if item.action ~= "hide" and item.action ~= "dim" then return nil end
  if item.ai == "unsure" then return "you" end
  if item.ai or item.settled or item.topic or item.action == "hide" then return nil end
  local r = item.reasons and item.reasons[1] and item.reasons[1][1]
  if type(r) == "string" and r:find("^rule:") then return nil end
  local db, now = ns.db, time()
  if ns.learned and ns.learned.reviews and now - (db.lastImportTime or 0) < 7 * 86400
     and now - (item.t or 0) < WAIT_DAYS * 86400 then
    return "companion"
  end
  return "you"
end

-- your decision on one message settles every open copy of it in the list
function ns.SettleCopies(item)
  local k = ns.Model.TextKey(item.msg or "")
  if not k then return end
  for _, o in ipairs(ns.db.history) do
    if o ~= item and o.ch ~= "whisper" and (o.action == "hide" or o.action == "dim")
       and ns.Model.TextKey(o.msg or "") == k then
      o.settled, o.ai = true, nil
    end
  end
end

-- the companion's LLM looked at the list after your last session: note what it decided
function ns.ImportReviews()
  local R = ns.learned and ns.learned.reviews
  if type(R) ~= "table" then return end
  for _, item in ipairs(ns.db.history) do
    local v = R[item.n .. ":" .. (item.t or 0)]
    if (v == "junk" or v == "fine" or v == "unsure") and not item.settled then
      local mine = ns.db.known[ns.Model.TextKey(item.msg or "") or ""]
      if mine then item.settled = true else item.ai = v end
    end
  end
end

---------------------------------------------------------------- decision history
function ns.AddHistory(e)
  local db = ns.db
  db.seq = db.seq + 1
  local item = {
    n = db.seq, t = e.wall, sender = e.sender, ch = e.ch, msg = e.raw,
    action = e.action, score = math.floor((e.p or 0) * 100 + 0.5), reasons = e.reasons, topic = e.topic,
    settled = e.settled,
  }
  local list = db.history
  list[#list + 1] = item
  while #list > HISTORY_MAX do
    -- keep what still needs a look: drop the oldest settled item first
    local settled, first = 0, nil
    for i, it in ipairs(list) do
      if not ns.Needs(it) then settled = settled + 1; first = first or i end
    end
    local old = table.remove(list, settled > SETTLED_MIN and first or 1)
    ns.liveHistory[old.n] = nil
  end
  ns.liveHistory[item.n] = e
  if ns.UI and ns.UI.OnHistory then ns.UI.OnHistory(item) end
end

function ns.FindHistory(n)
  for _, item in ipairs(ns.db.history) do
    if item.n == n then return item end
  end
end

-- the live entry for a history item, or a fresh one rebuilt from its text
function ns.EntryFromHistory(item)
  local e = ns.liveHistory[item.n]
  if e then return e end
  e = { t = GetTime(), wall = item.t, ch = item.ch, sender = item.sender, key = ns.Key(item.sender), raw = item.msg }
  ns.Model.Prepare(e)
  ns.liveHistory[item.n] = e
  return e
end

---------------------------------------------------------------- false-positive monitor
-- Every rescue counts as a false positive, every confirm as a correct call.
function ns.RecordReview(wasWrong)
  local fp, s = ns.db.fp, ns.db.settings
  local w = fp.window
  w[#w + 1] = wasWrong and 1 or 0
  while #w > 100 do table.remove(w, 1) end
  if not s.autoAdjust then return end
  local n = #w
  if n >= 50 then
    local bad = 0
    for i = n - 49, n do bad = bad + w[i] end
    if bad / 50 > 0.10 then
      fp.adj = math.min(0.99 - s.threshold, (fp.adj or 0) + 0.02)
      wipe(w)
      ns.Print(format("you've rescued more than 10%% of recent calls, so the hide threshold is now %d%%.",
        math.floor(ns.Model.Threshold() * 100 + 0.5)))
      return
    end
  end
  if n >= 100 and (fp.adj or 0) > 0 then
    local bad = 0
    for i = 1, n do bad = bad + w[i] end
    if bad / n < 0.02 then
      fp.adj = math.max(0, fp.adj - 0.01)
      wipe(w)
    end
  end
end

function ns.FPRate()
  local w = ns.db.fp.window
  if #w == 0 then return nil end
  local bad = 0
  for i = 1, #w do bad = bad + w[i] end
  return bad / #w
end

---------------------------------------------------------------- snapshots
function ns.Snapshot(trigger)
  local db = ns.db
  local count = 0
  for _ in pairs(db.manualDelta.junk) do count = count + 1 end
  for _ in pairs(db.manualDelta.fine) do count = count + 1 end
  local list = db.snapshots
  list[#list + 1] = { t = time(), trigger = trigger, count = count,
    data = { manual = deepCopy(db.manualDelta), topics = deepCopy(db.topics), rules = deepCopy(db.rules),
      known = deepCopy(db.known) } }
  while #list > SNAPSHOTS_MAX do table.remove(list, 1) end
  db.manualDirty = nil
end

function ns.RestoreSnapshot(i)
  local snap = ns.db.snapshots[i]
  if not snap then return false end
  ns.Snapshot("Before restore")
  local data = snap.data
  if data.manual then
    ns.db.manualDelta = deepCopy(data.manual)
    if data.topics then ns.db.topics = deepCopy(data.topics); ns.Topics.Rebuild() end
    if data.rules then ns.db.rules = deepCopy(data.rules) end
    if data.known then ns.db.known = deepCopy(data.known) end
  else
    ns.db.manualDelta = deepCopy(data) -- older backups held only the flags
  end
  for _, e in ipairs(ns.recent) do e.manual = nil end
  return true
end

---------------------------------------------------------------- dimming
-- Gray out the plain text of a message but leave links (and their colors) intact.
local DIM = "|cff777777"
function ns.Dim(msg)
  local out, pos, len = {}, 1, #msg
  while pos <= len do
    local s, e = msg:find("|H.-|h.-|h", pos)
    if not s then break end
    -- include the link's own color code and closing |r
    if s >= 11 and msg:sub(s - 10, s - 1):find("^|c%x%x%x%x%x%x%x%x$") then s = s - 10 end
    if msg:sub(e + 1, e + 2) == "|r" then e = e + 2 end
    if s > pos then out[#out + 1] = DIM .. msg:sub(pos, s - 1) .. "|r" end
    out[#out + 1] = msg:sub(s, e)
    pos = e + 1
  end
  if pos <= len then out[#out + 1] = DIM .. msg:sub(pos) .. "|r" end
  return table.concat(out)
end

---------------------------------------------------------------- rules (checked before the model)
-- Never Hide / Always Hide match a phrase anywhere in the message (case-insensitive);
-- the whitelist is by player.
function ns.CheckRules(e)
  local r = ns.db.rules
  if e.key and r.whitelist[e.key] then return "white" end
  -- player notes: only YOUR own tags count here; imported lists never hide anyone
  local notes = _G.IdiotFilterNotes
  if notes and e.key then
    if notes.GetFilterAction then
      -- Good categories are never filtered; Bad categories with "Hide in chat" are hidden
      local ok, act = pcall(notes.GetFilterAction, e.key)
      if ok and act == "white" then return "white" end
      if ok and act == "hide" and ns.db.settings.hideAvoid then return "avoid" end
    elseif notes.GetOwnTag then -- older Notes versions
      local ok, tag = pcall(notes.GetOwnTag, e.key)
      if ok and (tag == "trusted" or tag == "friend") then return "white" end
      if ok and tag == "avoid" and ns.db.settings.hideAvoid then return "avoid" end
    end
  end
  local text = e.lower or ""
  for _, phrase in ipairs(r.never) do
    if phrase ~= "" and text:find(phrase, 1, true) then return "never", phrase end
  end
  for _, phrase in ipairs(r.always) do
    if phrase ~= "" and text:find(phrase, 1, true) then return "always", phrase end
  end
end

function ns.AddRule(kind, text)
  local r = ns.db.rules
  if kind == "whitelist" then
    local key = ns.FindSender(text)
    if not key then return false end
    local e = ns.lastBySender[key]
    r.whitelist[key] = (e and e.sender) or text
  else
    local phrase = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if phrase == "" then return false end
    for _, p in ipairs(r[kind]) do if p == phrase then return false end end
    r[kind][#r[kind] + 1] = phrase
  end
  ns.db.manualDirty = true
  return true
end

function ns.RemoveRule(kind, value)
  local r = ns.db.rules
  if kind == "whitelist" then
    r.whitelist[value] = nil
  else
    for i = #r[kind], 1, -1 do if r[kind][i] == value then table.remove(r[kind], i) end end
  end
  ns.db.manualDirty = true
end

-- how many need you, and how many the companion will check first
function ns.UnreviewedCount()
  local you, companion = 0, 0
  for _, item in ipairs(ns.db.history) do
    local who = ns.Needs(item)
    if who == "you" then you = you + 1 elseif who then companion = companion + 1 end
  end
  return you, companion
end

function ns.MarkReviewed()
  ns.db.lastReview = time()
end

---------------------------------------------------------------- repeated-ad throttle
-- Not a judgment: the same ad from the same player is simply shown once per window (across all channels),
-- counting from the last copy you saw. Throttled lines don't teach the model, don't count as Unreviewed
-- and don't touch the false-positive monitor. Prices and other numbers are ignored when comparing.
ns.shownAds = {} -- sender key -> { {t, set}, ... } of ads you saw
local THROTTLE_SIM = 0.7

local function adWords(e)
  local set, n = {}, 0
  for _, w in ipairs(e.tokens or {}) do
    if not w:find("%d") and not set[w] then set[w] = true; n = n + 1 end
  end
  return set, n
end

local function overlap(a, b)
  local inter, na, nb = 0, 0, 0
  for w in pairs(a) do na = na + 1; if b[w] then inter = inter + 1 end end
  for _ in pairs(b) do nb = nb + 1 end
  local union = na + nb - inter
  return union > 0 and inter / union or 0
end

function ns.Throttle(e)
  local s = ns.db.settings
  if not s.throttleRepeats or e.protected or not e.key or e.action == "hide" then return end
  -- ads and group calls, or anything long enough to be one; not short chat replies like "ty"
  if not (e.tradeish or e.hasLink or e.cat or #(e.raw or "") >= 20) then return end
  local set, n = adWords(e)
  if n == 0 then return end
  local win = (tonumber(s.throttleMinutes) or 5) * 60
  local list = ns.shownAds[e.key] or {}
  for i = #list, 1, -1 do
    if e.t - list[i].t > win then table.remove(list, i) end
  end
  for _, o in ipairs(list) do
    if overlap(set, o.set) >= THROTTLE_SIM then
      e.action, e.throttled = "throttled", true
      local mins = math.max(0, math.floor((e.t - o.t) / 60))
      e.reasons = { { "throttle", 0, mins } }
      return
    end
  end
  list[#list + 1] = { t = e.t, set = set }
  while #list > 20 do table.remove(list, 1) end
  ns.shownAds[e.key] = list
end

---------------------------------------------------------------- the decision
function ns.Evaluate(msg, author, key, lineID, guid)
  local e = { id = lineID, t = GetTime(), wall = time(), ch = key, sender = author, key = ns.Key(author), raw = msg }
  ns.Model.Prepare(e)
  local rule, detail = ns.CheckRules(e)
  e.protected = ns.IsProtected(e.key, guid) or rule == "white"
  ns.AddRecent(e)
  local s = ns.db.settings
  if s.learnLive and not e.protected then ns.Signals.OnMessage(e) end

  if e.protected then
    e.p, e.action = 0, "pass"
  elseif rule == "never" then
    e.p, e.action, e.reasons, e.ruled = 0, "pass", { { "rule:never", 0, detail } }, true
  elseif rule == "always" then
    e.p, e.action, e.reasons, e.ruled = 1, "hide", { { "rule:always", 0, detail } }, true
  elseif rule == "avoid" then
    e.p, e.action, e.reasons, e.ruled = 1, "hide", { { "rule:notes", 0 } }, true
  elseif not ns.ApplyKnown(e) then
    ns.Model.Decide(e)
    ns.Topics.Apply(e)
  end
  if rule ~= "never" then ns.Throttle(e) end

  local sess, stats = ns.session, ns.db.stats
  if e.action == "hide" then
    sess.hidden = sess.hidden + 1
    stats.hidden = stats.hidden + 1
    ns.AddHistory(e)
  elseif e.action == "dim" then
    sess.dimmed = sess.dimmed + 1
    stats.dimmed = stats.dimmed + 1
    e.display = ns.Dim(msg)
    ns.AddHistory(e)
  elseif e.action == "throttled" then
    sess.throttled = (sess.throttled or 0) + 1
    stats.throttled = (stats.throttled or 0) + 1
    ns.AddHistory(e)
  else
    sess.passed = sess.passed + 1
    stats.passed = stats.passed + 1
    if not e.protected then
      if math.random() < PASSED_SAMPLE then ns.AddHistory(e) end
      if s.learnLive and not e.ruled and not e.settled and e.p < 0.15 and not e.labeled then
        ns.Model.Label(e, "fine", 0.05, "background") -- what normal chat looks like (this session only)
      end
    end
  end
  if ns.UI and ns.UI.OnDecision and e.action ~= "pass" then ns.UI.OnDecision(e) end
  return e
end

local function Respond(e, author, ...)
  if e.action == "hide" or e.action == "throttled" then return true end
  if e.action == "dim" and e.display then return false, e.display, author, ... end
  return false
end

-- Pausing (enabled) is for a while and shows on the pill. This is for players who don't want the filter at all.
function ns.IsOff() return ns.db.parts ~= nil and ns.db.parts.filter == false end

function ns.TurnOn(on)
  ns.db.parts = { filter = on and true or false }
  ns.SetChatLog(ns.db.settings.autoChatLog)
  if ns.Options and ns.Options.UpdatePill then ns.Options.UpdatePill() end
  if not on and ns.UI and ns.UI.Close then ns.UI.Close() end
end

local function ChannelFilter(frame, event, msg, author, ...)
  local db = ns.db
  if not db or not db.settings.enabled or ns.IsOff() then return false end
  if isSecret(msg) or isSecret(author) then return false end
  if type(msg) ~= "string" or type(author) ~= "string" then return false end
  local channelName, _, _, _, _, baseName, _, lineID, guid = select(2, ...)
  if isSecret(channelName) or isSecret(baseName) then return false end
  if isSecret(lineID) then lineID = nil end
  if isSecret(guid) then guid = nil end
  -- the filter runs once per chat window; reuse the first decision
  local cached = lineID and ns.byLine[lineID]
  if cached then return Respond(cached, author, ...) end
  local key = ns.ChannelKey(baseName, channelName)
  if not key or not db.settings.channels[key] then return false end
  local ok, e = pcall(ns.Evaluate, msg, author, key, lineID, guid)
  if not ok then
    if not ns.errorShown then ns.errorShown = true; ns.Print("error, message shown unfiltered: " .. tostring(e)) end
    return false
  end
  return Respond(e, author, ...)
end

---------------------------------------------------------------- chat log for the trainer
-- WoW writes chat to Logs\WoWChatLog.txt while logging is on. Only turn it off again if we turned it on.
function ns.SetChatLog(on)
  if not LoggingChat then return end
  on = on and not ns.IsOff()
  local ok, active = pcall(LoggingChat)
  if not ok then return end
  -- remembered in saved data, so it still knows after a /reload that it was the one who turned it on
  if on and not active then
    if pcall(LoggingChat, true) then ns.db.startedChatLog = true end
  elseif not on and active and ns.db.startedChatLog then
    pcall(LoggingChat, false)
    ns.db.startedChatLog = nil
  end
end

---------------------------------------------------------------- guild-recruitment whispers
-- Only whispers from strangers (not you, friends, guildmates, the whitelist, or anyone you've
-- whispered this session), and only when they read like a guild recruiting pitch.
local RECRUIT_WORDS = {
  "recruit", "join", "invite", "inv ", "inv?", "invite?", "looking for", "lf members", "members", "raiders",
  "raid team", "community", "we are a", "we're a", "our guild", "new guild", "social guild", "leveling guild",
  "levelling guild", "family", "chill guild", "active guild", "guild bank", "perks",
}

function ns.IsRecruitWhisper(msg)
  local clean = ns.Model.Clean(msg)
  local lower = " " .. clean:lower() .. " "
  if lower:find("recruiting", 1, true) then return true end
  local guildy = lower:find("guild", 1, true) or clean:find("<[^<>]+>")
  if not guildy then return false end
  for _, w in ipairs(RECRUIT_WORDS) do
    if lower:find(w, 1, true) then return true end
  end
  return false
end

local whisperSeen = {} -- lineID -> true/false (the filter runs once per chat window)

local function WhisperFilter(frame, event, msg, author, ...)
  local db = ns.db
  if not db or not db.settings.enabled or ns.IsOff() or not db.settings.blockRecruitWhispers then return false end
  if isSecret(msg) or isSecret(author) then return false end
  if type(msg) ~= "string" or type(author) ~= "string" then return false end
  local _, _, _, flags, _, _, _, _, lineID, guid = ...
  if isSecret(lineID) then lineID = nil end
  if isSecret(guid) then guid = nil end
  if isSecret(flags) then flags = nil end
  if lineID and whisperSeen[lineID] ~= nil then return whisperSeen[lineID] end
  local hide = false
  local ok = pcall(function()
    local key = ns.Key(author)
    if flags == "GM" or flags == "DEV" then return end
    if ns.IsProtected(key, guid) or (key and db.rules.whitelist[key]) or (key and ns.talkedTo[key]) then return end
    if not ns.IsRecruitWhisper(msg) then return end
    hide = true
    local e = { id = lineID, t = GetTime(), wall = time(), ch = "whisper", sender = author, key = key, raw = msg,
      p = 1, action = "hide", reasons = { { "rule:recruit", 0 } } }
    ns.session.hidden = ns.session.hidden + 1
    db.stats.hidden = db.stats.hidden + 1
    ns.AddHistory(e)
    if ns.UI and ns.UI.OnDecision then ns.UI.OnDecision(e) end
  end)
  if not ok then hide = false end
  if lineID then whisperSeen[lineID] = hide end
  return hide
end

---------------------------------------------------------------- saved data
local function newLayer(withEvents)
  local l = { junk = {}, fine = {}, nJunk = 0, nFine = 0 }
  if withEvents then l.events = {}; l.seen = {} end
  return l
end
ns.NewLayer = newLayer

local function fixLayer(l, withEvents)
  if type(l) ~= "table" then return newLayer(withEvents) end
  l.junk = l.junk or {}; l.fine = l.fine or {}
  l.nJunk = l.nJunk or 0; l.nFine = l.nFine or 0
  if withEvents then l.events = l.events or {}; l.seen = l.seen or {} end
  return l
end

---------------------------------------------------------------- your other computers
-- Synced.lua lists what you changed on your other computers: "was this, make it that". An entry whose "was"
-- doesn't fit any more is skipped (you changed it here meanwhile), and each list is taken over only once.
local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local TOPIC_FIELDS = { "name", "enabled", "threshold", "action", "strong", "context", "seeded", "hideLfg", "tagAnchor" }

local function syncTopic(topics, c)
  local t = topics[c.key]
  local here
  if t then
    here = {}
    for _, k in ipairs(TOPIC_FIELDS) do here[k] = t[k] end
  end
  if not same(here, c.was) then return end
  if not c.now then topics[c.key] = nil; return end
  t = t or { tokens = {} }
  for _, k in ipairs(TOPIC_FIELDS) do t[k] = deepCopy(c.now[k]) end
  topics[c.key] = t
end

local function syncPhrase(list, c)
  for i, p in ipairs(list) do
    if p == c.key then
      if not c.now then table.remove(list, i) end
      return
    end
  end
  if c.now then list[#list + 1] = c.key end
end

function ns.ApplySynced(db)
  local S = IdiotFilter_Synced
  if type(S) ~= "table" or type(S.changes) ~= "table" or S.stamp == db.synced then return end
  if S.born and S.born ~= db.born then return end -- meant for another account on this computer
  db.synced = S.stamp
  for _, c in ipairs(S.changes) do
    local t, key = nil, c.key
    if c.kind == "known" then t = db.known
    elseif c.kind == "white" then t = db.rules.whitelist
    elseif c.kind == "set" then t = db.settings
    elseif c.kind == "chan" then t = db.settings.channels
    elseif c.kind == "word" then t, key = db.topics[c.key] and db.topics[c.key].tokens, c.word
    elseif c.kind == "topic" then syncTopic(db.topics, c)
    elseif c.kind == "always" or c.kind == "never" then syncPhrase(db.rules[c.kind], c) end
    if t and same(t[key], c.was) then t[key] = deepCopy(c.now) end
  end
  local keys = {}
  for k in pairs(db.known) do keys[#keys + 1] = k end
  if #keys > KNOWN_MAX then
    table.sort(keys, function(a, b) return db.known[a].t > db.known[b].t end)
    for i = KNOWN_MAX + 1, #keys do db.known[keys[i]] = nil end
  end
end

local function InitDB()
  IdiotFilterDB = IdiotFilterDB or {}
  local db = IdiotFilterDB
  db.settings = db.settings or {}

  -- upgrades from earlier versions
  local schema = db.schema or 1
  if schema < 2 and type(db.senders) == "table" then
    local old = db.senders
    db.senders = {}
    for name, rec in pairs(old) do
      local k = ns.Key(name)
      if k then db.senders[k] = rec end
    end
  end
  if schema < 3 then
    -- 0.1 mixed starter, live and manual learning in one table; start the layers clean
    db.model, db.filtered, db.labels, db.seeded = nil, nil, nil, nil
    if db.settings.threshold == 0.90 then db.settings.threshold = 0.95 end
  end
  db.schema = 3

  copyDefaults(DEFAULTS, db.settings)
  db.autoDelta = fixLayer(db.autoDelta, true)
  db.manualDelta = fixLayer(db.manualDelta, false)
  db.senders = db.senders or {}
  db.history = db.history or {}
  db.snapshots = db.snapshots or {}
  local firstKnown = db.known == nil
  db.known = db.known or {}
  db.fp = db.fp or {}
  db.fp.window = db.fp.window or {}
  db.fp.adj = db.fp.adj or 0
  db.seq = db.seq or 0
  db.rules = db.rules or {}
  db.rules.always = db.rules.always or {}
  db.rules.never = db.rules.never or {}
  db.rules.whitelist = db.rules.whitelist or {}
  db.stats = db.stats or { hidden = 0, dimmed = 0, passed = 0, since = time() }
  db.lastReview = db.lastReview or time()
  ns.db = db
  if firstKnown then -- decisions from before 1.4 that are still in the list
    for _, item in ipairs(db.history) do
      if item.ch ~= "whisper" and type(item.msg) == "string" then
        if item.action == "confirmed" then ns.Remember(item.msg, "junk")
        elseif item.action == "rescued" then ns.Remember(item.msg, "fine") end
      end
    end
  end

  -- which saved data this is, so the companion can tell a fresh start from things you removed
  db.born = db.born or time() .. "-" .. GetTime()
  ns.Topics.Init()
  if type(IdiotFilter_Synced) == "table" then
    ns.ApplySynced(db)
    ns.Topics.Init() -- fills in and indexes topics that just arrived
  end
  ns.Seed() -- starter examples live in memory, never in saved data

  -- trainer model: when a new one appears, back up your flags and fade old live learning
  local L = IdiotFilter_LearnedModel
  if type(L) == "table" and type(L.junk) == "table" and type(L.fine) == "table" then
    L.nJunk = tonumber(L.nJunk) or 0
    L.nFine = tonumber(L.nFine) or 0
    ns.learned = L
    local stamp = tostring(L.generated or "")
    if stamp ~= "" and stamp ~= db.lastImport then
      ns.Snapshot("Pre-Import Backup")
      ns.Model.DecayAuto()
      db.lastImport = stamp
      db.lastImportTime = time()
      ns.ImportReviews()
    end
  end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
ev:SetScript("OnEvent", function(self, event, arg1, arg2)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    InitDB()
  elseif event == "PLAYER_LOGIN" then
    ns.myGUID = UnitGUID("player")
    -- Forever may return the surname where the realm used to be
    local first, second = UnitName("player")
    if type(second) == "string" and second ~= "" then
      ns.myKey = ns.Key(first .. " " .. second)
    else
      ns.myKey = ns.Key(first)
    end
    local add = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
    if add then
      add("CHAT_MSG_CHANNEL", ChannelFilter)
      add("CHAT_MSG_WHISPER", WhisperFilter)
    else
      ns.Print("could not find the chat filter API on this client. Nothing will be filtered.")
    end
    ns.SetChatLog(ns.db.settings.autoChatLog)
    ns.Signals.Install()
    ns.UI.Install()
    if ns.Options then ns.Options.Install() end
  elseif event == "PLAYER_LOGOUT" then
    if ns.db then
      ns.Model.PruneAuto()
      if ns.db.manualDirty then ns.Snapshot("Session Backup") end
    end
  elseif event == "CHAT_MSG_WHISPER_INFORM" then
    -- you whispered someone: their recent channel post was worth reading
    if ns.db and type(arg2) == "string" and not isSecret(arg2) then
      local k = ns.Key(arg2)
      if k then ns.talkedTo[k] = time() end -- a conversation: never filter their whispers
      if ns.db.settings.learnLive and not ns.IsOff() then ns.Signals.Positive(arg2, "whisper") end
    end
  end
end)
