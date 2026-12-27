-- settled messages: your decisions stick, the companion's LLM settles the rest (Idiot Filter 1.4.0)
arg = { [1] = 'addons/IdiotFilter' }
dofile('addon-tests/idiotfilter/harness.lua')
local fails = 0
local function check(name, cond, extra)
  print((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or ""))
  if not cond then fails = fails + 1 end
end
local function add(n, action, msg, more)
  local it = { n = n, t = time(), sender = "Some One", ch = "general", msg = msg, action = action, score = 90,
    reasons = { { "w:x", 1 } } }
  for k, v in pairs(more or {}) do it[k] = v end
  table.insert(ns.db.history, it)
  ns.db.seq = math.max(ns.db.seq, n)
  return it
end
local function reload(model)
  IdiotFilter_LearnedModel = model
  if FILES[1] == "LearnedModel.lua" then table.remove(FILES, 1) end
  FILTER, FILTERS, CHAINS = nil, {}, {} -- say() should reach the reloaded addon
  LoadAddon()
end

-- same cases as test_text_key_matches_the_addon in tests/test_chat_decides.py
local cases = {
  { "Moooooo!!", "moo" }, { "WTS Portals 5g, don't wait", "wts portals #g dont wait" },
  { "|cff0070dd|Hitem:1:2|h[Some Sword]|h|r pls", "itemlink pls" }, { "anal [Some Sword]", "anal itemlink" },
  { "  A  <Guild Tag>\tB ", "a guild tag b" }, { "привет  Мир", "привет Мир" }, { "123 !!", nil }, { "", nil },
  { "aaaaaaab {star} c", "aab c" }, { "[Some Sword] 5!", nil },
}
for _, c in ipairs(cases) do
  check("text key: " .. c[1], ns.Model.TextKey(c[1]) == c[2], tostring(ns.Model.TextKey(c[1])))
end

-- without the companion: gray messages are yours, confident hides and your own rules are not
local d1 = add(1, "dim", "purple monkey dishwasher parade")
local d2 = add(2, "dim", "Purple monkey, dishwasher parade!!")
add(3, "hide", "a confident hide")
add(4, "dim", "topic you chose to gray", { topic = "politics" })
add(5, "hide", "your rule", { reasons = { { "rule:always", 0, "x" } } })
local you, comp = ns.UnreviewedCount()
check("only unsure messages need you", you == 2 and comp == 0, you .. "/" .. comp)
ns.ConfirmJunk(d1)
check("confirming one settles its copies", ns.UnreviewedCount() == 0, ns.UnreviewedCount())
local hid, _, e = say("New Guy", "PURPLE monkey dishwasher parade")
check("the same message is hidden next time, no review", hid == true and e.settled and ns.UnreviewedCount() == 0, e.action)
ns.Rescue(d2)
local hid2, _, e2 = say("New Guy", "purple monkey dishwasher parade")
check("your latest decision wins", not hid2 and e2.action == "pass", e2.action)
ns.FlagSender("new guy", "junk")
check("flagging a player doesn't settle their text for everyone", ns.KnownVerdict("purple monkey dishwasher parade") == "fine")

-- with the companion
wipe(ns.db.history)
add(11, "dim", "one"); add(12, "dim", "two"); add(13, "hide", "three"); add(14, "dim", "four")
local t = time()
reload({ generated = "2026-12-27 10:00:00", nJunk = 0, nFine = 0, junk = {}, fine = {}, topics = {},
  known = { ["llm junk line here"] = "junk", ["llm fine line here"] = "fine", ["join our guild recruiting members"] = "fine",
    ["purple monkey dishwasher parade"] = "junk", ["wts llm junk"] = "junk" },
  reviews = { ["11:" .. t] = "junk", ["12:" .. t] = "unsure", ["13:" .. t] = "fine", ["99:1"] = "junk" } })
you, comp = ns.UnreviewedCount()
check("LLM verdicts settle the list; only its unsure one needs you", you == 1 and comp == 1, you .. "/" .. comp)
local asked = ns.db.history[2]
ns.AssignTopic(asked, "politics")
check("giving a topic settles it", ns.Needs(asked) == nil and ns.UnreviewedCount() == 0)
asked.topic, asked.settled, asked.ai = nil, nil, "unsure"
wall = wall + 3 * 86400
you, comp = ns.UnreviewedCount()
check("unchecked gray messages become yours after two days", you == 2 and comp == 0, you .. "/" .. comp)
check("LLM junk is hidden", select(3, say("Aa Bb", "LLM junk line here!")).action == "hide")
check("LLM junk in Trade is only dimmed", select(3, say("Aa Cc", "LLM junk line here", "trade")).action == "dim")
check("LLM junk with trade words is only dimmed", select(3, say("Aa Dd", "wts llm junk")).action == "dim")
check("LLM fine is shown", select(3, say("Aa Ee", "llm fine line here")).action == "pass")
check("topics still apply to LLM fine", select(3, say("Aa Ff", "join our guild, recruiting members")).topic == "guild")
check("your decision beats the LLM's", select(3, say("Aa Gg", "purple monkey dishwasher parade")).action == "pass")

-- a full list drops settled items before ones that need you
wipe(ns.db.history)
local keep = add(500, "dim", "needs a look")
keep.ai = "unsure"
for i = 1, 260 do say("Spam Er" .. i, "llm junk line here") end
check("a full list keeps what needs you", #ns.db.history == 200 and ns.db.history[1] == keep, #ns.db.history)

-- upgrade: decisions already in the list are remembered
IdiotFilterDB.known = nil
wipe(IdiotFilterDB.history)
table.insert(IdiotFilterDB.history, { n = 1, t = 1, ch = "general", msg = "old confirmed line", action = "confirmed" })
LoadAddon()
check("old confirmations are remembered", ns.KnownVerdict("old confirmed line") == "junk")
ns.Model.ResetLearning()
check("reset forgets them", ns.KnownVerdict("old confirmed line") == nil)
check("restoring the backup brings them back", ns.RestoreSnapshot(#ns.db.snapshots) and ns.KnownVerdict("old confirmed line") == "junk")
ns.UI.Toggle(1); ns.UI.Refresh(); ns.Options.UpdatePill()
print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
