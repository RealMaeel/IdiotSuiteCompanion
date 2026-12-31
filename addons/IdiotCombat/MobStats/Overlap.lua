-- Idiot Combat - Mob Stats: one set of numbers per bar.
-- The game (Options > Interface > Status Text, and always on mouse-over) and other addons can write HP and mana
-- on the same target bars. While ours are showing, theirs are made invisible (alpha 0) and nothing else about them
-- is touched: no game setting is changed, so turning our numbers off brings theirs straight back.
local ns = select(2, ...).MobStats
local O = {}
ns.Overlap = O

local hidden = { hp = {}, mp = {} } -- text -> the alpha it had before
local foreign = {}                  -- texts that came from another addon (for /icmob status)
O.mine = {}                         -- our own overlay frames, never searched

-- call obj:method(...) and return its first result only if it's readable
local function Get(obj, method, ...)
  if type(obj) ~= "table" or type(obj[method]) ~= "function" then return nil end
  return ns.Read(obj[method], obj, ...)
end

-- the standard frame's own number texts for a bar
local function GameTexts(bar)
  local out = {}
  for _, k in ipairs({ "TextString", "LeftText", "RightText" }) do
    if type(bar[k]) == "table" then out[#out + 1] = bar[k] end
  end
  return out
end

---------------------------------------------------------------- finding other addons' numbers
-- is the middle of this text inside the bar? nil when the game won't say
local function Inside(fs, bar)
  if not (fs.GetCenter and bar.GetRect) then return nil end
  local ok, x, y = pcall(fs.GetCenter, fs)
  local ok2, l, b, w, h = pcall(bar.GetRect, bar)
  if not (ok and ok2) then return nil end
  local s1, s2 = Get(fs, "GetEffectiveScale"), Get(bar, "GetEffectiveScale")
  local function known(v) return type(ns.Plain(v)) == "number" end
  if not (known(x) and known(y) and known(l) and known(b) and known(w) and known(h) and s1 and s2) then return nil end
  x, y = x * s1, y * s1
  return x >= l * s2 and x <= (l + w) * s2 and y >= b * s2 and y <= (b + h) * s2
end

-- a visible text with a number in it (a text the game hides from addons is taken for a number)
local function LooksLikeNumber(fs)
  if not Get(fs, "IsVisible") or (Get(fs, "GetAlpha") or 1) == 0 then return false end
  local ok, text = pcall(fs.GetText, fs)
  if not ok or text == nil then return false end
  if ns.issecret(text) then return true end
  return type(text) == "string" and text:find("%d") ~= nil
end

-- every text of another addon that sits on this bar, anywhere inside the target frame
local function ForeignTexts(bar)
  local out, skip = {}, {}
  for _, fs in ipairs(GameTexts(bar)) do skip[fs] = true end
  local root = TargetFrame
  if type(root) ~= "table" then return out end
  local content = root.TargetFrameContent
  local main = type(content) == "table" and content.TargetFrameContentMain
  if type(main) == "table" then
    if main.Name then skip[main.Name] = true end
    if main.LevelText then skip[main.LevelText] = true end
  end
  if root.totFrame then skip[root.totFrame] = true end
  if root.spellbar then skip[root.spellbar] = true end
  local function walk(frame, depth, onBar)
    if skip[frame] or O.mine[frame] or Get(frame, "IsForbidden") then return end
    onBar = onBar or frame == bar
    if frame.GetRegions then
      for _, r in ipairs({ frame:GetRegions() }) do
        if not skip[r] and Get(r, "GetObjectType") == "FontString" and LooksLikeNumber(r) then
          local inside = Inside(r, bar)
          if inside or (inside == nil and onBar) then out[#out + 1] = r end
        end
      end
    end
    if depth < 6 and frame.GetChildren then
      for _, c in ipairs({ frame:GetChildren() }) do pcall(walk, c, depth + 1, onBar) end
    end
  end
  pcall(walk, root, 0, false)
  return out
end

---------------------------------------------------------------- hiding and giving back
local function Hide(which, fs)
  local h = hidden[which]
  if h[fs] == nil then h[fs] = Get(fs, "GetAlpha") or 1 end
  pcall(fs.SetAlpha, fs, 0)
end

function O.Release(which)
  for fs, alpha in pairs(hidden[which]) do
    pcall(fs.SetAlpha, fs, alpha)
    foreign[fs] = nil
  end
  hidden[which] = {}
end

-- is something else set to show numbers on this bar all the time (not just on mouse-over)?
local function OthersShow(bar)
  if ns.Read(GetCVar, "statusText") == "1" or bar.forceShow then return true end
  if (ns.Plain(bar.lockShow) or 0) == 0 then
    for _, fs in ipairs(GameTexts(bar)) do
      if LooksLikeNumber(fs) then return true end -- another addon writing into the game's own text
    end
  end
  return #ForeignTexts(bar) > 0
end

-- Decide who writes on this bar. True: we do, and everything else on it is hidden. False: we stay off it.
-- fresh: look for other addons' texts again (new target, or once a second); otherwise just keep hidden what's hidden
local yields = {}
function O.Claim(which, bar, fresh)
  if not ns.db.settings.replaceOthers then
    if fresh or yields[which] == nil then
      O.Release(which)
      yields[which] = OthersShow(bar)
    end
    if yields[which] then O.Release(which); return false end
  else
    yields[which] = nil
  end
  for _, fs in ipairs(GameTexts(bar)) do Hide(which, fs) end
  if fresh then
    for _, fs in ipairs(ForeignTexts(bar)) do Hide(which, fs); foreign[fs] = true end
  end
  for fs in pairs(hidden[which]) do pcall(fs.SetAlpha, fs, 0) end
  return true
end

-- for /icmob status
function O.Describe()
  local names = {}
  for fs in pairs(foreign) do
    names[#names + 1] = tostring(Get(fs, "GetDebugName") or Get(fs, "GetName") or "unnamed text")
  end
  if #names > 0 then return "hiding the game's numbers and " .. #names .. " from other addons (" .. table.concat(names, ", ") .. ")" end
  if next(hidden.hp) then return "hiding the game's numbers under ours" end
  if yields.hp then return "staying off: something else already shows HP there" end
  return "nothing to hide right now"
end
