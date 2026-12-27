-- One play session for tests/test_sharing.py: loads the real addons with saved data and Synced.lua from a WoW
-- folder, runs some Lua, and writes the saved data back the way the game does at logout.
--   lua play_session.lua <wow folder> <time> <lua code>      (run from the repo root)
local wow, now, code = arg[1], tonumber(arg[2]), arg[3]
arg = { [1] = "addons/IdiotFilter" }
local SV = wow .. "/WTF/Account/TESTACCT/SavedVariables/"
local real = loadfile
local function run(path) local f = real(path); if f then f() end end

-- the harness loads Idiot Filter straight away, so put the saved data and Synced.lua in place first
loadfile = function(p)
  if p:find("Core%.lua$") then
    wall = now
    run(SV .. "IdiotFilter.lua")
    run(wow .. "/Interface/AddOns/IdiotFilter/Synced.lua")
  end
  return real(p)
end
dofile("addon-tests/idiotfilter/harness.lua")
loadfile = real
wall = now
run(SV .. "IdiotFilter_Notes.lua")
run(wow .. "/Interface/AddOns/IdiotFilter_Notes/Synced.lua")
notes = {}
local first = #frames
for _, f in ipairs({ "Notes.lua", "Share.lua", "Hooks.lua", "UI.lua" }) do
  assert(real("addons/IdiotFilter_Notes/" .. f))("IdiotFilter_Notes", notes)
end
for i = first + 1, #frames do
  if frames[i]._OnEvent then
    frames[i]._OnEvent(frames[i], "ADDON_LOADED", "IdiotFilter_Notes")
    frames[i]._OnEvent(frames[i], "PLAYER_LOGIN")
  end
end
assert(load(code))()
EVENT_FRAME._OnEvent(EVENT_FRAME, "PLAYER_LOGOUT")

local function dump(v, pad)
  if type(v) == "string" then
    return '"' .. v:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n") .. '"'
  elseif type(v) ~= "table" then
    return math.type(v) == "float" and string.format("%.16g", v) or tostring(v)
  end
  local out, n = {}, #v
  for i = 1, n do out[#out + 1] = pad .. dump(v[i], pad .. "\t") .. ", -- [" .. i .. "]\n" end
  for k, x in pairs(v) do
    if not (math.type(k) == "integer" and k >= 1 and k <= n) then
      out[#out + 1] = pad .. "[" .. dump(k, "") .. "] = " .. dump(x, pad .. "\t") .. ",\n"
    end
  end
  return "{\n" .. table.concat(out) .. pad:sub(2) .. "}"
end
for file, var in pairs({ IdiotFilter = "IdiotFilterDB", IdiotFilter_Notes = "IdiotFilterNotesDB" }) do
  local f = assert(io.open(SV .. file .. ".lua", "w"))
  f:write("\n" .. var .. " = " .. dump(_G[var], "\t") .. "\n")
  f:close()
end
