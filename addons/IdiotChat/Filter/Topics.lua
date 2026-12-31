-- Idiot Chat: topic filters (politics, religion, real-world news, sports, guild recruitment, and your own)
--
-- A topic fires when a message has ONE strong keyword, or TWO+ distinct topic words.
-- Context-only words ("party", "vote", "team") count only next to another topic word,
-- so "LFG party" never triggers Politics. Words with two meanings ("head", "woke") are read from the words
-- around them first (Senses.lua) and count only when they mean the topic.
-- Each topic learns: Assign a message to it and its words count toward the topic;
-- Rescue it or say "Not this topic" and those words count against it.
local ns = select(2, ...).Filter
local T = {}
ns.Topics = T

local ASSIGN_W = 1.5   -- weight per word when you assign a message to a topic
local MAX_WORD_W = 3   -- most one learned word can add
local STRONG_W = 5     -- one strong keyword scores 99.3%, so it clears any Sensitivity setting

-- Starter keywords: real-world terms only. Lore words (king, war, council, alliance,
-- horde, god, light, legion...) are deliberately left out.
T.DEFAULTS = {
  politics = {
    name = "Politics", enabled = true,
    strong = "trump, biden, obama, kamala, democrat, democrats, republican, republicans, gop, maga, " ..
      "liberal, liberals, conservative, conservatives, leftist, leftists, congress, senate, senator, " ..
      "election, elections, ballot, impeach, impeachment, abortion, immigration, socialism, socialist, " ..
      "communism, communist, fascism, fascist, woke, potus, tariff, tariffs, putin, zelensky, netanyahu",
    context = "party, left, right, vote, voting, bill, state, government, tax, taxes, policy, rights, " ..
      "law, laws, country, america, border, freedom, president",
  },
  religion = {
    name = "Religion", enabled = false,
    strong = "jesus, christ, christian, christians, christianity, bible, allah, islam, muslim, muslims, " ..
      "quran, atheist, atheists, atheism, judaism, jewish, hindu, hinduism, buddhism, buddhist, church, " ..
      "scripture, pope, satan, religion, religious",
    context = "god, pray, prayer, faith, heaven, hell, sin, worship, believe, soul",
  },
  news = {
    name = "Real-World News", enabled = false,
    strong = "covid, pandemic, ukraine, gaza, israel, palestine, cnn, msnbc, foxnews, inflation, " ..
      "recession, headlines",
    context = "news, breaking, attack, economy, market, prices, government, president, war, country",
  },
  sports = {
    name = "Sports", enabled = false,
    strong = "nfl, nba, mlb, nhl, superbowl, touchdown, quarterback, playoffs, worldcup, fifa, espn, " ..
      "football, soccer, basketball, baseball, hockey, nascar, ufc, cowboys, packers, yankees, lakers, " ..
      "chiefs, patriots, steelers",
    context = "game, team, score, season, coach, league, draft, fans, match, win",
  },
}

-- Guild recruitment: "guild" (or a real <Guild Tag>) is a topic word that needs a second, recruiting word
-- next to it, so "<Hearth> recruiting, social guild, all levels" fires while "Recruiting for ZG, need 2 dps",
-- "LFM MC need heals", "<Hearth> LF2M heals for MC" and "where's the guild bank?" don't.
-- "guild" starts as a learned word, so "Not this topic" can weaken it like any other.
T.DEFAULTS.guild = {
  name = "Guild Recruitment", enabled = true, action = "hide",
  hideLfg = true,     -- guild ads often say "LF tank/healer for our raid team": hide them anyway
  tagAnchor = true,   -- a real <Guild Name> tag counts as a topic word
  strong = "ginv, ginvite",
  context = "recruiting, recruit, recruits, recruitment, members, join, joining, raiders, casual, social, " ..
    "levels, active, friendly, community, discord, family, apply, application, applications, newbies, " ..
    "welcome, adults, mature, roleplay, whisper, pst",
  tokens = { guild = 2, guilds = 2 },
}

-- Sexual jokes: mostly word combinations from Senses.lua, because "head", "wood" or "balls" alone say nothing.
-- The keywords here have no other meaning in WoW chat.
T.DEFAULTS.sexualjokes = {
  name = "Sexual Jokes", enabled = true, action = "hide",
  strong = "anal, blowjob, blowjobs, handjob, handjobs, boner, boners, boobs, boobies, tits, porn, pornhub, " ..
    "onlyfans, horny, dildo, cum, orgasm, nudes, milf, milfs",
  context = "sex, sexy, naked, kinky, daddy, bed, wet, hard",
}
local JOKES = "sexualjokes"

-- a real guild tag: <Ironforge Hearth>, not <3, <-- or a short emote
local TAG_PATTERN = "<%a[%a%s'%-][%a%s'%-][%a%s'%-]+>"
local TAG_W = 2

local cache = {} -- id -> { strong = set, context = set }

-- the same normalization chat words get (lowercase, "sooooo" -> "soo")
local function norm(w)
  w = w:lower():gsub("^%s+", ""):gsub("%s+$", "")
  local out, prev, run = {}, nil, 0
  for c in w:gmatch(".") do
    if c == prev then run = run + 1 else prev, run = c, 1 end
    if run <= 2 then out[#out + 1] = c end
  end
  return table.concat(out)
end

function T.ParseList(text)
  local list, seen = {}, {}
  for w in (text or ""):gmatch("[^,]+") do
    w = norm(w)
    if w ~= "" and not seen[w] then seen[w] = true; list[#list + 1] = w end
  end
  return list
end

function T.ListText(list)
  return table.concat(list or {}, ", ")
end

local function setOf(list)
  local s = {}
  for _, w in ipairs(list or {}) do s[w] = true end
  return s
end

function T.Rebuild()
  wipe(cache)
  for id, t in pairs(ns.db.topics) do
    cache[id] = { strong = setOf(t.strong), context = setOf(t.context) }
  end
end

local function newTopic(name, def)
  local tokens = {}
  for w, n in pairs(def and def.tokens or {}) do tokens[w] = { n, 0 } end
  return {
    name = name, enabled = true, threshold = 0.92, action = def and def.action or "dim",
    strong = def and T.ParseList(def.strong) or {}, context = def and T.ParseList(def.context) or {},
    tokens = tokens, seeded = def ~= nil,
    hideLfg = def and def.hideLfg or nil, tagAnchor = def and def.tagAnchor or nil,
  }
end

function T.Init()
  local db = ns.db
  db.topics = db.topics or {}
  for id, def in pairs(T.DEFAULTS) do
    if not db.topics[id] then
      local t = newTopic(def.name, def)
      t.enabled = def.enabled
      db.topics[id] = t
    end
  end
  for _, t in pairs(db.topics) do
    t.tokens = t.tokens or {}
    t.strong = t.strong or {}
    t.context = t.context or {}
    t.threshold = t.threshold or 0.92
    t.action = t.action or "dim"
  end
  T.Rebuild()
end

-- topics sorted by name, for lists and menus
function T.Sorted(enabledOnly)
  local list = {}
  for id, t in pairs(ns.db.topics) do
    if not enabledOnly or t.enabled then list[#list + 1] = { id = id, t = t } end
  end
  table.sort(list, function(a, b) return a.t.name:lower() < b.t.name:lower() end)
  return list
end

function T.Create(name)
  name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return nil end
  local id = name:lower():gsub("[^%w]", "")
  if id == "" or ns.db.topics[id] then return nil end
  ns.db.topics[id] = newTopic(name)
  T.Rebuild()
  ns.db.manualDirty = true
  return id
end

function T.Delete(id)
  local def = T.DEFAULTS[id]
  if def then -- starter topics are reset, not deleted
    local t = newTopic(def.name, def)
    t.enabled = ns.db.topics[id] and ns.db.topics[id].enabled or false
    ns.db.topics[id] = t
  else
    ns.db.topics[id] = nil
  end
  T.Rebuild()
  ns.db.manualDirty = true
end

-- words in a message that can carry a topic
local function contentWords(e)
  local list, seen = {}, {}
  for _, w in ipairs(e.tokens or {}) do
    if #w >= 3 and not w:find("^%d+$") and not ns.Model.STOP[w] and not seen[w] then
      seen[w] = true
      list[#list + 1] = w
    end
  end
  return list
end

local function learnedWeight(id, t, w, both)
  local tok = t.tokens[w]
  local v = 0
  if tok then v = (tok[1] or 0) - (tok[2] or 0) end
  local L = ns.learned and ns.learned.topics and ns.learned.topics[id]
  if L and L[w] then v = v + L[w] end
  if v > MAX_WORD_W then v = MAX_WORD_W end
  if v < 0 and not both then v = 0 end
  return v
end

-- score one topic: probability-like value 0-1, the words that matched, and for jokes "sure" or "maybe"
function T.Score(id, e)
  local t, c = ns.db.topics[id], cache[id]
  if not t or not c then return 0 end
  local sum, distinct, strong, ctx = 0, 0, false, 0
  local words, ctxWords, seen = {}, {}, {}
  local content = {}
  for _, w in ipairs(contentWords(e)) do content[w] = true end
  for _, w in ipairs(e.tokens or {}) do
    if not seen[w] and not (e.plainWords and e.plainWords[w]) then
      seen[w] = true
      -- keywords you listed always count, even short ones like "uk" or "eu";
      -- words learned from assignments must be real content words (3+ letters, not filler)
      if c.strong[w] then
        sum, distinct, strong = sum + STRONG_W, distinct + 1, true
        words[#words + 1] = w
      else
        local lw = content[w] and learnedWeight(id, t, w) or 0
        if lw >= 0.5 then
          sum, distinct = sum + lw, distinct + 1
          words[#words + 1] = w
        elseif c.context[w] then
          ctx = ctx + 1
          ctxWords[#ctxWords + 1] = w
        end
      end
    end
  end
  if t.tagAnchor and e.raw and e.raw:find(TAG_PATTERN) then
    sum, distinct = sum + TAG_W, distinct + 1
    words[#words + 1] = "<guild tag>"
  end
  if distinct >= 1 and ctx > 0 then -- context words only count next to a real topic word
    sum, distinct = sum + ctx, distinct + ctx
    for _, w in ipairs(ctxWords) do words[#words + 1] = w end
  end
  if id == JOKES then
    if strong then return 1 - math.exp(-sum), words, "sure" end
    if e.crude then
      -- "Not this topic" on a joke counts against its word, so the same combination needs more next time
      local lead = e.crude[1] + math.min(0, learnedWeight(id, t, e.crude[3], true))
      if lead >= ns.Senses.SURE then return 0.99, { e.crude[2] }, "sure" end
      if lead >= 1 then return 0.93, { e.crude[2] }, "maybe" end
    end
  end
  if not strong and distinct < 2 then return 0, words end
  return 1 - math.exp(-sum), words
end

local RANK = { pass = 0, dim = 1, hide = 2 }

-- after the junk model: a topic can raise the action, never lower it
function T.Apply(e)
  local best, bestP, bestWords, bestSure
  for id, t in pairs(ns.db.topics) do
    if t.enabled then
      local p, words, sure = T.Score(id, e)
      if p >= t.threshold and (not bestP or p > bestP) then best, bestP, bestWords, bestSure = id, p, words, sure end
    end
  end
  if not best then return end
  local t = ns.db.topics[best]
  local action = t.action == "hide" and "hide" or "dim"
  -- protected messages (links, LFG, trade, questions) are only dimmed by topics,
  -- except guild ads that mention roles ("LF tank for our raid team") and clear sexual jokes ("anal [Sword]")
  if bestSure == "maybe" then action = "dim" end
  if action == "hide" and e.cat and bestSure ~= "sure" and ns.db.settings.protectCategories and not (t.hideLfg and e.cat == "lfg") then
    action = "dim"
  end
  e.topic = best
  e.reasons = e.reasons or {}
  table.insert(e.reasons, 1, { "topic:" .. best, math.floor(bestP * 100 + 0.5) / 100, table.concat(bestWords, ", ") })
  if RANK[action] > RANK[e.action or "pass"] then
    e.action = action
    e.p = math.max(e.p or 0, bestP)
  end
end

-- you put a message in a topic: its words count toward that topic
function T.Assign(id, e)
  local t = ns.db.topics[id]
  if not t then return 0 end
  local n = 0
  for _, w in ipairs(contentWords(e)) do
    local tok = t.tokens[w] or { 0, 0 }
    tok[1] = tok[1] + ASSIGN_W
    t.tokens[w] = tok
    n = n + 1
  end
  ns.db.manualDirty = true
  return n
end

-- "not this topic" (or a rescue of a topic decision): the matched learned words count against it
function T.Unassign(id, e)
  local t, c = ns.db.topics[id], cache[id]
  if not t or not c then return 0 end
  local n = 0
  for _, w in ipairs(contentWords(e)) do
    if not c.strong[w] then -- strong keywords are edited in the Topics tab instead
      local tok = t.tokens[w] or { 0, 0 }
      tok[2] = tok[2] + ASSIGN_W
      t.tokens[w] = tok
      n = n + 1
    end
  end
  ns.db.manualDirty = true
  return n
end
