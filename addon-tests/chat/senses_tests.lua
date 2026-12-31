-- words with two meanings: the combination decides, not the word (Idiot Chat 2.2.0)
arg = { [1] = 'addons/IdiotChat/Filter' }
dofile('addon-tests/chat/harness.lua')
local fails = 0
local function check(name, cond, extra)
  print((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or ""))
  if not cond then fails = fails + 1 end
end
local n = 0
local function one(msg, ch) -- a new player each time, long after the last message: no conversation, no repeats
  n = n + 1
  advance(3600)
  local _, _, e = say("Player N" .. n, msg, ch)
  return e
end
local function expect(want, list)
  for _, msg in ipairs(list) do
    local e = one(msg)
    check(want .. ": " .. msg, e.action == want, e.action .. " " .. ns.Model.Explain(e.reasons))
  end
end

expect("pass", { -- "head" the world buff, the item, the everyday word
  "head in 5 min at org gates", "Onyxia head dropping in 2 minutes", "anyone dropping head tonight?", "when is head",
  "who's giving head buff", "our guild is giving the ony head in 10", "getting head and zg then logging off",
  "just got head and dmf, ready for raid", "did I miss head?", "need head and heart before MC", "head popping soon in SW",
  "turning in head at 8 server", "Nef head in 3 mins, get in SW", "WTB head enchant", "best head for a level 40 warrior?",
  "give me a heads up before the pull", "get head to toe tier 2", "I'm heading to IF", "head to the inn and wait",
  "my head hurts after that wipe", "it went over his head lol", "got the head from van cleef? hand it in", "Thrall wants the head",
  "my gf and I got ony head together",
  -- the other words
  "tips appreciated", "just the tip of the spear dropped", "WTS lockbox opening, just the tip please, any fee is fine",
  "WTB simple wood", "need wood for a campfire", "snow balls in the mailbox", "a bone fragments farm spot?", "wts runed copper rod",
  "enchant my staff please", "how much gold for the mount at 40", "blow your cooldowns now", "the boss blew me up", "it blew me away",
  "tap that mob first", "can't tap that rare its tagged", "give me a ride on the zeppelin", "warlocks suck at tanking",
  "this patch sucks", "the drop rate is nuts", "it's going nuts in here", "clear the trash before the boss", "trash mobs respawn fast",
  "i just woke up, what did I miss", "make a conservative pull or lose threat", "swimming to wetlands, soaking wet",
  "what did she say about the raid", "dps suck on this server",
})
expect("hide", {
  "I love getting head from your mom", "my gf is giving me head right now lol", "she gave me good head", "Onyxia gives great head",
  "giving free head behind the inn", "who wants to give me head", "got some sloppy head last night", "getting head lol",
  "just the tip", "blow me", "deez nuts", "suck my balls", "I got morning wood", "polish my big rod", "come stroke my staff",
  "mount me", "ride my face", "I'd tap that", "that's what she said", "call me daddy", "bone your mom",
  "anal [Thunderfury]", "send nudes", "want a blowjob?", "blow my load",
})
expect("dim", { "anyone getting head tonight?" }) -- could be either: shown in gray

-- the conversation settles the unclear ones
advance(3600)
say("Al A", "world buff at 8, everyone welcome")
check("after talk about buffs it is the buff", select(3, say("Bo B", "anyone else getting head tonight?")).action == "pass")
advance(3600)
say("Cy C", "my wife gave me head")
check("after a joke it is a joke", select(3, say("Di D", "I am getting head too")).action == "hide")
advance(3600)
say("Cy E", "my wife gave me head")
check("a joke before it doesn't make the buff one", select(3, say("Di F", "ony head in 5 min")).action == "pass")

-- what the jokes taught must not cost the buff anything
IdiotFilter_LearnedModel = nil
ns.learned = { nJunk = 200, nFine = 200, junk = { ["w:head"] = 40, ["b:getting head"] = 20, ["c:hea"] = 40, ["c:ead"] = 40,
  ["c:^he"] = 40, ["c:ad$"] = 40, ["w:zorp"] = 40 }, fine = {}, topics = {}, known = { ["getting head buff"] = "junk", ["getting head"] = "junk" } }
check("learned junk on the word doesn't touch the buff", one("getting head before the buffs run out").action == "pass")
check("an LLM verdict on the exact words doesn't either", one("Getting head buff!").action == "pass")
local e = one("so head")
check("the word alone never hides", e.action ~= "hide" and (e.evidence or 0) == 0, e.action .. " " .. (e.evidence or 0))
-- the same for any learned word: one word can't hide a longer message
check("one learned word hides a short message", one("zorp zorp").action == "hide", ns.Model.Explain(one("zorp zorp").reasons))
ns.learned.nFine = 2000
local long = one("zorp somewhere near ratchet docks today")
check("one learned word only grays out a longer one", long.action == "dim", long.action .. " " .. long.p)
ns.learned.junk["b:zorp somewhere"] = 20
check("a learned combination hides it", one("zorp somewhere near ratchet docks today").action == "hide")
ns.learned = nil

-- the player's word counts
local j = one("giving head")
check("joke hidden before", j.action == "hide" and j.topic == "sexualjokes", j.action)
ns.Rescue(ns.db.history[#ns.db.history])
check("rescued: the same combination is no longer hidden", one("he is giving head").action ~= "hide")
ns.db.topics.sexualjokes.enabled = false
check("the topic can be turned off", one("deez nuts").action == "pass")
ns.db.topics.sexualjokes.enabled = true
ns.db.topics.sexualjokes.action = "dim"
check("or only gray them out", one("deez nuts").action == "dim")
ns.db.topics.sexualjokes = nil
ns.Topics.Init()
check("players who already have the addon get the topic", ns.db.topics.sexualjokes.enabled and ns.db.topics.sexualjokes.action == "hide")

-- other topics read their words the same way
ns.db.topics.religion.enabled = true
check("woke in politics", one("this game went woke").topic == "politics")
check("church in religion", one("the church says so").topic == "religion")
check("the church in Stormwind is a place", one("the quest is in the church in stormwind").topic == nil)
print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
