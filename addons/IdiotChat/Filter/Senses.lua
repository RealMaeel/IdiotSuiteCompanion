-- Idiot Chat: words with two meanings.
--
-- "head" is the Onyxia buff in "head dropping in 5" and a sexual joke in other company, so the word alone says
-- nothing. Each entry below lists the word combinations that show which one is meant:
--   crude  { points, "phrase" }  a joke, when the phrase is there
--   cues   words that make a phrase from crude more certain when they are anywhere in the message
--   game   words anywhere in the message that show the game is meant (3 points each); weak ones give 1
--   plain  phrases where the word is used normally ("head to Ironforge")
-- The reading with more points wins. Without either, the word is left open and never hides anything by itself.
--
-- Phrases: "a/b" is either word, "*" is up to two words of any kind, a name in capitals is a list from LISTS.
-- Kept as mild as it can be while still matching what people type.
local ns = select(2, ...).Filter
local S = {}
ns.Senses = S

local GAME, WEAK, PLAIN = 3, 1, 5   -- points
local GAME_MAX = 6                  -- two strong game words are as good as ten
S.SURE = 2                          -- ahead by this much: hidden. Ahead by less: gray
local TALK_WINDOW, TALK_LINES = 180, 15 -- how far back the channel's talk helps to read a word

local LISTS = {
  GIVE = "give/gives/giving/givin/gave/gimme",
  GET = "get/gets/getting/gettin/got/receive/receives/receiving/want/wants",
  MY = "my/your/ur/his/her/their",
  ME = "me/him/her/them",
  FEEL = "suck/sucks/sucking/lick/licks/licking/grab/grabs/grabbing/touch/touching/tickle/stroke/stroking/polish/polishing/rub/rubbing/ride/riding/hold/holding",
}

-- people and places that turn "got head" into a joke
local PRIVATE = "gf girlfriend wife bf boyfriend husband mom mum mommy moms sister chick bed knees mouth lips tongue " ..
  "throat teeth sloppy horny sexy sex zipper unzip hooker swallow swallows spit naked kinky night giggity lol lmao lmfao haha hehe"
local WEAK_GAME = "raid raids raiding guild boss loot quest org orgrimmar sw stormwind server min mins minute minutes " ..
  "timer cd summon summons log logged group instance wts wtb lfm lfg"

local WORDS = {
  { word = "head", crude = {
      { 2, "GIVE * head" }, { 5, "GIVE * good/great/best/amazing/awesome/terrible/bad head" }, { 1, "GET * head" },
      { 2, "sloppy/toothy head" }, { 2, "head from/by ME/MY/ur/you" }, { 1, "love/loves/enjoy/enjoys * head" },
    },
    cues = PRIVATE, weak = WEAK_GAME,
    game = "ony onyxia onyxias nef nefarian nefs buff buffs buffed wbuff wbuffs rallying dragonslayer dmf songflower " ..
      "chronoboon boon zg hakkar drop drops dropping dropped pop pops popping popped turn turnin turned turning helm " ..
      "helmet enchant enchants arcanum libram slot vancleef thrall",
    talk = "buff buffs rallying dragonslayer dropping popping songflower",
    plain = { "head to/over/back/out/up/down/north/south/east/west/into/toward/towards/there/home/start/hunter/count/on/shot/first/hurts",
      "a/my/your/ur/his/their/its/thralls/big head", "GET the head" },
  },
  { word = "blow", forms = "blow blows blowing blew", crude = {
      { 3, "WORD ME" }, { 3, "WORD job/jobs" }, { 3, "WORD MY load/loads" },
    },
    plain = { "WORD ME up/away/off/out/over/to" }, game = "cds cooldowns", weak = "",
  },
  { word = "tip", crude = { { 3, "just the tip" }, { 2, "only the tip" } }, cues = PRIVATE,
    game = "enchant enchants enchanting mats lockbox lockboxes lockpicking portal portals port ports free gold fee money " ..
      "wts wtb lfw appreciated craft crafting spear sword iceberg", weak = "" },
  { word = "wood", crude = { { 3, "morning wood" }, { 1, "got/getting/have/has wood" }, { 2, "GIVE/giving ME wood" } },
    cues = PRIVATE, weak = WEAK_GAME, game = "simple log logs star stack stacks farm sell selling buy buying lumber fire campfire vendor craft" },
  { word = "balls", crude = { { 3, "FEEL * balls" }, { 2, "MY balls" }, { 2, "sweaty/hairy/blue/saggy balls" }, { 2, "balls deep" } },
    cues = PRIVATE, weak = "", game = "fire frost snow cannon crystal slime shadow magic" },
  { word = "nuts", crude = { { 3, "deez/deeez/these/dem nuts" }, { 3, "FEEL * nuts" }, { 2, "MY nuts" } }, cues = PRIVATE,
    weak = "", game = "bolts squirrel squirrels cooking recipe food" },
  { word = "bone", forms = "bone bones", crude = { { 2, "bone ME" }, { 2, "bone MY mom/mum/wife/sister" }, { 2, "jump/jumped * bones" } },
    cues = PRIVATE, weak = WEAK_GAME, game = "fragment fragments skeleton skeletons undead dust armor spear chips" },
  { word = "rod", crude = { { 2, "big/long/hard/thick/throbbing/stiff/meat rod" }, { 3, "FEEL MY * rod" } },
    cues = PRIVATE, weak = "", game = "fishing fish lure copper silver golden truesilver arcanite runed enchant enchanting wts wtb craft pole" },
  { word = "staff", crude = { { 3, "FEEL MY * staff" }, { 2, "hard/throbbing/meat staff" } }, cues = PRIVATE,
    weak = "", game = "int intellect spirit spellpower enchant enchants enchanting mage priest warlock druid drop drops dropped wts wtb roll" },
  { word = "mount", crude = { { 2, "mount me" }, { 3, "mount MY mom/mum/wife/sister/gf/girlfriend" } }, cues = PRIVATE, weak = WEAK_GAME,
    game = "training trainer gold epic level cost costs speed horse ram tiger kodo raptor wolf buy vendor 40 60" },
  { word = "ride", forms = "ride riding", crude = { { 2, "WORD me" }, { 2, "WORD MY face/mom/mum/wife/sister" } }, cues = PRIVATE,
    weak = WEAK_GAME, game = "training trainer gold epic horse ram tiger kodo raptor wolf boat zeppelin tram griffin gryphon" },
  { word = "tap", crude = { { 1, "tap that/dat" }, { 2, "id/would/wanna/gonna * tap that/dat" }, { 3, "tap that/dat ass/booty" } }, cues = PRIVATE,
    weak = WEAK_GAME, game = "mob mobs rare elite named tag tagged kill spawn mana life warlock" },
  { word = "suck", forms = "suck sucking", crude = { { 2, "WORD my/deez/these/me" }, { 2, "WORD on my/deez/these" } }, cues = PRIVATE,
    weak = "", game = "", plain = { "WORD it up", "WORD my blood/mana/life" } },
  { word = "wet", crude = { { 2, "make/makes/made/making/get/gets me * wet" }, { 1, "soaking wet" } }, cues = PRIVATE,
    weak = "", game = "rain raining swim swimming water wetlands river ocean" },
  { word = "daddy", crude = { { 2, "harder/spank/choke * daddy" }, { 2, "call me daddy" }, { 1, "yes daddy" } }, cues = PRIVATE, weak = "", game = "" },
  { word = "said", crude = { { 2, "thats what she said" }, { 2, "that is/was what she said" }, { 2, "what she said lol/lmao/haha" } }, weak = "", game = "" },

  -- no joke here, but the word on its own says too little for the junk filter or a topic
  { word = "trash", weak = "", game = "mob mobs pull pulls clear cleared clearing pack packs respawn respawns boss bosses farm loot vendor gray grey bags drop drops",
    other = { "trash player/players/guild/human/at/talk/kid", "you/your/youre/ur/he/hes/shes/theyre are/is/so/such trash", "you/youre/ur/hes/shes trash" } },
  { word = "woke", weak = "", game = "alarm sleep slept asleep morning", plain = { "woke up/me/him/her/them/to/from/the", "just/i woke" }, },
  { word = "conservative", weak = "", game = "pull pulls pulling mana threat aggro heals healing cooldowns dps estimate" },
  { word = "church", weak = "", game = "stormwind scarlet monastery cathedral sm westfall duskwood goldshire npc trainer quest mobs undead graveyard" },
}

---------------------------------------------------------------- reading the lists
local byForm = {} -- every spelling of a word -> its entry

local function set(text)
  local s = {}
  for w in (text or ""):gmatch("%S+") do s[w] = true end
  return s
end

local function phrase(text, forms)
  local out = {}
  for part in text:gmatch("%S+") do
    if part == "*" then out[#out + 1] = "*"
    else
      local alt = {}
      for w in part:gmatch("[^/]+") do
        if w == "WORD" then for f in pairs(forms) do alt[f] = true end
        elseif LISTS[w] then for x in LISTS[w]:gmatch("[^/]+") do alt[x] = true end
        else alt[w] = true end
      end
      out[#out + 1] = alt
    end
  end
  return out
end

for _, d in ipairs(WORDS) do
  d.formSet = set(d.forms or d.word)
  for f in pairs(d.formSet) do byForm[f] = d end
  d.cueSet, d.gameSet, d.weakSet, d.talkSet = set(d.cues), set(d.game), set(d.weak), set(d.talk)
  for _, c in ipairs(d.crude or {}) do c.p = phrase(c[2], d.formSet) end
  for _, k in ipairs({ "plain", "other" }) do
    for i, text in ipairs(d[k] or {}) do d[k][i] = phrase(text, d.formSet) end
  end
end

-- does the phrase start at token i? Returns the token it ends on.
local function matchAt(p, tokens, i, j)
  j = j or 1
  if j > #p then return i - 1 end
  if p[j] == "*" then
    for skip = 0, 2 do
      local last = matchAt(p, tokens, i + skip, j + 1)
      if last then return last end
    end
    return nil
  end
  if tokens[i] and p[j][tokens[i]] then return matchAt(p, tokens, i + 1, j + 1) end
end

local function find(p, tokens)
  for i = 1, #tokens do
    local last = matchAt(p, tokens, i)
    if last then return table.concat(tokens, " ", i, last) end
  end
end

local function findAny(list, tokens)
  for _, p in ipairs(list or {}) do if find(p, tokens) then return true end end
end

---------------------------------------------------------------- one message
local function judge(d, tokens)
  local crude, words = 0, nil
  for _, c in ipairs(d.crude or {}) do
    local hit = find(c.p, tokens)
    if hit then
      -- phrases overlap ("giving head", "giving good head"): the strongest counts
      if c[1] > crude then crude, words = c[1], hit end
    end
  end
  local cue, strong, weak = false, 0, 0
  for _, t in ipairs(tokens) do
    if not d.formSet[t] then
      if d.cueSet[t] then cue = true end
      if d.gameSet[t] then strong = strong + GAME elseif d.weakSet[t] then weak = WEAK end
    end
  end
  if crude > 0 and cue then crude = crude + 2 end
  local game = math.min(GAME_MAX, strong) + weak
  if findAny(d.plain, tokens) then game = game + PLAIN end
  return crude, game, words
end

-- what the channel was just talking about: "game", "crude" or nil
local function talk(d, e)
  local r, seen = ns.recent, 0
  for i = #r, 1, -1 do
    local o = r[i]
    if o ~= e and o.ch == e.ch then
      seen = seen + 1
      if seen > TALK_LINES or (e.t or 0) - (o.t or 0) > TALK_WINDOW then return nil end
      local was = o.senses and o.senses[d.word]
      if was then return was end
      for _, t in ipairs(o.tokens or {}) do if d.talkSet[t] then return "game" end end
    end
  end
end

-- Sets e.senses (word -> "game" / "crude"), e.plainWords (spellings that mean nothing special here) and
-- e.crude ({ points ahead, the words }) when a joke is the better reading.
function S.Read(e)
  e.senses, e.plainWords, e.crude = nil, nil, nil
  local done
  for _, t in ipairs(e.tokens or {}) do
    local d = byForm[t]
    if d and not (done and done[d]) then
      done = done or {}
      done[d] = true
      local crude, game, words = judge(d, e.tokens)
      local lead = crude - game
      if crude > 0 and lead > 0 and lead < S.SURE then -- close: the conversation decides
        local was = talk(d, e)
        if was == "game" then lead, game = 0, crude elseif was == "crude" then lead = S.SURE end
      end
      local sense
      if crude > 0 and lead > 0 then
        sense = "crude"
        if not e.crude or lead > e.crude[1] then e.crude = { lead, words, d.word } end
      elseif game > 0 and not findAny(d.other, e.tokens) then
        sense = "game"
        e.plainWords = e.plainWords or {}
        for f in pairs(d.formSet) do e.plainWords[f] = true end
      end
      if sense then
        e.senses = e.senses or {}
        e.senses[d.word] = sense
      end
    end
  end
end

-- a word with two meanings is never evidence by itself, whatever was learned about it
function S.TwoMeanings(w) return byForm[w] ~= nil end

-- Clues that may not count toward junk in this message: the word itself, phrases with it, and the letter chunks
-- only it has. "head dropping in 5" must not pay for the jokes that taught the filter about "head".
function S.Innocent(e)
  if not e.plainWords then return nil end
  local out, others = {}, {}
  local function chunks(w, into)
    local p = "^" .. w .. "$"
    for j = 1, #p - 2 do into["c:" .. p:sub(j, j + 2)] = true end
  end
  for i, t in ipairs(e.tokens) do
    if e.plainWords[t] then
      out["w:" .. t] = true
      if e.tokens[i - 1] then out["b:" .. e.tokens[i - 1] .. " " .. t] = true end
      if e.tokens[i + 1] then out["b:" .. t .. " " .. e.tokens[i + 1]] = true end
      chunks(t, out)
    else
      chunks(t, others)
    end
  end
  for g in pairs(others) do out[g] = nil end
  return out
end
