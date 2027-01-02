-- Idiot Combat - Range: the crowd control window, with a small stand-in for the game's macros, so a click really picks a mob.
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end

------------------------------------------------------------------ the game
local now, fighting, hidden, secure = 100, false, false, {}
local SECRET = {}
issecretvalue = function(v) return v == SECRET end
GetTime = function() return now end
time = os.time
InCombatLockdown = function() return fighting end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
strtrim = function(s) return s end
UIParent, GameTooltip = nil, nil
Enum = { StatusBarTimerDirection = { RemainingTime = 1 } }

local blocked = 0       -- changes to clickable windows in a fight, which the game refuses
local LOCKED = { SetAttribute = 1, Show = 1, Hide = 1, SetPoint = 1, ClearAllPoints = 1, SetSize = 1, EnableMouse = 1, SetShown = 1 }
local methods = {}
local function Frame(name, template)
  local f = { _shown = true, _attr = {}, _secure = template and template:find("^Secure") ~= nil }
  setmetatable(f, { __index = function(t, k)
    if LOCKED[k] then
      return function(s, ...)
        if s._secure and fighting then blocked = blocked + 1 return end
        if methods[k] then return methods[k](s, ...) end
      end
    end
    if methods[k] then return methods[k] end
    if type(k) == "string" and k:find("^%u") then return function() end end
  end })
  if name then _G[name] = f end
  return f
end
methods = {
  Show = function(s) s._shown = true end, Hide = function(s) s._shown = false end,
  SetShown = function(s, v) s._shown = v end, IsShown = function(s) return s._shown end, IsVisible = function(s) return s._shown end,
  SetText = function(s, t) s._text = t end, GetText = function(s) return s._text end,
  SetAttribute = function(s, k, v) s._attr[k] = v end, GetAttribute = function(s, k) return s._attr[k] end,
  SetScript = function(s, k, fn) s["_" .. k] = fn end, GetScript = function(s, k) return s["_" .. k] end,
  CreateTexture = function() return Frame() end, CreateFontString = function() return Frame() end,
  SetSize = function(s, w, h) s._w, s._h = w, h end, GetHeight = function(s) return s._h or 0 end,
  GetPoint = function(s) if s._moved then return "TOPLEFT", nil, "TOPLEFT", 40, -50 end return "CENTER", nil, "CENTER", 0, 0 end,
  StartMoving = function(s) assert(not fighting) s._moved = true s._moving = true end, StopMovingOrSizing = function(s) s._moving = nil end, IsProtected = function(s) return s._secure end,
  SetUnit = function(s, u) s._unit = u end,
  AddAuraSlot = function(s, _, filter, o) s._filter, s._ids = filter, o.candidateFilters.includeSpellIDs; o.initializeFrame(Frame()) end,
}
local eventFrame
CreateFrame = function(_, name, _, template) local f = Frame(name, template); return f end
UIParent, GameTooltip = Frame(), Frame()
local driver
RegisterStateDriver = function(f, _, v) assert(not fighting); driver = v end
UnregisterStateDriver = function() end
UISpecialFrames, SlashCmdList = {}, {}
local later
C_Timer = { After = function(_, f) later = f end }

local NAMES = { [118] = "Polymorph", [5782] = "Fear", [710] = "Banish" }
local known = { Polymorph = 12824, Fear = 5782 }
C_Spell = {
  GetSpellName = function(id) return NAMES[id] end, GetSpellTexture = function() return 1 end,
  GetSpellInfo = function(x) if known[x] then return { spellID = known[x], name = x, iconID = 1 } end end,
}
local CLASS = "MAGE"
UnitClass = function() return CLASS, CLASS end

-- mobs: { guid, name, dead, plate }. units: what each token shows
local mobs, units, last = {}, {}, nil
local function Unit(u)
  local n = tostring(u):match("^nameplate(%d+)$")
  if n then for _, m in ipairs(mobs) do if m.plate == tonumber(n) then return m end end return nil end
  return units[u]
end
UnitExists = function(u) return Unit(u) ~= nil end
UnitIsDead = function(u) local m = Unit(u) return m ~= nil and m.dead == true end
UnitCanAttack = function(_, u) local m = Unit(u) if hidden then return SECRET end return m ~= nil and not m.friend end
UnitName = function(u) local m = Unit(u) if not m then return nil end if hidden then return SECRET end return m.name end
UnitGUID = function(u) local m = Unit(u) if not m then return nil end if hidden then return SECRET end return m.guid end
C_NamePlate = { GetNamePlateForUnit = function(u) local m = Unit(u) if m and m.plate then return { namePlateUnitToken = "nameplate" .. m.plate } end end }

local ns, Fire
local function Target(m) if units.target ~= m then last = units.target or last; units.target = m; Fire("PLAYER_TARGET_CHANGED") end end
local function Focus(m) if units.focus ~= m then units.focus = m; Fire("PLAYER_FOCUS_CHANGED") end end

-- the game's [conditions], as far as the bars use them
local function Parse(text)
  local any
  for set in text:gmatch("%[(.-)%]") do
    any = true
    local unit, ok = "target", true
    for c in set:gmatch("[^,]+") do
      local m = Unit(unit)
      if c:sub(1, 1) == "@" then unit = c:sub(2)
      elseif c == "harm" then ok = ok and m ~= nil and not m.friend
      elseif c == "noharm" then ok = ok and not (m and not m.friend)
      elseif c == "dead" then ok = ok and m ~= nil and m.dead == true
      elseif c == "nodead" then ok = ok and not (m and m.dead)
      elseif c == "combat" then ok = ok and fighting
      else error("unknown condition " .. c) end
    end
    if ok then return (text:gsub("%[.-%]", "")):match("^%s*(.-)%s*$"), unit end
  end
  if any then return nil end
  return text, nil
end
local sent = 0
local CAST = { Polymorph = 12824, Fear = 5782 }
local function Cast(spell, m)
  if not m or m.dead or m.friend then return nil end
  sent = sent + 1
  Fire("UNIT_SPELLCAST_SENT", "player", hidden and SECRET or m.name, "c" .. sent, CAST[spell])
  return { m = m, guid = "c" .. sent, id = CAST[spell] }
end
local function Land(c) Fire("UNIT_SPELLCAST_SUCCEEDED", "player", c.guid, c.id) end
local function Click(row, button)
  row:GetScript("PreClick")(row)
  local cast
  local text = row._attr[button or "macrotext1"]
  assert(#text <= 255, "macro too long")
  for line in text:gmatch("[^\n]+") do
    local cmd, rest = line:match("^/(%a+)%s*(.*)$")
    local action, unit = Parse(rest)
    if action then
      if cmd == "stopmacro" then break
      elseif cmd == "cast" then cast = Cast(action, unit and Unit(unit) or units.target) or cast
      elseif cmd == "focus" then Focus(Unit(action))
      elseif cmd == "cleartarget" then Target(nil)
      elseif cmd == "targetlasttarget" then Target(last)
      elseif cmd == "targetexact" then for _, m in ipairs(mobs) do if m.name == action then Target(m) break end end
      else error("unknown command " .. cmd) end
    end
  end
  return cast
end

dofile("addon-shared/IdiotSuiteStyle.lua")
local function Load(class)
  CLASS, units, last, fighting, hidden, blocked, sent = class, {}, nil, false, false, 0, 0
  ns = {}
  IdiotCheckRangeDB = nil
  local suite, seen = { Range = ns }, {}
  local make = CreateFrame
  CreateFrame = function(...) local f = make(...) seen[#seen + 1] = f return f end
  Fire = function() end
  assert(loadfile("addon-shared/IdiotSuiteSynced.lua"))("IdiotCombat", suite)
  for _, f in ipairs({ "Core.lua", "Control.lua" }) do assert(loadfile("addons/IdiotCombat/Range/" .. f))("IdiotCombat", suite) end
  for _, f in ipairs(seen) do if f._OnEvent then eventFrame = f break end end
  CreateFrame = make
  local ev = eventFrame
  Fire = function(...) ev._OnEvent(ev, ...) end
  Fire("ADDON_LOADED", "IdiotCombat")
  Fire("PLAYER_LOGIN")
end
local function Start() Fire("PLAYER_REGEN_DISABLED") fighting = true end
local function Stop() fighting = false Fire("PLAYER_REGEN_ENABLED") end
local function Wait(s) now = now + s ns.modules.control:Tick(1) end

------------------------------------------------------------------ click, fight something else, click again
mobs = { { guid = "A", name = "Conjurer", plate = 1 }, { guid = "B", name = "Warrior", plate = 2 } }
local A, B = mobs[1], mobs[2]
Load("MAGE")
local row = IdiotCombatControl1
check("a bar for the spell you know", row.used and row.spellName == "Polymorph")
check("hidden until there's an enemy or a fight", driver:find("%[combat%]") and driver:find("hide$"), driver)
Target(A)
local c = Click(row)
check("first click: on your target, which becomes the focus", c and c.m == A and units.focus == A)
Start() Land(c)
check("the bar names the mob and follows it", row.name:GetText() == "Conjurer" and row.box._unit == "focus", row.name:GetText())
check("the game's bar looks for every rank, only yours", row.box._ids[118] and row.box._ids[12826] and row.box._filter == "HARMFUL|PLAYER")
Target(B)
c = Click(row)
check("in a fight, other mob targeted: a click lands on the same mob", c and c.m == A)
check("your target stays", units.target == B)
Land(c)
Wait(2)
check("a broken one says what to do", row.say:GetText() == "Not controlled: click", row.say:GetText())
c = Click(row, "macrotext2")
check("right-click: moves to your target", c and c.m == B and units.focus == B)
Land(c)
check("the bar moved along", row.name:GetText() == "Warrior", row.name:GetText())
B.dead = true Wait(1)
Target(A)
c = Click(row)
check("focus died: the next click takes your target", c and c.m == A)
check("nothing protected was touched in the fight", blocked == 0, blocked)
B.dead = nil
Stop()

------------------------------------------------------------------ pulled from the action bar
Load("MAGE") row = IdiotCombatControl1
Target(A)
c = Cast("Polymorph", A) Start() Land(c)
Target(B)
c = Click(row)
check("cast from the action bar: a click still finds the mob", c and c.m == A and units.focus == A)
check("and gives your target back", units.target == B, units.target and units.target.name)
Land(c)
local before = row._attr.macrotext1
c = Click(row)
check("and again", c and c.m == A and row._attr.macrotext1 == before)
Stop()

mobs[3] = { guid = "C", name = "Conjurer", plate = 3 }
Load("MAGE") row = IdiotCombatControl1
Target(mobs[3])
c = Cast("Polymorph", mobs[3]) Start() Land(c)
Target(B)
check("two of that name: a click does nothing rather than hit the wrong one", Click(row) == nil and units.target == B)
check("and the bar says so", row.name:GetText():find("not your focus") ~= nil, row.name:GetText())
Target(mobs[3])
c = Click(row, "shift-macrotext1")
check("Shift-click takes it over", c and c.m == mobs[3])
Stop()

------------------------------------------------------------------ dungeon: names and GUIDs hidden
Load("MAGE") row = IdiotCombatControl1
hidden = true
Target(A) c = Click(row) Start() Land(c) Target(B)
c = Click(row)
check("hidden names: a click still lands on the same mob", c and c.m == A)
Land(c)
check("hidden names: the bar follows the focus", row.box._unit == "focus", row.box._unit)
Fire("NAME_PLATE_UNIT_REMOVED", "nameplate1") A.plate = nil Wait(1)
check("its nameplate gone: still followed", row.box._unit == "focus", row.box._unit)
A.plate = 1
Stop()
Load("MAGE") row = IdiotCombatControl1
hidden = true
Target(A) c = Cast("Polymorph", A) Start() Land(c) Target(B)
check("hidden names, from the action bar: a click never hits your target", Click(row) == nil)
check("the bar follows it by its nameplate", row.box._unit == "nameplate1", row.box._unit)
Stop()

------------------------------------------------------------------ several mobs
Load("WARLOCK") row = IdiotCombatControl1
check("Banish isn't known: no bar", IdiotCombatControl2.used == false and not IdiotCombatControl2._shown)
Target(A) c = Click(row) Start() Land(c)
Target(B) c = Cast("Fear", B) Land(c)
local function Others()
  local t = {}
  for i, f in ipairs(ns.modules.control.others) do if f.mob then t[#t + 1] = f.mob.name end end
  return table.concat(t, ",")
end
check("a second feared mob gets its own bar, the focus keeps the clickable one", row.mob.guid == "A" and Others() == "Warrior", Others())
B.dead = true Wait(1)
check("dead: its bar goes", Others() == "")
B.dead = nil
Wait(10)
check("the focus stays listed for the whole fight", row.mob ~= nil)
check("no protected calls", blocked == 0, blocked)
Stop() Wait(40)
check("forgotten after the fight", row.mob == nil)

------------------------------------------------------------------ other states
Load("MAGE") row = IdiotCombatControl1
Start() ns.db.control.enabled = false ns.modules.control:Refresh()
check("turned off in a fight: waits", blocked == 0 and driver ~= "hide")
Stop()
check("and then hides", driver == "hide", driver)
ns.db.control.enabled = true
ns.SetLocked(false)
check("unlocked: shown, to drag it", driver == "show")
Start() ns.SetLocked(true) Stop()
check("locked in a fight: no protected calls", blocked == 0, blocked)
check("test mode", pcall(ns.modules.control.Test, ns.modules.control, true) and driver == "show")
ns.modules.control:Test(false)

-- moving it with the mouse, without unlocking anything
Load("MAGE")
local grip = ns.modules.control.grip
check("a grip to drag it by, without a command", ns.db.locked and grip._shown)
grip:GetScript("OnDragStart")(grip) grip:GetScript("OnDragStop")(grip)
check("dragged: the place is kept", ns.db.pos.control and ns.db.pos.control[1] == "TOPLEFT" and ns.db.pos.control[2] == 40 and not IdiotCombatControl._moving)
ns.db.pos.control = nil
grip:GetScript("OnDragStart")(grip)
Start()
check("a fight starts mid-drag: let go and kept", not IdiotCombatControl._moving and ns.db.pos.control ~= nil and not grip._shown)
grip:GetScript("OnDragStart")(grip)
check("no moving in a fight", not IdiotCombatControl._moving and blocked == 0, blocked)
Stop()
check("the grip is back after it", grip._shown)
check("moved once: the bars go as usual after a fight", driver ~= "show", driver)
ns.db.pos.control = nil
Start() Stop()
check("never moved: they stay a while after a fight, to be dragged", driver == "show", driver)
later()
check("then they go", driver ~= "show", driver)
Load("WARRIOR")
check("a class without these spells: no window", pcall(ns.modules.control.Refresh, ns.modules.control) and ns.movers.control == nil)
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
