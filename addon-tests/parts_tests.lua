-- The page Options > AddOns > Idiot Suite: every part has a switch, the menu follows it, and off really is off.
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end
local Magic
function Magic()
  return setmetatable({}, { __index = function(_, k)
    return function() return k:find("^Create") and Magic() or 1 end
  end })
end

local proxies, order, headers, menu, said, opened = {}, {}, {}, {}, {}, nil
local onEvent
CreateFrame = function() local f = Magic(); f.SetScript = function(_, k, fn) if k == "OnEvent" then onEvent = fn end end; return f end
UIParent, Minimap, GameTooltip = Magic(), Magic(), Magic()
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) said[#said + 1] = t end }
SlashCmdList = {}
C_AddOns = { IsAddOnLoaded = function() return true end }
CreateSettingsListSectionHeaderInitializer = function(t) headers[#headers + 1] = t; return {} end
Settings = {
  RegisterVerticalLayoutCategory = function(name) return { ID = name }, Magic() end,
  RegisterProxySetting = function(_, var, _, name, def, get, set)
    proxies[var] = { get = get, set = set, name = name }; order[#order + 1] = var; get(); return {}
  end,
  CreateCheckbox = function(_, _, tip) assert(type(tip) == "string") end,
  RegisterAddOnCategory = function() end, OpenToCategory = function(id) opened = id end,
}
local function Root()
  local r = { list = {} }
  function r:CreateTitle() end
  function r:CreateDivider() end
  function r:CreateButton(t, fn) local b = Root(); b.text, b.fn = t, fn; self.list[#self.list + 1] = b; return b end
  return r
end
MenuUtil = { CreateContextMenu = function(_, fn) menu = Root(); fn(nil, menu) end }
local function InMenu(text)
  local function look(r) for _, b in ipairs(r.list) do if b.text == text or look(b) then return true end end return false end
  return look(menu)
end

-- the state each part keeps its switch in, and what they call
local refreshed = 0
local function Refresh() refreshed = refreshed + 1 end
local filterOn, notesOn, shopOn, planOn, tipsOn = true, true, true, true, true
local chat = { Filter = { IsOff = function() return not filterOn end, TurnOn = function(v) filterOn = v end },
               Notes = { IsOff = function() return not notesOn end, UI = { TurnOn = function(v) notesOn = v end } } }
local combat = { Range = { modules = { range = { Refresh = Refresh }, reminders = { Refresh = Refresh }, control = { Refresh = Refresh } } },
                 MobStats = { db = { settings = { enabled = true } }, Display = { Update = Refresh } } }
IdiotCheckGearDB, IdiotPrepDB, IdiotStashDB = {}, {}, { tooltip = true, vendors = true, panel = true }
local suites = { IdiotChat = chat, IdiotCombat = combat, IdiotGear = { CraftedChanged = Refresh, Bags = { IsOn = function() return tipsOn end, TurnOn = function(v) tipsOn = v end } },
  IdiotLeveling = { Plates = { Refresh = Refresh }, TurnOnShopping = function(v) IdiotPrepDB.shopping = v end,
                    TurnOnGuide = function(v) IdiotPrepDB.guide = v end },
  IdiotProfessions = { NotifySoon = Refresh, TurnOnPlan = function(v) IdiotStashDB.shopPlan = v end } }
for _, a in ipairs({ "IdiotProfessions", "IdiotChat", "IdiotCombat", "IdiotGear", "IdiotLeveling" }) do
  assert(loadfile("addons/" .. a .. "/IdiotSuiteButton.lua"))(a, suites[a])
  assert(loadfile("addons/" .. a .. "/Parts.lua"))(a, suites[a])
end
for _, e in ipairs(IdiotSuiteButton.ENTRIES) do for _, i in ipairs(e.items) do SlashCmdList[i[2]] = function() end end end

-- the page is made while Range Bars has no saved data yet: that mustn't break it
onEvent()
combat.Range.db = { range = { enabled = true }, reminders = { enabled = true }, control = { enabled = true } }
IdiotPrepDB.marks = { questIcons = true }
check("one page, addons in the menu's order", table.concat(headers, ",") ==
  "Idiot Chat,Idiot Combat,Idiot Gear,Idiot Leveling,Idiot Professions", table.concat(headers, ","))
local many = {}
for _, p in ipairs(IdiotSuiteButton.parts) do many[p.addon] = (many[p.addon] or 0) + 1 end
for a, n in pairs(many) do check(a .. ": a few plain switches, not a wall of them", n >= 2 and n <= 4, n) end
for _, var in ipairs(order) do
  local p = proxies[var]
  local was = p.get()
  p.set(false); local off = p.get()
  p.set(true)
  check(p.name .. ": on at first, and off and on again", was == true and off == false and p.get() == true)
end

IdiotSuiteButton.OpenMenu()
check("menu: everything while on", InMenu("Player notes") and InMenu("Shopping plan") and InMenu("Turn parts on or off"))
proxies.IDIOTSUITE_IDIOTCHAT_NOTES.set(false); proxies.IDIOTSUITE_IDIOTCHAT_FILTER.set(false)
proxies.IDIOTSUITE_IDIOTPROFESSIONS_PLAN.set(false)
IdiotSuiteButton.OpenMenu()
check("menu: without the parts that are off", not InMenu("Player notes") and not InMenu("Shopping plan") and InMenu("Open window"))
check("menu: and no empty addon", not InMenu("Idiot Chat"))
SlashCmdList.IDIOTSUITE("options")
check("/isuite options opens the page", opened == "Idiot Suite")
IdiotSuiteButton.SayOff("Player notes")
check("a command says how to turn it on", said[#said]:find("Player notes is turned off", 1, true) and said[#said]:find("/isuite options", 1, true))
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
