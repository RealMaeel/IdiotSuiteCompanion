-- Idiot Chat: text cleanup, features, the layered naive Bayes model and the hide/dim decision.
-- Keep Prepare() in step with prepare() in companion/idiot_filter_trainer.py.
--
-- Layers (counts are added together at scoring time):
--   seed     starter examples, in memory only (Seed.lua)
--   learned  LearnedModel.lua from the trainer (LLM labels only)
--   auto     IdiotFilterDB.autoDelta: waves, repeats, reactions, /ignore, whispers, invites
--   manual   IdiotFilterDB.manualDelta: your flags and rescues (what Undo snapshots)
--   session  background "normal chat" learning, in memory only
local ns = select(2, ...).Filter
local M = {}
ns.Model = M

local MAX_TOKENS = 30
local MAX_GRAM_LEN = 120
local SMOOTH = 0.5
local CLAMP = 3
local WEIGHT = { w = 1.0, b = 0.8, c = 0.25, m = 0.6 }

M.ACTIVATE = 3.0       -- a clue counts toward junk only once its junk weight reaches this
M.HIDE_EVIDENCE = 6.0  -- strongest clue needs this much weight for a full hide
M.AUTO_EVENTS = 3      -- separate waves/repeats/reactions before auto learning may fully hide
M.AUTO_CAP = 2.0       -- most automatic signals can add for one message
M.MANUAL_W = 3.0       -- one manual flag
M.PROBATION = 0.10     -- dim band below the hide threshold
M.ONE_WORD_MAX = 3     -- in a message with more real words than this, one junk word alone only grays it out
local AUTO_MAX = 2500  -- clues kept in autoDelta
local AUTO_DAYS = 60   -- drop auto clues not seen for this long

-- subtracted from the score; these messages also can't be fully hidden without a manual flag
local CAT_OFFSET = { link = -1.5, lfg = -1.5, trade = -1.2, question = -0.8 }

-- everyday words: they still shape the score, but can never be the evidence behind a hide
local STOP = {}
for w in ([[a an the of to in on at for and or but is are was were be been it its this that
  these those i me my you your ur u he she him her they them we us our his their what who
  how why when where which with from by as if so not no yes do does did have has had can
  will just like get got go going im its dont all any some one out up about there here
  then than too very really more full]]):gmatch("%a+") do STOP[w] = true end

M.STOP = STOP

local function evidenceWord(f)
  local kind, rest = f:sub(1, 1), f:sub(3)
  if kind == "w" then return not STOP[rest] and rest ~= "#" and not ns.Senses.TwoMeanings(rest) end
  if kind == "b" then
    local x, y = rest:match("^(%S+) (%S+)$")
    return x and not (STOP[x] and STOP[y]) -- a phrase needs at least one real word
  end
  return false
end

local LEET = { ["0"] = "o", ["1"] = "i", ["3"] = "e", ["4"] = "a", ["5"] = "s", ["7"] = "t", ["@"] = "a", ["$"] = "s" }

local TRADE = {
  "^wts$", "^wtb$", "^wtt$", "^lfw$", "^lf%d*m?$", "^lfg$", "^selling$", "^buying$",
  "^%d+g$", "^%d+k$", "^cod$", "^price", "^tips?$", "^craft",
}
local LFG_WORDS = {
  lfg = true, lfm = true, inv = true, invite = true, boss = true, worldboss = true,
  rare = true, spawn = true, spawned = true, summon = true, summons = true, tank = true, healer = true,
}
local MARKET_WORDS = { wts = true, wtb = true, wtt = true, lfw = true, selling = true, buying = true, cod = true }

local function isTrade(w)
  for i = 1, #TRADE do
    if w:find(TRADE[i]) then return true end
  end
  return false
end

local function collapse(w)
  local out, prev, run = {}, nil, 0
  for c in w:gmatch(".") do
    if c == prev then run = run + 1 else prev, run = c, 1 end
    if run <= 2 then out[#out + 1] = c end
  end
  return table.concat(out)
end

function M.Clean(msg)
  local hasLink = msg:find("|H", 1, true) ~= nil
  local s = msg:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|cn[^:]*:", "")
  s = s:gsub("|r", "")
  s = s:gsub("|H.-|h.-|h", " itemlink ")
  s = s:gsub("|T.-|t", "")
  s = s:gsub("|A.-|a", "")
  s = s:gsub("{[^}]*}", "")
  return s, hasLink
end

-- One key for "the same message": case, punctuation, prices, links and stretched letters don't matter.
-- Keep in step with text_key() in idiot_suite/vendor/trainer_core.py. nil when there is nothing to compare.
function M.TextKey(msg)
  local s = M.Clean(msg):lower()
  s = s:gsub("%[[^%]]*%]", " itemlink "):gsub("'", "")
  s = s:gsub("[%c%s%p]+", " "):gsub("%d+", "#")
  local n
  repeat s, n = s:gsub("(%l)%1%1", "%1%1") until n == 0
  s = s:gsub("^ ", ""):gsub(" $", "")
  local real = false -- only links or numbers: which item it was is gone
  for w in s:gmatch("%S+") do if w ~= "itemlink" and w ~= "#" then real = true; break end end
  if not real or #s > 200 or not s:find("[%a\128-\255]") then return nil end
  return s
end

---------------------------------------------------------------- features
function M.Prepare(e)
  local clean, hasLink = M.Clean(e.raw)
  e.hasLink = hasLink

  local letters, caps = 0, 0
  for c in clean:gmatch("%a") do
    letters = letters + 1
    if c:find("%u") then caps = caps + 1 end
  end

  local lower = clean:lower()
  e.lower = lower
  local tokens, tradeish = {}, false
  local lfg, market = false, false
  for w in lower:gmatch("[%w@%$']+") do
    w = w:gsub("'", "")
    if w ~= "" then
      if isTrade(w) then
        tradeish = true
        if w:find("^lf%d*m?$") or w == "lfg" then lfg = true else market = true end
      elseif w:find("%a") and w:find("[013457@%$]") then
        w = w:gsub("[013457@%$]", LEET)
      end
      w = collapse(w)
      if LFG_WORDS[w] then lfg = true end
      if MARKET_WORDS[w] then market = true end
      tokens[#tokens + 1] = w
    end
  end
  e.tokens = tokens
  e.text = table.concat(tokens, " ")
  e.tradeish = tradeish

  -- protected category (strongest wins)
  local coords = clean:find("%d+%.?%d*%s*,%s*%d+%.?%d*") ~= nil
  if hasLink then e.cat = "link"
  elseif lfg or coords then e.cat = "lfg"
  elseif market then e.cat = "trade"
  elseif clean:find("?", 1, true) and #clean > 15 then e.cat = "question"
  else e.cat = nil end

  local feats, grams = {}, {}
  local function add(f) feats[f] = true end
  local n = math.min(#tokens, MAX_TOKENS)
  local useGrams = #clean <= MAX_GRAM_LEN
  for i = 1, n do
    local t = tokens[i]
    if t:find("^%d+$") then add("w:#") else add("w:" .. t) end
    if i < n then add("b:" .. t .. " " .. tokens[i + 1]) end
    if useGrams then
      local p = "^" .. t .. "$"
      for j = 1, #p - 2 do
        local g = p:sub(j, j + 2)
        grams[g] = true
        add("c:" .. g)
      end
    end
  end

  if letters >= 6 and caps / letters > 0.7 then add("m:caps") end
  if #tokens <= 2 then add("m:short") elseif #tokens >= 25 then add("m:long") end
  if hasLink then add("m:link") end
  if tradeish then add("m:trade") end
  if clean:find("?", 1, true) then add("m:question") end
  if clean:find("!!", 1, true) then add("m:bang") end

  e.mentions = nil
  for w in lower:gmatch("%a+") do
    local a = ns.activeNames[w]
    if a and a.key ~= e.key and (e.t or 0) - a.t < 300 then
      e.mentions = a.key
      add("m:mention")
      break
    end
  end

  e.feats, e.grams = feats, grams
  ns.Senses.Read(e)
  return e
end

---------------------------------------------------------------- layers
local sessionLayer = { junk = {}, fine = {}, nJunk = 0, nFine = 0 }
local lastEvent = {} -- clue -> last event key that counted (session only)

local function layers()
  local db = ns.db
  return ns.seedLayer, ns.learned, db.autoDelta, db.manualDelta, sessionLayer
end

local function get(l, side, f)
  return l and l[side][f] or 0
end

local function junkCount(f)
  local seed, learned, auto, manual = layers()
  return get(seed, "junk", f) + get(learned, "junk", f) + get(auto, "junk", f) + get(manual, "junk", f)
end

local function fineCount(f)
  local seed, learned, auto, manual, sess = layers()
  return get(seed, "fine", f) + get(learned, "fine", f) + get(auto, "fine", f) + get(manual, "fine", f)
    + get(sess, "fine", f)
end

function M.Totals()
  local j, f = 0, 0
  local all = { layers() } -- the trainer layer may be nil, so don't use ipairs
  for i = 1, 5 do
    local l = all[i]
    if l then j = j + (l.nJunk or 0); f = f + (l.nFine or 0) end
  end
  return j, f
end

function M.Breakdown(f)
  local seed, learned, auto, manual, sess = layers()
  return {
    seedJ = get(seed, "junk", f), learnedJ = get(learned, "junk", f),
    autoJ = get(auto, "junk", f), manualJ = get(manual, "junk", f),
    fine = fineCount(f), fineTrusted = fineCount(f) - get(sess, "fine", f), events = auto.events[f] or 0,
  }
end

local function addTo(l, cls, e, w, eventKey)
  local side = (cls == "junk") and l.junk or l.fine
  for f in pairs(e.feats) do
    local v = (side[f] or 0) + w
    -- keep negative values: a clue reset is stored as a negative offset in your flags layer
    if v > -0.0001 and v < 0.0001 then side[f] = nil else side[f] = v end
  end
  if cls == "junk" then l.nJunk = math.max(0, l.nJunk + w) else l.nFine = math.max(0, l.nFine + w) end
  if l.seen then
    local day = math.floor(time() / 86400)
    for f in pairs(e.feats) do l.seen[f] = day end
    if cls == "junk" and eventKey then
      for f in pairs(e.feats) do
        if lastEvent[f] ~= eventKey then
          lastEvent[f] = eventKey
          l.events[f] = (l.events[f] or 0) + 1
        end
      end
    end
  end
end
M.AddTo = addTo

---------------------------------------------------------------- labels
-- src: "manual" (your flags, rescues), "background", or an automatic signal
-- ("wave", "repeat", "reaction", "ignore", "whisper", "invite").
function M.Label(e, cls, w, src, eventKey)
  local db = ns.db
  if src == "manual" then
    if e.manual == cls then return end
    if e.manual then addTo(db.manualDelta, e.manual, e, -M.MANUAL_W) end -- switching your mind
    addTo(db.manualDelta, cls, e, M.MANUAL_W)
    ns.Signals.AdjustSender(e.key, cls, 2)
    e.manual = cls
    e.labeled = true
    db.manualDirty = true
  elseif src == "background" then
    if e.labeled then return end
    addTo(sessionLayer, "fine", e, w)
    e.labeled = true
  else
    if e.manual then return end -- your call stands
    local used = e.autoW or 0
    local allow = math.min(w, M.AUTO_CAP - used)
    if allow <= 0 then return end
    e.autoW = used + allow
    addTo(db.autoDelta, cls, e, allow, eventKey)
    ns.Signals.AdjustSender(e.key, cls, allow)
    e.labeled = true
  end
end

---------------------------------------------------------------- deciding
function M.Threshold()
  local s, fp = ns.db.settings, ns.db.fp
  local adj = s.autoAdjust and (fp.adj or 0) or 0
  return math.min(0.99, s.threshold + adj)
end

local function realWords(e)
  local n, seen = 0, {}
  for _, w in ipairs(e.tokens) do
    if not seen[w] and not STOP[w] and not w:find("^%d+$") then seen[w] = true; n = n + 1 end
  end
  return n
end

-- Sets e.p, e.action ("hide" / "dim" / "pass"), e.evidence and e.reasons.
function M.Decide(e)
  local s = ns.db.settings
  local nJ, nF = M.Totals()
  local dj, df = nJ + 2 * SMOOTH, nF + 2 * SMOOTH
  local logit, maxEv, maxF, maxManual = 0, 0, nil, false
  local r1, r2, r3 -- top three junk clues {f, c}
  local innocent = ns.Senses.Innocent(e)
  local junkWords, combo = 0, false -- a full hide needs a combination, not one word

  for f in pairs(e.feats) do
    local j, fi = junkCount(f), fineCount(f)
    if j < M.ACTIVATE or (innocent and innocent[f]) then j = 0 end
    if j + fi > 0 then
      local c = math.log((j + SMOOTH) / dj) - math.log((fi + SMOOTH) / df)
      if c > CLAMP then c = CLAMP elseif c < -CLAMP then c = -CLAMP end
      c = c * (WEIGHT[f:sub(1, 1)] or 1)
      logit = logit + c
      if c > 0 and evidenceWord(f) then
        -- Evidence = the strongest single word or phrase's TRUSTED junk weight, minus its fine
        -- weight. (Letter chunks and traits like "very short" support the score but can't be evidence.)
        -- Trusted: starter set, your flags, the trainer, and live learning only once the
        -- clue has been seen in 3+ separate events (so one wave can only dim).
        local b = M.Breakdown(f)
        local trusted = b.seedJ + b.manualJ + b.learnedJ + ((b.events >= M.AUTO_EVENTS) and b.autoJ or 0)
        local ev = trusted - b.fineTrusted -- background learning only shapes the score
        if ev >= M.ACTIVATE then
          if f:sub(1, 1) == "b" then combo = true else junkWords = junkWords + 1 end
        end
        if ev > maxEv then maxEv, maxF, maxManual = ev, f, b.manualJ > 0 end
      end
      if c > 0 then
        -- rank real words above filler words and letter chunks when explaining
        local k = f:sub(1, 1)
        local rank = (evidenceWord(f) or k == "m") and c or c * 0.3
        if not r1 or rank > r1[3] then r1, r2, r3 = { f, c, rank }, r1, r2
        elseif not r2 or rank > r2[3] then r2, r3 = { f, c, rank }, r2
        elseif not r3 or rank > r3[3] then r3 = { f, c, rank } end
      end
    end
  end

  local reasons = {}
  for _, r in ipairs({ r1, r2, r3 }) do
    reasons[#reasons + 1] = { r[1], math.floor(r[2] * 10 + 0.5) / 10 } -- compact: {clue, weight}
  end
  local rep = ns.Signals.SenderBonus(e.key)
  logit = logit + rep
  if rep >= 0.5 or rep <= -0.5 then reasons[#reasons + 1] = { "rep", rep } end
  local protectedCat = s.protectCategories and e.cat
  if protectedCat then
    local off = CAT_OFFSET[e.cat]
    logit = logit + off
    reasons[#reasons + 1] = { "cat:" .. e.cat, off }
  end
  if e.waveId then reasons[#reasons + 1] = { "wave", 0 } end

  local p = 1 / (1 + math.exp(-logit))
  e.p, e.evidence, e.reasons, e.topClue = p, maxEv, reasons, maxF

  -- protected messages need one of YOUR flags behind the top clue to be fully hidden
  local thr = M.Threshold()
  local enough = combo or junkWords >= 2 or realWords(e) <= M.ONE_WORD_MAX
  if p >= thr and maxEv >= M.HIDE_EVIDENCE and enough and not (protectedCat and not maxManual) then
    e.action = "hide"
  elseif s.probation and p >= thr - M.PROBATION then
    e.action = "dim"
  else
    e.action = "pass"
  end
end

---------------------------------------------------------------- upkeep
-- a new trainer model arrived: halve live learning instead of wiping it
function M.DecayAuto()
  local a = ns.db.autoDelta
  for _, side in ipairs({ "junk", "fine" }) do
    local t = a[side]
    for f, v in pairs(t) do
      v = v * 0.5
      if v < 0.5 then t[f] = nil else t[f] = v end
    end
  end
  a.nJunk, a.nFine = a.nJunk * 0.5, a.nFine * 0.5
  for f in pairs(a.seen) do
    if not a.junk[f] and not a.fine[f] then a.seen[f] = nil; a.events[f] = nil end
  end
end

-- keep autoDelta small: drop stale clues, then the weakest
function M.PruneAuto()
  local a = ns.db.autoDelta
  local today = math.floor(time() / 86400)
  local function drop(f)
    a.junk[f], a.fine[f], a.seen[f], a.events[f] = nil, nil, nil, nil
  end
  local list = {}
  for f, day in pairs(a.seen) do
    if today - day > AUTO_DAYS then drop(f) else list[#list + 1] = f end
  end
  if #list <= AUTO_MAX then return end
  table.sort(list, function(x, y)
    return (a.junk[x] or 0) + (a.fine[x] or 0) < (a.junk[y] or 0) + (a.fine[y] or 0)
  end)
  for i = 1, #list - AUTO_MAX do drop(list[i]) end
end

function M.ResetLearning()
  local db = ns.db
  ns.Snapshot("Before reset")
  db.autoDelta = ns.NewLayer(true)
  db.manualDelta = ns.NewLayer(false)
  db.known = {}
  sessionLayer = { junk = {}, fine = {}, nJunk = 0, nFine = 0 }
  wipe(lastEvent)
  wipe(db.senders)
  for _, e in ipairs(ns.recent) do e.manual, e.labeled, e.autoW = nil, nil, nil end
end

---------------------------------------------------------------- plain-English reasons
local META = {
  caps = "all caps", short = "very short", long = "very long", link = "has a link", trade = "trade words",
  question = "a question", bang = "lots of !!", mention = "aimed at another player",
}
local CAT = { link = "has a link (protected)", lfg = "group/event info (protected)",
  trade = "trade post (protected)", question = "a question (protected)" }

function M.Explain(reasons)
  if type(reasons) ~= "table" then return "" end
  local out = {}
  for _, r in ipairs(reasons) do
    local f, c = r[1], r[2] or 0
    local strength = c >= 2 and " (strong)" or ""
    local kind, val = f:match("^(%a):(.*)$")
    if f == "rule:notes" then
      out[#out + 1] = "player is in one of your Bad categories (player notes)"
    elseif f == "rule:recruit" then
      out[#out + 1] = "guild recruitment whisper from a stranger"
    elseif f == "rule:always" then
      out[#out + 1] = format("your Always Hide rule '%s'", tostring(r[3] or ""))
    elseif f == "rule:never" then
      out[#out + 1] = format("your Never Hide rule '%s'", tostring(r[3] or ""))
    elseif f:find("^topic:") then
      local t = ns.db and ns.db.topics[f:sub(7)]
      out[#out + 1] = format("topic %s (%s)", t and t.name or f:sub(7), tostring(r[3] or ""))
    elseif f == "known:you" then
      out[#out + 1] = "you decided this message before"
    elseif f == "known:llm" then
      out[#out + 1] = "the LLM settled this message before"
    elseif f == "rep" then
      out[#out + 1] = c > 0 and "sender flagged before" or "sender trusted"
    elseif f == "wave" then
      out[#out + 1] = "copycat wave"
    elseif f == "throttle" then
      local m = tonumber(r[3]) or 0
      out[#out + 1] = m < 1 and "repeated ad (same as one you saw under a minute ago)"
        or format("repeated ad (same as one you saw %d min ago)", m)
    elseif f:find("^cat:") then
      out[#out + 1] = CAT[f:sub(5)] or f
    elseif kind == "w" then
      out[#out + 1] = format("word '%s'%s", val == "#" and "(number)" or val, strength)
    elseif kind == "b" then
      out[#out + 1] = format("phrase '%s'%s", val, strength)
    elseif kind == "c" then
      out[#out + 1] = format("spelling like '%s'", (val:gsub("[%^%$]", "")))
    elseif kind == "m" then
      out[#out + 1] = META[val] or val
    end
  end
  return table.concat(out, ", ")
end

---------------------------------------------------------------- learned clues (Rules tab)
-- strongest junk words and phrases across all layers
function M.TopClues(limit)
  local seen, list = {}, {}
  local seed, learned, auto, manual = layers()
  for _, l in ipairs({ seed, auto, manual }) do
    for f in pairs(l.junk) do seen[f] = true end
  end
  if learned then for f in pairs(learned.junk) do seen[f] = true end end
  for f in pairs(seen) do
    if evidenceWord(f) then
      local j = junkCount(f)
      if j >= M.ACTIVATE then list[#list + 1] = { f = f, j = j, fine = fineCount(f) } end
    end
  end
  table.sort(list, function(a, b) return a.j > b.j end)
  while #list > (limit or 50) do table.remove(list) end
  return list
end

-- neutralize a clue: your flags layer gets an offsetting amount so its total junk weight is 0
function M.ResetClue(f)
  local manual = ns.db.manualDelta
  local total = junkCount(f)
  if total <= 0 then return end
  manual.junk[f] = (manual.junk[f] or 0) - total
  ns.db.manualDirty = true
end

function M.ClueLabel(f)
  local kind, val = f:match("^(%a):(.*)$")
  return (kind == "b" and "phrase: " or "word: ") .. (val or f)
end
