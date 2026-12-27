-- texlua tests/v13_tests.lua : guild recruitment topic + repeated-ad throttle (Idiot Filter 1.3.0)
arg = { [1] = 'addons/IdiotFilter' }
dofile('addon-tests/idiotfilter/harness.lua')
local fails = 0
local function check(name, cond, extra)
  print((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or ""))
  if not cond then fails = fails + 1 end
end
local function show(e) return string.format("%s p=%.2f topic=%s why=%s", e.action, e.p or 0, tostring(e.topic), ns.Model.Explain(e.reasons)) end

ns.db.settings.throttleRepeats = false -- topic tests first, without the throttle

-- GUILD RECRUITMENT TOPIC
local g = ns.db.topics.guild
check("guild topic exists, on, set to hide", g and g.enabled and g.action == "hide", g and g.action)
local function hidden(author, msg, ch)
  local _, _, e = say(author, msg, ch)
  return e
end
local a = hidden("Rec One", "<Ironforge Hearth> is recruiting, social guild, all levels welcome")
check("guild ad hidden", a.action == "hide" and a.topic == "guild", show(a))
local b = hidden("Rec Two", "<Dawn Patrol> recruiting casual raiders, whisper me")
check("tag + recruiting word hidden (no 'guild' word)", b.action == "hide" and b.topic == "guild", show(b))
local c = hidden("Raid Lead", "Recruiting for ZG, need 2 dps")
check("raid recruiting not a guild ad", c.topic ~= "guild", show(c))
local d = hidden("Raid Lead2", "LFM MC need heals and a tank")
check("raid LFM not a guild ad", d.topic ~= "guild", show(d))
local e = hidden("Guild Raider", "<Ironforge Hearth> LF2M heals for MC")
check("guild-tagged raid LFM not a guild ad", e.topic ~= "guild", show(e))
local f = hidden("Asker", "where is the guild bank in stormwind")
check("'guild bank' question not a guild ad", f.topic ~= "guild", show(f))
local h = hidden("Hearts", "i <3 this zone <-- so pretty")
check("<3 and <-- are not guild tags", h.topic ~= "guild", show(h))
local i = hidden("Rec Three", "Friendly guild recruiting! LF tank and healer for our raid team, all levels welcome")
check("guild ad with LFG words still hidden (lfg exemption)", i.action == "hide" and i.topic == "guild", show(i))
local j = hidden("Rec Four", "/ginv for a fun leveling crew")
check("ginv is strong on its own", j.topic == "guild", show(j))
-- the guild topic's starter word can be unlearned
local adItem
for _, it in ipairs(ns.db.history) do if it.topic == "guild" and it.msg:find("guild") then adItem = it; break end end
ns.NotTopic(adItem, "guild")
check("Not this topic weakens 'guild'", (g.tokens.guild[2] or 0) > 0)
-- older saves get the new topic
ns.db.topics.guild = nil
ns.Topics.Init()
check("existing saves gain the guild topic", ns.db.topics.guild and ns.db.topics.guild.tagAnchor == true)

-- REPEATED-AD THROTTLE
ns.db.settings.throttleRepeats = true
ns.db.settings.throttleMinutes = 5
local unreviewed0 = ns.UnreviewedCount()
local fpw0 = #ns.db.fp.window
local _, _, p1 = say("Port Mage", "WTS portals to Org UC TB 5g tips welcome", "trade")
check("first ad shows", p1.action ~= "throttled", show(p1))
local blocked, _, p2 = say("Port Mage", "WTS portals to Org UC TB 4g tips welcome!!", "trade", { dt = 30 })
check("same ad 30s later throttled (price changed)", p2.action == "throttled" and blocked == true, show(p2))
check("explains as a repeated ad", ns.Model.Explain(p2.reasons):find("repeated ad") ~= nil, ns.Model.Explain(p2.reasons))
local _, _, p3 = say("Port Mage", "WTS portals to Org UC TB 5g tips welcome", nil, { dt = 2 })
check("same ad in General throttled too (per sender, all channels)", p3.action == "throttled", show(p3))
local _, _, other = say("Other Mage", "WTS portals to Org UC TB 5g tips welcome", "trade", { dt = 5 })
check("a different player's ad still shows", other.action ~= "throttled", show(other))
local _, _, diff = say("Port Mage", "anyone know where the rare spawns in this zone", nil, { dt = 5 })
check("a different message from the same player shows", diff.action ~= "throttled", show(diff))
check("throttled lines don't count as Unreviewed", ns.UnreviewedCount() == unreviewed0, ns.UnreviewedCount())
check("throttled lines don't touch the FP monitor", #ns.db.fp.window == fpw0)
advance(5 * 60)
local _, _, p4 = say("Port Mage", "WTS portals to Org UC TB 5g tips welcome", "trade")
check("after the window it shows again", p4.action ~= "throttled", show(p4))
local _, _, p5 = say("Port Mage", "WTS portals to Org UC TB 5g tips welcome", "trade", { dt = 60 })
check("and the window starts over", p5.action == "throttled", show(p5))
local _, _, ty1 = say("Short Guy", "ty", nil)
local _, _, ty2 = say("Short Guy", "ty", nil)
check("short replies are not throttled", ty2.action ~= "throttled", show(ty2))
ns.AddRule("never", "portals")
local _, _, nv = say("Port Mage", "WTS portals to Org UC TB 5g tips welcome", "trade", { dt = 10 })
check("Never Hide rule beats the throttle", nv.action == "pass", show(nv))
ns.RemoveRule("never", "portals")
-- review: Show brings it back without learning
local thr
for _, it in ipairs(ns.db.history) do if it.action == "throttled" then thr = it end end
check("throttled lines are listed in history", thr ~= nil)
local before = ns.db.manualDirty
ns.ShowThrottled(thr)
check("Show marks it shown", thr.action == "shown")
check("session counts repeats", (ns.session.throttled or 0) >= 3, ns.session.throttled)
ns.db.settings.throttleRepeats = false
local _, _, off = say("Port Mage", "WTS portals to Org UC TB 5g tips welcome", "trade", { dt = 10 })
check("throttle can be turned off", off.action ~= "throttled", show(off))

-- window and settings code paths
ns.UI.Toggle(1)
ns.UI.Refresh()
print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
