-- Idiot Chat - Player Notes: sharing lists as a text string you choose to give to someone.
-- Format v2:  IFN2;<from>;@<catId>^<name>^<kind>^<icon>;...;<player>^<catId>^<reason>;...
-- Fields are %-encoded, and the string never contains "|" (WoW treats it as a formatting
-- code in edit boxes). v1 strings (IFN1, fixed tags) still import.
local ns = select(2, ...).Notes
local S = {}
ns.Share = S

local MAX_REASON = 80

local function enc(s)
  return (tostring(s or ""):gsub("[%%%^;|@\r\n]", function(c) return format("%%%02X", c:byte()) end))
end

local function dec(s)
  return (tostring(s or ""):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- kinds: set of category kinds to include (default bad + caution); withNotes: include short notes
function S.Export(kinds, withNotes)
  kinds = kinds or { bad = true, caution = true }
  local me = ns.JoinName(UnitName("player")) or "Unknown"
  local parts, n, usedCats = { "IFN2", enc(me) }, 0, {}
  local keys = {}
  for key in pairs(ns.db.players) do keys[#keys + 1] = key end
  table.sort(keys)
  local rows = {}
  for _, key in ipairs(keys) do
    local e = ns.db.players[key]
    local c = ns.Cat(e.tag)
    if c and kinds[c.kind] then
      local reason = ""
      if withNotes and e.note and e.note ~= "" then reason = e.note:sub(1, MAX_REASON) end
      rows[#rows + 1] = enc(e.name or key) .. "^" .. enc(e.tag) .. "^" .. enc(reason)
      usedCats[e.tag] = c
      n = n + 1
    end
  end
  for id, c in pairs(usedCats) do
    parts[#parts + 1] = "@" .. enc(id) .. "^" .. enc(c.name) .. "^" .. c.kind .. "^" .. c.icon
  end
  for _, r in ipairs(rows) do parts[#parts + 1] = r end
  return table.concat(parts, ";"), n
end

-- map a shared category onto one of yours: same name, else same id+kind, else a new one
-- (if there's room), else your starter category of the same type
local FALLBACK = { bad = "avoid", caution = "caution", good = "trusted", neutral = "caution" }
local function mapCategory(id, name, kind, icon)
  kind = ns.KINDS[kind] and kind or "caution"
  local byName = ns.FindCat(name)
  if byName then return byName end
  local mine = ns.Cat(id)
  if mine and mine.kind == kind then return id end
  local new = ns.AddCategory(name, kind, icon)
  if new then ns.db.categories[new].imported = true; return new end
  return FALLBACK[kind]
end

local V1 = { avoid = "avoid", caution = "caution", trusted = "trusted", friend = "friend" }

-- returns sourceName, count  or  nil, errorText
function S.Import(text)
  text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local fields = {}
  for f in (text .. ";"):gmatch("([^;]*);") do fields[#fields + 1] = f end
  local version = fields[1]
  if (version ~= "IFN1" and version ~= "IFN2") or not fields[2] or fields[2] == "" then
    return nil, "that doesn't look like a player notes list."
  end
  local source = dec(fields[2])
  local catMap, entries, n = {}, {}, 0
  for i = 3, #fields do
    local f = fields[i]
    if f:sub(1, 1) == "@" then
      local id, name, kind, icon = f:sub(2):match("^([^%^]*)%^([^%^]*)%^([^%^]*)%^?(.*)$")
      if id then catMap[dec(id)] = mapCategory(dec(id), dec(name), kind, icon) end
    else
      local name, tag, reason = f:match("^([^%^]*)%^([^%^]*)%^?(.*)$")
      if name then
        tag = dec(tag)
        local local_tag = catMap[tag] or (version == "IFN1" and V1[tag]) or (ns.Cat(tag) and tag)
        name = dec(name)
        local key = ns.Key(name)
        if key and local_tag and ns.Cat(local_tag) then
          entries[key] = { name = name, tag = local_tag, note = dec(reason):sub(1, MAX_REASON) }
          n = n + 1
        end
      end
    end
  end
  if n == 0 then return nil, "the list was empty." end
  -- a newer list from the same person replaces their old one
  ns.db.imported[source] = { at = time(), entries = entries }
  ns.Changed()
  return source, n
end

function S.RemoveSource(source)
  ns.db.imported[source] = nil
  ns.Changed()
end

function S.Sources()
  local list = {}
  for src, data in pairs(ns.db.imported) do
    local n = 0
    for _ in pairs(data.entries or {}) do n = n + 1 end
    list[#list + 1] = { source = src, count = n, at = data.at }
  end
  table.sort(list, function(a, b) return a.source:lower() < b.source:lower() end)
  return list
end
