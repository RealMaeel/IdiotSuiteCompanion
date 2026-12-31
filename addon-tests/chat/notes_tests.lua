arg = { [1] = 'addons/IdiotChat/Filter' }
dofile('addon-tests/chat/harness.lua')   -- loads Idiot Filter
local fails = 0
local function check(name, cond, extra)
  print((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or ""))
  if not cond then fails = fails + 1 end
end
local IFns = ns
local nns = {}
CVARS = { nameplateShowFriends = "0" }
GetCVarBool = function(k) return CVARS[k] == "1" end
SetCVar = function(k, v) CVARS[k] = v end
INCOMBAT = false
InCombatLockdown = function() return INCOMBAT end
MAGIC_METHODS.SetSize = function(s, w, h) s._w, s._h = w, h end
MAGIC_METHODS.SetTextColor = function(s, r, g, b) s._color = { r, g, b } end
local function LoadNotes()
  nns = {}
  SENDER_FILTERS = {}
  local n0 = #frames
  for _, f in ipairs({ "Notes.lua", "Share.lua", "Hooks.lua", "UI.lua" }) do
    assert(loadfile("addons/IdiotChat/Notes/" .. f))("IdiotChat", { Notes = nns })
  end
  for i = n0 + 1, #frames do
    local fr = frames[i]
    if fr._OnEvent then fr._OnEvent(fr, "ADDON_LOADED", "IdiotChat"); fr._OnEvent(fr, "PLAYER_LOGIN") end
  end
  -- the event frame Hooks.lua creates at login (group, LFG and nameplate events)
  for i = #frames, n0 + 1, -1 do
    if frames[i]._OnEvent then NOTES_EVENTS = frames[i]; break end
  end
end
LoadNotes()
ns = IFns
local function plain(s) return (s or ""):gsub("|T.-|t", "<icon>"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end

-- CATEGORIES
local cats = nns.SortedCats()
check("starter categories", #cats == 5 and nns.Cat("spammer") and nns.Cat("avoid").kind == "bad", #cats)
local good = nns.AddCategory("Good Person", "good")
local sucks = nns.AddCategory("Sucks", "bad", "skull")
check("create custom categories", good == "goodperson" and sucks == "sucks" and nns.Cat(sucks).icon == "skull")
check("duplicate name refused", nns.AddCategory("good person") == nil)
check("find category by name", nns.FindCat("Good Person") == "goodperson" and nns.FindCat("SPAMMER") == "spammer")

-- ENTRIES + TYPED NOTES
nns.SetEntry("Bob Stone", "avoid", "ninja'd the Arcanite Reaper")
nns.SetEntry("Kind Soul", good, "great healer, ran BRD with us")
nns.SetEntry("Spam Guy", "spammer", "spams Trade every 30 seconds")
nns.SetEntry("Rude Dude", sucks, "they suck because they rage-quit every dungeon")
check("typed note saved", IdiotFilterNotesDB.players["rude dude"].note:find("rage%-quit") ~= nil)
check("name-format independent", IdiotFilterNotes.GetOwnTag("bob-stone") == "avoid")

-- IDIOT FILTER (Good = never filtered, Bad + hide = hidden)
check("filter action: good -> white", IdiotFilterNotes.GetFilterAction("kind soul") == "white")
check("filter action: spammer -> hide", IdiotFilterNotes.GetFilterAction("spam guy") == "hide")
check("filter action: sucks (bad, hide default on) -> hide", IdiotFilterNotes.GetFilterAction("rude dude") == "hide")
local _, _, e = say("Spam Guy", "hello everyone how is it going")
check("Spammer hidden in channel", e.action == "hide" and ns.Model.Explain(e.reasons):find("Bad categories") ~= nil, e.action)
local _, _, k = say("Kind Soul", "MOOOOOOO")
check("Good Person never filtered", k.action == "pass", k.action)
nns.Cat(sucks).hide = false
check("Bad without 'hide in chat' isn't hidden", IdiotFilterNotes.GetFilterAction("rude dude") == nil)
nns.Cat(sucks).hide = true
nns.SetEntry("Wary One", "caution", "")
check("Caution never hides", IdiotFilterNotes.GetFilterAction("wary one") == nil)

-- CHAT ICONS next to the name
local rn = ShownName("CHAT_MSG_SAY", "hey all", "Rude Dude")
check("icon with the name in /say", rn == "Rude Dude |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:0|t", rn)
local _, msg = RunChain("CHAT_MSG_SAY", "hey all", "Rude Dude")
check("the message itself isn't changed", msg == "hey all", msg)
check("class colored names keep their color", plain(ShownName("CHAT_MSG_SAY", "x", "Rude Dude", "|cffff0000Rude Dude|r")) == "Rude Dude <icon>")
check("dashed names match too", plain(ShownName("CHAT_MSG_SAY", "x", "Rude-Dude")) == "Rude-Dude <icon>")
check("icon on whispers you send", plain(ShownName("CHAT_MSG_WHISPER_INFORM", "x", "Rude Dude")) == "Rude Dude <icon>")
check("same first name, other player: no icon", ShownName("CHAT_MSG_SAY", "x", "Rude Awakening") == "Rude Awakening")
check("not on other events", ShownName("CHAT_MSG_SYSTEM", "x", "Rude Dude") == "Rude Dude")
check("secret names are left alone", ShownName("CHAT_MSG_SAY", "x", "SECRET") == "SECRET")
local gm = ShownName("CHAT_MSG_GUILD", "gz", "Kind Soul")
check("good players get an icon too", gm:find("ReadyCheck%-Ready") ~= nil, gm)
IdiotFilterNotesDB.settings.chatName = true
local nm = ShownName("CHAT_MSG_PARTY", "pull?", "Wary One")
check("optional category name after icon", plain(nm) == "Wary One <icon>Caution", plain(nm))
IdiotFilterNotesDB.settings.chatName = false
check("untagged players untouched", ShownName("CHAT_MSG_SAY", "hi", "Stranger Person") == "Stranger Person")
local h2 = RunChain("CHAT_MSG_CHANNEL", "WTS stuff", "Spam Guy", "", "2. Trade", "", "", 2, 2, "Trade", 7, 99010, "G-s")
check("full chain: Spammer hidden in Trade", h2 == true)

-- NAMEPLATES
local plate = Magic()
PLATES.nameplate1 = plate
plate.namePlateUnitToken = "nameplate1"
UNITS.nameplate1 = { "Rude", "Dude" }
NOTES_EVENTS._OnEvent(NOTES_EVENTS, "NAME_PLATE_UNIT_ADDED", "nameplate1")
local nFramesBefore = #frames
check("nameplate icon created", frames[#frames]._shown == true, tostring(frames[#frames]._shown))
NOTES_EVENTS._OnEvent(NOTES_EVENTS, "NAME_PLATE_UNIT_REMOVED", "nameplate1")
check("nameplate icon hidden on remove", frames[#frames]._shown == false)
NOTES_EVENTS._OnEvent(NOTES_EVENTS, "NAME_PLATE_UNIT_ADDED", "nameplate1")
check("nameplate icon reused", #frames == nFramesBefore and frames[#frames]._shown == true)
local badge = frames[#frames]
check("a big mark above the head", badge._w == 34, badge._w)
check("bad players' marks glow", badge.glow._shown == true)
check("no category name by default", badge.label._shown == false)
IdiotFilterNotesDB.settings.plateLabel = true
IdiotFilterNotesDB.settings.plateBig = false
nns.Changed()
check("category name under the mark, in the category's colour", badge.label._shown and badge.label._text == "Sucks"
  and badge.label._color[1] == 1, badge.label._text)
check("small icon when Large Marks is off", badge._w == 22)
IdiotFilterNotesDB.settings.plateGlow = false
nns.Changed()
check("glow can be turned off", badge.glow._shown == false)
IdiotFilterNotesDB.settings.plateLabel, IdiotFilterNotesDB.settings.plateBig, IdiotFilterNotesDB.settings.plateGlow = false, true, true
-- WoW's friendly nameplates switch, from the Notes settings
local fp = PROXIES.IDIOTFILTERNOTES_FRIENDPLATES
check("friendly nameplates switch in the settings", fp and fp.get() == false)
fp.set(true)
check("turns on WoW's friendly nameplates", CVARS.nameplateShowFriends == "1" and fp.get() == true)
INCOMBAT = true
fp.set(false)
check("not in combat (WoW doesn't allow it)", CVARS.nameplateShowFriends == "1")
INCOMBAT = false
nns.RemoveEntry("rude dude")
check("removing the tag clears the visible nameplate icon", frames[#frames]._shown == false)
nns.SetEntry("Rude Dude", sucks, "they suck because they rage-quit every dungeon")
IdiotFilterNotesDB.settings.nameplate = false
nns.Changed()
check("nameplate setting off hides icons", frames[#frames]._shown == false)
IdiotFilterNotesDB.settings.nameplate = true
UNITS.nameplate1, PLATES.nameplate1 = nil, nil
PLATES.nameplate2 = Magic(); UNITS.nameplate2 = { "SECRET" }
local okSec = pcall(NOTES_EVENTS._OnEvent, NOTES_EVENTS, "NAME_PLATE_UNIT_ADDED", "nameplate2")
check("secret nameplate names are skipped safely", okSec)
PLATES.nameplate2, UNITS.nameplate2 = nil, nil

-- DELETE CATEGORY: players move to the starter category of the same type
local ok, to = nns.DeleteCategory(sucks)
check("delete custom category", ok and to == "avoid" and IdiotFilterNotesDB.players["rude dude"].tag == "avoid")
check("starter fallbacks can't be deleted", nns.DeleteCategory("avoid") == false)

-- SHARING v2 with custom categories
local spamCat = nns.AddCategory("Gold Seller", "bad", "skull")
nns.SetEntry("Gold Bot", spamCat, "whispers gold ads")
local text, n = nns.Share.Export(nil, false)
check("export includes bad + caution players only", n == 5 and text:find("Gold Bot") and not text:find("Kind Soul"), n)
check("export carries category definitions", text:find("@goldseller^Gold Seller^bad^skull", 1, true) ~= nil)
check("no | in export", not text:find("|", 1, true))
-- a friend without the Gold Seller category imports it
local saved = { players = IdiotFilterNotesDB.players, categories = IdiotFilterNotesDB.categories }
IdiotFilterNotesDB.players = {}
IdiotFilterNotesDB.categories = nil
IdiotFilterNotesDB.imported = {}
LoadNotes(); ns = IFns
local src, cnt = nns.Share.Import(text)
check("import works", src == "Testy Tester" and cnt == 5, tostring(src) .. " " .. tostring(cnt))
local ge, gsrc = nns.Lookup("gold bot")
check("missing category created on import", ge and nns.Cat(ge.tag) and nns.Cat(ge.tag).name == "Gold Seller" and nns.Cat(ge.tag).imported, ge and ge.tag)
check("imported entries never hide", IdiotFilterNotes.GetFilterAction("gold bot") == nil)
local im = ShownName("CHAT_MSG_SAY", "hi", "Gold Bot")
check("imported players get a marked icon", im:find("%*") ~= nil, im)
-- v1 strings still import
local okV1 = nns.Share.Import("IFN1;Old%20Friend;Grief Er^avoid^trains mobs")
check("old v1 share strings still import", okV1 == "Old Friend" and nns.Lookup("grief er").tag == "avoid")
IdiotFilterNotesDB.players, IdiotFilterNotesDB.categories, IdiotFilterNotesDB.imported = saved.players, saved.categories, {}

-- TOOLTIP
local tip = Magic(); local lines = {}
tip.GetUnit = function() return "Kind Soul", "mouseover" end
tip.AddLine = function(_, t) lines[#lines + 1] = t end
UNITS.mouseover = { "Kind", "Soul" }
TOOLTIP_CALLS[1](tip)
check("tooltip shows icon, category and note", plain(table.concat(lines, " ")):find("<icon> Good Person") and table.concat(lines, " "):find("great healer"), plain(table.concat(lines, " | ")))
UNITS.mouseover = nil

-- GROUP ALERT uses each category's Warn setting
ALERTS = {}
UNITS.party1 = { "Bob", "Stone" }      -- Avoid: warn on
UNITS.party2 = { "Spam", "Guy" }       -- Spammer: warn off
nns.Hooks.CheckGroup()
check("alert only for categories set to Warn", #ALERTS == 1 and ALERTS[1]:find("Bob Stone"), #ALERTS)
UNITS.party1, UNITS.party2 = nil, nil
nns.Hooks.CheckGroup()

-- MENU lists every category
local okM, errM = pcall(function()
  local root = Magic()
  MENUS["MENU_UNIT_PLAYER"](nil, root, { name = "New", surname = "Guy" })
  local sub = root._items[1]
  local found
  for _, it in ipairs(sub._items) do if plain(it._label):find("Gold Seller") then found = it end end
  check("menu lists custom categories", found ~= nil)
  found._fn()
end)
check("menu quick tag with custom category", okM and IdiotFilterNotes.GetOwnTag("new guy") == spamCat, errM)

-- FIRST AND LAST NAMES: menus opened from chat pass the full name; old first-name notes are never guessed at
local function PlayerMenu(ctx)
  local root = Magic()
  MENUS["MENU_UNIT_PLAYER"](nil, root, ctx)
  local items = {}
  for _, it in ipairs(root._items and root._items[1]._items or {}) do items[plain(it._label)] = it end
  return items, root._items
end
local db = IdiotFilterNotesDB
PlayerMenu({ name = "Chatty Person" })["<icon> Caution"]._fn()
check("menu from chat saves the full name", db.players["chatty person"] and db.players["chatty person"].name == "Chatty Person")
local _, none = PlayerMenu({ name = "Hidden", surname = "SECRET" })
check("hidden last name: no note on the first name alone", none == nil)
db.players["olden"] = { name = "Olden", tag = "avoid", note = "from before", added = 1, updated = 1 }
check("old first-name note isn't guessed onto anyone", ShownName("CHAT_MSG_SAY", "x", "Olden Times") == "Olden Times")
local items = PlayerMenu({ name = "Olden", surname = "Times" })
check("menu offers the old note", items['Use Your Old "Olden" Note'] ~= nil)
items['Use Your Old "Olden" Note']._fn()
check("old note moves to the full name", not db.players["olden"] and db.players["olden times"].note == "from before"
  and db.players["olden times"].name == "Olden Times")
check("and gets its chat icon", plain(ShownName("CHAT_MSG_SAY", "x", "Olden Times")) == "Olden Times <icon>")
db.players["olden"] = { name = "Olden", tag = "avoid", note = "another", added = 1, updated = 1 }
nns.UI.Edit("Olden")
local oe = IdiotFilterNotesEditor
oe.name:SetText("Olden Times"); oe.save._OnClick()
check("editing never overwrites another player's note", db.players["olden"] and db.players["olden times"].note == "from before")
oe.name:SetText("Olden Days"); oe.save._OnClick()
check("adding the last name in the editor renames the note", not db.players["olden"] and db.players["olden days"].note == "another")
printed = {}
SlashCmdList.IDIOTFILTERNOTES("add Solo avoid")
check("first name alone gets a hint", printed[#printed]:find("first and last name") ~= nil, printed[#printed])

-- UI
ROWS_BUILT = 0
local okW, errW = pcall(SlashCmdList.IDIOTFILTERNOTES, "")
check("notes window opens", okW and IdiotFilterNotesWindow and IdiotFilterNotesWindow:IsShown(), errW)
check("rows rendered", ROWS_BUILT >= 5, ROWS_BUILT)
local okC, errC = pcall(SlashCmdList.IDIOTFILTERNOTES, "categories")
check("categories window opens", okC and IdiotFilterNotesCategories and IdiotFilterNotesCategories:IsShown(), errC)
local okCyc, errCyc = pcall(function()
  local r = IdiotFilterNotesCategories.rows[1]
  local before = nns.Cat(r.id).icon
  r.icon._OnClick()
  assert(nns.Cat(r.id).icon ~= before, "icon didn't change")
  local kb = nns.Cat(r.id).kind
  r.kind._OnClick()
  assert(nns.Cat(r.id).kind ~= kb, "kind didn't change")
  r.kind._OnClick(); r.kind._OnClick(); r.kind._OnClick() -- back around
  r.name:SetText("Renamed"); r.name._OnEnterPressed(r.name)
  assert(nns.Cat(r.id).name == "Renamed", "rename failed")
end)
check("category icon, type and name edits", okCyc, errCyc)
local okNew = pcall(function()
  local fake = Magic(); fake.editBox = Magic(); fake.editBox:SetText("Good Tank")
  StaticPopupDialogs["IDIOTFILTERNOTES_NEWCAT"].OnAccept(fake)
end)
check("new category popup", okNew and nns.FindCat("good tank") ~= nil)
for _, cmd in ipairs({ "share", "import", "list", "add Grief Er spammer floods trade", "remove grief er", "help" }) do
  local okS, errS = pcall(SlashCmdList.IDIOTFILTERNOTES, cmd)
  check("slash '" .. cmd .. "'", okS, errS)
end
local okE, errE = pcall(function()
  nns.UI.Edit("Edit Me")
  local ed = IdiotFilterNotesEditor
  local pick
  for _, b in ipairs(ed.tags) do if b.tag == "spammer" then pick = b end end
  pick._OnClick(pick)
  ed.note:SetText("note text")
  ed.save._OnClick()
end)
check("editor saves chosen category", okE and IdiotFilterNotes.GetOwnTag("edit me") == "spammer", errE)
check("settings registered (incl. nameplate)", PROXIES["IDIOTFILTERNOTES_NAMEPLATE"] ~= nil and PROXIES["IDIOTFILTERNOTES_CHATNAME"] ~= nil)
IFns.Options.Install()
check("Idiot Filter shows the Bad-categories setting", PROXIES["IDIOTFILTER_HIDEAVOID"] ~= nil)
-- upgrade from Notes 1.0 data (no categories table yet)
IdiotFilterNotesDB = { players = { ["old guy"] = { name = "Old Guy", tag = "friend", note = "" } }, imported = {}, settings = {} }
LoadNotes(); ns = IFns
check("1.0 data upgrades (friend kept)", nns.Cat("friend") and IdiotFilterNotes.GetOwnTag("old guy") == "friend" and IdiotFilterNotes.GetFilterAction("old guy") == "white")
-- the whole part turned off, and on again
local offSaid
IdiotSuiteButton = { SayOff = function(n) offSaid = n end }
nns.SetEntry("Old Guy", "friend", "")
local function Tagged() return ShownName("CHAT_MSG_SAY", "hi", "Old Guy") ~= "Old Guy" end
local wasTagged = Tagged()
nns.UI.TurnOn(false)
check("off: no icon in chat", wasTagged and not Tagged())
check("off: the filter ignores your categories", IdiotFilterNotes.GetFilterAction("old guy") == nil)
local offRoot = Magic()
MENUS["MENU_UNIT_FRIEND"](nil, offRoot, { name = "Old Guy" })
check("off: nothing in the right-click menu", not offRoot._items or #offRoot._items == 0)
SlashCmdList.IDIOTFILTERNOTES("")
check("off: the command says so", offSaid == "Player notes", offSaid)
nns.UI.TurnOn(true)
check("on again: your notes are still there", Tagged() and IdiotFilterNotes.GetFilterAction("old guy") == "white")
print(fails == 0 and "ALL PASSED" or (fails .. " FAILED"))
