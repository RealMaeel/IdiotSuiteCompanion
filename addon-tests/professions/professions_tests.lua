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
local function Settle() local n = 0; while #later > 0 do n = n + 1; assert(n < 200, "never settles"); table.remove(later, 1)() end end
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

local ns = {}
for _, file in ipairs({ "Core", "Vendors", "RecipeData", "Learn", "Path", "Recipe", "Mail", "Plan", "Leveling", "Window" }) do
  assert(loadfile(DIR .. "/" .. file .. ".lua"))("IdiotProfessions", ns)
end
local ev = frames[1]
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
  for _, r in ipairs(ns.win.rows) do if r:IsShown() then t[#t + 1] = r.name:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " = " .. r.who:GetText() end end
  return table.concat(t, "; ")
end
check("search", Rows() == "Silk Cloth  x26 = You 2, Pim Vale 24", Rows())
SlashCmdList.IDIOTSTASH("nothing like it")
check("search without results", Rows() == "" and ns.win.status:GetText() == "0 items")
SlashCmdList.IDIOTSTASH("rare")
check("found in another bank", Rows() == "Rare Dust  x5 = Pim Vale 5", Rows())
check("says whose bank is missing", ns.CharacterText():find("Mira Vale|cff9a9a9a (bank not seen yet)", 1, true) ~= nil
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
local tiers = Plain(ns.TierText())
check("tier: what the next one needs and the handiest trainer", tiers == "Tailoring 49 / 75  next: Journeyman (up to 150): "
  .. "skill 50, level 10, costs 0g 5s 0c\n    Trainer: Uma, Stormwind City (43, 73) +1 more", tiers)
check("tier: not in the panel before your skill allows it", not LearnText(false):find("Next tier"))
SKILLS[197].rank = 50
check("tier: in the panel once it does", LearnText(true):find("^Next tier\nJourneyman") ~= nil, LearnText(true))
check("tier: your level still counts", not ns.TierText():find("you can learn"))
UnitLevel = function() return 10 end
check("tier: ready", ns.TierText():find("you can learn") ~= nil)
SKILLS[197] = { name = "Tailoring", rank = 260, maxRank = 300 }
SKILLS[185] = { name = "Cooking", rank = 130, maxRank = 150 }
tiers = Plain(ns.TierText())
check("tier: highest, and a book for cooking", tiers:find("Tailoring 260 / 300  highest tier", 1, true) ~= nil
  and tiers:find("Expert (up to 225): skill 125\n    From a book a vendor sells", 1, true) ~= nil, tiers)
form:Init({ recipeID = SPELL, learned = false })
check("panel: shows how to learn a recipe without materials", ns.panel:IsShown() and PanelText():find("Learn it", 1, true) ~= nil)

-- cheapest next: 1 silk 100c, 2 thread 10c at a vendor, 50 linen, 51 bolt (made from 2 linen, or 90c)
NAMES[50], NAMES[51], NAMES[60], NAMES[61], NAMES[62] = "Linen", "Bolt", "Shirt", "Robe", "Cape"
local AH, VENDOR = { [1] = 100, [50] = 30, [51] = 90, [PATTERN] = 5000 }, { [2] = 10 }
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AH[id] end,
  GetVendorPriceByItemID = function(_, id) return VENDOR[id] end } } }
local function Recipe(id, name, item, difficulty, learned, ...)
  RECIPES[id] = { outputItemID = item, quantityMin = 1, reagentSlotSchematics = { ... } }
  return { recipeID = id, name = name, relativeDifficulty = difficulty, learned = learned }
end
local BOOK = {
  [201] = Recipe(201, "Bolt", 51, 3, true, Slot(50, 2)),
  [202] = Recipe(202, "Shirt", 60, 0, true, Slot(51, 1), Slot(2, 1)),
  [203] = Recipe(203, "Robe", 61, 1, true, Slot(1, 1)),
  [204] = Recipe(204, "Cape", 62, 0, true, Slot(77, 1)),
  [SPELL] = Recipe(SPELL, "Fancy", 63, 0, false, Slot(2, 1)),
}
C_TradeSkillUI.GetAllRecipeIDs = function() return { 201, 202, 203, 204, SPELL } end
C_TradeSkillUI.GetRecipeInfo = function(id) return BOOK[id] end
local cooling
C_TradeSkillUI.GetRecipeCooldown = function(id) return id == cooling and 60 or nil, false end
C_TradeSkillUI.GetBaseProfessionInfo = function() return { professionID = 197 } end
SKILLS = { [197] = { name = "Tailoring", rank = 100, maxRank = 150 } }
local function Path()
  local t = {}
  for _, r in ipairs(ns.PathRows(202)) do t[#t + 1] = Plain(r.text) end
  return table.concat(t, "\n")
end
pim.bags, pim.bank, BAGS = {}, nil, { [0] = {} }
got = Path()
-- shirt: 10 bolts made from 20 linen (600, not 900) + 100 thread; robe: 14 crafts at 100
check("path: cheapest first, making a part when that's cheaper", got:find("1. Shirt  0g 7s 0c\nabout 10 crafts\nGet: 10 Fine Thread, 20 Linen\n2. Robe  0g 14s 0c\nabout 14 crafts", 1, true) ~= nil, got)
check("path: no price comes last, gray recipes not at all", got:find("3. Cape  price not known", 1, true) ~= nil and not got:find("Bolt"))
check("path: a recipe above your skill is left out", not got:find("Fancy"))
pim.bags = { [1] = 10 }
BAGS[0] = { { 1, 4 } }
got = Path()
check("path: what you own changes the order", got:find("1. Robe  free\nabout 14 crafts\nPim Vale has: 10 Silk Cloth\n2. Shirt", 1, true) ~= nil, got)
pim.bags = { [1] = 7 }
got = Path()
check("path: part owned, the rest bought", got:find("1. Robe  0g 3s 0c\nabout 14 crafts\nPim Vale has: 7 Silk Cloth\nGet: 3 Silk Cloth", 1, true) ~= nil, got)
cooling = 203
check("path: not while it's on cooldown", not Path():find("Robe"))
cooling = nil
SKILLS[197] = { name = "Tailoring", rank = 236, maxRank = 300 }
got = Path()
check("path: a recipe worth buying counts its price", got:find("Fancy  0g 51s 0c\nabout 10 crafts\nLearn first: buy the recipe, 0g 50s 0c", 1, true) ~= nil, got)
pim.bags[PATTERN] = 1
check("path: or free when you have it", Path():find("1. Fancy  0g 1s 0c", 1, true) ~= nil, Path())
SKILLS[197] = { name = "Tailoring", rank = 150, maxRank = 150 }
got = Path()
check("path: at the cap it's the next tier", got:find("^Next tier\nExpert") ~= nil and not got:find("crafts"), got)
SKILLS[197] = { name = "Tailoring", rank = 300, maxRank = 300 }
check("path: done", Path():find("Nothing left to level", 1, true) ~= nil)
SKILLS[197] = { name = "Tailoring", rank = 100, maxRank = 150 }
form:Init({ recipeID = 202, learned = true })
ns.panel.swap:_OnClick()
check("path: in the panel", ns.panel:IsShown() and PanelText():find("^Tailoring 100 to 110") ~= nil and not ns.panel.more:IsShown(), PanelText())
ns.panel.swap:_OnClick()
check("path: and back", PanelText():find("^Bolt  0 / 1") ~= nil and ns.panel.more:IsShown(), PanelText())
Auctionator = nil
check("path: works without prices", Path():find("Prices need the Auctionator addon", 1, true) ~= nil)
SKILLS, pim.bags, pim.bank, BAGS = {}, { [1] = 15 }, { [1] = 9, [4] = 5 }, { [0] = { { 1, 2 }, { 2, 5 } } }

-- for leveling: ItemTree's route against what the others hold
local function Hint() return ns.win.hint:GetText() end
SlashCmdList.IDIOTSTASH("level")
check("leveling: says it needs ItemTree", Rows() == "" and Hint():find("ItemTree addon") ~= nil, Hint())
local ready, tab, changed, held = false, false, nil, { [1] = 7 }
local ROUTE = { [1] = { needed = true, need = 40, profession = "Tailoring" }, [4] = { needed = true, profession = "Enchanting" } }
ItemTreeAPI = {
  version = 1, IsReady = function() return ready end, RequestData = function() return ready end,
  RegisterReadyCallback = function() return true end, RegisterChangeCallback = function(fn) changed = fn; return true end,
  GetHeldCounts = function(id) return held[id] or 0, 0, 0 end,
  GetItemFacts = function(id) return { route = tab and (ROUTE[id] or { needed = false }) or nil } end,
}
ns.RefreshWindow()
check("leveling: waits for ItemTree's data", Hint():find("still loading") ~= nil, Hint())
ready = true
changed(); Settle()
check("leveling: says the tab is off", Hint():find("Professions tab") ~= nil, Hint())
tab = true
changed(); Settle()
check("leveling: what you're short of, and who has it",
  Rows() == "Rare Dust  x5 = Pim Vale 5; Silk Cloth  x24 = |cffffb040need 33:|r Pim Vale 24" and Hint() == "", Rows())
check("leveling: why, in the tooltip", ns.win.rows[2].why == "Tailoring: 33 more to get for your leveling route", ns.win.rows[2].why)
held[1] = 40
ns.RefreshWindow()
check("leveling: what you have enough of is left out", Rows() == "Rare Dust  x5 = Pim Vale 5", Rows())
ROUTE[4] = nil
ns.RefreshWindow()
check("leveling: nothing to send", Rows() == "" and Hint():find("nothing your leveling route") ~= nil, Hint())
ns.win.level:_OnClick()
check("leveling: back to everything", Rows():find("Silk Cloth  x26 = You 2, Pim Vale 24", 1, true) ~= nil
  and Hint() == "" and ns.win.rows[1].why == nil, Rows())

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

io.write(fails == 0 and "ALL PASS\n" or (fails .. " FAILED\n"))
os.exit(fails == 0 and 0 or 1)
