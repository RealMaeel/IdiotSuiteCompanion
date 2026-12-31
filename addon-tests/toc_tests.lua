-- Every addon loads exactly the Lua files it ships, and carries the same shared files.
local SHARED = { "IdiotSuiteButton.lua", "IdiotSuiteStyle.lua" }
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end
local function read(path) local f = io.open(path, "rb"); if not f then return nil end local s = f:read("a"); f:close(); return s end

local first = {}
for _, addon in ipairs({ "IdiotChat", "IdiotCombat", "IdiotGear", "IdiotLeveling", "IdiotProfessions" }) do
  local dir, listed = "addons/" .. addon .. "/", {}
  for line in (read(dir .. addon .. ".toc") or ""):gmatch("[^\r\n]+") do
    if not line:find("^#") then listed[line:gsub("\\", "/")] = true end
  end
  local missing, extra = {}, {}
  for f in pairs(listed) do if not read(dir .. f) then missing[#missing + 1] = f end end
  for path in io.popen("find " .. dir .. " -name '*.lua'"):lines() do
    if not listed[path:sub(#dir + 1)] then extra[#extra + 1] = path end
  end
  check(addon .. ": every listed file is there", next(listed) and #missing == 0, table.concat(missing, " "))
  check(addon .. ": every file is listed", #extra == 0, table.concat(extra, " "))
  for _, f in ipairs(SHARED) do
    local s = read(dir .. f)
    first[f] = first[f] or s
    check(addon .. ": same " .. f, s and s == first[f] and listed[f])
  end
  if addon ~= "IdiotChat" then                             -- Idiot Chat reads its Synced files itself
    local s = read(dir .. "IdiotSuiteSynced.lua")
    check(addon .. ": same IdiotSuiteSynced.lua", s and s == read("addon-shared/IdiotSuiteSynced.lua") and listed["IdiotSuiteSynced.lua"])
  end
end
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
