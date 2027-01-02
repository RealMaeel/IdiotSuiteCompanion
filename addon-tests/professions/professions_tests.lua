-- Idiot Professions: run outside the game with made-up characters, bags and vendors (texlua / Lua 5.3)
local DIR = "addons/IdiotProfessions"
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end

unpack = unpack or table.unpack

local methods = {}
local function Obj()
  return setmetatable({ _shown = true, _enabled = true, _lines = {} }, { __index = function(_, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:find("^%u") then return function() end end
  end })
end
function methods.Show(s) local was = s._shown; s._shown = true; if not was and s._OnShow then s:_OnShow() end end
function methods.Hide(s) s._shown = false end
function methods.IsShown(s) return s._shown end
methods.IsVisible = methods.IsShown
function methods.SetShown(s, v) if v then s:Show() else s:Hide() end end
function methods.SetText(s, t) s._text = t; if s._OnTextChanged then s:_OnTextChanged() end end
function methods.GetText(s) return s._text or "" end
function methods.GetStringHeight(s) return 12 * (1 + select(2, (s._text or ""):gsub("\n", ""))) end
function methods.SetScript(s, k, f) s["_" .. k] = f end
methods.HookScript = methods.SetScript
function methods.SetEnabled(s, v) s._enabled = v and true or false end
function methods.SetChecked(s, v) s._checked = v and true or false end
function methods.GetChecked(s) return s._checked end
function methods.CreateFontString() return Obj() end
function methods.CreateTexture() return Obj() end
function methods.GetParent(s) return s._parent end
function methods.AddLine(s, t) s._lines[#s._lines + 1] = t end
function methods.AddDoubleLine(s, a, b) s._lines[#s._lines + 1] = a .. " | " .. b end
function methods.Click(s) if s._checked ~= nil then s._checked = not s._checked end; s:_OnClick() end
-- a screen of 1229 x 768 (16:10) with the profession window somewhere on it
local WIN = { left = 16, width = 673 }
function methods.GetEffectiveScale() return 1 end
function methods.GetWidth() return 1229 end
function methods.GetLeft() return WIN.left end
function methods.GetRight() return WIN.left and WIN.left + WIN.width end
function methods.SetPoint(s, p, rel, relp) s._at = { p, rel, relp } end
local frames = {}
CreateFrame = function(_, name) local f = Obj(); frames[#frames + 1] = f; if name then _G[name] = f end; return f end
UIParent, GameTooltip, ItemRefTooltip, DEFAULT_CHAT_FRAME, MerchantFrame = Obj(), Obj(), Obj(), Obj(), Obj()
MerchantFrame:Hide()
UISpecialFrames, SlashCmdList, tinsert = {}, {}, table.insert
IsShiftKeyDown = function() return false end
hooksecurefunc = function(t, k, f) if type(t) == "string" then t, k, f = _G, t, k end; local old = t[k]; t[k] = function(...) old(...); f(...) end end
local later = {}
C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
local function Settle() local n = 0; while #later > 0 do n = n + 1; assert(n < 5000, "never settles"); table.remove(later, 1)() end end
local NOW = 1800000000
time = function() return NOW end
local SECRET = {}
issecretvalue = function(v) return v == SECRET end

-- three characters of one player, and one on another realm
local WHO = { guid = "P-1", first = "Mira", last = "Vale", realm = "Testrealm", faction = "Alliance" }
UnitGUID = function() return WHO.guid end
UnitName = function() return WHO.first, WHO.last end
GetRealmName = function() return WHO.realm end
UnitFactionGroup = function() return WHO.faction end
GetRealZoneText = function() return "Elwynn Forest" end
C_Map = { GetAreaInfo = function(id) return ({ [12] = "Elwynn Forest", [1519] = "Stormwind City", [40] = "Westfall" })[id] end }
Enum = { BankType = { Character = 0 }, TooltipDataType = { Item = 0 }, CraftingReagentType = { Basic = 1, Finishing = 2 } }
NUM_BAG_SLOTS, NUM_REAGENTBAG_SLOTS = 4, 1

local NAMES = { [1] = "Silk Cloth", [2] = "Fine Thread", [3] = "Soulbound Sword", [4] = "Rare Dust", [5] = "Red Dye" }
-- [bag] = { slots = n, { id, count, bound }, ... }; 6 and up are the bank
local BAGS = {}
C_Container = {
  GetContainerNumSlots = function(b) return BAGS[b] and (BAGS[b].slots or 16) or 0 end,
  GetContainerItemInfo = function(b, s)
    local it = BAGS[b][s]
    if it == SECRET then return SECRET end
    return it and { itemID = it[1], stackCount = it[2], isBound = it[3] or false, itemName = NAMES[it[1]] }
  end,
}
local TABS = { 6 }
C_Bank = { FetchPurchasedBankTabIDs = function() return TABS end }
local function Held(id, from, to)
  local n = 0
  for b = from, to do for _, it in pairs(BAGS[b] or {}) do if type(it) == "table" and it[1] == id then n = n + it[2] end end end
  return n
end
local requested = 0
C_Item = {
  GetItemNameByID = function(id) return id ~= 4 and NAMES[id] or nil end,
  RequestLoadItemDataByID = function() requested = requested + 1 end,
  GetItemCount = function(id, bank) return Held(id, 0, bank and 14 or 5) end,
  GetItemIconByID = function() return 1 end,
}
local BANK_CRAFT = false
ItemUtil = { GetCraftingReagentCount = function(id) return C_Item.GetItemCount(id, BANK_CRAFT) end }

-- vendors
local NPC = {
  [7] = { name = "Zed", zone = 1519, side = "AH" }, [8] = { name = "Ann", zone = 40, side = "A" },
  [9] = { name = "Grok", zone = 1637, side = "H" }, [10] = { name = "Faire", zone = 12, side = "AH", faction = 1555 },
  [11] = { name = "Bob", zone = 12, side = "A" },
}
local lib = {
  Item = { vendors = function(id) return ({ [2] = { 7, 8, 9, 10, 11 }, [5] = { 9 } })[id] end },
  Npc = {
    friendlyToFaction = function(n) return NPC[n].side end, factionID = function(n) return NPC[n].faction or 1 end,
    name = function(n) return NPC[n].name end, spawns = function(n) return { [NPC[n].zone] = { { 43.4, 73.2 } } } end,
  },
  Support = { Get = function() return nil end },
}
GetLibQuestieDB = function() return lib end
UnitLevel = function() return 9 end
local SKILLS = {}
C_SkillInfo = { GetSkillLineInfoByID = function(id) return SKILLS[id] end }

-- recipe: 4 silk (in two slots), 1 thread, 2 dust, 1 red dye; the finishing slot is optional
local function Slot(id, n, t) return { required = t == nil, reagentType = t or 1, quantityRequired = n, reagents = { { itemID = id } } } end
local RECIPES = {
  [100] = { reagentSlotSchematics = { Slot(1, 3), Slot(1, 1), Slot(2, 1), Slot(4, 2), Slot(5, 1), Slot(3, 1, 2) } },
  [101] = { reagentSlotSchematics = {} },
}
C_TradeSkillUI = { GetRecipeSchematic = function(id) return RECIPES[id] end }
local loaded = {}
C_AddOns = { GetAddOnMetadata = function() return "test" end, IsAddOnLoaded = function(n) return loaded[n] end }
local post
TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end }

-- the mailbox: INBOX = { { cod = n, { id, count }, ... }, ... }; attachments are { id, count, bag, slot }
local INBOX, HIDDEN, ATTACHED, CURSOR = {}, 0, {}, nil
MailFrame, SendMailFrame, SendMailNameEditBox = Obj(), Obj(), Obj()
SendMailFrame:Hide()
MailFrameTab_OnClick = function(_, tab) SendMailFrame:SetShown(tab == 2) end
InCombatLockdown = function() return false end
GetInboxNumItems = function() return #INBOX, #INBOX + HIDDEN end
GetInboxHeaderInfo = function(i) return 1, 1, "x", "y", 0, INBOX[i].cod or 0 end
GetInboxItem = function(i, s) local it = INBOX[i][s]; if it then return NAMES[it[1]], it[1], 1, it[2] end end
GetSendMailItem = function(i) local it = ATTACHED[i]; if it then return NAMES[it[1]], it[1], 1, it[2] end end
SendMail = function() end
ClearCursor = function() CURSOR = nil end
C_Container.GetContainerNumFreeSlots = function() return 5, 0 end
local info = C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo = function(b, s)
  local it = info(b, s)
  if type(it) == "table" then it.isLocked = BAGS[b][s].locked end
  return it
end
C_Container.PickupContainerItem = function(b, s)
  if CURSOR and CURSOR.split then                         -- arrives a moment later, both ends locked until then
    local from, n = CURSOR.from, CURSOR.split
    BAGS[b] = BAGS[b] or {}
    from.locked = true
    later[#later + 1] = function() from[2] = from[2] - n; from.locked = nil; BAGS[b][s] = { from[1], n } end
    CURSOR = nil
  else
    CURSOR = { from = BAGS[b][s] }
  end
end
C_Container.SplitContainerItem = function(b, s, n) CURSOR = { from = BAGS[b][s], split = n } end
ClickSendMailItemButton = function()
  assert(CURSOR and not CURSOR.split, "a split stack straight into the mail")
  CURSOR.from.locked = true
  ATTACHED[#ATTACHED + 1] = CURSOR.from
  CURSOR = nil
end

function methods.GetFrameLevel() return 1 end
C_Spell = { GetSpellInfo = function(id) return SPELLS[id] and { name = SPELLS[id] } end, GetSpellTexture = function() return 1 end }
SPELLS = {}

local ns = {}
time, GetTime = time or os.time, GetTime or os.clock
IdiotSuiteButton = {}
for _, file in ipairs({ "IdiotSuiteStyle", "IdiotSuiteSynced", "Core", "Vendors", "RecipeData", "Learn", "SkillData", "Route", "Skillups", "Recipe", "Mail", "Make", "Plan", "Guide", "Upgrades", "Strip",
                        "Window" }) do
  assert(loadfile(DIR .. "/" .. file .. ".lua"))("IdiotProfessions", ns)
end
-- a profession made up for the leveling guide: bolts, shirts, robes, a cape taught by nobody known, a hat from a recipe
local HATBOOK = 90
ns.RecipeData[999] = { [901] = "270 0 t 100", [902] = "280 0 t 100", [903] = "280 0 t 100", [904] = "280 0 d", [905] = "280 90 d" }
ns.SkillData[999] = { [901] = "51 1 260 270 280 50:2", [902] = "60 1 300 310 320 51:1,2:1", [903] = "61 1 300 310 320 1:1",
  [904] = "62 1 300 310 320 2:1", [905] = "63 1 300 310 320 2:1" }
ns.Tiers[999] = { { name = "Artisan", skill = 200, level = 35, spell = 3909, cost = 50000, max = 300 } }
local ev = frames[1]
local saidOff
local madeBy = IdiotSuiteButton.makers
IdiotSuiteButton = { SayOff = function(n) saidOff = n end }
local function Fire(e, a) ev:_OnEvent(e, a) end
local function Login(who, bags)
  WHO, BAGS, ns.bankOpen = who, bags, false
  Fire("PLAYER_ENTERING_WORLD"); Settle()
end
local Mira = WHO
local Bank = { guid = "P-2", first = "Pim", last = "Vale", realm = "Testrealm", faction = "Alliance" }
local Orc = { guid = "P-3", first = "Grum", last = "Vale", realm = "Testrealm", faction = "Horde" }
local Far = { guid = "P-4", first = "Far", last = "", realm = "Otherrealm", faction = "Alliance" }

Fire("ADDON_LOADED", "IdiotProfessions")
check("settings start on", IdiotStashDB.tooltip and IdiotStashDB.vendors and IdiotStashDB.panel)

-- the bank character
Login(Bank, { [0] = { { 1, 12 }, { 3, 1, true } }, [5] = { { 1, 3 } }, [6] = { { 1, 8 }, { 4, 5 } }, [7] = { { 1, 1 } } })
local pim = IdiotStashDB.chars["P-2"]
check("bags add up, the reagent bag too", pim.bags[1] == 15, pim.bags[1])
check("soulbound things aren't kept", pim.bags[3] == nil)
check("first and last name", pim.name == "Pim Vale", pim.name)
check("no bank before it was opened", pim.bank == nil)
TABS = { 6, 7, 8 }
Fire("BANKFRAME_OPENED"); Settle()
check("bank saved over all its bags, an empty slot is fine", pim.bank and pim.bank[1] == 9 and pim.bank[4] == 5)
Fire("BANKFRAME_CLOSED")
BAGS[6], BAGS[7] = nil, nil
Fire("BAG_UPDATE_DELAYED"); Settle()
check("closing the bank doesn't empty it", pim.bank[1] == 9)
Fire("BANKFRAME_OPENED"); Settle()
check("a bank that hasn't loaded doesn't overwrite it", pim.bank[1] == 9)
Fire("BANKFRAME_CLOSED")
local old = pim.bags
BAGS[0][1] = SECRET
Fire("BAG_UPDATE_DELAYED")
check("hidden values change nothing", pim.bags == old)

Login(Orc, { [0] = { { 1, 99 } } })
Login(Far, { [0] = { { 1, 99 } } })
check("no last name", IdiotStashDB.chars["P-4"].name == "Far")
Login(Mira, { [0] = { { 1, 2 } }, [6] = { { 1, 5 } } })

-- tooltips
local function Tip(id)
  GameTooltip._lines = {}
  post(GameTooltip, { id = id })
  return table.concat(GameTooltip._lines, "\n")
end
check("tooltip: only who can mail it to you", Tip(1) == "Pim Vale | 15 in bags, 9 in bank", Tip(1))
check("tooltip: bank only", Tip(4) == "Pim Vale | 5 in bank", Tip(4))
check("tooltip: vendor where you are first, not the faire or the other faction",
  Tip(2) == "Sold by Bob, Elwynn Forest (43, 73) +2 more", Tip(2))
check("tooltip: only the other faction sells it", Tip(5) == "", Tip(5))
MerchantFrame:Show()
check("tooltip: no vendor line at a vendor", Tip(2) == "")
MerchantFrame:Hide()
NOW = NOW + 3 * 86400
check("tooltip: old counts say so", Tip(4):find("%(3 days ago%)") ~= nil, Tip(4))
IdiotStashDB.tooltip = false
check("tooltip: can be turned off", Tip(1) == "")
IdiotStashDB.tooltip = true
GameTooltip._lines = {}
post(GameTooltip, { id = SECRET }); post(Obj(), { id = 1 })
check("tooltip: hidden items and other tooltips are left alone", #GameTooltip._lines == 0)

-- recipes
local page, form = Obj(), Obj()
form._parent, page.SchematicForm = page, form
function form.Init(s, info) s.info = info end
function form.GetRecipeInfo(s) return s.info end
ProfessionsFrame = Obj()
ProfessionsFrame.CraftingPage = page
Fire("ADDON_LOADED", "Blizzard_Professions")
form:Init(nil)
check("no recipe, no panel", ns.panel == nil)
form:Init({ recipeID = 100 }); Settle()
local function PanelText()
  local t = {}
  for _, r in ipairs(ns.panel.rows) do if r:IsShown() then t[#t + 1] = r.text:GetText() end end
  return (table.concat(t, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local got = PanelText()
check("panel: slots of one item are added up", got:find("Silk Cloth  2 / 4", 1, true) ~= nil, got)
check("panel: your own bank", got:find("Your bank: 5", 1, true) ~= nil)
check("panel: another character", got:find("Pim Vale: 15 in bags, 9 in bank", 1, true) ~= nil)
check("panel: vendor", got:find("Fine Thread  0 / 1\nVendor: Bob, Elwynn Forest (43, 73) +2 more", 1, true) ~= nil)
check("panel: nowhere", got:find("Red Dye  0 / 1\nNot on your other characters, and no vendor known.", 1, true) ~= nil)
check("panel: optional reagents are left out", not got:find("Soulbound Sword"))
check("panel: name known from the other character's bags", got:find("Rare Dust  0 / 2", 1, true) ~= nil)
ns.panel.more:_OnClick()
check("panel: more of it", PanelText():find("Silk Cloth  2 / 8", 1, true) ~= nil and ns.panel.count:GetText() == "To make 2")
BANK_CRAFT = true
form:Init({ recipeID = 100 })
got = PanelText()
check("panel: keeps the number for the same recipe", got:find("Silk Cloth  7 / 8", 1, true) ~= nil, got)
check("panel: a bank the game counts already isn't listed again", not got:find("Your bank"))
BANK_CRAFT = false
BAGS[0][2] = { 2, 5 }
Fire("BAG_UPDATE_DELAYED"); Settle()
check("panel: follows your bags", PanelText():find("Fine Thread  5 / 2\nRare", 1, true) ~= nil, PanelText())
form:Init({ recipeID = 101 })
check("panel: hidden when a recipe needs nothing", not ns.panel:IsShown())
form:Init({ recipeID = 100 })
check("panel: a new recipe starts at one", ns.panel.count:GetText() == "To make 1")
ns.lib, GetLibQuestieDB = nil, nil
form:Init({ recipeID = 100 })
check("without QuestieDB it doesn't talk about vendors", not PanelText():lower():find("vendor") and PanelText():find("Pim Vale") ~= nil)
RECIPES[102] = { reagentSlotSchematics = { Slot(77, 1) } }
requested = 0
form:Init({ recipeID = 102 }); Fire("ITEM_DATA_LOAD_RESULT", 77); Settle(); Fire("ITEM_DATA_LOAD_RESULT", 77); Settle()
check("an unknown item is asked for once", requested == 1 and PanelText():find("Item 77") ~= nil, requested)

-- never on top of the profession window
local function Side() return ns.panel:IsShown() and ns.panel._at[1] or "hidden" end
form:Init({ recipeID = 100 })
check("panel: right of the window when it fits", Side() == "TOPLEFT" and ns.panel._at[3] == "TOPRIGHT", Side())
WIN.left = 579
form:Init({ recipeID = 100 })
check("panel: left of it when the window was moved right", Side() == "TOPRIGHT" and ns.panel._at[3] == "TOPLEFT", Side())
WIN.left = 270
ns.panel:_OnUpdate(1)
check("panel: gives way when neither side has room", Side() == "hidden")
form:Init({ recipeID = 100 })
check("panel: and stays away", Side() == "hidden")
WIN.left = 16
form:Init({ recipeID = 100 })
check("panel: back once there is room", Side() == "TOPLEFT")

-- the window
SlashCmdList.IDIOTSTASH("silk")
local function Rows()
  local t = {}
  for _, r in ipairs(ns.win.rows) do if r:IsShown() then t[#t + 1] = r.name:GetText() .. "  x" .. r.total:GetText() .. " = " .. r.who:GetText() end end
  return table.concat(t, "; ")
end
check("search", Rows() == "Silk Cloth  x26 = You 2, Pim Vale 24", Rows())
SlashCmdList.IDIOTSTASH("nothing like it")
check("search without results", Rows() == "" and ns.win.status:GetText() == "0 items")
SlashCmdList.IDIOTSTASH("rare")
check("found in another bank", Rows() == "Rare Dust  x5 = Pim Vale 5", Rows())
check("says whose bank is missing", ns.CharacterText():find("Mira Vale|cff929ca6 (bank not seen yet)", 1, true) ~= nil
  and not ns.CharacterText():find("Grum"), ns.CharacterText())

-- learning recipes: a real one with its pattern; the people and places are made up
local LINE, SPELL, PATTERN
for id, text in pairs(ns.RecipeData[197]) do
  local item = tonumber(text:match("^%d+ (%-?%d+)"))
  if item > 0 and text:find("^235 ") then LINE, SPELL, PATTERN = 197, id, item end
end
check("data: a tradable tailoring pattern", PATTERN ~= nil, PATTERN)
RECIPES[SPELL] = { reagentSlotSchematics = {} }
local function Plain(s) return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function LearnText(known)
  local t = {}
  for _, r in ipairs(ns.LearnRows({ recipeID = SPELL, learned = known })) do t[#t + 1] = Plain(r.text) end
  return table.concat(t, "\n")
end
SKILLS[197] = { name = "Tailoring", rank = 49, maxRank = 75 }
got = LearnText(false)
check("learn: without the other addons it still says how", got:find("Learn it  Tailoring 235\n", 1, true)
  and got:find("What's Training?", 1, true) and not got:find("Auction"), got)
check("learn: nothing for a recipe you know", LearnText(true) == "", LearnText(true))
ns.places = nil
WhatsTraining_RecipeSourcesData = {
  sources = {
    { name = "Eva", side = "Alliance", places = { { area = 40, pins = { 10.2, 20.4 } } } },
    { name = "Uma", side = "Alliance", places = { { area = 1519, pins = { 43.4, 73.2 } } } },
    { name = "Zug", side = "Horde", places = { { area = 12, pins = { 1, 1 } } } },
    { name = "Big Boar", places = { { area = 40 } } },
  },
  recipes = {
    [SPELL] = { vendors = { 3, { source = 1 } }, quests = { { name = "Sew It", alternatives = {
        { sides = { "Horde" }, level = 5, starts = { 3 } }, { sides = { "Alliance" }, level = 20, starts = { 2 } } } } },
      drops = { { category = "world", levels = { 10, 20 } }, { category = "specific", sources = { 4 } },
        { category = "zone", area = 12, method = "fishing" } } },
    [3909] = { trainers = { 1, 2, 3 } },
  },
}
local listed, age = 12345, 0
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return id == PATTERN and listed or nil end,
  GetAuctionAgeByItemID = function() return age end } } }
got = LearnText(false)
check("learn: vendor of your faction", got:find("Vendor: Eva, Westfall (10, 20)\n", 1, true) ~= nil, got)
check("learn: your faction's quest", got:find("Quest: Sew It (level 20), from Uma, Stormwind City (43, 73)", 1, true) ~= nil)
check("learn: drops", got:find("Drop: any enemy of level 10 to 20; Big Boar, Westfall +1 more", 1, true) ~= nil)
check("learn: auction price", got:find("Auction house: 1g 23s 45c", 1, true) ~= nil and not got:find("ago"))
age = 3
check("learn: old auction price says so", LearnText(false):find("45c (3 days ago)", 1, true) ~= nil)
age = nil
check("learn: very old auction price says so", LearnText(false):find("(over 3 weeks ago)", 1, true) ~= nil)
listed = nil
check("learn: never listed", LearnText(false):find("not seen there by Auctionator", 1, true) ~= nil)
pim.bags[PATTERN] = 1
check("learn: another character has the pattern", LearnText(false):find("Pim Vale has it: 1 in bags", 1, true) ~= nil, LearnText(false))
pim.bags[PATTERN] = nil

-- tiers
local lines, can = ns.TierLines(197)
check("tier: what the next one needs and the handiest trainer", Plain(table.concat(lines, "\n")) == "Journeyman (up to 150): "
  .. "skill 50, level 10, costs 0g 5s 0c\nTrainer: Uma, Stormwind City (43, 73) +1 more" and not can, table.concat(lines, "\n"))
check("tier: not in the panel before your skill allows it", not LearnText(false):find("Next tier"))
SKILLS[197].rank = 50
check("tier: in the panel once it does", LearnText(true):find("^Next tier\nJourneyman") ~= nil, LearnText(true))
check("tier: your level still counts", not select(2, ns.TierLines(197)))
UnitLevel = function() return 10 end
check("tier: ready", select(2, ns.TierLines(197)))
SKILLS[185] = { name = "Cooking", rank = 130, maxRank = 150 }
got = Plain(table.concat(ns.TierLines(185), "\n"))
check("tier: a book for cooking", got:find("Expert (up to 225): skill 125\nFrom a book a vendor sells", 1, true) ~= nil, got)
SKILLS[185] = nil
local spots, kind = ns.WhereTo(SPELL)
check("where to: a vendor of your faction", kind == "vendor" and #spots == 1 and spots[1].name == "Eva")
spots, kind = ns.WhereTo(3909)
check("where to: trainers first", kind == "trainer" and #spots == 2)
form:Init({ recipeID = SPELL, learned = false })
check("panel: shows how to learn a recipe without materials", ns.panel:IsShown() and PanelText():find("Learn it", 1, true) ~= nil)

-- the leveling guide, on the made-up profession 999: 1 silk 100c, 2 thread 10c, 50 linen 30c, 51 bolt (2 linen, or 90c)
NAMES[50], NAMES[51], NAMES[60], NAMES[61], NAMES[62] = "Linen", "Bolt", "Shirt", "Robe", "Cape"
local AH, VENDOR, SELL = { [1] = 100, [50] = 30, [51] = 90 }, { [2] = 10 }, {}
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AH[id] end,
  GetVendorPriceByItemID = function(_, id) return VENDOR[id] end } } }
C_Item.GetItemInfo = function(id) return NAMES[id], nil, 1, 1, 1, "", "", 1, "", 1, SELL[id] end
SPELLS = { [901] = "Weave Bolt", [902] = "Shirt", [903] = "Robe", [904] = "Cape", [905] = "Hat" }
local LEARNED, cooling = { [901] = true, [902] = true, [903] = true }, nil
C_TradeSkillUI.GetRecipeInfo = function(id) return { recipeID = id, learned = LEARNED[id] or false } end
C_TradeSkillUI.GetRecipeCooldown = function(id) return id == cooling and 60 or nil, false end
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 999 } end
local function Route(rank, cap, choices)
  local t = {}
  for _, s in ipairs(ns.Route(999, rank, cap, choices)) do
    t[#t + 1] = s.id and ("%s %d-%d x%d %d"):format(ns.RecipeName(s.id), s.from, s.to, math.ceil(s.crafts), math.floor(s.cost + 0.5))
      or s.tier and "learn " .. s.tier.name .. " at " .. s.at or ("gap %d-%d"):format(s.from, s.to)
  end
  return table.concat(t, ", ")
end
SKILLS = { [999] = { name = "Weaving", rank = 280, maxRank = 300 } }
pim.bags, pim.bank, BAGS = {}, nil, { [0] = {} }
-- shirt: a bolt made from 2 linen (60, not 90) + thread 10 = 70 a craft; robe 100
got = Route(280, 300)
check("route: the cheapest, making a part when that's cheaper", got == "Shirt 280-300 x20 1400", got)
local s = ns.Route(999, 280, 300)[1]
check("route: what to buy and make", s.buy[50] == 40 and s.buy[2] == 20 and not s.buy[51] and s.make[51] == 20)
got = Route(200, 225)
check("route: a gap where nothing gives skill, a tier on the way", got:find("^gap 200%-225, learn Artisan at 225, gap 225%-270, ") ~= nil, got)
got = Route(270, 300)
check("route: green gives less, and what it made is used later", got == "Weave Bolt 270-280 x59 3515, Shirt 280-300 x20 200", got)
LEARNED[901] = nil
s = ns.Route(999, 280, 300)[1]
check("route: learns to make a part when that pays off", s.parts[1].id == 901 and s.cost == 1500 and #s.parts == 1, s.cost)
LEARNED[901] = true
pim.bags = { [1] = 6 }
BAGS[0] = { { 1, 4 } }
got = Route(280, 300)
check("route: what you own goes first and is used up", got == "Robe 280-290 x10 0, Shirt 290-300 x10 700", got)
s = ns.Route(999, 280, 300)[1]
check("route: yours first, the rest by mail", s.own[1] == 4 and s.mail["Pim Vale"][1] == 6 and not next(s.buy))
cooling = 903
check("route: not what's on cooldown", not Route(280, 300):find("Robe"))
cooling = nil
got = Route(280, 300, { { id = 902, from = 280, to = 300 } })
check("route: a choice from elsewhere is followed", got == "Shirt 280-300 x20 1400", got)
got = Route(280, 300, { { id = 904, from = 280, to = 300 }, { id = 12345, from = 0, to = 300 } })
check("route: but not one that can't be made", got == "Robe 280-290 x10 0, Shirt 290-300 x10 700", got)
pim.bags, BAGS = {}, { [0] = {} }
AH[HATBOOK] = 200
got = Route(280, 300)
check("route: no trip for a recipe that hardly saves anything", got == "Shirt 280-300 x20 1400", got)
AH[1], AH[50], AH[51] = 10000, 3000, 9000
got = Route(280, 300)
check("route: a recipe worth buying, with its price", got == "Hat 280-300 x20 400", got)
Auctionator.API.v1.GetAuctionAgeByItemID = function(_, id) return id ~= HATBOOK and 1 or nil end
check("route: not one that was last seen at auction over three weeks ago", Route(280, 300) == "Shirt 280-300 x20 120200", Route(280, 300))
Auctionator.API.v1.GetAuctionAgeByItemID = nil
AH[1], AH[50], AH[51] = 100, 30, 90
AH[HATBOOK] = 5000
check("route: not one that costs more than it saves", Route(280, 300) == "Shirt 280-300 x20 1400", Route(280, 300))
pim.bags[HATBOOK] = 1
check("route: free when a character has it", Route(280, 300) == "Hat 280-300 x20 200", Route(280, 300))
pim.bags = {}
AH[HATBOOK], AH[1] = nil, nil
SELL[1] = 5
s = ns.Route(999, 280, 300)[1]
check("route: no price is a guess from what vendors pay, and says so", s.id == 903 and s.cost == 600 and s.guess == 600, s.cost .. " " .. s.guess)
check("price: sold by a vendor, never seen there", ns.Price(5) == nil)
VENDOR[2], SELL[2], ns.lib = nil, 3, lib
check("price: four times what vendors pay", ns.Price(2) == 12, tostring(ns.Price(2)) .. " " .. #ns.Sellers(2))
VENDOR[2], AH[1], SELL[1], SELL[2], ns.lib = 10, 100, nil, nil, nil

local function GuideText(win)
  local t = { win.name:GetText() .. " " .. win.rank:GetText(), win.summary:GetText() }
  if win.notice:IsShown() then t[#t + 1] = win.notice.title:GetText() end
  for _, r in ipairs(win.rows) do
    if r:IsShown() then
      t[#t + 1] = ("%s | %s | %s"):format(r.name:GetText(), r.range:GetText(), r.cost:GetText())
      if r.detail:GetText() ~= "" then t[#t + 1] = r.detail:GetText() end
    end
  end
  return Plain(table.concat(t, "\n"))
end
pim.bags, BAGS = { [1] = 6 }, { [0] = { { 1, 4 } } }
form:Init({ recipeID = 100, learned = true })
ns.panel.swap:_OnClick()
got = GuideText(ns.guidePanel)
check("guide: beside the profession window, instead of the recipe", ns.guidePanel:IsShown() and not ns.panel:IsShown())
check("guide: steps, the first one open", got == [[Weaving 280 / 300
To 300: 7s, about 20 crafts.
Robe | 280 to 290, about 10 crafts | free
Mail from Pim Vale: 6 Silk Cloth
You have: 4 Silk Cloth
Shirt | 290 to 300, about 10 crafts | 7s]], got)
ns.guidePanel.rows[2]:_OnClick()
got = GuideText(ns.guidePanel)
check("guide: a click opens a step", got:find("Get: 20 Linen, 10 Fine Thread\nMake: 10 Bolt", 1, true) ~= nil, got)
ns.guidePanel.rows[2]:_OnClick()
check("guide: and closes it", not GuideText(ns.guidePanel):find("Linen"))
WIN.left = 270
ns.guidePanel:_OnUpdate(1)
check("guide: gives way without room", not ns.guidePanel:IsShown())
WIN.left = 16
ns.RefreshRecipe()
ns.guidePanel.swap:_OnClick()
check("guide: back to the recipe", ns.panel:IsShown() and not ns.guidePanel:IsShown() and PanelText():find("Silk Cloth", 1, true) ~= nil)
do                                                         -- the first step needs things that must be bought
  local bags, sent = BAGS, nil
  BAGS, pim.bags = { [0] = {} }, {}
  ns.NotifySoon(); Settle()
  local v1 = Auctionator.API.v1
  v1.ConvertToSearchString = function(_, t) return t.searchString .. " x" .. t.quantity end
  v1.CreateShoppingList = function(_, name, list) sent = name .. ": " .. table.concat(list, ", ") end
  ns.panel.swap:_OnClick()
  local shop = ns.guidePanel.shop
  check("guide: says first what to buy", shop:IsShown() and shop.title:GetText():find("^Buy first, for ") ~= nil, shop.title:GetText() .. "\n" .. Plain(shop.body:GetText()))
  if shop.send:IsShown() then shop.send:_OnClick() end
  check("guide: and can make an Auctionator list of it", sent ~= nil and sent:find("^Idiot Professions: Weaving: ") ~= nil and shop.send:GetText() == "List made", sent)
  BAGS, pim.bags = bags, { [1] = 6 }
  ns.NotifySoon(); Settle()
  check("guide: nothing to buy, no box", not shop:IsShown())

  -- the whole shopping list
  BAGS, pim.bags = { [0] = { { 1, 4 } } }, {}
  IdiotStashDB.plans = {}
  SKILLS[999] = { name = "Weaving", rank = 270, maxRank = 280 }
  ns.lib = lib                                             -- thread is sold by vendors
  ns.NotifySoon(); Settle()
  local win = ns.guidePanel
  check("list: steps first, the route for the least gold", win.tabs:IsShown() and win.tabs.selected == "steps" and ns.LevelFor() == "cheap"
    and not win.goal:IsShown())
  win.tabs.buttons[2]:_OnClick()
  local function List()
    local out = { win.shop.title:GetText() }
    for _, r in ipairs(win.rows) do if r:IsShown() then out[#out + 1] = r.name:GetText() .. ", " .. r.range:GetText() end end
    return table.concat(out, "\n")
  end
  got = List()
  check("list: up to the skill you can reach now", win.shop:IsShown() and win.reach:IsShown() and got:find("^To buy for 270 to 280\n%d+ Linen, Auction house$") ~= nil, got)
  check("list: the switch says both", win.reach.buttons[1].label:GetText() == "To 280" and win.reach.selected == "cap")
  win.reach.buttons[2]:_OnClick()
  got = List()
  check("list: or all the way to 300", got:find("^To buy for 270 to 300\n") ~= nil and got:find("Fine Thread, Vendor: ", 1, true) ~= nil, got)
  local sum, rows = 0, ns.RouteList(win.data.steps, 300)
  for _, s in ipairs(win.data.steps) do sum = sum + (s.buy and s.buy[50] or 0) end
  check("list: one row per thing, for all steps together", rows[1].id == 50 and rows[1].n == math.ceil(sum - 0.001), rows[1].n .. " " .. sum)
  win.shop.send:_OnClick()
  check("list: to Auctionator, without what vendors sell", sent and sent:find("^Idiot Professions: Weaving to 300: %d+ Linen x?%d*") == nil
    and sent:find("^Idiot Professions: Weaving to 300: Linen x%d+$") ~= nil, sent)

  -- what a shopping plan for something else set aside is bought again
  local steps = { { id = 902, from = 220, to = 230, buy = { [50] = 3 }, own = { [1] = 4 }, mail = {}, parts = {} } }
  IdiotStashDB.plans = { { guid = "P-1", recipe = 200, name = "Widget", want = 1, made = 0, mats = { { id = 1, need = 3 } } } }
  rows = ns.RouteList(steps, 300)
  check("list: not what a plan needs", #rows == 2 and rows[2].id == 1 and rows[2].n == 3, #rows)
  IdiotStashDB.plans[1].recipe = 902
  check("list: a plan for a step of the route is the same thing", #ns.RouteList(steps, 300) == 1)
  IdiotStashDB.plans = {}
  steps[1].learn, steps[1].fee = { how = "buy", fee = 200, item = HATBOOK }, 200
  rows = ns.RouteList(steps, 300)
  check("list: patterns too, first", rows[1].id == HATBOOK and rows[1].n == 1 and rows[1].recipe and #rows == 2)
  check("list: only as far as asked", #ns.RouteList(steps, 220) == 0)

  -- the fastest route: bolts are bought, not made
  local info = C_Spell.GetSpellInfo
  C_Spell.GetSpellInfo = function(id) local i = info(id); if i then i.castTime = id == 903 and 2000 or 30000 end return i end
  BAGS, AH[1] = { [0] = {} }, 1000
  SKILLS[999] = { name = "Weaving", rank = 280, maxRank = 300 }
  ns.NotifySoon(); Settle()
  win.tabs.buttons[1]:_OnClick()
  check("goal: the dropdown, once the game says how long crafts take", win.goal:IsShown() and win.goal:GetText() == "Cheapest"
    and win.data.summary:find("about 20 crafts, 10 min.", 1, true) ~= nil and win.now.name == "Shirt", win.data.summary)
  win.goal:_OnClick(); Settle()
  check("goal: the fastest costs more", win.goal:GetText() == "Fastest" and win.now.name == "Robe"
    and win.data.summary:find("To 300: 2g, about 20 crafts, 1 min.", 1, true) ~= nil, win.data.summary)
  win.tabs.buttons[2]:_OnClick()
  check("goal: the shopping list follows", List() == "To buy for 280 to 300\n20 Silk Cloth, Auction house" and not win.reach:IsShown(), List())
  win.goal:_OnClick(); Settle()
  check("goal: and back", ns.LevelFor() == "cheap" and IdiotStashDB.levelFor == nil)
  C_Spell.GetSpellInfo = info

  -- a shirt needs a loom at the camp
  NAMES[279959], AH[279959], AH[1] = "Loom", 500, 2000
  C_TradeSkillUI.GetRecipeRequirements = function(id) return { { name = id == 902 and "Loom" or "Anvil", type = 0, met = false } } end
  ns.HasStations = function(line) return line == 999 end
  ns.NotifySoon(); Settle()
  check("camp: the checkbox, not ticked at first", win.camp:IsShown() and not ns.AvoidsCamp())
  check("camp: one loom on the shopping list", List() == "To buy for 280 to 300\n40 Linen, Auction house\nLoom, Auction house\n20 Fine Thread, Vendor: Bob, Elwynn Forest (43, 73) +2 more", List())
  win.tabs.buttons[1]:_OnClick()
  check("camp: the step says so, and who can place it", win.now.step.station == 279959
    and table.concat(win.now.details, "\n"):find("Loom, stands for 15 min. Placing one takes skill 300, so someone else has to", 1, true) ~= nil,
    table.concat(win.now.details, "\n"))
  check("camp: kept for when the window wasn't open", IdiotStashDB.stations[902] == 279959 and not IdiotStashDB.stations[903])
  BAGS = { [0] = { { 279959, 1 } } }
  ns.NotifySoon(); Settle()
  check("camp: not bought if you have one", win.now.step.own[279959] == 1 and not win.now.step.buy[279959])
  BAGS = { [0] = {} }
  win.camp._checked = true
  win.camp:_OnClick(); Settle()
  check("camp: ticked, without the loom", ns.AvoidsCamp() and win.now.name == "Robe" and not win.now.step.station, win.now.name)
  IdiotStashDB.avoidCamp, IdiotStashDB.stations, C_TradeSkillUI.GetRecipeRequirements = nil, nil, nil
  ns.NotifySoon(); Settle()
  win.tabs.buttons[1]:_OnClick()

  -- the game shows another color than the bundled numbers say: the game is right
  local shirt, get = ns.FindRecipe(902), C_TradeSkillUI.GetRecipeInfo
  C_TradeSkillUI.GetRecipeInfo = function(id) local i = get(id); i.relativeDifficulty = id == 902 and 2 or nil; return i end
  ns.NotifySoon(); Settle()
  check("colors: taken from the game", ns.SkillColor(shirt, 280) == 2 and shirt.yellow == 280 and shirt.green == 280 and shirt.gray == 320)
  C_TradeSkillUI.GetRecipeInfo = function(id) local i = get(id); i.relativeDifficulty = id == 902 and 1 or nil; return i end
  ns.NotifySoon(); Settle()
  check("colors: and again when the game changes it", ns.SkillColor(shirt, 280) == 1 and ns.SkillColor(shirt, 300) >= 1)
  C_TradeSkillUI.GetRecipeInfo, IdiotStashDB.colors = get, nil
  shirt.yellow, shirt.green, shirt.gray = 300, 310, 320

  -- a vendor that wants a reputation first, and recipes for others
  ns.RecipeNeeds[905] = "r59:5/60:6"
  check("needs: not without the reputation", select(2, ns.RecipeOpen(905)) == false and ns.RecipeOpen(905) == true)
  C_Reputation = { GetFactionDataByID = function(id) return { reaction = id == 60 and 6 or 4 } end }
  check("needs: one of the two is enough", select(2, ns.RecipeOpen(905)) == true)
  C_Reputation = nil
  ns.RecipeNeeds[905] = "fHorde"
  check("needs: the other faction's", not ns.RecipeOpen(905))
  ns.RecipeNeeds[905] = "s9788"
  check("needs: a specialization", not ns.RecipeOpen(905))
  ns.RecipeNeeds[905] = "m30"
  check("needs: another currency than gold", ns.RecipeOpen(905) and not select(2, ns.RecipeOpen(905)))
  ns.RecipeNeeds[905] = nil

  -- which recipes you know is kept for when the profession wasn't opened yet
  local was = LEARNED
  LEARNED = {}
  check("known: kept from the last time the window was open", IdiotStashDB.chars["P-1"].known[999][902] and ns.Route(999, 280, 300)[1].id == 902)
  LEARNED = was

  -- tooltips: only at the icon, and beside the window
  local row, tip = win.rows[1], nil
  local set = GameTooltip.SetItemByID
  GameTooltip.SetItemByID = function(_, id) tip = id end
  row:_OnEnter()
  check("tooltip: not for the whole row", tip == nil)
  row.icon:_OnEnter()
  check("tooltip: at the icon, outside the list", tip ~= nil and GameTooltip._at and (GameTooltip._at[3] == "TOPLEFT" or GameTooltip._at[3] == "TOPRIGHT"))
  row.icon:_OnLeave()
  GameTooltip.SetItemByID = set

  AH[1], ns.lib = 100, nil
  v1.ConvertToSearchString, v1.CreateShoppingList = nil, nil
  BAGS, pim.bags = bags, { [1] = 6 }
  ns.NotifySoon(); Settle()
  ns.guidePanel.swap:_OnClick()
end
SlashCmdList.IDIOTSTASH("level")
check("guide: a window of its own", ns.guide:IsShown() and GuideText(ns.guide):find("^Weaving 280") ~= nil and not ns.guide.swap:IsShown())
SKILLS[999] = { name = "Weaving", rank = 225, maxRank = 225 }
SKILLS[182] = { name = "Herbalism", rank = 10, maxRank = 75 }
ns.RefreshGuide()
got = GuideText(ns.guide)
check("guide: a tier your level is too low for", got:find("Artisan needs level 35, you are 10", 1, true) ~= nil, got)
UnitLevel = function() return 40 end
ns.RefreshGuide()
check("guide: or that you can learn now", GuideText(ns.guide):find("You can learn Artisan now, 5g", 1, true) ~= nil, GuideText(ns.guide))
ns.guide.swap:_OnClick()
check("guide: next profession, one that's gathered", GuideText(ns.guide):find("^Herbalism 10 / 75\nLeveled by gathering") ~= nil, GuideText(ns.guide))
SKILLS[182], SKILLS[999] = nil, { name = "Weaving", rank = 300, maxRank = 300 }
ns.RefreshGuide()
check("guide: done", GuideText(ns.guide):find("Nothing left to level", 1, true) ~= nil, GuideText(ns.guide))
SKILLS = {}
ns.RefreshGuide()
check("guide: no profession", GuideText(ns.guide):find("^No profession yet") ~= nil, GuideText(ns.guide))
SlashCmdList.IDIOTSTASH("level")
check("guide: and closed again", not ns.guide:IsShown())
-- switched off as a part
SKILLS = { [999] = { name = "Weaving", rank = 280, maxRank = 300 } }
SlashCmdList.IDIOTSTASH("level")
form:Init({ recipeID = 100, learned = true })
ns.panel.swap:_OnClick()
check("guide off: both were open", ns.guide:IsShown() and ns.guidePanel:IsShown())
IdiotStashDB.guide = false
local route, worked = ns.Route, 0
ns.Route = function(...) worked = worked + 1; return route(...) end
ns.NotifySoon(); Settle()
check("guide off: both close and the recipe is back", not ns.guide:IsShown() and not ns.guidePanel:IsShown() and ns.panel:IsShown())
check("guide off: no button on the recipe panel", not ns.panel.swap:IsShown())
SlashCmdList.IDIOTSTASH("level")
check("guide off: the command says so, and nothing is worked out", not ns.guide:IsShown() and worked == 0 and saidOff == "The profession leveling guide")
SlashCmdList.IDIOTSTASH("silk")
check("guide off: no button in the window", ns.win:IsShown() and not ns.win.level:IsShown())
IdiotStashDB.guide, IdiotStashDB.shopPlan, ns.Route = nil, false, route
ns.RefreshRecipe()
ns.panel.swap:_OnClick()
check("plan off: no plan button in the guide", ns.guidePanel:IsShown() and not ns.guidePanel.plan:IsShown())
IdiotStashDB.shopPlan = nil
ns.guidePanel.swap:_OnClick()
ns.NotifySoon(); Settle()
check("guide on again: the buttons are back", ns.panel.swap:IsShown() and ns.win.level:IsShown())
ns.win:Hide()
-- the next step on the profession window itself
do
  LEARNED = { [901] = true, [902] = true, [903] = true }
  SKILLS = { [999] = { name = "Weaving", rank = 280, maxRank = 300 } }
  pim.bags, BAGS = { [1] = 6 }, { [0] = { { 1, 4 } } }
  local high, up, down = 768, 650, 56
  UIParent.GetHeight = function() return high end
  ProfessionsFrame.GetTop, ProfessionsFrame.GetBottom = function() return up end, function() return down end
  local function Strip() return Plain(ns.strip.text:GetText()) end
  ns.NotifySoon(); Settle()
  check("strip: what to craft next, and who has it", ns.strip:IsShown() and Strip() == "Next: 10 x Robe, 280 to 290.  mail from Pim Vale", Strip())
  check("strip: above the window", ns.strip.side == "above")
  up, down = 760, 166
  ns.strip:_OnUpdate(1)
  check("strip: below it when it touches the top", ns.strip.side == "below")
  down = 10
  ns.strip:_OnUpdate(1)
  check("strip: on the title bar when there's no room at all", ns.strip.side == "inside")
  pim.bags, BAGS = {}, { [0] = {} }
  ns.NotifySoon(); Settle()
  check("strip: what's missing", Strip() == "Next: 20 x Shirt, 280 to 300.  missing 40 Linen, 20 Fine Thread", Strip())
  check("strip: the tooltip has the details", ns.strip.tip:find("Make:", 1, true) and ns.strip.tip:find("Click to show this recipe", 1, true))
  IdiotStashDB.panel = false                                -- the recipe panel closed for good
  ns.strip:_OnClick()
  check("strip: opens the guide, also without the recipe panel", ns.guidePanel:IsShown() and ns.strip.button:GetText() == "Close guide")
  form:Init({ recipeID = 100, learned = true })
  check("strip: and it stays when a recipe is chosen", ns.guidePanel:IsShown())
  ns.strip.button:_OnClick()
  check("strip: and closes it", not ns.guidePanel:IsShown() and not ns.planning and ns.strip.button:GetText() == "Leveling guide")
  WIN.left = 270                                            -- no room beside the window
  ns.strip:_OnClick()
  check("strip: no room, a window of its own", ns.guide:IsShown() and not ns.guidePanel:IsShown() and not ns.planning and ns.guide.line == 999)
  ns.strip.button:_OnClick()
  check("strip: which closes too", not ns.guide:IsShown())
  WIN.left, IdiotStashDB.panel = 16, true

  -- a click takes you to the recipe
  local shown
  C_TradeSkillUI.OpenRecipe = function(id) shown = id; form:Init({ recipeID = id, learned = true }) end
  ns.strip:_OnClick()
  check("click: the line shows the next step's recipe", shown == 902 and not ns.GuideShown())
  form:Init({ recipeID = 100, learned = true })
  ns.strip.button:_OnClick()
  local row = ns.guidePanel.rows[1]
  check("click: the first step says so", row.go:IsShown() and row.go:GetText() == "Show recipe")
  shown = nil
  row:_OnClick()
  check("click: a step shows its recipe and stays open", shown == 902 and row.isOpen)
  shown = nil
  row:_OnClick()
  check("click: once it's there, a click closes the step", not shown and not row.isOpen)
  local calm = InCombatLockdown
  form:Init({ recipeID = 100, learned = true })
  InCombatLockdown = function() return true end
  row:_OnClick()
  check("click: not in a fight, it only opens the step", not shown and row.isOpen)
  InCombatLockdown = calm
  -- one that has to be learned first: the hat, from a pattern another character has
  LEARNED[902], LEARNED[903], IdiotStashDB.chars["P-1"].known, pim.bags = nil, nil, nil, { [HATBOOK] = 1 }
  ns.NotifySoon(); Settle()
  row = ns.guidePanel.rows[1]
  check("click: a recipe to learn says where", row.entry.step.learn ~= nil and row.go:GetText() == "Where to learn" and ns.strip.tip:find("Click for where to learn it", 1, true) ~= nil)
  if row.isOpen then row:_OnClick() end
  row:_OnClick()
  check("click: and opens the step, not the recipe", not shown and row.isOpen and row.detail:GetText():find("Learn first", 1, true) ~= nil)
  ns.guidePanel.close:_OnClick()
  ns.strip:_OnClick()
  check("click: the line opens the guide for it", not shown and ns.guidePanel:IsShown())
  ns.strip.button:_OnClick()
  LEARNED[902], LEARNED[903], pim.bags, C_TradeSkillUI.OpenRecipe = true, true, {}, nil
  ns.NotifySoon(); Settle()

  local base = C_TradeSkillUI.GetBaseProfessionInfo
  C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 182 } end
  SKILLS[182] = { name = "Herbalism", rank = 10, maxRank = 75 }
  form:Init({ recipeID = 100, learned = true })
  check("strip: another profession, a gathered one", Strip() == "Herbalism: next tier, Journeyman, at skill 50", Strip())
  SKILLS[182].rank = 75
  ns.RefreshStrip()
  check("strip: at the cap, the next tier", Strip():find("You can learn Journeyman now", 1, true) ~= nil, Strip())
  C_TradeSkillUI.GetBaseProfessionInfo = function() return nil end
  local recipe = ns.recipe
  ns.recipe = nil
  ns.RefreshStrip()
  check("strip: on the overview, one that can be crafted", Strip():find("Shirt", 1, true) ~= nil, Strip())
  ns.recipe, C_TradeSkillUI.GetBaseProfessionInfo = recipe, base
  IdiotStashDB.guide = false
  ns.RefreshStrip()
  check("strip: gone with the guide off", not ns.strip:IsShown())
  IdiotStashDB.guide = nil
  SKILLS = {}
  ns.RefreshStrip()
  check("strip: nothing without professions", not ns.strip:IsShown())
end
-- learning from your own crafts
do
  LEARNED = { [901] = true, [902] = true, [903] = true }
  SKILLS = { [999] = { name = "Weaving", rank = 270, maxRank = 300 } }
  pim.bags, BAGS = {}, { [0] = {} }
  local bolt, line = ns.FindRecipe(901)
  check("skill-ups: finds a craft's recipe", bolt and line == 999 and not ns.FindRecipe(12345))
  local n = 0
  local function Cast(id, points, stop, late)
    n = n + 1
    ns.skillEvents:_OnEvent("UNIT_SPELLCAST_START", "player", "c" .. n, id)
    if points and not late then SKILLS[999].rank = SKILLS[999].rank + points end
    if not stop then ns.skillEvents:_OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "c" .. n, id) end
    if points and late then SKILLS[999].rank = SKILLS[999].rank + points end
  end
  local function At(skill) local t = IdiotStashDB.skillups and IdiotStashDB.skillups[901]; t = t and t[skill]; return t and t[1] .. "/" .. t[2] or "none" end
  check("skill-ups: nothing seen, the estimate as it was", ns.Chance(bolt, 260) == 1 and ns.Chance(bolt, 270) == 0.5 and ns.Chance(bolt, 280) == 0)
  Cast(901, 0); Settle()
  Cast(901, 0); Cast(901, 1); Settle()
  check("skill-ups: counted at the skill they were made at", At(270) == "3/1", At(270))
  Cast(901, 1, nil, true); Settle()
  check("skill-ups: also when the skill rises after the craft", At(271) == "1/1", At(271))
  Cast(901, nil, true); Cast(12345); Settle()
  check("skill-ups: not a stopped craft, or another spell", At(272) == "none", At(272))
  ns.skillEvents:_OnEvent("UNIT_SPELLCAST_START", "player", SECRET, SECRET)
  SKILLS[999].rank = 280
  Cast(901); Settle()
  check("skill-ups: not a gray craft", At(280) == "none")
  SKILLS[999].rank, SKILLS[999].maxRank = 275, 275
  Cast(901); Settle()
  check("skill-ups: not at the cap", At(275) == "none")
  SKILLS[999].rank, SKILLS[999].maxRank = 272, 300
  IdiotStashDB.guide = false
  Cast(901, 1); Settle()
  check("skill-ups: not with the guide off", At(272) == "none")
  IdiotStashDB.guide = nil

  local function Saw(id, skill, crafts, points) IdiotStashDB.skillups = { [id] = { [skill] = { crafts, points } } }; ns.skillEvents:_OnEvent("UNIT_SPELLCAST_START", "player", "x", id) end
  local function Fresh()                                    -- a craft of the hat makes it look again; the hat's skill is far off
    LEARNED[905] = true
    SKILLS[999].rank = 299
    Cast(905, 1); Settle()
    SKILLS[999].rank = 270
  end
  Saw(901, 270, 4, 4); Fresh()
  local lucky = ns.Chance(bolt, 270)
  check("skill-ups: four lucky crafts change little", lucky > 0.5 and lucky < 0.6, lucky)
  Saw(901, 270, 400, 100); Fresh()
  local sure = ns.Chance(bolt, 270)
  check("skill-ups: four hundred count for nearly everything", math.abs(sure - 0.25) < 0.02, sure)
  check("skill-ups: never more than certain once yellow", ns.Chance(bolt, 260) == 1 and ns.Chance(bolt, 270) <= 1)
  local shirt = ns.FindRecipe(902)
  local green = ns.Chance(shirt, 310)
  check("skill-ups: other green recipes follow", math.abs(green - 0.25) < 0.03, green)
  got = ns.Route(999, 270, 300)[1]
  check("skill-ups: the route plans more crafts, and materials", got.id == 901 and got.crafts > 59 * 1.8 and got.buy[50] > 118 * 1.8, got.crafts)
  local g = ns.Guide(999)
  local text = Plain(table.concat(g.entries[1].details, "\n"))
  check("skill-ups: the guide shows your results", text:find("Your results: 100 points from 400 crafts while green", 1, true) ~= nil
    and g.summary:find("Learned from 401 of your crafts", 1, true) ~= nil, text .. " " .. g.summary)
  IdiotStashDB.skillups = nil
  IdiotProfessions_OtherCrafts = { [901] = { [270] = { 40, 40 } } }
  Saw(901, 270, 2, 0); Fresh()                             -- 2 here, the hat, and 40 there
  check("skill-ups: crafts made on another computer count along", ns.CraftsSeen() == 43 and not IdiotStashDB.skillups[901][270][3], ns.CraftsSeen())
  IdiotProfessions_OtherCrafts, IdiotStashDB.skillups = nil, nil
  Fresh()
  IdiotStashDB.skillups = nil
end
-- gear upgrades you can craft (Upgrades.lua), with a made-up Idiot Gear that compares
do
  local clock, level, heard = 0, 20, IdiotSuiteButton
  GetTime = GetTime or function() return clock end
  debugprofilestop = function() clock = clock + 1; return clock end
  UnitLevel = function() return level end
  NAMES[60], NAMES[61], NAMES[62], NAMES[63], NAMES[64], NAMES[50] = "Shirt", "Robe", "Cape", "Hat", "Boots", "Linen"
  local GEAR = { [60] = { need = 18, more = 0.12, score = 12, slot = 5 }, [61] = { need = 23, more = 0.4, score = 40, slot = 5 },
    [62] = { need = 10, more = 0.5, score = 5, slot = 15 }, [63] = { need = 20, more = 1, score = 9, slot = 1, empty = true },
    [64] = { need = 20, more = 0.05, score = 5, slot = 5 } }
  C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 1, GEAR[id] and 4 or 7, 1 end
  ns.RecipeData[999][906], ns.SkillData[999][906] = nil, nil
  local state, slow, asked, listeners = "on", {}, 0, {}
  IdiotSuiteButton = { SayOff = function() end, upgrades = { listeners = listeners, State = function() return state end,
    For = function(id, most)
      asked = math.max(asked, most)
      if slow[id] then return nil end
      local g = GEAR[id]
      if not g or g.need > most then return false end
      return { need = g.need, more = g.more, score = g.score, scale = "Test", slot = g.slot, equip = "INVTYPE_X", empty = g.empty }
    end } }
  INVTYPE_X = "Slot"
  LEARNED = { [902] = true }
  AH, VENDOR = { [90] = 500 }, {}
  pim.bags, BAGS = {}, { [0] = { { 51, 1 } } }
  SKILLS = { [999] = { name = "Weaving", rank = 280, maxRank = 300 } }
  WIN.left, ns.planning = 16, false
  -- the game's recipe list
  local rows, onInit = {}, nil
  local function GameRow(id)
    local r = Obj()
    r.CreateFontString = function(s) s.mark = Obj(); return s.mark end
    return { row = r, node = { GetData = function() return { recipeInfo = id and { recipeID = id } } end } }
  end
  for i, id in ipairs({ 902, 903, 905, 901 }) do rows[i] = GameRow(id) end
  ScrollUtil = { AddInitializedFrameCallback = function(_, fn, owner) onInit = function(...) fn(owner, ...) end end }
  ProfessionsFrame.CraftingPage.RecipeList = { ScrollBox = Obj() }
  ProfessionsFrame.CraftingPage.RecipeList.ScrollBox.ForEachFrame = function(_, fn) for _, r in ipairs(rows) do fn(r.row, r.node) end end
  ns.HookRecipeList()
  local function Mark(i) local m = rows[i].row.mark; return m and m:IsShown() and Plain(m:GetText()) or "none" end
  local function Names(line)
    local t = {}
    for _, e in ipairs(ns.UpgradeList(line)) do t[#t + 1] = e.kind .. " " .. NAMES[e.item] end
    return table.concat(t, ", ")
  end

  slow[60] = true
  ns.NotifySoon(); Settle()
  check("upgrades: says it's still looking", Names() == "2 Hat, 3 Robe", Names())
  slow[60] = nil
  ns.NotifySoon(); Settle()
  check("upgrades: now, to learn first, and soon", Names() == "1 Shirt, 2 Hat, 3 Robe", Names())
  check("upgrades: five levels ahead unless told otherwise", asked == 25, asked)
  check("upgrades: nothing nobody knows how to get", not Names():find("Cape"))
  check("upgrades: the button at the profession window", ns.strip.gear:IsShown() and ns.strip.gear:GetText() == "Upgrades: 1 now, 2 soon", ns.strip.gear:GetText())
  check("upgrades: marks in the recipe list", Mark(1) == "+12%" and Mark(2) == "level 23" and Mark(3) == "upgrade" and Mark(4) == "none",
    Mark(1) .. " " .. Mark(2) .. " " .. Mark(3) .. " " .. Mark(4))
  rows[1].node = rows[4].node
  onInit(rows[1].row, rows[1].node)
  check("upgrades: a reused row loses its mark", Mark(1) == "none")
  local text = {}
  for _, e in ipairs(ns.UpgradeList()) do text[NAMES[e.item]] = Plain(table.concat(ns.UpgradeLines(e), " / ")) end
  check("upgrades: how much, and what is missing", text.Shirt == "Slot, 12% better / Missing: 1 Fine Thread", text.Shirt)
  check("upgrades: an empty slot, and where the recipe is", text.Hat:find("nothing worn there now", 1, true)
    and text.Hat:find("Learn first: recipe from the auction house, 5s", 1, true) ~= nil, text.Hat)
  check("upgrades: the level it needs", text.Robe:find("Needs: level 23", 1, true) ~= nil, text.Robe)

  -- the list beside the window
  ns.strip.gear:_OnClick()
  local function Rows(win) local n, t = 0, {}; for _, r in ipairs(win.rows) do if r:IsShown() then t[#t + 1] = Plain(r.name:GetText()) end end return table.concat(t, ", ") end
  check("upgrades: a list beside the window", ns.upgradesPanel:IsShown() and not ns.panel:IsShown() and Rows(ns.upgradesPanel)
    == "Craft and wear now, Shirt, Now, once you learn the recipe, Hat, In your next 5 levels, Robe", Rows(ns.upgradesPanel))
  local opened
  C_TradeSkillUI.OpenRecipe = function(id) opened = id end
  ns.upgradesPanel.rows[2]:_OnClick()
  check("upgrades: a click shows the recipe", opened == 902, opened)
  ns.upgradesPanel.rows[2]:_OnEnter()
  check("upgrades: and says so", ns.upgradesPanel.rows[2].go:IsShown() and ns.upgradesPanel.rows[2].go:GetText() == "Show recipe"
    and ns.upgradesPanel.rows[4].go:GetText() == "Where to learn", ns.upgradesPanel.rows[4].go:GetText())
  form:Init({ recipeID = 100, learned = true })
  check("upgrades: and the list stays", ns.upgradesPanel:IsShown() and not ns.panel:IsShown())
  for _ = 1, 3 do ns.upgradesPanel.less:_OnClick() end
  Settle()
  check("upgrades: fewer levels", IdiotStashDB.upgradeLevels == 2 and Names() == "1 Shirt, 2 Hat" and ns.upgradesPanel.count:GetText() == "Look ahead: next 2 levels", Names())
  for _ = 1, 30 do ns.upgradesPanel.more:_OnClick() end
  Settle()
  check("upgrades: at most 20", IdiotStashDB.upgradeLevels == 20)
  ns.strip.button:_OnClick()
  check("upgrades: the guide takes its place", ns.guidePanel:IsShown() and not ns.upgradesPanel:IsShown())
  ns.strip.gear:_OnClick()
  check("upgrades: and the other way round", ns.upgradesPanel:IsShown() and not ns.guidePanel:IsShown())
  ns.strip.gear:_OnClick()
  check("upgrades: and closes", not ns.upgradesPanel:IsShown() and not ns.upgrading)

  -- a shopping plan from the list
  do
    local sellers, plans = ns.Sellers, IdiotStashDB.plans
    IdiotStashDB.plans, IdiotStashDB.upgradeLevels = {}, nil
    NAMES[90] = "Pattern: Hat"
    LEARNED = { [901] = true, [902] = true }
    BAGS, AH = { [0] = {} }, { [50] = 30, [51] = 90, [90] = 500 }
    ns.Sellers = function(id) return id == 2 and { { name = "Ann", zoneName = "Westfall" } } or {} end
    VENDOR[2] = 10
    ns.NotifySoon(); Settle()
    ns.strip.gear:_OnClick(); Settle()
    local panel = ns.upgradesPanel
    local function RowOf(name) for _, r in ipairs(panel.rows) do if r:IsShown() and r.entry and r.name:GetText() == name then return r end end end
    local function Text() local t = {}; for _, d in ipairs(ns.PlanRows()) do t[#t + 1] = Plain(d.text) end return table.concat(t, "\n") end
    local function Want(name, part) local got = Text(); check(name, got:find(part, 1, true) ~= nil, got) end
    check("plan upgrades: a button at each", RowOf("Shirt").plan:IsShown() and RowOf("Shirt").plan:GetText() == "Plan" and panel.open:GetText() == "Shopping plan")
    RowOf("Shirt").plan:_OnClick(); Settle()
    check("plan upgrades: and it's planned", ns.PlanFor(902).want == 1 and RowOf("Shirt").plan:GetText() == "Planned" and panel.open:GetText() == "Shopping plan (1)")
    Want("plan upgrades: cloth is cheaper than the bolt, so make it", "Bolt  0 / 1\n    Make 1, from:\n    Linen  0 / 2")
    Want("plan upgrades: what to buy in all", "Still to buy, about 0g 0s 70c\n2  Linen  0g 0s 60c\n1  Fine Thread  0g 0s 10c\n    Vendor: Ann, Westfall")
    AH[50] = 60
    Want("plan upgrades: the bolt itself when that's cheaper", "Still to buy, about 0g 1s 0c\n1  Bolt  0g 0s 90c")
    AH[50], AH[51] = nil, nil
    Want("plan upgrades: no price seen", "Still to buy, at least 0g 0s 10c\n2  Linen  no price seen yet")
    AH[50], AH[51] = 30, 90
    pim.bags = { [50] = 1 }
    Want("plan upgrades: another character's cloth is asked for", "Pim Vale sends 1 (1 in bags)")
    Want("plan upgrades: and the rest bought", "1  Linen  0g 0s 30c")
    pim.bags = { [51] = 1 }
    check("plan upgrades: a finished bolt beats making one", not Text():find("Make", 1, true) and not Text():find("Linen", 1, true), Text())
    pim.bags = {}
    BAGS[0] = { { 50, 2 }, { 2, 1 } }
    Fire("BAG_UPDATE_DELAYED"); Settle()
    check("plan upgrades: nothing to buy with cloth in the bags", #ns.ToBuy() == 0 and ns.Reminder():find("you have everything for 1 x Shirt", 1, true) ~= nil, ns.Reminder())
    BAGS[0] = {}
    Fire("BAG_UPDATE_DELAYED"); Settle()

    RowOf("Hat").plan:_OnClick(); Settle()
    Want("plan upgrades: the recipe is bought too, once", "1  Pattern: Hat  0g 5s 0c")
    local hat = ns.PlanFor(905)
    hat.want = 3
    check("plan upgrades: also for three hats", ns.PlanNeed(hat, hat.mats[1]) == 1 and ns.PlanNeed(hat, hat.mats[2]) == 3)
    LEARNED[905] = true
    ns.NotifySoon(); Settle()
    check("plan upgrades: until it's learned", hat.learn == nil and #hat.mats == 1 and not Text():find("Pattern", 1, true), Text())
    ns.EndPlan(hat); Settle()

    -- the list for Auctionator, without what a vendor sells
    local sent
    Auctionator = Auctionator or { API = { v1 = {} } }
    local v1 = Auctionator.API.v1
    local make, convert = v1.CreateShoppingList, v1.ConvertToSearchString
    v1.ConvertToSearchString = function(_, t) return t.quantity .. " " .. t.searchString end
    v1.CreateShoppingList = function(_, _, terms) sent = table.concat(terms, ", ") end
    panel.open:_OnClick(); Settle()
    check("plan upgrades: the plan opens", ns.planWin:IsShown() and ns.planWin.list:IsShown())
    ns.planWin.list:_OnClick()
    check("plan upgrades: a list for Auctionator", sent == "2 Linen", sent)
    v1.CreateShoppingList, v1.ConvertToSearchString = make, convert
    ns.planWin:Hide()

    RowOf("Shirt").plan:_OnClick(); Settle()
    check("plan upgrades: again takes it off", ns.PlanFor(902) == nil and RowOf("Shirt").plan:GetText() == "Plan")
    check("plan upgrades: all for now", panel.all._enabled and #panel.all.list == 2, #panel.all.list)
    panel.all:_OnClick(); Settle()
    check("plan upgrades: adds the shirt and the hat, not the robe", #IdiotStashDB.plans == 2 and ns.PlanFor(902) and ns.PlanFor(905)
      and not ns.PlanFor(903) and not panel.all._enabled)
    BAGS[0] = { { 60, 1 } }
    IdiotStashDB.plans = {}
    ns.NotifySoon(); Settle()
    check("plan upgrades: not for one you have", not RowOf("Shirt").plan:IsShown() and #panel.all.list == 1)
    IdiotStashDB.shopPlan = false
    ns.NotifySoon(); Settle()
    check("plan upgrades: no buttons with the shopping plan off", not RowOf("Hat").plan:IsShown() and not panel.all:IsShown() and not panel.open:IsShown())
    IdiotStashDB.shopPlan, IdiotStashDB.plans, ns.Sellers = nil, plans, sellers
    ns.strip.gear:_OnClick()
  end

  -- skill that is still to come: five points a level
  SKILLS[999].rank, IdiotStashDB.upgradeLevels = 262, 3
  LEARNED, IdiotStashDB.chars["P-1"].known = {}, nil
  ns.NotifySoon(); Settle()
  check("upgrades: not a recipe that is 18 points away with 3 levels", Names() == "", Names())
  IdiotStashDB.upgradeLevels = 4
  level = 30
  ns.NotifySoon(); Settle()
  check("upgrades: but with 4, the better of two for one slot", Names() == "3 Robe, 3 Hat" or Names() == "3 Hat, 3 Robe", Names())
  text = Plain(table.concat(ns.UpgradeLines(ns.UpgradeList()[1]), " / "))
  check("upgrades: says the skill", text:find("Needs: Weaving 280 (you have 262)", 1, true) ~= nil, text)

  -- a window of its own, and off
  SlashCmdList.IDIOTSTASH("upgrades"); Settle()
  check("upgrades: /iprof upgrades", ns.upgrades:IsShown())
  state = "pawn"; ns.NotifySoon(); Settle()
  check("upgrades: says that Pawn is missing", ns.upgrades.note:GetText():find("needs the Pawn addon", 1, true) ~= nil and not ns.strip.gear:IsShown())
  IdiotSuiteButton.upgrades = nil
  ns.NotifySoon(); Settle()
  check("upgrades: or Idiot Gear", ns.upgrades.note:GetText():find("needs the Idiot Gear addon", 1, true) ~= nil and Mark(2) == "none")
  ns.upgrades:Hide()
  IdiotStashDB.upgradeLevels, IdiotSuiteButton, level = nil, heard, 9
  LEARNED = {}
end
-- the real data: every profession gets a whole route
LEARNED = {}
for line in pairs(ns.SkillData) do
  if line ~= 999 and ns.HasRoute(line) then
    local steps = ns.Route(line, 1, 75)
    local _, crafts, _, gap = ns.RouteTotal(steps)
    check("data: a route for " .. line, crafts > 0 and gap <= 50, crafts .. " crafts, " .. gap .. " points without")
  end
end
C_TradeSkillUI.GetBaseProfessionInfo = nil
C_Item.GetItemInfo = nil
SKILLS, pim.bags, pim.bank, BAGS = {}, { [1] = 15 }, { [1] = 9, [4] = 5 }, { [0] = { { 1, 2 }, { 2, 5 } } }

form:Init({ recipeID = 100 })
ns.win.checks[3]._checked = true
ns.win.checks[3]:Click(); Settle()
check("panel can be turned off", not IdiotStashDB.panel and not ns.panel:IsShown())
form:Init({ recipeID = 100 })
check("and stays off", not ns.panel:IsShown())
IdiotStashDB.panel = true

---------------------------------------------------------------- the shopping plan
local function PlanText()
  local t = {}
  for _, r in ipairs(ns.planWin.rows) do if r:IsShown() then t[#t + 1] = r.text:GetText() end end
  return (table.concat(t, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end
local function Has(name, text)
  local got = PlanText()
  check(name, got:find(text, 1, true) ~= nil, got)
end
local function Mail(e) ns.mailEvents:_OnEvent(e); Settle() end
local casts = 0
local function Craft(spell) casts = casts + 1; ns.planEvents:_OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast" .. casts, spell); Settle() end
local said = {}
function DEFAULT_CHAT_FRAME.AddMessage(_, t) said[#said + 1] = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
local function Enter(who, bags)                           -- log in to someone, their bags stay theirs
  said, ns.reminded, ns.mailOpen = {}, nil, false
  Login(who, bags)
  ns.planEvents:_OnEvent("PLAYER_ENTERING_WORLD", true, false); Settle()
end
-- sends what is attached, the way the game does it
local function Send(to)
  SendMail(to)
  for _, it in ipairs(ATTACHED) do
    for _, bag in pairs(BAGS) do for s, x in pairs(bag) do if x == it then bag[s] = nil end end end
  end
  ATTACHED = {}
  Mail("MAIL_SEND_SUCCESS"); Fire("BAG_UPDATE_DELAYED"); Settle()
end
Orc.realm = "Elsewhere"
IdiotStashDB.chars["P-2"].bags, IdiotStashDB.chars["P-2"].bank = {}, {}
-- five widgets of 4 silk each: Pim has enough for three, Tess for two and some to spare
local Tess = { guid = "P-5", first = "Tess", last = "Vale", realm = "Testrealm", faction = "Alliance" }
RECIPES[200] = { reagentSlotSchematics = { Slot(1, 4) } }
local miraBags, pimBags, tessBags = { [0] = {} }, { [0] = { { 1, 12 } } }, { [0] = { { 1, 7 }, { 1, 3 } } }
Login(Bank, pimBags)
Login(Tess, tessBags)
Enter(Mira, miraBags)
check("plan: quiet at login without one", #said == 0, said[1])
SlashCmdList.IDIOTSTASH("plan")
Has("plan: says how to start one", "press Start plan")
form:Init({ recipeID = 200, name = "Widget" })
check("plan: the button", ns.panel.plan:GetText() == "Start plan")
for _ = 1, 4 do ns.panel.more:_OnClick() end
ns.panel.plan:_OnClick(); Settle()
check("plan: started", ns.panel.plan:GetText() == "Show plan")
Has("plan: everyone's share adds up", "5 x Widget\nYou craft it, 0 made\nSilk Cloth  0 / 20\n    Pim Vale sends 12 (12 in bags)\n    Tess Vale sends 8 (8 in bags)")

Enter(Bank, pimBags)
check("plan: told at login what to send", said[1] == "Idiot Professions: shopping plan: send 12 Silk Cloth to Mira Vale. Details: /iprof plan", said[1])
Has("plan: the same on the next character", "Send to Mira Vale\n12  Silk Cloth")
ns.planWin:Hide()
Mail("MAIL_SHOW")
check("plan: opens at the mailbox", ns.planWin:IsShown())
ns.planWin.fill:_OnClick(); Settle()
check("plan: fills in the mail", SendMailNameEditBox:GetText() == "Mira Vale" and #ATTACHED == 1 and ATTACHED[1][2] == 12)
Has("plan: shows it is attached", "12  Silk Cloth  12 attached")
Send("Mira Vale")
check("plan: nothing left to send", not ns.planWin.fill:IsShown() and not PlanText():find("Send to"))
Has("plan: what was sent counts, the rest is asked of the other", "Silk Cloth  12 / 20\n    12 of them in their mailbox\n    Tess Vale sends 8")
Mail("MAIL_CLOSED")
check("plan: and goes away with it", not ns.planWin:IsShown())

Enter(Tess, tessBags)
check("plan: still only 8 of the 10", said[1]:find("send 8 Silk Cloth to Mira Vale", 1, true) ~= nil, said[1])
Mail("MAIL_SHOW")
ns.planWin.fill:_OnClick(); Settle()
local sum = 0
for _, it in ipairs(ATTACHED) do sum = sum + it[2] end
check("plan: splits a stack to send exactly 8", sum == 8 and #ATTACHED == 2, sum)
ns.planWin.fill:_OnClick(); Settle()
check("plan: filling in twice adds nothing", #ATTACHED == 2)
ATTACHED[3] = { 1, 2 }
Mail("MAIL_SEND_INFO_UPDATE")
Has("plan: warns about too many", "10 attached, 2 too many")
ATTACHED[3] = nil
SendMail("mira-vale")
Mail("MAIL_FAILED"); Mail("MAIL_SEND_SUCCESS")
check("plan: a failed mail doesn't count", IdiotStashDB.chars["P-1"].mail[1] == 12)
Send("mira-vale")
check("plan: both mails add up", IdiotStashDB.chars["P-1"].mail[1] == 20)
Has("plan: all of it is on its way", "Silk Cloth  20 / 20\n    20 of them in their mailbox")
Mail("MAIL_CLOSED")
Enter(Bank, pimBags)
check("plan: nobody is asked again", #said == 0, said[1])

INBOX = { { { 1, 12 } }, { { 1, 5 }, { 1, 3 } }, { cod = 100, { 1, 50 } } }
Enter(Mira, miraBags)
check("plan: the crafter hears it has arrived", said[1] and said[1]:find("materials for Widget are in your mailbox; you have everything for 5 x Widget", 1, true) ~= nil, said[1])
form:Init({ recipeID = 200, name = "Widget" })
check("panel: your own mailbox", PanelText():find("Your mailbox: 20", 1, true) ~= nil, PanelText())
check("panel: remembers the plan's number", ns.panel.count:GetText() == "To make 5")
Mail("MAIL_SHOW"); Mail("MAIL_INBOX_UPDATE")
check("plan: mail you'd have to pay for isn't yours", IdiotStashDB.chars["P-1"].mail[1] == 20)
table.remove(INBOX, 1); miraBags[0][1] = { 1, 12 }
Fire("BAG_UPDATE_DELAYED"); Mail("MAIL_INBOX_UPDATE")
Has("plan: taking mail out counts once", "Silk Cloth  20 / 20\n    8 of them in your mailbox")
INBOX, HIDDEN = {}, 3
Mail("MAIL_INBOX_UPDATE")
check("plan: a mailbox too full to show it all is trusted less", IdiotStashDB.chars["P-1"].mail[1] == 8)
HIDDEN = 0; miraBags[0][2] = { 1, 8 }
Fire("BAG_UPDATE_DELAYED"); Mail("MAIL_INBOX_UPDATE"); Mail("MAIL_CLOSED")

ns.TogglePlan(true)
miraBags[0][2] = { 1, 4 }
Fire("BAG_UPDATE_DELAYED"); Craft(200)
Has("plan: crafting counts down", "5 x Widget\nYou craft it, 1 made\nSilk Cloth  16 / 16")
check("panel: and so does its number", ns.panel.count:GetText() == "To make 4" and ns.panel.plan:GetText() == "Show plan", ns.panel.count:GetText())
Craft(999)
check("plan: other spells don't", IdiotStashDB.plans[1].made == 1)
ns.panel.more:_OnClick()
check("plan: a new number can be saved", ns.panel.plan:GetText() == "Update plan")
ns.panel.plan:_OnClick(); Settle()
Has("plan: changed", "6 x Widget\nYou craft it, 1 made\nSilk Cloth  16 / 20\n    Tess Vale sends 2 (2 in bags)\n    Still to get: 2")

-- a second crafter needs silk too and keeps their own; two plans never count the same cloth twice
RECIPES[201] = { reagentSlotSchematics = { Slot(1, 3) } }
Enter(Tess, tessBags)
ns.StartPlan(201, 1, "Gadget"); Settle()
Has("plan: a crafter keeps what they need", "Silk Cloth  2 / 3\n    Still to get: 1")
check("plan: and isn't asked to send it", not PlanText():find("You send"), PlanText())
-- soulbound materials count for the crafter only
tessBags[0][9] = { 1, 5, true }
Fire("BAG_UPDATE_DELAYED"); Settle()
Has("plan: soulbound ones are used first", "Silk Cloth  3 / 3")
Has("plan: the rest can go", "Send to Mira Vale\n2  Silk Cloth")
IdiotStashDB.chars["P-2"].mail, IdiotStashDB.chars["P-2"].bank = { [1] = 1 }, { [1] = 1 }
Enter(Bank, { [0] = {} })
Has("plan: what has to be fetched first", "2  Silk Cloth (1 in your bank, 1 in your mailbox)")
Mail("MAIL_SHOW")
check("plan: nothing in the bags to fill in yet", ns.planWin.fill:IsShown() and not ns.planWin.fill._enabled)
Mail("MAIL_CLOSED")
Enter(Far, { [0] = {} })
Has("plan: not on another realm", "No plan yet")
Enter(Mira, miraBags)
for _ = 1, 5 do Craft(200) end
check("plan: finished ones go away", ns.PlanFor(200) == nil and said[#said]:find("plan finished: 6 x Widget", 1, true) ~= nil, said[#said])
ns.TogglePlan(true)
for _, r in ipairs(ns.planWin.rows) do if r:IsShown() and r.plan then r.done:_OnClick(); break end end
check("plan: End ends it", #IdiotStashDB.plans == 0)
table.insert(IdiotStashDB.plans, { guid = "P-2", recipe = 1, name = "x", want = 1, made = 0, mats = {} })

-- the shopping plan turned off: nothing pops up, and it's all there once it's back on
local off
IdiotSuiteButton = { SayOff = function(n) off = n end }
ns.StartPlan(200, 1, "Widget"); ns.TogglePlan(true); Settle()
ns.TurnOnPlan(false); Settle()
check("plan off: its window closes", not ns.planWin:IsShown())
SlashCmdList.IDIOTSTASH("plan"); Mail("MAIL_SHOW")
check("plan off: no window at the mailbox or by command", not ns.planWin:IsShown() and off == "The shopping plan", off)
check("plan off: no button at recipes", ns.panel.plan:IsShown() == false)
Mail("MAIL_CLOSED"); ns.TurnOnPlan(true); Settle(); ns.TogglePlan(true)
Has("plan on again: still there", "1 x Widget")
ns.EndPlan(ns.PlanFor(200)); Settle()

SlashCmdList.IDIOTSTASH("forget Pim Vale"); Settle()
check("a forgotten character's plans go too", #IdiotStashDB.plans == 0)
check("forget a character", IdiotStashDB.chars["P-2"] == nil and #ns.Others(1) == 1)
SlashCmdList.IDIOTSTASH("forget Mira Vale")
check("never the one you're on", IdiotStashDB.chars["P-1"] ~= nil)

-- buy it, or have one of your characters make it (Make.lua), with the real smelting recipes
do
  local function Plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  NAMES[2841], NAMES[2840], NAMES[3576], NAMES[2770], NAMES[2771] = "Bronze Bar", "Copper Bar", "Tin Bar", "Copper Ore", "Tin Ore"
  local BRONZE, CUBAR, TINBAR, CUORE, TINORE = 2841, 2840, 3576, 2770, 2771
  local db = IdiotStashDB
  db.plans, db.makeOrBuy, db.guide, db.shopPlan, db.chars = {}, nil, nil, nil, {}
  InCombatLockdown = function() return false end
  LEARNED, cooling = {}, nil
  AH, VENDOR = { [BRONZE] = 300, [CUBAR] = 120, [TINBAR] = 150, [CUORE] = 50, [TINORE] = 60 }, {}
  SKILLS = {}
  Login(Bank, { [0] = {} })
  Login(Tess, { [0] = {} })
  Login(Mira, { [0] = {} })
  local pim, tess = db.chars["P-2"], db.chars["P-5"]
  pim.leveling = { [186] = { name = "Mining", rank = 100, needs = {} } }
  local none = function() return 0 end
  local function Ask(item, n, left) return ns.MakeOrBuy(ns.MakeContext(left or none, "P-1"), item, n) end
  local function Cost(list) local sum = 0; for id, n in pairs(list.buy) do sum = sum + AH[id] * n end; return sum end

  local c = Ask(BRONZE, 100)
  check("make: a miner whose window wasn't opened is offered, not taken", #c.options == 2 and c.options[2].name == "Pim Vale" and not c.options[2].sure and c.pick.buy)
  pim.leveling[186].rank = 60
  check("make: not below the skill it takes", #Ask(BRONZE, 100).options == 1)
  check("make: copper comes with mining", #Ask(CUBAR, 1).options == 2 and Ask(CUBAR, 1).pick.name == "Pim Vale")
  pim.leveling[186].rank = 100
  pim.known = { [186] = { [2657] = true, [2659] = true, [3304] = true } }
  c = Ask(BRONZE, 100)
  check("make: 100 bronze bars from ore beat buying them", c.pick.name == "Pim Vale" and c.pick.cost == 5500 and c.pick.crafts == 50 and c.options[1].cost == 30000, c.pick.cost)
  c.pick.item = BRONZE
  local a, b = ns.WayText(c.pick)
  check("make: says who, and what to buy", a == "Pim Vale makes it" and b == "Buy 50 Copper Ore, 50 Tin Ore.", b)
  a, b = ns.WayText(Ask(BRONZE, 100, function(id) return id == CUBAR and 20 or 0 end).pick)
  check("make: what you have isn't bought", b == "Buy 30 Copper Ore, 50 Tin Ore. You have 20 Copper Bar.", b)
  AH[CUORE] = 130
  check("make: bars when ore is dearer", select(2, ns.WayText(Ask(BRONZE, 100).pick)) == "Buy 50 Copper Bar, 50 Tin Ore.")
  AH[CUORE] = nil
  check("make: without a price for ore, bars", select(2, ns.WayText(Ask(BRONZE, 100).pick)) == "Buy 50 Copper Bar, 50 Tin Ore.")
  AH[CUORE] = 50
  AH[BRONZE] = 57
  check("make: not for next to nothing", Ask(BRONZE, 100).pick.buy)
  AH[BRONZE] = 300
  pim.faction = "Horde"
  check("make: not by the other faction", #Ask(BRONZE, 100).options == 1)
  pim.faction = "Alliance"
  pim.leveling = {}
  check("make: not by who gave mining up", #Ask(BRONZE, 100).options == 1)
  pim.leveling = { [186] = { name = "Mining", rank = 100, needs = {} } }
  local w = ns.WhoMakes(BRONZE)
  check("who makes it, for quests", w and w.line == "Mining" and not w.mine and #w.names + #w.maybe == 1 and madeBy == ns.WhoMakes, w and w.names[1])
  check("nobody makes ore", ns.WhoMakes(CUORE) == nil)
  tess.leveling, tess.known = pim.leveling, pim.known
  check("make: every character who can is listed", #Ask(BRONZE, 100).options == 3)
  db.makeOrBuy = { [BRONZE] = "P-5" }
  check("make: the one you chose", Ask(BRONZE, 100).pick.name == "Tess Vale")
  tess.leveling, tess.known = nil, nil
  check("make: until they can't", Ask(BRONZE, 100).pick.name == "Pim Vale")
  db.makeOrBuy = nil

  -- the whole list
  local l = ns.MakeList({ { id = BRONZE, n = 100 }, { id = CUBAR, n = 10 } }, function(id) return id == TINBAR and 5 or 0 end)
  check("make: a list down to the ore", l.buy[CUORE] == 60 and l.buy[TINORE] == 45 and not l.buy[BRONZE] and not l.buy[CUBAR], l.buy[CUORE])
  check("make: one choice for an item needed twice", #l.choices == 3 and l.steps[1].n + l.steps[2].n == 105 and l.steps[3].id == BRONZE, #l.choices)
  check("make: what it saves", l.saved == 30000 + 1200 - (2500 + 45 * 60) - 500, l.saved)
  check("make: a step in words", select(2, ns.MakeText(l.steps[3])) == "from 50 Copper Bar, 50 Tin Bar", select(2, ns.MakeText(l.steps[3])))

  check("make: a part knows what it is for", l.choices[#l.choices].parent == BRONZE and l.choices[1].parent == nil)
  if ns.ready == nil then ns.ready = true end
  IdiotSuiteButton = { SayOff = function() end }
  assert(loadfile(DIR .. "/Make.lua"))("IdiotProfessions", ns)
  Login(Mira, { [0] = { { CUBAR, 20 } } })
  local M = IdiotSuiteButton.buyOrMake
  check("make: for quest lists, without what the quests take themselves", M.List({ { id = BRONZE, n = 100 } }, { [CUBAR] = 15 }).buy[CUORE] == 45,
    M.List({ { id = BRONZE, n = 100 } }, { [CUBAR] = 15 }).buy[CUORE])
  Login(Mira, { [0] = {} })

  -- in the shopping plan
  RECIPES[300] = { reagentSlotSchematics = { Slot(BRONZE, 100) } }
  ns.StartPlan(300, 1, "Bronze Statue"); Settle()
  ns.TogglePlan(true); ns.RefreshPlan()
  Has("make: the plan buys ore", "50  Copper Ore")
  Has("make: and says who smelts it", "Bronze Bar  0 / 100\n    Pim Vale makes 100, from:\n    Copper Bar  0 / 50\n        Pim Vale makes 50, from:\n        Copper Ore  0 / 50")
  Has("make: with a choice for each", "Buy it or make it\n100  Bronze Bar")
  local function Options()
    local t = {}
    for _, r in ipairs(ns.planWin.rows) do
      if r:IsShown() then for _, o in ipairs(r.options.lines) do if o:IsShown() then t[#t + 1] = o end end end
    end
    return t
  end
  local o = Options()
  check("make: side by side with the cost", Plain(o[1].name:GetText()) == "Buy it" and o[1].cost:GetText() == "3g 0s 0c" and not o[1].dot:IsShown()
    and Plain(o[2].name:GetText()) == "Pim Vale makes it" and o[2].cost:GetText() == "0g 55s 0c" and o[2].dot:IsShown(), o[1].cost:GetText() .. " " .. o[2].cost:GetText())
  o[1]:_OnClick()
  Has("make: one click buys it instead", "100  Bronze Bar  3g 0s 0c")
  check("make: kept", db.makeOrBuy[BRONZE] == "buy" and not PlanText():find("Ore", 1, true), PlanText())
  -- a click on what is made: who makes it, or the recipe if it's you
  local shown, was = nil, C_TradeSkillUI.OpenRecipe
  C_TradeSkillUI.OpenRecipe = function(id) shown = id end
  local function Click(text)
    said, shown = {}, nil
    for _, r in ipairs(ns.planWin.rows) do
      if r:IsShown() and Plain(r.text:GetText()):find(text, 1, true) then r:_OnEnter(); r:_OnClick(); return r.go:IsShown() end
    end
  end
  check("make: a click says who makes it", Click("100  Bronze Bar") == false and not shown
    and said[1] == "Idiot Professions: Pim Vale makes Bronze Bar. Log in to that character for the recipe.", said[1])
  check("make: a click on your own plan shows its recipe", Click("1 x Bronze Statue") and shown == 300, shown)
  check("make: nothing to open for what is bought", Click("Still to buy") == false and not shown and #said == 0)
  Options()[2]:_OnClick()
  Login(Bank, { [0] = {} }); ns.RefreshPlan()
  check("make: on the miner it's the smelting recipe", Click("50  Copper Bar") and shown == 2657, shown)
  check("make: also for what it makes", Click("You make") and (shown == 2657 or shown == 3304), shown)
  check("make: and who crafts the plan", not Click("1 x Bronze Statue") and said[1]:find("Mira Vale makes Bronze Statue", 1, true) ~= nil, said[1])
  Login(Mira, { [0] = {} }); ns.RefreshPlan()
  C_TradeSkillUI.OpenRecipe = was
  check("make: another click, and it's the cheapest again", db.makeOrBuy[BRONZE] == nil and PlanText():find("50  Copper Ore", 1, true) ~= nil)

  -- Mira buys the ore, Pim is asked to smelt it once it's there
  Login(Mira, { [0] = { { CUORE, 50 }, { TINORE, 50 } } })
  local to = ns.ToSend()
  check("make: ore goes to the miner", #to == 1 and to[1].name == "Pim Vale" and #to[1].items == 2 and #ns.ToBuy() == 0)
  Login(Mira, { [0] = {} })
  Login(Bank, { [0] = {} })
  check("make: the miner hears nothing before it's there", ns.Reminder() == nil, ns.Reminder())
  check("make: but sees what is to be bought for it", #ns.ToBuy() == 2)
  Login(Bank, { [0] = { { CUORE, 50 }, { TINORE, 50 } } })
  local r = ns.Reminder() or ""
  check("make: smelt the parts", r:find("you can make 50 Copper Bar, 50 Tin Bar", 1, true) == nil and #ns.ToMake() == 3 and ns.ToMake()[1].ready and not ns.ToMake()[3].ready, r)
  Login(Bank, { [0] = { { CUBAR, 50 }, { TINBAR, 50 } } })
  r = ns.Reminder() or ""
  check("make: then the bars for Mira", r:find("you can make 100 Bronze Bar for Mira Vale", 1, true) ~= nil, r)
  Login(Bank, { [0] = { { BRONZE, 100 } } })
  to = ns.ToSend()
  check("make: and send them", #to == 1 and to[1].name == "Mira Vale" and to[1].items[1].n == 100 and #ns.ToMake() == 0)
  Login(Bank, { [0] = {} })
  Login(Mira, { [0] = {} })
  db.plans = {}

  -- in the recipe panel and the profession guide
  form:Init({ recipeID = 300, name = "Bronze Statue" }); Settle()
  check("make: the recipe panel says who can make it", PanelText():find("Pim Vale can make 100: about 0g 55s 0c, to buy 3g 0s 0c", 1, true) ~= nil, PanelText())
  LEARNED = { [902] = true }
  SKILLS = { [999] = { name = "Weaving", rank = 290, maxRank = 300 } }
  local shirt
  for _, x in ipairs(ns.RecipesOf(999)) do if x.id == 902 then shirt = x end end
  local mats = shirt.mats
  shirt.mats, AH[1] = { { id = BRONZE, need = 10 } }, 100000
  ns.NotifySoon(); Settle()
  local g = ns.Guide(999)
  local e = g.entries[1]
  local details = Plain(table.concat(e.details, "\n"))
  check("make: the guide's step says it too", details:find("Get: 50 Copper Ore, 50 Tin Ore", 1, true) and details:find("Pim Vale makes: 100 Bronze Bar, from 50 Copper Bar, 50 Tin Bar", 1, true) ~= nil, details)
  check("make: and costs that much less", g.summary:find("55s", 1, true) ~= nil, g.summary)
  ns.guide = ns.guide or nil
  if not (ns.guide and ns.guide:IsShown()) then ns.ToggleGuide() end
  ns.guide.chosen = 999
  ns.guide.view = "list"
  ns.RefreshGuide()
  local function List()
    local t = {}
    for _, row in ipairs(ns.guide.rows) do
      if row:IsShown() then
        t[#t + 1] = Plain(row.name:GetText() .. ": " .. row.range:GetText())
        for _, x in ipairs(row.options.lines) do if x:IsShown() then t[#t + 1] = (x.dot:IsShown() and "(x) " or "( ) ") .. Plain(x.name:GetText()) end end
      end
    end
    return table.concat(t, "\n")
  end
  local text = List()
  check("make: the guide's list, choices first", text:find("100 Bronze Bar: \n( ) Buy it\n(x) Pim Vale makes it\n", 1, true) ~= nil, text)
  check("make: then who makes what, then what to buy", text:find("100 Bronze Bar: Pim Vale makes from 50 Copper Bar, 50 Tin Bar\nBuy: For all of it.\n50 Copper Ore: Auction house", 1, true) ~= nil, text)
  for _, row in ipairs(ns.guide.rows) do
    if row:IsShown() and row.entry.kind == "choice" and row.entry.item == BRONZE then row.options.lines[1]:_OnClick() break end
  end
  said = {}
  for _, row in ipairs(ns.guide.rows) do if row:IsShown() and row.entry.kind == "choice" then row:_OnClick() break end end
  check("make: a click on the item says who makes it there too", said[1] and said[1]:find("Pim Vale makes Bronze Bar", 1, true) ~= nil, said[1])
  check("make: a click changes the guide's list", db.makeOrBuy[BRONZE] == "buy" and List():find("100 Bronze Bar: Auction house", 1, true) ~= nil, List())
  shirt.mats, db.makeOrBuy = mats, nil
  ns.guide:Hide()

  -- every recipe there is, known by someone, with made-up prices: it ends, and the cheapest is never dearer than buying
  local known, items, seed = {}, {}, 7
  for line, list in pairs(ns.SkillData) do
    known[line] = {}
    for id, t in pairs(list) do
      known[line][id] = true
      for x in t:gmatch("(%d+):") do items[tonumber(x)] = true end
      items[tonumber(t:match("^%d+"))] = true
    end
  end
  items[0] = nil
  for id in pairs(items) do seed = (seed * 1103 + id) % 99991; AH[id] = seed % 5000 + 10 end
  pim.leveling, pim.known = nil, known
  local wrong, made, clock = nil, 0, os.clock()
  for id in pairs(items) do
    local x = Ask(id, 7)
    if not x.pick.buy then made = made + 1 end
    if x.pick.cost > x.options[1].cost then wrong = id end
    local list = ns.MakeList({ { id = id, n = 7 } }, none)
    if Cost(list) > x.options[1].cost + 0.5 then wrong = id end
  end
  check("make: every material in every profession", not wrong and made > 50, (wrong or "") .. " " .. made .. " made, " .. math.floor((os.clock() - clock) * 1000) .. " ms")
  AH = {}
end

-- who needs a material (Needs.lua), for the icons in the bags
do
  local clock, fighting = 0, false
  GetTime = function() return clock end
  debugprofilestop = function() clock = clock + 0.001; return clock * 1000 end
  InCombatLockdown = function() return fighting end
  IdiotSuiteButton = { SayOff = function() end }
  IdiotStashDB.guide, IdiotStashDB.shopPlan, IdiotStashDB.plans, IdiotStashDB.skillups, IdiotStashDB.chars = nil, nil, {}, nil, {}
  cooling, AH, VENDOR = nil, { [1] = 100, [50] = 30, [51] = 90 }, { [2] = 10 }
  LEARNED = { [901] = true, [902] = true, [903] = true }
  ns.Tiers[186] = ns.Tiers[186] or {}
  assert(loadfile(DIR .. "/Needs.lua"))("IdiotProfessions", ns)
  local M, told = IdiotSuiteButton.materials, 0
  M.listeners[1] = function() told = told + 1 end
  SKILLS = { [999] = { name = "Weaving", rank = 280, maxRank = 300 } }
  Login(Bank, { [0] = {} })
  local u = M.For(50)
  check("needs: the route's linen, 2 for each of 20 bolts", u.mine == 40 and u.why == "leveling Weaving (40)", u.why)
  check("needs: nothing unsure, and tells", u.unsure == nil and told > 0, u.unsure)
  check("needs: work is spread over frames", clock > 0.02)
  check("needs: no material, nobody needs it", M.For(3) == nil)
  local sellers = ns.Sellers
  ns.Sellers = function(id) return id == 2 and { {} } or {} end
  check("needs: thread a vendor sells", M.For(2).vendor and M.For(2).mine == 20, tostring(M.For(2).vendor) .. " " .. M.For(2).mine)

  ns.Sellers = sellers
  SKILLS = {}
  Login(Mira, { [0] = { { 50, 60 } } })
  u = M.For(50)
  check("needs: another character's", u.mine == 0 and #u.others == 1 and u.others[1].name == "Pim Vale" and u.others[1].n == 40, #u.others)
  IdiotStashDB.chars["P-2"].mail = { [50] = 15 }
  check("needs: what's on its way counts", M.For(50).others[1].n == 25)
  IdiotStashDB.chars["P-2"].mail = { [50] = 40 }
  check("needs: enough set aside", #M.For(50).others == 0)
  IdiotStashDB.chars["P-2"].mail = nil
  table.insert(IdiotStashDB.plans, { guid = "P-1", recipe = 200, name = "Widget", want = 3, made = 1, mats = { { id = 50, need = 5 } } })
  u = M.For(50)
  check("needs: a plan of your own as well", u.mine == 10 and u.why == "the plan for Widget (10)" and u.others[1].n == 40, u.why)
  IdiotStashDB.plans = {}

  -- copper ore 2770 becomes copper bars 2840 at mining 1
  NAMES[2840] = "Copper Bar"
  IdiotStashDB.chars["P-2"].leveling[164] = { name = "Blacksmithing", rank = 20, needs = { [2840] = { 30, 25 } } }
  u = M.For(2840)
  check("needs: says from which skill", u.others[1].why == "leveling Blacksmithing (30, from skill 25)", u.others[1].why)
  check("needs: ore is no use without a miner", #M.For(2770).others == 0 and M.For(2770).mine == 0)
  IdiotStashDB.chars["P-1"].leveling[186] = { name = "Mining", rank = 5, needs = {} }
  u = M.For(2770)
  check("needs: ore, for the one who smelts", u.mine == 30 and u.why == "making Copper Bar for Pim Vale (30)", tostring(u.why) .. u.mine)

  IdiotStashDB.chars["P-9"] = { name = "New Vale", realm = "Testrealm", faction = "Alliance", bags = {} }
  check("needs: someone not seen yet", M.For(50).unsure:find("Log in once with New Vale", 1, true) ~= nil)
  IdiotStashDB.chars["P-9"] = nil
  IdiotStashDB.guide = false
  u = M.For(50)
  check("needs: guide off, can't say", u.unsure:find("is off", 1, true) ~= nil and #u.others == 0)
  IdiotStashDB.guide = nil

  -- never while fighting
  fighting, told = true, 0
  SKILLS = { [999] = { name = "Weaving", rank = 290, maxRank = 300 } }
  clock = clock + 100; ns.NotifySoon()
  for _ = 1, 20 do if #later > 0 then table.remove(later, 1)() end end
  check("needs: waits for the end of a fight", IdiotStashDB.chars["P-1"].leveling[999] == nil)
  fighting = false; Settle()
  check("needs: then catches up", IdiotStashDB.chars["P-1"].leveling[999].needs[50][1] == 20)

  -- colors of real recipes, against what the game shows
  for _, c in ipairs({ { 2660, 15, 35, 55 }, { 3337, 100, 112, 125 }, { 9918, 175, 180, 185 }, { 2737, 55, 75, 95 }, { 18417, 245, 260, 275 } }) do
    local r = ns.FindRecipe(c[1])
    check("data: colors of " .. c[1], r.yellow == c[2] and r.green == c[3] and r.gray == c[4], r.yellow .. " " .. r.green .. " " .. r.gray)
  end

  -- every real profession from the start
  local slow = 0
  debugprofilestop = function() return os.clock() * 1000 end
  for line in pairs(ns.SkillData) do
    if line ~= 999 and ns.HasRoute(line) then
      SKILLS = { [line] = { name = "Real " .. line, rank = 1, maxRank = 75 } }
      local t = os.clock(); clock = clock + 100; ns.NotifySoon(); Settle(); slow = math.max(slow, os.clock() - t)
      local l = IdiotStashDB.chars["P-1"].leveling[line]
      check("needs: real profession " .. line, l and next(l.needs) ~= nil)
    end
  end
  -- what any recipe further on takes is needed later, on the route or not, learned or not
  do
    local me = IdiotStashDB.chars["P-1"]
    for line in pairs(ns.SkillData) do
      if line ~= 999 then
        for _, rank in ipairs({ 1, 150 }) do
          me.leveling = { [line] = { name = "Real", rank = rank, needs = {} } }
          local lost
          for _, r in ipairs(ns.RecipesOf(line)) do
            if r.gray > rank then for _, m in ipairs(r.mats) do if not M.For(m.id).later then lost = r.id end end end
          end
          check("later: every material ahead of skill " .. rank .. ", profession " .. line, not lost, lost)
        end
      end
    end
    -- Goldthorn (3821) at Alchemy 1; Peacebloom (2447) is done with at 300
    me.leveling = { [171] = { name = "Alchemy", rank = 1, needs = {} } }
    local u = M.For(3821)
    check("later: a herb for recipes not learned yet", u.mine == 0 and u.later and u.later:find("^Alchemy: .+%(skill %d+%) and %d+ more"), u.later)
    me.leveling[171].rank = 300
    check("later: not when its recipes are all gray", M.For(2447).later == nil, M.For(2447).later)
    -- iron ore (2772) is only good to a smith with a miner
    me.leveling = { [164] = { name = "Blacksmithing", rank = 1, needs = {} } }
    check("later: ore without a miner", M.For(2772).later == nil, M.For(2772).later)
    IdiotStashDB.chars["P-2"].leveling = { [186] = { name = "Mining", rank = 300, needs = {} } }
    u = M.For(2772)
    check("later: ore, for the character who smelts", u.later == nil and u.laterOthers[1].name == "Pim Vale"
      and u.laterOthers[1].why:find("for Mira Vale", 1, true) ~= nil, u.laterOthers[1] and u.laterOthers[1].why)
  end

  -- who can still learn from a recipe (Books.lua)
  do
    assert(loadfile(DIR .. "/Books.lua"))("IdiotProfessions", ns)
    local learned = frames[#frames]
    local line, spell, item, skill
    for id in pairs(ns.RecipeData[197]) do
      local _, s, i = ns.RecipeFacts(id)
      if i and s > 100 and s < 250 and ns.SkillData[197][id] and (not spell or id < spell) then spell, item, skill = id, i, s end
    end
    local me, pim = IdiotStashDB.chars["P-1"], IdiotStashDB.chars["P-2"]
    local function Tailor(rank) return rank and { [197] = { name = "Tailoring", rank = rank, needs = {} } } or {} end
    local function Set(mine, his, known)
      SKILLS = mine and { [197] = { name = "Tailoring", rank = mine, maxRank = 300 } } or {}
      me.leveling, pim.leveling, me.known, pim.known, pim.bags = Tailor(mine), Tailor(his), nil, known and { [197] = known } or nil, {}
      return M.Book(item)
    end
    check("recipe: not for a material", M.Book(2447) == nil)
    u = Set(300, nil)
    check("recipe: you can learn it", u.mine == 1 and u.why == "Tailoring, now 300" and not u.others[1], u.why)
    u = Set(5, nil)
    check("recipe: also when your skill is too low", u.mine == 1 and u.why == ("Tailoring %d, now 5"):format(skill), u.why)
    u = Set(nil, 300, { [1] = true })
    check("recipe: another character", u.mine == 0 and u.others[1].name == "Pim Vale" and not u.unsure, u.unsure)
    u = Set(nil, 300, { [spell] = true })
    check("recipe: knows it already", not u.others[1] and not u.unsure and u.none == "Pim Vale knows it.", u.none)
    u = Set(nil, 300)
    check("recipe: window never opened there", not u.others[1] and u.unsure == "Open Tailoring on Pim Vale once to see if they know this.", u.unsure)
    u = Set(nil, 5)
    check("recipe: but with too little skill they can't know it", u.others[1] and not u.unsure)
    Set(nil, 300, { [1] = true }); pim.bags = { [item] = 1 }
    u = M.Book(item); check("recipe: has one already", not u.others[1] and u.none == "Pim Vale has one.", u.none)
    u = Set(nil, nil); check("recipe: nobody has the profession", u.mine == 0 and not u.unsure and u.none:find("None of your", 1, true) ~= nil)
    pim.leveling = nil; check("recipe: not seen yet", M.Book(item).unsure:find("Log in once with Pim Vale", 1, true) ~= nil)
    Set(300, nil)
    ITEM_SPELL_KNOWN = "Already known"
    C_TooltipInfo = { GetItemByID = function() return { lines = { { leftText = SECRET }, { leftText = "Already known" } } } end }
    u = M.Book(item); check("recipe: the game says you know it", u.mine == 0 and u.none == "Mira Vale knows it.", u.none)
    C_TooltipInfo = nil
    me.known = { [197] = {} }; learned:_OnEvent("NEW_RECIPE_LEARNED", spell)
    check("recipe: learned just now", M.Book(item).mine == 0)
    -- the book for the next tier of Cooking
    pim.leveling = { [185] = { name = "Cooking", rank = 130, needs = {} } }
    check("recipe: a cookbook for the next tier", M.Book(16072).others[1].name == "Pim Vale")
    pim.leveling[185].rank = 160; check("recipe: not when past it", not M.Book(16072).others[1])
    -- new in Forever: not in the list
    local instant = C_Item.GetItemInfoInstant
    C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 1, 9, id == 999001 and 2 or 0 end
    Set(300, 300, { [1] = true }); u = M.Book(999001)
    check("recipe: unlisted, yours if the game doesn't say known", u.mine == 1 and u.unsure:find("Open Tailoring on Pim", 1, true) ~= nil, u.unsure)
    check("recipe: a book that isn't for a profession", M.Book(999002) == nil)
    C_Item.GetItemInfoInstant = instant
  end
  print(("slowest route: %.0f ms in all"):format(slow * 1000))
end

io.write(fails == 0 and "ALL PASS\n" or (fails .. " FAILED\n"))
os.exit(fails == 0 and 0 or 1)
