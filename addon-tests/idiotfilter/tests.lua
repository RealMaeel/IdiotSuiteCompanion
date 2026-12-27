local fails = 0
local function check(name, cond, extra)
  print((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. extra .. "]") or ""))
  if not cond then fails = fails + 1 end
end
local function show(e) return string.format("%s p=%.3f ev=%.1f why=%s", e.action, e.p, e.evidence or 0, ns.Model.Explain(e.reasons)) end

-- 1. seeded junk
local hid, _, e = say("Cow Pie", "MOOOOOOOO")
check("moo hidden out of the box", hid == true, show(e))
-- 2. trade post
local _, _, e2 = say("Bob Stone", "WTS |cff1eff00|Hitem:2589::::::::1:::::::|h[Linen Cloth]|h|r 5g each", "trade")
check("trade post passes", e2.action == "pass", show(e2))
-- 3. ordinary chat
local _, _, e3 = say("Ann Lee", "anyone want to group for wailing caverns")
check("normal chat passes", e3.action == "pass", show(e3))
-- 4. question
local _, _, e4 = say("Ann Lee", "where do i train cooking in stormwind?")
check("question passes", e4.action == "pass", show(e4))
-- 5. dedupe across chat windows
local before = ns.session.hidden + ns.session.dimmed + ns.session.passed
say("Cow Pie", "moo", nil, { line = 9999 })
say("Cow Pie", "moo", nil, { line = 9999, dt = 0 })
local after = ns.session.hidden + ns.session.dimmed + ns.session.passed
check("same lineID counted once", after - before == 1, tostring(after - before))
-- 6. secret values pass through untouched
local r = FILTER(nil, "CHAT_MSG_CHANNEL", "SECRET", "X", "", "1. General", "", "", 1, 1, "General", 7, 50000, "G")
check("secret msg passes", r == false)
local r2 = FILTER(nil, "CHAT_MSG_CHANNEL", "hello", "X", "", "SECRET", "", "", 1, 1, "SECRET", 7, 50001, "G")
check("secret channel name passes", r2 == false)
-- 7. own messages never filtered
local _, _, me = say("RealMaeel", "moo", nil, { guid = "Player-1-ME" })
check("own message protected", me.action == "pass")
check("myKey includes surname", ns.myKey == "RealMaeel", tostring(ns.myKey))
-- 8. a new meme wave: dims at first, never fully hidden by one wave
local acts = {}
for i, who in ipairs({ "Al A", "Bo B", "Cy C", "Di D", "RealMaeel E" }) do
  local _, _, w = say(who, "banana phone lol", nil, { dt = 3 })
  acts[#acts + 1] = w.action
end
check("single wave does not fully hide", not table.concat(acts, ","):find("hide"), table.concat(acts, ","))
local b = ns.Model.Breakdown("w:banana")
check("one wave = one event", b.events == 1, "events=" .. b.events .. " autoJ=" .. b.autoJ)
-- 9. three separate waves -> graduation allowed
for wave = 2, 3 do
  advance(600)
  for i, who in ipairs({ "Fa F", "Gu G", "Ha H", "Io I" }) do say(who .. wave, "banana phone lol", nil, { dt = 3 }) end
end
advance(600)
local _, _, g = say("Zed Z", "banana phone lol")
b = ns.Model.Breakdown("w:banana")
check("three waves = three events", b.events == 3, "events=" .. b.events)
check("pattern graduates after 3 waves", g.action == "hide", show(g))
-- 10. dimming keeps links clickable
local dimmed = ns.Dim("look |cff1eff00|Hitem:1|h[Thing]|h|r here")
check("dim keeps link intact", dimmed == "|cff777777look |r|cff1eff00|Hitem:1|h[Thing]|h|r|cff777777 here|r", dimmed)
-- 11. protected link message with junk words can't be auto-hidden
local _, _, pl = say("Yo Yo", "banana phone lol |cff1eff00|Hitem:1|h[Thing]|h|r")
check("link message not auto-hidden", pl.action ~= "hide", show(pl))
-- 12. manual flags: 1 flag dims max, 2 flags can hide
local _, _, t1 = say("Troll Guy", "your guild is full of potatoes")
check("unknown insult passes at first", t1.action == "pass", show(t1))
ns.FlagSender("troll guy", "junk")
local _, _, t2 = say("Troll Guy2", "your guild is full of potatoes")
check("after 1 flag: not hidden (evidence 3)", t2.action ~= "hide", show(t2))
ns.Model.Label(t2, "junk", nil, "manual")
local _, _, t3 = say("Troll Guy3", "your guild is full of potatoes")
check("after 2 flags: hidden", t3.action == "hide", show(t3))
local _, _, ord = say("Nice Person", "a list of things to do in the full moon festival")
check("common words alone don't hide", ord.action ~= "hide", show(ord))
-- 13. rescue lowers it and records FP
local item = ns.db.history[#ns.db.history]
ns.Rescue(item)
check("rescue recorded", #ns.db.fp.window >= 1 and ns.db.fp.window[#ns.db.fp.window] == 1)
-- 14. FP monitor raises threshold
local base = ns.Model.Threshold()
for i = 1, 50 do ns.RecordReview(i % 5 == 0) end -- 20% rescues
check("threshold raised on high FP", ns.Model.Threshold() > base, string.format("%.2f -> %.2f", base, ns.Model.Threshold()))
-- 15. evidence is max single clue, not a sum
local _, _, mx = say("Mo O", "moo moo moo")
local sum = 0
for f in pairs(mx.feats) do local b = ns.Model.Breakdown(f); sum = sum + b.seedJ + b.manualJ end
check("evidence is max clue, not a sum", (mx.evidence or 0) < sum / 2, string.format("%.1f vs sum %.1f", mx.evidence or 0, sum))
-- 17. per-message auto cap
local capE = { feats = { ["w:zzz"] = true }, key = "cap test" }
for i = 1, 5 do ns.Model.Label(capE, "junk", 1.0, "wave", "w-cap" .. i) end
check("auto cap 2.0 per message", (ns.db.autoDelta.junk["w:zzz"] or 0) <= 2.0001, tostring(ns.db.autoDelta.junk["w:zzz"]))
-- 18. normalized names
check("name keys", ns.Key("Bob-Stone") == "bob stone" and ns.Key("  BOB   stone ") == "bob stone")
-- 19. reasons explain
check("explain works", ns.Model.Explain(g.reasons):find("banana") ~= nil, ns.Model.Explain(g.reasons))
-- 20. slash commands don't error
for _, c in ipairs({ "stats", "channels", "threshold 96", "snapshots", "help", "dim off", "dim on", "junk zed" }) do
  local ok, err = pcall(SlashCmdList.IDIOTFILTER, c)
  check("slash " .. c, ok, err)
end
print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
