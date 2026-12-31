-- Idiot Stash: run outside the game with made-up characters, bags and vendors (texlua / Lua 5.3)
local DIR = "addons/IdiotStash"
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end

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
hooksecurefunc = function(t, k, f) local old = t[k]; t[k] = function(...) old(...); f(...) end end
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
  for b = from, to do for _, it in ipairs(BAGS[b] or {}) do if it[1] == id then n = n + it[2] end end end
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

local ns = {}
for _, file in ipairs({ "Core", "Vendors", "Recipe", "Leveling", "Window" }) do
  assert(loadfile(DIR .. "/" .. file .. ".lua"))("IdiotStash", ns)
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

Fire("ADDON_LOADED", "IdiotStash")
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
SlashCmdList.IDIOTSTASH("forget Pim Vale"); Settle()
check("forget a character", IdiotStashDB.chars["P-2"] == nil and #ns.Others(1) == 0)
SlashCmdList.IDIOTSTASH("forget Mira Vale")
check("never the one you're on", IdiotStashDB.chars["P-1"] ~= nil)

io.write(fails == 0 and "ALL PASS\n" or (fails .. " FAILED\n"))
os.exit(fails == 0 and 0 or 1)
