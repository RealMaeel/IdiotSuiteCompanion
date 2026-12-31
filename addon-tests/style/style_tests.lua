-- The shared look (IdiotSuiteStyle.lua): run outside the game (texlua / Lua 5.3)
local FILE = "addon-shared/IdiotSuiteStyle.lua"
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra ~= nil and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end

-- Only methods named here exist, by kind of object, so a misspelled call fails
local common = {}
for m in ([[SetPoint ClearAllPoints SetAllPoints SetAlpha]]):gmatch("%S+") do common[m] = function() end end
function common.SetSize(s, w, h) s.w, s.h = w, h; if s.scripts and s.scripts.OnSizeChanged then s.scripts.OnSizeChanged(s) end end
function common.SetWidth(s, w) s.w = w end
function common.SetHeight(s, h) s.h = h end
function common.GetWidth(s) return s.w or 0 end
function common.GetHeight(s) return s.h or 0 end
function common.Show(s) s.shown = true end
function common.Hide(s) s.shown = false end
function common.SetShown(s, v) s.shown = v and true or false end
function common.IsShown(s) return s.shown end
local function Kind(extra, noops, base)
  local k = setmetatable(extra, { __index = base or common })
  for m in noops:gmatch("%S+") do k[m] = function() end end
  return { __index = k }
end
local Texture = Kind({ SetColorTexture = function(s, ...) s.color = { ... } end, SetVertexColor = function(s, ...) s.color = { ... } end,
  SetTexture = function(s, t) s.texture = t end, SetVertexOffset = function(s, i, x, y) s.corner = s.corner or {}; s.corner[i] = { x, y } end },
  "SetTexCoord SetDesaturated")
local String = Kind({ SetText = function(s, t) s.text = t end, SetTextColor = function(s, ...) s.color = { ... } end,
  GetStringWidth = function(s) return 6 * #(s.text or "") end }, "SetJustifyH SetWordWrap")
local function New(meta) return setmetatable({ shown = true }, meta) end
local frame = {
  CreateTexture = function() return New(Texture) end, CreateFontString = function() return New(String) end,
  SetScript = function(s, k, f) s.scripts[k] = f end, GetFrameLevel = function() return 1 end,
}
local Frame = Kind(frame, [[SetFrameStrata EnableMouse EnableMouseWheel SetFrameLevel SetClampedToScreen SetMovable RegisterForDrag
  StartMoving StopMovingOrSizing SetHitRectInsets SetResizable]])
function frame.SetToplevel(s, v) s.top = v end
function frame.Raise(s) s.raised = (s.raised or 0) + 1 end
function frame.SetResizeBounds(s, w, h) s.least = { w, h } end
function frame.StartSizing(s, point) s.sizing = point end
local button = { SetFontString = function(s, f) s.fs = f end, SetText = function(s, t) s.fs.text = t end,
  Enable = function(s) s.scripts.OnEnable(s) end, Disable = function(s) s.scripts.OnDisable(s) end,
  SetCheckedTexture = function(s) s.mark = New(Texture) end, GetCheckedTexture = function(s) return s.mark end }
local slider = { SetThumbTexture = function(s) s.thumb = New(Texture) end, GetThumbTexture = function(s) return s.thumb end,
  SetMinMaxValues = function(s, a, b) s.min, s.max = a, b end, GetValue = function(s) return s.v end,
  SetValue = function(s, v) s.v = math.max(s.min, math.min(v, s.max)); if s.scripts.OnValueChanged then s.scripts.OnValueChanged(s, s.v) end end }
local KINDS = { Frame = Frame, Button = Kind(button, "", frame), CheckButton = Kind(button, "", frame),
  Slider = Kind(slider, "SetOrientation SetValueStep SetObeyStepOnDrag", frame),
  EditBox = Kind({ GetText = function(s) return s.text end }, "SetFontObject SetAutoFocus SetTextInsets ClearFocus", frame),
  ScrollFrame = Kind({ SetVerticalScroll = function(s, v) s.at = v end }, "SetScrollChild", frame) }
CreateFrame = function(kind, name) local f = New(KINDS[kind]); f.scripts = {}; if name then _G[name] = f end; return f end
UIParent, UISpecialFrames, tinsert, GameFontHighlightSmall = CreateFrame("Frame"), {}, table.insert, {}
local lines = {}
GameTooltip = { SetOwner = function() lines = {} end, AddLine = function(_, t) lines[#lines + 1] = t end, Show = function() end,
  Hide = function() lines = {} end }
C_Item = { GetItemQualityByID = function(id) return id end, GetItemIconByID = function(id) return 1000 + id end }
ITEM_QUALITY_COLORS = { [1] = { r = 1, g = 1, b = 1 }, [2] = { r = 0.1, g = 1, b = 0 } }

dofile(FILE)
local S = IdiotSuiteStyle
local function Same(a, b) for i = 1, 3 do if a[i] ~= b[i] then return false end end return true end

-- the newest copy wins
local button1 = S.Button
dofile(FILE)
check("a second copy of the same version changes nothing", S.Button == button1 and IdiotSuiteStyle == S)
S.version = 0
dofile(FILE)
check("a newer copy takes over in the same table", IdiotSuiteStyle == S and S.Button ~= button1 and S.version > 0)

-- window
local moved
local win = S.Window({ name = "StyleTest", w = 300, h = 200, title = "Hello", footer = true, moved = function(f) moved = f end })
check("a window starts hidden, with title, body and footer", not win.shown and win.titleText.text == "Hello" and win.body and win.footer)
check("Escape closes it", UISpecialFrames[1] == "StyleTest")
win.scripts.OnDragStop(win)
check("the addon hears where it was dragged", moved == win)
win:Show(); win.close.scripts.OnClick(win.close)
check("the cross closes it", not win.shown)
local fixed = S.Window({ name = "StylePanel", w = 280, h = 200, fixed = true })
check("a fixed panel can't be dragged and leaves Escape alone", not fixed.scripts.OnDragStart and #UISpecialFrames == 1 and not fixed.footer)

-- in front of each other, and their size
do
  local made, old = {}, CreateFrame
  CreateFrame = function(...) local f = old(...); made[#made + 1] = f; return f end
  local resized, sizes = 0, { Sized = { 900, 100 } }
  UIParent:SetSize(1000, 700)
  local w = S.Window({ name = "Sized", w = 400, h = 300, footer = true, min = { 300, 200 }, sizes = sizes, resized = function() resized = resized + 1 end })
  CreateFrame = old
  check("a click brings a window to the front, a fixed panel stays put", w.top and not fixed.top)
  for _, f in ipairs(made) do if f.scripts.OnShow then f.scripts.OnShow(f) end end
  check("so does opening it", w.raised == 1)
  check("it opens in the size it was left in, but never too small", w.w == 900 and w.h == 200 and w.least[1] == 300)
  local corner = w.grips[3]
  corner.scripts.OnMouseDown(corner, "LeftButton")
  corner.scripts.OnUpdate(corner, 0.03)
  check("dragging the corner changes the size", w.sizing == "BOTTOMRIGHT" and resized == 0)
  corner.scripts.OnUpdate(corner, 0.03)
  w:SetSize(500.4, 350)
  corner.scripts.OnMouseUp(corner)
  check("what's inside follows, and the size is kept", resized == 2 and sizes.Sized[1] == 500 and sizes.Sized[2] == 350 and not corner.scripts.OnUpdate)
  check("a window is solid", S.color.window[4] == 1)
end

-- button
local b = S.Button(win, "Go", 80, 22, true)
check("a main button has white text", b.fs.text == "Go" and Same(b.label.color, S.color.white))
b:Disable()
check("a disabled button is gray", Same(b.label.color, S.color.off))
b:Hover(true)
check("and stays gray under the mouse", Same(b.label.color, S.color.off))
b:Enable()
check("an enabled one is back", Same(b.label.color, S.color.white))
S.Tip(b, "Title", function() return "Body" end)
b.scripts.OnEnter(b)
check("a tooltip can work out its text", lines[1] == "Title" and lines[2] == "Body")
b.scripts.OnLeave(b)
check("and goes away", #lines == 0)

-- input
local e = S.Input(win, 170, "Search", true)
e.text = "x"; e.scripts.OnTextChanged(e)
check("the hint hides while there is text", not e.hint.shown)
e.text = ""; e.scripts.OnTextChanged(e)
check("and comes back", e.hint.shown)

-- picker
for _, style in ipairs({ "tabs", "switch" }) do
  local got
  local p = S.Picker(win, { { "a", "One" }, { "b", "Two" } }, function(k) got = k end, style)
  p.buttons[2].scripts.OnClick(p.buttons[2])
  p:Select("b")
  check(style .. ": a click tells which, and only that one is marked", got == "b" and p.buttons[2].on and not p.buttons[1].on)
end

-- lists
local icon = S.Icon(win, 20)
icon:SetItem(2)
check("an item shows its own icon", icon.tex.texture == 1002)
local row = S.Row(CreateFrame("Button"))
row:Look(1); row:Look(2, true); row:LookGroup(); row.scripts.OnEnter(row); row.scripts.OnLeave(row)
local sc = S.Scroll(win)
sc:SetSize(100, 100); sc.child:SetHeight(250); sc:Fit()
check("a long list gets a scroll bar", sc.bar.shown and sc.bar.max == 150)
sc.scripts.OnMouseWheel(sc, -1)
check("the wheel scrolls down", sc.at == 84, sc.at)
sc.child:SetHeight(50); sc:Fit()
check("a short list goes back to the top, without a bar", sc.at == 0 and not sc.bar.shown)

-- the rest
local s = S.Slider(win, 170, 0, 10, 1)
s:SetValue(4)
check("a slider keeps its value", s:GetValue() == 4)
local bar = S.Progress(win, 102, 10)
bar:Set(52, 75, 50); bar:Set(0, 0); bar:Set(90, 75, 80)
local d = S.Diamond(win, 10)
d:SetSkill("orange")
check("the diamond's corners sit in the middle of its sides", d.corner[1][1] == 5 and d.corner[2][2] == 5 and d.corner[3][2] == -5 and d.corner[4][1] == -5)
check("it takes the skill's color", Same(d.color, S.skill.orange))
local n = S.Notice(win); n.title:SetText("a"); n.body:SetText("b")
local c = S.Check(win, "Tick me")
c:Disable()
check("a disabled box has gray text", Same(c.label.color, S.color.off))

-- every copy that an addon carries must be this one
local ls = io.popen("ls addons/*/IdiotSuiteStyle.lua 2>/dev/null")
local source = io.open(FILE):read("a")
for path in ls:lines() do check("same file: " .. path, io.open(path):read("a") == source) end

io.write(fails == 0 and "ALL PASSED\n" or fails .. " FAILED\n")
os.exit(fails == 0 and 0 or 1)
