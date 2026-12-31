-- Idiot Chat - Player Notes: player notes and your own categories.
-- Your own entries and entries imported from other people's lists are kept apart.
-- Imported entries only mark and warn; they never hide anyone by themselves.
local ADDON, suite = ...
suite.Notes = suite.Notes or {}   -- each part of this addon has a table of its own
local ns = suite.Notes
_G.IdiotFilterNotesNS = ns

---------------------------------------------------------------- icons and kinds
ns.ICONS = {
  { id = "check", tex = "Interface\\RaidFrame\\ReadyCheck-Ready", label = "Check" },
  { id = "x", tex = "Interface\\RaidFrame\\ReadyCheck-NotReady", label = "X" },
  { id = "question", tex = "Interface\\RaidFrame\\ReadyCheck-Waiting", label = "Question" },
  { id = "star", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", label = "Star" },
  { id = "circle", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_2", label = "Circle" },
  { id = "diamond", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3", label = "Diamond" },
  { id = "triangle", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_4", label = "Triangle" },
  { id = "moon", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_5", label = "Moon" },
  { id = "square", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_6", label = "Square" },
  { id = "cross", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7", label = "Cross" },
  { id = "skull", tex = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", label = "Skull" },
}
ns.ICON_BY_ID = {}
for i, ic in ipairs(ns.ICONS) do ic.index = i; ns.ICON_BY_ID[ic.id] = ic end

ns.KINDS = {
  good = { label = "Good", color = "4dff88", order = 3 },
  caution = { label = "Caution", color = "ffb300", order = 2 },
  bad = { label = "Bad", color = "ff4d4d", order = 1 },
  neutral = { label = "Neutral", color = "cccccc", order = 4 },
}
ns.KIND_ORDER = { "good", "caution", "bad", "neutral" }
ns.MAX_CATEGORIES = 12

-- starter categories; you can rename them, change icons, and add your own.
-- avoid / caution / trusted are kept (they're the fallbacks when a category is deleted).
local DEFAULT_CATEGORIES = {
  avoid = { name = "Avoid", icon = "x", kind = "bad", hide = true, alert = true, order = 1, core = true },
  spammer = { name = "Spammer", icon = "square", kind = "bad", hide = true, alert = false, order = 2 },
  caution = { name = "Caution", icon = "question", kind = "caution", hide = false, alert = true, order = 3, core = true },
  trusted = { name = "Trusted", icon = "check", kind = "good", hide = false, alert = false, order = 4, core = true },
  friend = { name = "Friend", icon = "star", kind = "good", hide = false, alert = false, order = 5 },
}
local FALLBACK = { bad = "avoid", caution = "caution", good = "trusted", neutral = "caution" }

local DEFAULTS = {
  tooltip = true,      -- show category and note in player tooltips
  chatTag = true,      -- icon next to tagged players' names in chat
  chatName = false,    -- also show the category name after the icon
  nameplate = true,    -- icon above tagged players' nameplates
  plateBig = true,     -- a big mark (34) rather than a small icon (22)
  plateGlow = true,    -- pulsing glow behind marks for players in "bad" categories
  plateLabel = false,  -- category name under the mark
  groupAlert = true,   -- warn when a player in a "warn" category joins your group or applies
  alertSound = true,
}

function ns.Print(text)
  DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffIdiot Chat:|r " .. tostring(text))
end

local function isSecret(v) return issecretvalue and v ~= nil and issecretvalue(v) end
ns.IsSecret = isSecret

---------------------------------------------------------------- names
-- Same rule as the filter: lowercase, spaces/dashes collapsed, so "Bob Stone",
-- "bob-stone" and "BOB STONE" are one player.
function ns.Key(name)
  if type(name) ~= "string" or name == "" or isSecret(name) then return nil end
  local k = name:lower():gsub("[%s%-]+", " ")
  k = k:gsub("^ ", ""):gsub(" $", "")
  if k == "" then return nil end
  return k
end

-- Forever gives the surname where other clients give the realm. A hidden (secret) surname means we don't
-- know who this is: never fall back to the first name alone, many players share it.
function ns.JoinName(first, second)
  if isSecret(first) or isSecret(second) then return nil end
  if type(first) ~= "string" or first == "" then return nil end
  if type(second) == "string" and second ~= "" and not first:find("[%s%-]") then
    return first .. " " .. second
  end
  return first
end

function ns.UnitFullName(unit)
  if not unit or not UnitIsPlayer or not UnitIsPlayer(unit) then return nil end
  local ok, a, b = pcall(UnitName, unit)
  if not ok then return nil end
  return ns.JoinName(a, b)
end

-- true for "Bob" on Forever, where players are told apart by first and last name
function ns.FirstNameOnly(name)
  local key = ns.Key(name)
  if not key or key:find(" ", 1, true) or not RegionalUniqueNamesEnabled then return false end
  return RegionalUniqueNamesEnabled() and true or false
end

---------------------------------------------------------------- categories
function ns.Cat(id) return id and ns.db and ns.db.categories[id] or nil end

function ns.SortedCats()
  local list = {}
  for id, c in pairs(ns.db.categories) do list[#list + 1] = { id = id, c = c } end
  table.sort(list, function(a, b)
    if (a.c.order or 99) ~= (b.c.order or 99) then return (a.c.order or 99) < (b.c.order or 99) end
    return a.c.name:lower() < b.c.name:lower()
  end)
  return list
end

function ns.CountCats()
  local n = 0
  for _ in pairs(ns.db.categories) do n = n + 1 end
  return n
end

-- find a category by id or by (case-insensitive) name
function ns.FindCat(word)
  if type(word) ~= "string" then return nil end
  local w = word:lower()
  if ns.db.categories[w] then return w end
  for id, c in pairs(ns.db.categories) do
    if c.name:lower() == w then return id end
  end
end

function ns.AddCategory(name, kind, icon)
  name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" or ns.CountCats() >= ns.MAX_CATEGORIES then return nil end
  if ns.FindCat(name) then return nil end
  local id = name:lower():gsub("[^%w]", "")
  if id == "" then id = "cat" end
  local base, n = id, 1
  while ns.db.categories[id] do n = n + 1; id = base .. n end
  kind = ns.KINDS[kind] and kind or "bad"
  local maxOrder = 0
  for _, c in pairs(ns.db.categories) do maxOrder = math.max(maxOrder, c.order or 0) end
  ns.db.categories[id] = {
    name = name, icon = ns.ICON_BY_ID[icon or ""] and icon or (kind == "good" and "check" or kind == "caution" and "question" or "x"),
    kind = kind, hide = kind == "bad", alert = kind ~= "good", order = maxOrder + 1,
  }
  ns.Changed()
  return id
end

-- entries in a deleted category move to the starter category of the same type
function ns.DeleteCategory(id)
  local c = ns.db.categories[id]
  if not c or c.core then return false end
  local to = FALLBACK[c.kind] or "avoid"
  ns.db.categories[id] = nil
  for _, e in pairs(ns.db.players) do if e.tag == id then e.tag = to end end
  for _, list in pairs(ns.db.imported) do
    for _, e in pairs(list.entries or {}) do if e.tag == id then e.tag = to end end
  end
  ns.Changed()
  return true, to
end

function ns.IconString(iconId, size)
  local ic = ns.ICON_BY_ID[iconId or ""] or ns.ICON_BY_ID.question
  return format("|T%s:%d|t", ic.tex, size or 0)
end

-- icon + colored category name (+ * when it came from someone else's list)
function ns.TagText(tag, imported, size)
  local c = ns.Cat(tag)
  if not c then return "" end
  local k = ns.KINDS[c.kind] or ns.KINDS.neutral
  return format("%s |cff%s%s%s|r", ns.IconString(c.icon, size or 14), k.color, c.name, imported and "*" or "")
end

-- what goes next to the name in chat
function ns.ChatBadge(tag, imported)
  local c = ns.Cat(tag)
  if not c then return nil end
  local icon = ns.IconString(c.icon, 0)
  if ns.db.settings.chatName then
    local k = ns.KINDS[c.kind] or ns.KINDS.neutral
    return format("%s|cff%s%s%s|r", icon, k.color, c.name, imported and "*" or "")
  end
  return icon .. (imported and "|cff999999*|r" or "")
end

---------------------------------------------------------------- entries
function ns.SetEntry(name, tag, note)
  local key = ns.Key(name)
  if not key or not ns.Cat(tag) then return nil end
  local p = ns.db.players
  local e = p[key]
  local now = time()
  if e then
    e.tag, e.note, e.updated = tag, note or e.note or "", now
    if name ~= key then e.name = name end
  else
    e = { name = name, tag = tag, note = note or "", added = now, updated = now }
    p[key] = e
  end
  ns.Changed()
  return e
end

function ns.RemoveEntry(key)
  ns.db.players[key] = nil
  ns.Changed()
end

-- Notes saved before 1.3.0 may hold only a first name. They could belong to any player with that name, so
-- they never match by themselves: you pick the player. Returns that old note for "Bob Stone", if there is one.
function ns.OldFirstNameEntry(name)
  local first = (ns.Key(name) or ""):match("^(%S+) ")
  local e = first and ns.db.players[first]
  if e and ns.FirstNameOnly(first) then return e, first end
end

-- gives a note its new name; refuses when the new name already has a note
function ns.RenameEntry(key, name)
  local p, to = ns.db.players, ns.Key(name)
  local e = p[key]
  if not e or not to or (to ~= key and p[to]) then return false end
  p[key] = nil
  e.name = name
  p[to] = e
  ns.Changed()
  return true
end

-- your entry first; otherwise the most recent imported one. Returns entry, sourceName (nil = yours)
function ns.Lookup(nameOrKey)
  local key = ns.Key(nameOrKey)
  if not key or not ns.db then return nil end
  local own = ns.db.players[key]
  if own then return own, nil end
  local best, bestSrc, bestAt
  for src, list in pairs(ns.db.imported) do
    local e = list.entries and list.entries[key]
    if e and (not best or (list.at or 0) > bestAt) then
      best, bestSrc, bestAt = e, src, list.at or 0
    end
  end
  return best, bestSrc
end

local listeners = {}
function ns.OnChange(fn) listeners[#listeners + 1] = fn end
function ns.Changed()
  for _, fn in ipairs(listeners) do pcall(fn) end
end

---------------------------------------------------------------- public API (used by the filter)
-- Only YOUR entries affect filtering. Imported entries never hide anyone.
function ns.IsOff() return ns.db.parts ~= nil and ns.db.parts.notes == false end

_G.IdiotFilterNotes = {
  -- "white" (good category: never filter), "hide" (bad category with Hide in chat on), or nil
  GetFilterAction = function(nameOrKey)
    local key = ns.Key(nameOrKey)
    local e = key and ns.db and not ns.IsOff() and ns.db.players[key]
    local c = e and ns.Cat(e.tag)
    if not c then return nil end
    if c.kind == "good" then return "white" end
    if c.kind == "bad" and c.hide then return "hide" end
    return nil
  end,
  GetOwnTag = function(nameOrKey)
    local key = ns.Key(nameOrKey)
    local e = key and ns.db and ns.db.players[key]
    return e and e.tag or nil
  end,
  Lookup = function(nameOrKey) if ns.db then return ns.Lookup(nameOrKey) end end,
  SetEntry = function(name, tag, note) if ns.db then return ns.SetEntry(name, tag, note) end end,
}

---------------------------------------------------------------- your other computers
-- Synced.lua lists what you changed on your other computers: "was this, make it that". An entry whose "was"
-- doesn't fit any more is skipped (you changed it here meanwhile), and each list is taken over only once.
local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

function ns.ApplySynced(db)
  local S = IdiotFilterNotes_Synced
  if type(S) ~= "table" or type(S.changes) ~= "table" or S.stamp == db.synced then return end
  if S.born and S.born ~= db.born then return end -- meant for another account on this computer
  db.synced = S.stamp
  local tables = { player = db.players, cat = db.categories, list = db.imported, set = db.settings }
  for _, c in ipairs(S.changes) do
    local t = tables[c.kind]
    if t and same(t[c.key], c.was) then t[c.key] = c.now end
  end
end

---------------------------------------------------------------- saved data
local function Init()
  IdiotFilterNotesDB = IdiotFilterNotesDB or {}
  local db = IdiotFilterNotesDB
  db.players = db.players or {}
  db.imported = db.imported or {}
  db.settings = db.settings or {}
  for k, v in pairs(DEFAULTS) do
    if db.settings[k] == nil then db.settings[k] = v end
  end
  if not db.categories then
    db.categories = {}
    for id, c in pairs(DEFAULT_CATEGORIES) do
      local copy = {}
      for k, v in pairs(c) do copy[k] = v end
      db.categories[id] = copy
    end
  end
  -- which saved data this is, so the companion can tell a fresh start from things you removed
  db.born = db.born or time() .. "-" .. GetTime()
  ns.ApplySynced(db)
  for id, c in pairs(DEFAULT_CATEGORIES) do -- the three fallbacks always exist
    if c.core and not db.categories[id] then
      local copy = {}
      for k, v in pairs(c) do copy[k] = v end
      db.categories[id] = copy
    end
  end
  ns.db = db
  -- entries pointing at a category that no longer exists fall back to Caution
  for _, e in pairs(db.players) do if not db.categories[e.tag] then e.tag = "caution" end end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    Init()
  elseif event == "PLAYER_LOGIN" then
    if ns.Hooks then ns.Hooks.Install() end
    if ns.UI then ns.UI.Install() end
  end
end)
