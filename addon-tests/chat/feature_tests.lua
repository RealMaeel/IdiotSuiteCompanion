arg = { [1] = 'addons/IdiotChat/Filter' }
dofile('addon-tests/chat/harness.lua')
local fails = 0
local function check(name, cond, extra)
  print((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or ""))
  if not cond then fails = fails + 1 end
end
local function show(e) return string.format("%s p=%.2f topic=%s why=%s", e.action, e.p or 0, tostring(e.topic), ns.Model.Explain(e.reasons)) end

-- TOPICS
local _, _, a = say("Pol Guy", "trump is going to win the election again")
check("politics strong keyword dims", a.action == "dim" and a.topic == "politics", show(a))
local _, _, b = say("Lfg Guy", "lfg party for deadmines need tank")
check("'LFG party' does not trigger politics", b.topic == nil, show(b))
local _, _, c = say("Vote Guy", "vote for my party")
check("context words alone don't trigger", c.topic == nil, show(c))
local _, _, c2 = say("Vote Guy", "vote for the republicans party")
check("strong + context triggers", c2.topic == "politics", show(c2))
local _, _, d = say("Sports Fan", "the cowboys lost again lol")
check("sports is off by default", d.topic == nil, show(d))
ns.db.topics.sports.enabled = true
local _, _, d2 = say("Sports Fan", "the cowboys lost again lol")
check("sports on: triggers", d2.topic == "sports", show(d2))
-- lore words never trigger politics
local _, _, lore = say("Lore Guy", "the alliance king sent the council to war against the horde")
check("lore words don't trigger politics", lore.topic == nil, show(lore))
-- protected: topic 'hide' becomes dim on a question
ns.db.topics.politics.action = "hide"
local _, _, q = say("Asker", "does anyone think biden will run again?")
check("topic hide downgraded to dim on a question", q.action == "dim", show(q))
local _, _, h = say("Ranter", "biden and trump are both clowns")
check("topic hide works", h.action == "hide", show(h))
ns.db.topics.politics.action = "dim"
-- learning a new topic word by assignment
local _, _, m1 = say("Crypto Bro", "bitcoin to the moon buy dogecoin now")
check("crypto not a topic yet", m1.topic == nil, show(m1))
local id = ns.Topics.Create("Crypto")
check("create topic", id == "crypto")
local item = ns.db.history[#ns.db.history]
ns.AddHistory(m1)
ns.AssignTopic(ns.db.history[#ns.db.history], "crypto")
local _, _, m2 = say("Crypto Bro2", "dogecoin and bitcoin pumping hard")
check("assigned topic learns", m2.topic == "crypto", show(m2))
ns.NotTopic(ns.db.history[#ns.db.history], "crypto")
local _, _, m3 = say("Crypto Bro3", "dogecoin and bitcoin pumping hard")
check("not-this-topic unlearns", m3.topic == nil, show(m3))
-- topic word from the trainer layer
ns.learned = { nJunk = 0, nFine = 0, junk = {}, fine = {}, topics = { politics = { filibuster = 3, cloture = 3 } } }
local _, _, tl = say("Wonk", "the filibuster and cloture rules")
check("trainer topic words count", tl.topic == "politics", show(tl))
ns.learned = nil

-- RULES
ns.AddRule("always", "Buy Gold")
local _, _, r1 = say("Seller", "cheap BUY GOLD at goldsite")
check("always hide rule", r1.action == "hide" and ns.Model.Explain(r1.reasons):find("Always Hide"), show(r1))
ns.AddRule("never", "moo")
local _, _, r2 = say("Cow", "MOOOOOO")
check("never hide rule beats the model", r2.action == "pass", show(r2))
ns.RemoveRule("never", "moo")
local _, _, r3 = say("Cow", "MOOOOOO")
check("rule removed", r3.action == "hide", show(r3))
ns.AddRule("whitelist", "Cow")
local _, _, r4 = say("Cow", "MOOOOOO")
check("whitelisted player passes", r4.action == "pass" and ns.db.rules.whitelist["cow"], show(r4))
-- CLUE RESET
local clues = ns.Model.TopClues(50)
check("top clues listed", #clues > 0 and clues[1].f, clues[1] and clues[1].f)
ns.Model.ResetClue("w:moo")
local _, _, r5 = say("Cow2", "moo")
check("reset clue stops hiding", r5.action ~= "hide", show(r5))
local _, _, r6 = say("Cow3", "moo moo")
local flagged = ns.db.history[#ns.db.history]
-- SNAPSHOT with topics/rules
ns.Snapshot("test")
local snapIndex = #ns.db.snapshots
ns.db.topics.crypto = nil
check("crypto removed before restore", ns.db.topics.crypto == nil)
ns.RestoreSnapshot(snapIndex)
check("restore brings back topics", ns.db.topics.crypto ~= nil)
-- full snapshot list (5): restoring still uses the right backup even though a new one is added first
for i = 1, 6 do ns.Snapshot("fill " .. i) end
ns.db.topics.crypto = nil
ns.RestoreSnapshot(#ns.db.snapshots)
check("restore from a full backup list", ns.db.topics.crypto ~= nil)
-- sensitivity 99%: one strong keyword still triggers
ns.db.topics.politics.threshold = 0.99
local _, _, hi = say("Strong One", "biden said what")
check("strong keyword clears 99% sensitivity", hi.topic == "politics", show(hi))
ns.db.topics.politics.threshold = 0.92
-- short keywords you add yourself work (even ones on the filler list)
ns.db.topics.news.enabled = true
table.insert(ns.db.topics.news.strong, "uk")
table.insert(ns.db.topics.news.context, "us")
ns.Topics.Rebuild()
local _, _, uk = say("Brit", "the uk is in the news")
check("2-letter strong keyword works", uk.topic == "news", show(uk))
local _, _, us = say("Yank", "join us for the raid")
check("2-letter context word alone doesn't trigger", us.topic == nil, show(us))
ns.db.topics.news.enabled = false

-- REVIEW ACTIONS
for i = 1, 3 do say("Troll " .. i, "your mom is a potato farmer") end
local hist = ns.db.history
local last = hist[#hist]
ns.Rescue(last)
check("rescue marks item", last.action == "rescued")
check("unreviewed count works", type(ns.UnreviewedCount()) == "number", ns.UnreviewedCount())

-- WINDOW: build + every tab
ROWS_BUILT = 0
local ok, err = pcall(ns.UI.Toggle, 1)
check("window builds", ok, err)
check("main window (not fallback)", IdiotFilterMain ~= nil and IdiotFilterMain:IsShown())
for tab = 1, 4 do
  local ok2, err2 = pcall(function() IdiotFilterMain.Tabs[tab]._OnClick() end)
  check("tab " .. tab .. " opens", ok2, err2)
end
check("rows rendered", ROWS_BUILT > 0, ROWS_BUILT)
local printedErr = false
for _, m in ipairs(printed) do if m:find("window error") then printedErr = m end end
check("no refresh errors", not printedErr, printedErr)
-- click review buttons on a rendered row
IdiotFilterMain.Tabs[1]._OnClick()
local page = IdiotFilterMain.pages[1]
local box = page.list
page.pills[2]._OnClick(page.pills[2]) -- "All": the list opens on "Needs you"
local okRow, errRow = pcall(function()
  for _, it in ipairs(box._data) do
    local row = Magic(); box._view._init(row, it)
    for _, b in ipairs(row.btn) do if b.fn and b._text ~= "Topic" then b.fn(b, it) break end end
    break
  end
end)
check("review button click", okRow, errRow)
local okT, errT = pcall(function()
  local row = Magic(); box._view._init(row, box._data[1])
  for _, b in ipairs(row.btn) do if b._text == "Topic" then b.fn(b, box._data[1]) end end
  LAST_MENU._items[1]._fn()
end)
check("topic menu assign", okT, errT)
-- rules tab modes
for _, mode in ipairs({ "always", "never", "whitelist", "clues" }) do
  local okm, errm = pcall(function()
    IdiotFilterMain.Tabs[3]._OnClick()
    for _, b in ipairs(IdiotFilterMain.pages[3].modes) do if b.key == mode then b._OnClick() end end
  end)
  check("rules mode " .. mode, okm, errm)
end
-- topics tab: select + save
local okS, errS = pcall(function()
  IdiotFilterMain.Tabs[2]._OnClick()
  local pane = IdiotFilterMain.pages[2].pane
  pane.strong:SetText("trump, biden, newword")
  pane.save._OnClick()
end)
check("topics save", okS, errS)
check("topics save applied", ns.db.topics.politics.strong[3] == "newword" or ns.db.topics.crypto, table.concat(ns.db.topics.politics.strong, ","):sub(1, 40))
-- stats tab restore button
local okR, errR = pcall(function()
  IdiotFilterMain.Tabs[4]._OnClick()
  StaticPopupDialogs["IDIOTFILTER_RESTORE"].OnAccept(nil, 1)
end)
check("restore from stats tab", okR, errR)
-- popups
local okP, errP = pcall(function()
  local fake = Magic(); fake.editBox = Magic(); fake.editBox:SetText("Gossip")
  StaticPopupDialogs["IDIOTFILTER_NEWTOPIC"].OnAccept(fake)
  local fake2 = Magic(); fake2.editBox = Magic(); fake2.editBox:SetText("MyChannel")
  StaticPopupDialogs["IDIOTFILTER_CHANNEL"].OnAccept(fake2)
end)
check("popups work", okP and ns.db.topics.gossip and ns.db.settings.channels.mychannel, errP)
StaticPopupDialogs["IDIOTFILTER_RESETSETTINGS"].OnAccept()
check("reset settings restores defaults", ns.db.settings.channels.mychannel == nil and ns.db.settings.threshold == 0.95 and ns.db.topics.gossip)

-- SETTINGS
check("settings registered", PROXIES["IDIOTFILTER_THRESHOLD"] ~= nil)
PROXIES["IDIOTFILTER_THRESHOLD"].set(97)
check("threshold slider maps to 0.97", math.abs(ns.db.settings.threshold - 0.97) < 1e-9 and PROXIES["IDIOTFILTER_THRESHOLD"].get() == 97)
PROXIES["IDIOTFILTER_CH_LOOKINGFORGROUP"].set(true)
check("channel checkbox", ns.db.settings.channels.lookingforgroup == true)
PROXIES["IDIOTFILTER_PROBATION"].set(false)
check("probation toggle", ns.db.settings.probation == false)
PROXIES["IDIOTFILTER_PROBATION"].set(true)
local okB = pcall(BUTTONS["Filter window"])
check("settings open-window button", okB)

-- GUILD RECRUITMENT WHISPERS
local wline = 70000
local function whisper(from, text, opts)
  opts = opts or {}
  wline = wline + 1
  return FILTERS.CHAT_MSG_WHISPER(nil, "CHAT_MSG_WHISPER", text, from, "Common", "", "", opts.flags or "", 0, 0, "", 7, wline, opts.guid or ("G-" .. from))
end
local spam = {
  "Hey! <Dark Legion> is recruiting all levels, want an invite?",
  "Would you like to join our guild? We are a chill leveling guild",
  "<Realigned> founding team recruiting, we raid Tue/Thu. Interested?",
  "hi, our guild is looking for active members, guild bank and perks!",
  "Recruiting for a new social guild, inv?",
}
for _, t in ipairs(spam) do check("recruit whisper hidden: " .. t:sub(1, 30), whisper("Rando Guy", t) == true) end
local normal = {
  "hey can you invite me to your group for the quest?",
  "are you in a guild?",
  "thanks for the help earlier!",
  "how much for the fiery enchant?",
  "wanna group for deadmines?",
}
for _, t in ipairs(normal) do check("normal whisper passes: " .. t:sub(1, 30), whisper("Nice Guy", t) == false) end
-- someone you've whispered can recruit you without being filtered
EVENT_FRAME._OnEvent(EVENT_FRAME, "CHAT_MSG_WHISPER_INFORM", "hello", "Pal Person")
check("whisper from someone you messaged passes", whisper("Pal Person", "want to join our guild?") == false)
check("GM whisper never filtered", whisper("Game Master", "join our guild", { flags = "GM" }) == false)
check("own guid never filtered", whisper("Testy Tester", "join our guild", { guid = "Player-1-ME" }) == false)
check("recruit whisper is in Review", ns.db.history[#ns.db.history].ch == "whisper" and
  ns.Model.Explain(ns.db.history[#ns.db.history].reasons):find("recruitment") ~= nil)
-- rescue lets that person through for the session
local witem
for i = #ns.db.history, 1, -1 do if ns.db.history[i].ch == "whisper" then witem = ns.db.history[i] break end end
ns.Rescue(witem)
check("rescued whisper shown", witem.action == "rescued" and printed[#printed]:find("Rescued whisper") ~= nil)
check("rescued sender let through", whisper(witem.sender, "join our guild today") == false)
-- setting off
ns.db.settings.blockRecruitWhispers = false
check("setting off: nothing filtered", whisper("Rando Two", "recruiting! join our guild") == false)
ns.db.settings.blockRecruitWhispers = true
check("settings checkbox registered", PROXIES["IDIOTFILTER_BLOCKRECRUITWHISPERS"] ~= nil)

-- CHAT LOG
check("chat logging turned on at login", CHATLOG == true)
PROXIES["IDIOTFILTER_AUTOCHATLOG"].set(false)
check("setting off stops the log we started", CHATLOG == false and ns.db.settings.autoChatLog == false)
PROXIES["IDIOTFILTER_AUTOCHATLOG"].set(true)
check("setting on starts it again", CHATLOG == true)

-- PILL
check("pill exists", IdiotFilterPill ~= nil)
IdiotFilterPill._OnClick(IdiotFilterPill, "RightButton")
check("pill right-click pauses", ns.db.settings.enabled == false and IdiotFilterPill.text._text == "IF: OFF", IdiotFilterPill.text._text)
IdiotFilterPill._OnClick(IdiotFilterPill, "RightButton")
check("pill resumes", ns.db.settings.enabled == true)
local okE = pcall(IdiotFilterPill._OnEnter, IdiotFilterPill)
check("pill tooltip", okE)

-- MENU
local okM, errM = pcall(function()
  local root = Magic()
  MENUS["MENU_UNIT_FRIEND"](nil, root, { name = "Troll", server = "3" })
  local sub = root._items[1]
  for _, it in ipairs(sub._items) do if it._fn then it._fn() end end
end)
check("right-click submenu", okM, errM)
local okM2, errM2 = pcall(function()
  local root = Magic()
  MENUS["MENU_CHAT_PLAYER"](nil, root, { name = "Nobody Here" })
  check("menu disables when no message", root._items[1]._items[1]._enabled == false)
end)
check("menu with unknown player", okM2, errM2)
local okM3, errM3 = pcall(function()
  local root = Magic()
  MENUS["MENU_UNIT_FRIEND"](nil, root, { name = "Troll", server = "SECRET" })
end)
check("menu ignores a secret server value", okM3, errM3)

-- SLASH
for _, cmdline in ipairs({ "", "settings", "stats", "channels", "threshold 95", "help", "learn on", "junk troll 1" }) do
  local oks, errs = pcall(SlashCmdList.IDIOTFILTER, cmdline)
  check("slash '" .. cmdline .. "'", oks, errs)
end

-- the whole part turned off, and on again (pausing is something else: that keeps the pill)
local offSaid
IdiotSuiteButton = { SayOff = function(n) offSaid = n end }
ns.UI.Toggle(1)
ns.TurnOn(false)
check("off: window and pill are gone", not IdiotFilterMain:IsShown() and not IdiotFilterPill:IsShown())
local seenBefore = ns.session.passed + ns.session.hidden + ns.session.dimmed
FILTER(nil, "CHAT_MSG_CHANNEL", "WTS boost cheap gold www", "Off Tester", "", "2. Trade", "", "", 0, 2, "Trade", 0, 987654, "g")
check("off: chat isn't looked at", ns.session.passed + ns.session.hidden + ns.session.dimmed == seenBefore)
SlashCmdList.IDIOTFILTER("")
check("off: the command says so", offSaid == "The chat filter", offSaid)
ns.TurnOn(true)
FILTER(nil, "CHAT_MSG_CHANNEL", "WTS boost cheap gold www", "Off Tester", "", "2. Trade", "", "", 0, 2, "Trade", 0, 987654, "g")
check("on again: pill back, chat looked at", IdiotFilterPill:IsShown() and ns.session.passed + ns.session.hidden + ns.session.dimmed > seenBefore)

-- FALLBACK WINDOW when ScrollBox API is missing
local saved = CreateScrollBoxListLinearView
CreateScrollBoxListLinearView = nil
LoadAddon()
local okF, errF = pcall(ns.UI.Toggle)
check("fallback window used when API missing", okF and IdiotFilterWindow ~= nil and IdiotFilterWindow:IsShown(), errF)
CreateScrollBoxListLinearView = saved

print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
