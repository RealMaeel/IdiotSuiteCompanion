-- One play session for tests/test_same_everywhere.py: an addon's saved data goes in, IdiotSuiteSynced.lua takes over what
-- the companion brought, some Lua changes it, and it's saved the way the game does at logout.
--   lua synced_session.lua <SavedVariables folder> <AddOns folder> <addon> <time> <lua code> <variable=its global=its file>...
local saved, addons, addon, now, code = arg[1], arg[2], arg[3], tonumber(arg[4]), arg[5]
time, GetTime = function() return now end, function() return 1.5 end
local function run(path) local f = loadfile(path); if f then f() end end
run(saved .. "/" .. addon .. ".lua")
local ns, vars = {}, {}
if addon == "IdiotLeveling" then
  ns.Guide, ns.On = {}, function() end
  assert(loadfile("addons/IdiotLeveling/Learn.lua"))(addon, ns)
end
assert(loadfile("addons/" .. addon .. "/IdiotSuiteSynced.lua"))(addon, ns)
for i = 6, #arg do
  local var, global, file = arg[i]:match("^(.-)=(.-)=(.*)$")
  run(addons .. "/" .. addon .. "/" .. file)
  _G[var] = _G[var] or {}
  if ns.Learn then ns.Learn.Tidy(_G[var]) end
  ns.TakeSynced(_G[var], _G[global])
  if ns.Learn then ns.Learn.Tidy(_G[var]) end
  vars[i - 5] = var
end
assert(load(code))()

local function dump(v, pad)
  if type(v) == "string" then return '"' .. v:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n") .. '"' end
  if type(v) ~= "table" then return math.type(v) == "float" and string.format("%.14g", v) or tostring(v) end
  local out, n = {}, #v
  for i = 1, n do out[#out + 1] = pad .. dump(v[i], pad .. "\t") .. ", -- [" .. i .. "]\n" end
  for k, x in pairs(v) do
    if not (math.type(k) == "integer" and k >= 1 and k <= n) then out[#out + 1] = pad .. "[" .. dump(k, "") .. "] = " .. dump(x, pad .. "\t") .. ",\n" end
  end
  return "{\n" .. table.concat(out) .. pad:sub(2) .. "}"
end
local f = assert(io.open(saved .. "/" .. addon .. ".lua", "w"))
for _, var in ipairs(vars) do f:write("\n" .. var .. " = " .. dump(_G[var], "\t") .. "\n") end
f:close()
