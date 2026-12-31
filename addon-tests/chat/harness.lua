-- WoW API mock to run Idiot Filter outside the game (Lua 5.3 via texlua)
local DIR = arg[1]
clock = 1000
GetTime = function() return clock end
wall = 1766000000
time = function() return wall end
date = os.date
format = string.format
tinsert = table.insert
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
issecretvalue = function(v) return v == "SECRET" end
UnitGUID = function() return "Player-1-ME" end
hooksecurefunc = function() end
GetChannelList = function() return 1, "General - Stormwind City", false, 2, "Trade - City", false end
IsShiftKeyDown = function() return false end
CHATLOG = false
LoggingChat = function(v) if v ~= nil then CHATLOG = v end return CHATLOG end
SlashCmdList, UISpecialFrames, StaticPopupDialogs = {}, {}, {}
StaticPopup_Show = function(name, a, b, data) LAST_POPUP = { name, a, b, data } end
C_Timer = { After = function() end }
math.random = (function() local r = 0 return function() r = (r + 0.37) % 1 return r end end)()
printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }

-- generic UI object: unknown methods are no-ops returning another object
ROWS_BUILT = 0
local methods
function Magic()
  return setmetatable({ _shown = false, _text = "" }, { __index = function(t, k)
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:find("^%u") then return function() return Magic() end end
    return nil -- plain fields are nil, like on real frames
  end })
end
methods = {
  Show = function(s) s._shown = true end, Hide = function(s) s._shown = false end,
  SetShown = function(s, v) s._shown = v and true or false end, IsShown = function(s) return s._shown end,
  SetText = function(s, t) s._text = t end, GetText = function(s) return s._text or "" end,
  SetScript = function(s, k, f) s["_" .. k] = f end, GetScript = function(s, k) return s["_" .. k] end,
  GetChecked = function() return true end,
  GetFrameLevel = function() return 1 end, GetValue = function() return 0 end,
  GetWidth = function() return 100 end, GetHeight = function() return 100 end, GetStringWidth = function() return 50 end,
  GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end,
  SetElementInitializer = function(s, tmpl, init) s._init = init end,
  SetDataProvider = function(s, dp)
    s._data = dp.list
    for _, d in ipairs(dp.list) do local row = Magic(); s._view._init(row, d); ROWS_BUILT = ROWS_BUILT + 1 end
  end,
  CreateButton = function(s, text, fn) local b = Magic(); b._label = text; b._fn = fn; s._items = s._items or {}; s._items[#s._items + 1] = b; return b end,
  SetEnabled = function(s, v) s._enabled = v end,
}
MAGIC_METHODS = methods -- tests can add recorders (SetSize...)
ScrollUtil = { InitScrollBoxListWithScrollBar = function(box, bar, view) box._view = view end }
CreateScrollBoxListLinearView = function() return Magic() end
CreateDataProvider = function(list) return { list = list } end
GameTooltip, UIParent, ChatFrame1Tab = Magic(), Magic(), Magic()
MinimalSliderWithSteppersMixin = { Label = { Right = 1 }, Event = { OnValueChanged = 1 } }
CreateMinimalSliderFormatter = function() return function() end end
PROXIES = {}
Settings = {
  VarType = { Boolean = "boolean", Number = "number" },
  RegisterVerticalLayoutCategory = function() return Magic(), Magic() end,
  RegisterProxySetting = function(cat, var, vt, name, def, get, set) PROXIES[var] = { get = get, set = set, def = def }; return {} end,
  CreateCheckbox = function() end, CreateSlider = function() end,
  CreateSliderOptions = function() return Magic() end,
  RegisterAddOnCategory = function() end, OpenToCategory = function() end,
}
CreateSettingsListSectionHeaderInitializer = function() return {} end
CreateSettingsButtonInitializer = function(name, text, fn) BUTTONS = BUTTONS or {}; BUTTONS[name] = fn; return {} end
MENUS = {}
Menu = { ModifyMenu = function(tag, fn) MENUS[tag] = fn end }
MenuUtil = { CreateContextMenu = function(owner, gen) local root = Magic(); gen(owner, root); LAST_MENU = root end }

frames = {}
CreateFrame = function(ftype, name, parent, template)
  local f = Magic()
  f.RegisterEvent = function() end
  if name then _G[name] = f end
  frames[#frames + 1] = f
  return f
end
FILTER, FILTERS, CHAINS = nil, {}, {}
ChatFrame_AddMessageEventFilter = function(ev, fn)
  if not FILTERS[ev] then FILTERS[ev] = fn end         -- first registered (Idiot Filter)
  if ev == "CHAT_MSG_CHANNEL" and not FILTER then FILTER = fn end
  CHAINS[ev] = CHAINS[ev] or {}
  table.insert(CHAINS[ev], fn)
end
-- run the whole filter chain like Blizzard's chat frame: returns hidden, finalMessage
function RunChain(ev, msg, author, ...)
  local args = { msg, author, ... }
  for _, fn in ipairs(CHAINS[ev] or {}) do
    local res = { fn(nil, ev, table.unpack(args)) }
    if res[1] then return true, nil end
    if res[2] ~= nil then for i = 2, #res do args[i - 1] = res[i] end end
  end
  return false, args[1]
end
-- the sender name as chat shows it, after the addons' name filters
SENDER_FILTERS = {}
ChatFrameUtil = { AddSenderNameFilter = function(fn) SENDER_FILTERS[#SENDER_FILTERS + 1] = fn end }
function ShownName(ev, msg, author, shown)
  shown = shown or author
  for _, fn in ipairs(SENDER_FILTERS) do shown = fn(ev, shown, msg, author) or shown end
  return shown
end
RegionalUniqueNamesEnabled = function() return true end -- Forever: first and last name, no realm
-- extra APIs used by Idiot Filter Notes
UNITS = {}   -- unit -> {name, surname}
UnitIsPlayer = function(u) return UNITS[u] ~= nil end
UnitExists = function(u) return UNITS[u] ~= nil end
UnitName = function(u)
  if u == nil or u == "player" then return "Testy", "Tester" end
  local x = UNITS[u]; if x then return x[1], x[2] end
end
IsInRaid = function() return false end
IsInGroup = function() return next(UNITS) ~= nil end
GetNumGroupMembers = function() return 0 end
ALERTS = {}
RaidNotice_AddMessage = function(frame, text) ALERTS[#ALERTS + 1] = text end
RaidWarningFrame, ChatTypeInfo = {}, { RAID_WARNING = {} }
PlaySound, SOUNDKIT = function() SOUNDS = (SOUNDS or 0) + 1 end, { RAID_WARNING = 8959 }
TOOLTIP_CALLS = {}
Enum = { TooltipDataType = { Unit = 2 } }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) TOOLTIP_CALLS[#TOOLTIP_CALLS + 1] = fn end }
PLATES = {}  -- unit -> plate frame
C_NamePlate = {
  GetNamePlateForUnit = function(u) return PLATES[u] end,
  GetNamePlates = function() local l = {} for _, p in pairs(PLATES) do l[#l + 1] = p end return l end,
}
APPLICANTS = {}
C_LFGList = {
  GetApplicants = function() local ids = {} for id in pairs(APPLICANTS) do ids[#ids + 1] = id end return ids end,
  GetApplicantInfo = function(id) return { numMembers = #APPLICANTS[id] } end,
  GetApplicantMemberInfo = function(id, i) return APPLICANTS[id][i] end,
}

dofile("addon-shared/IdiotSuiteStyle.lua")
FILES = { "LearnedModel.lua", "Core.lua", "Senses.lua", "Model.lua", "Seed.lua", "Signals.lua", "Topics.lua", "UI.lua", "Settings.lua" }
function LoadAddon(login)
  ns = {}
  local n0 = #frames
  for _, f in ipairs(FILES) do assert(loadfile(DIR .. "/" .. f))("IdiotChat", { Filter = ns }) end
  for i = n0 + 1, #frames do
    local fr = frames[i]
    if fr._OnEvent then
      fr._OnEvent(fr, "ADDON_LOADED", "IdiotChat")
      if login ~= false then fr._OnEvent(fr, "PLAYER_LOGIN") end
      EVENT_FRAME = fr
    end
  end
end
LoadAddon()

local line = 0
function say(author, msg, ch, opts)
  opts = opts or {}
  clock = clock + (opts.dt or 5); wall = wall + (opts.dt or 5)
  line = line + 1
  local base = ch == "trade" and "Trade - City" or "General - Stormwind City"
  local id = opts.line or line
  local a, b, c = FILTER(nil, "CHAT_MSG_CHANNEL", msg, author, "Common", "1. " .. base, "", "", 1, 1, base, 7, id, opts.guid or ("G-" .. author))
  return a, b, ns.byLine[id]
end
function advance(sec) clock = clock + sec; wall = wall + sec end
