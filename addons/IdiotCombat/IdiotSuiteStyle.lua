-- The Idiot Suite look: flat, dark, green accents. Every suite addon carries this same file, listed
-- right after IdiotSuiteButton.lua in its .toc; the newest copy wins. It only draws: what a button or box does stays in the addon.
-- Call it through the global when a window is built (local S = IdiotSuiteStyle), not while files load, so that the
-- newest copy is the one used.
local VERSION = 2

if IdiotSuiteStyle and (IdiotSuiteStyle.version or 0) >= VERSION then return end
local S = IdiotSuiteStyle or {}
IdiotSuiteStyle = S
S.version = VERSION

local WHITE = "Interface\\Buttons\\WHITE8X8"
local ICON = "Interface\\Icons\\INV_Misc_Spyglass_03"
S.TITLE, S.FOOTER, S.PAD, S.ROW = 30, 40, 10, 28

-- surfaces and lines: { red, green, blue, alpha }
S.color = {
    window = { 0.078, 0.094, 0.114, 1 }, title = { 0.114, 0.137, 0.165, 1 }, footer = { 0.102, 0.122, 0.145, 1 },
    well = { 0.051, 0.063, 0.075, 1 }, stripe = { 0.067, 0.082, 0.102, 1 }, group = { 0.102, 0.125, 0.153, 1 },
    hover = { 1, 1, 1, 0.06 }, selected = { 0.125, 0.204, 0.184, 1 },
    border = { 0.22, 0.259, 0.302, 1 }, line = { 0.165, 0.196, 0.231, 1 }, box = { 0.333, 0.38, 0.427, 1 },
    accent = { 0.2, 0.8, 0.6, 1 }, tick = { 1, 0.82, 0, 1 },
    button = { 0.145, 0.173, 0.204, 1 }, buttonEdge = { 0.239, 0.282, 0.325, 1 }, primary = { 0.122, 0.49, 0.369, 1 },
    text = { 0.875, 0.894, 0.91, 1 }, dim = { 0.573, 0.612, 0.651, 1 }, white = { 1, 1, 1, 1 },
    off = { 0.38, 0.41, 0.44, 1 },
}
-- the same few colors inside a text, closed with |r
S.text = { good = "|cff5fd878", need = "|cffffb84d", bad = "|cffff7070", accent = "|cff45d6a6", dim = "|cff929ca6",
           gold = "|cffffd100", white = "|cffffffff" }
-- the game's own colors for how likely a craft is to give skill
S.skill = { orange = { 1, 0.5, 0.25, 1 }, yellow = { 1, 1, 0, 1 }, green = { 0.25, 0.75, 0.25, 1 }, gray = { 0.5, 0.5, 0.5, 1 } }

local C = S.color
local function RGBA(c) return c[1], c[2], c[3], c[4] or 1 end

---------------------------------------------------------------------------------------------- pieces

function S.Fill(parent, color, layer, sub)
    local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
    t:SetColorTexture(RGBA(color))
    return t
end

-- one screen pixel wide or high, however the game is scaled
local function Thin(t, side)
    if PixelUtil and PixelUtil[side] then PixelUtil[side](t, 1, 1)
    elseif side == "SetHeight" then t:SetHeight(1) else t:SetWidth(1) end
end

-- a line along one edge of a frame: "TOP" or "BOTTOM"
function S.Line(parent, edge, color)
    local t = S.Fill(parent, color or C.line, "BORDER")
    t:SetPoint(edge .. "LEFT")
    t:SetPoint(edge .. "RIGHT")
    Thin(t, "SetHeight")
    return t
end

-- background and a thin border. Recolor with frame:SetBox(fill, edge); nil leaves that part as it is.
function S.Box(frame, fill, edge)
    local bg = S.Fill(frame, fill, "BACKGROUND", -8)
    bg:SetAllPoints()
    local edges = { S.Line(frame, "TOP", edge), S.Line(frame, "BOTTOM", edge) }
    for _, side in ipairs({ "LEFT", "RIGHT" }) do
        local t = S.Fill(frame, edge or C.line, "BORDER")
        t:SetPoint("TOP" .. side)
        t:SetPoint("BOTTOM" .. side)
        Thin(t, "SetWidth")
        edges[#edges + 1] = t
    end
    frame.SetBox = function(_, f, e)
        if f then bg:SetColorTexture(RGBA(f)) end
        if e then for _, t in ipairs(edges) do t:SetColorTexture(RGBA(e)) end end
    end
    return frame
end

-- size: "small" (default), "normal" or "large"
local FONTS = { small = "GameFontHighlightSmall", normal = "GameFontHighlight", large = "GameFontHighlightLarge" }
function S.Text(parent, size, color)
    local t = parent:CreateFontString(nil, "ARTWORK", FONTS[size or "small"] or size)
    t:SetJustifyH("LEFT")
    t:SetTextColor(RGBA(color or C.text))
    return t
end

-- a tooltip on any frame; text can be a function
function S.Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        if self.Hover then self:Hover(true) end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 1, 1)
        local body = text
        if type(text) == "function" then body = text(self) end
        if body then GameTooltip:AddLine(body, C.text[1], C.text[2], C.text[3], true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function(self)
        if self.Hover then self:Hover(false) end
        GameTooltip:Hide()
    end)
end

local function Hoverable(frame)
    frame:SetScript("OnEnter", function(self) self:Hover(true) end)
    frame:SetScript("OnLeave", function(self) self:Hover(false) end)
end

---------------------------------------------------------------------------------------------- controls

-- primary: the one main button of a window. b:SetSelected(on) for buttons that switch a view.
function S.Button(parent, text, w, h, primary)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w or 100, h or 22)
    S.Box(b, C.button, C.buttonEdge)
    local label = S.Text(b)
    label:SetPoint("LEFT", 4, 0)
    label:SetPoint("RIGHT", -4, 0)
    label:SetJustifyH("CENTER")
    label:SetWordWrap(false)
    b:SetFontString(label)
    b.label, b.primary = label, primary
    local over, off = false, false
    local function Paint()
        local fill, edge = C.button, C.buttonEdge
        if off then fill, edge = C.well, C.line
        elseif b.selected then fill, edge = C.selected, C.accent
        elseif b.primary then fill, edge = C.primary, C.accent
        elseif over then edge = C.accent end
        b:SetBox(fill, edge)
        label:SetTextColor(RGBA(off and C.off or (b.primary or b.selected or over) and C.white or C.text))
    end
    function b:Hover(on) over = on; Paint() end
    function b:SetSelected(on) self.selected = on and true or false; Paint() end
    function b:SetPrimary(on) self.primary = on and true or false; Paint() end
    b:SetScript("OnEnable", function() off = false; Paint() end)
    b:SetScript("OnDisable", function() off = true; Paint() end)
    b:SetScript("OnMouseDown", function() if not off then label:SetAlpha(0.7) end end)
    b:SetScript("OnMouseUp", function() label:SetAlpha(1) end)
    Hoverable(b)
    b:SetText(text or "")
    Paint()
    return b
end

function S.Close(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    local x = S.Text(b, "large", C.dim)
    x:SetPoint("CENTER")
    x:SetText("\195\151")                                 -- the multiplication sign
    function b:Hover(on) x:SetTextColor(RGBA(on and C.white or C.dim)) end
    Hoverable(b)
    b:SetScript("OnClick", function() parent:Hide() end)
    return b
end

-- box.label is its text, and clicking that ticks it too
function S.Check(parent, text)
    local box = CreateFrame("CheckButton", nil, parent)
    box:SetSize(16, 16)
    S.Box(box, C.well, C.box)
    box:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
    local mark = box:GetCheckedTexture()
    if mark then
        mark:ClearAllPoints()
        mark:SetPoint("CENTER")
        mark:SetSize(24, 24)
        mark:SetDesaturated(true)
        mark:SetVertexColor(RGBA(C.accent))
    end
    box.label = S.Text(box)
    box.label:SetPoint("LEFT", box, "RIGHT", 6, 0)
    -- before: how much is between the box and the label, if something was put there
    function box:SetLabel(label, before)
        self.label:SetText(label)
        local w = self.label:GetStringWidth()
        if type(w) == "number" then self:SetHitRectInsets(-2, -w - (before or 6) - 2, -3, -3) end
    end
    box:SetLabel(text or "")
    function box:Hover(on) self:SetBox(nil, on and C.accent or C.box) end
    Hoverable(box)
    box:SetScript("OnEnable", function(self) self.label:SetTextColor(RGBA(C.text)) end)
    box:SetScript("OnDisable", function(self) self.label:SetTextColor(RGBA(C.off)) end)
    return box
end

-- hint: gray text while it is empty; search: with a magnifier. Add scripts with HookScript, not SetScript.
function S.Input(parent, w, hint, search)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(w or 170, 22)
    S.Box(e, C.well, C.buttonEdge)
    e:SetFontObject(GameFontHighlightSmall)
    e:SetAutoFocus(false)
    e:SetTextInsets(search and 24 or 8, 8, 0, 0)
    if search then
        local glass = e:CreateTexture(nil, "ARTWORK")
        glass:SetTexture("Interface\\Common\\UI-Searchbox-Icon")
        glass:SetSize(14, 14)
        glass:SetPoint("LEFT", 6, -2)
    end
    e.hint = S.Text(e, "small", C.dim)
    e.hint:SetPoint("LEFT", search and 24 or 8, 0)
    e.hint:SetText(hint or "")
    e:SetScript("OnTextChanged", function(self) self.hint:SetShown((self:GetText() or "") == "") end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function(self) self:SetBox(nil, C.accent) end)
    e:SetScript("OnEditFocusLost", function(self) self:SetBox(nil, C.buttonEdge) end)
    return e
end

function S.Slider(parent, w, min, max, step)
    local s = CreateFrame("Slider", nil, parent)
    s:SetOrientation("HORIZONTAL")
    s:SetSize(w or 170, 16)
    s:SetMinMaxValues(min, max)
    s:SetValueStep(step)
    s:SetObeyStepOnDrag(true)
    s:EnableMouse(true)
    local track = S.Fill(s, C.line)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    s:SetThumbTexture(WHITE)
    local thumb = s:GetThumbTexture()
    if thumb then
        thumb:SetSize(8, 14)
        thumb:SetVertexColor(RGBA(C.text))
        local done = S.Fill(s, C.accent, "BORDER")
        done:SetPoint("LEFT")
        done:SetPoint("RIGHT", thumb, "LEFT")
        done:SetHeight(4)
    end
    return s
end

-- buttons for views. style "tabs": underlined words. style "switch": joined boxes.
-- list: { { key, label }, ... }. bar:Select(key) marks one; onPick(key) runs on a click.
function S.Picker(parent, list, onPick, style)
    local bar, x = CreateFrame("Frame", nil, parent), 0
    local tabs = style == "tabs"
    bar.buttons = {}
    for i, item in ipairs(list) do
        local b = CreateFrame("Button", nil, bar)
        local label = S.Text(b, tabs and "normal" or "small", C.dim)
        label:SetPoint("CENTER")
        label:SetText(item[2])
        local w = label:GetStringWidth()
        w = math.ceil(type(w) == "number" and w or 50) + (tabs and 24 or 20)
        b:SetSize(w, tabs and 28 or 22)
        b:SetPoint("LEFT", x, 0)
        x = x + w + (tabs and 4 or -1)
        if tabs then
            b.under = S.Fill(b, C.accent, "ARTWORK")
            b.under:SetPoint("BOTTOMLEFT")
            b.under:SetPoint("BOTTOMRIGHT")
            b.under:SetHeight(2)
        else
            S.Box(b, C.well, C.buttonEdge)
        end
        b.key, b.label = item[1], label
        function b:Paint(on)
            self.on = on
            label:SetTextColor(RGBA(on and C.white or C.dim))
            if tabs then self.under:SetShown(on) else self:SetBox(on and C.selected or C.well) end
        end
        function b:Hover(over) label:SetTextColor(RGBA((over or self.on) and C.white or C.dim)) end
        Hoverable(b)
        b:SetScript("OnClick", function() if onPick then onPick(b.key) end end)
        b:Paint(false)
        bar.buttons[i] = b
    end
    bar:SetSize(math.max(x, 1), tabs and 28 or 22)
    function bar:Select(key)
        self.selected = key
        for _, b in ipairs(self.buttons) do b:Paint(b.key == key) end
    end
    return bar
end

---------------------------------------------------------------------------------------------- lists

-- an item's icon with a thin border. icon:SetItem(id) takes the item's own icon and the color of its quality.
function S.Icon(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size or 20, size or 20)
    S.Box(f, C.well, C.box)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetPoint("TOPLEFT", 1, -1)
    f.tex:SetPoint("BOTTOMRIGHT", -1, 1)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)             -- without the picture's own frame
    function f:SetIcon(texture, edge)
        self.tex:SetTexture(texture or 134400)
        self:SetBox(nil, edge or C.box)
    end
    function f:SetItem(id)
        local q = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
        local c = q and q > 1 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        self:SetIcon(C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id), c and { c.r, c.g, c.b, 1 })
    end
    return f
end

-- stripes, hover and a chosen state for a list row. Call row:Look(i, selected) each time the row is filled.
function S.Row(row)
    local bg = S.Fill(row, C.well)
    bg:SetAllPoints()
    local over = S.Fill(row, C.hover, "BORDER")
    over:SetAllPoints()
    over:Hide()
    local bar = S.Fill(row, C.accent, "ARTWORK")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("BOTTOMLEFT")
    bar:SetWidth(3)
    bar:Hide()
    function row:Look(i, selected)
        bg:SetColorTexture(RGBA(selected and C.selected or i % 2 == 0 and C.stripe or C.well))
        bar:SetShown(selected and true or false)
    end
    -- for a heading between rows
    function row:LookGroup()
        bg:SetColorTexture(RGBA(C.group))
        bar:Hide()
    end
    function row:Hover(on) over:SetShown(on) end
    Hoverable(row)
    return row
end

-- the dark area a list sits in
function S.Well(parent)
    return S.Box(CreateFrame("Frame", nil, parent), C.well, C.line)
end

-- the same area around a list of the game's own (ScrollBox): its rows would cover a border on the list itself
function S.Around(list)
    local f = S.Well(list:GetParent())
    f:SetPoint("TOPLEFT", list, -1, 1)
    f:SetPoint("BOTTOMRIGHT", list, 1, -1)
    list:SetFrameLevel(f:GetFrameLevel() + 1)
    return f
end

-- how wide a frame is now, or a guess while the game doesn't know yet
function S.Wide(frame, guess)
    local w = frame:GetWidth()
    return type(w) == "number" and w > 1 and w or guess
end

-- scroll.child holds the content (child: a frame of your own instead). It is as wide as the scroll area, and the bar
-- follows its height by itself; scroll:Fit() does that at once.
function S.Scroll(parent, child)
    local f = CreateFrame("ScrollFrame", nil, parent)
    f.child = child or CreateFrame("Frame", nil, f)
    f.child:SetSize(10, 10)
    f:SetScrollChild(f.child)
    local bar = CreateFrame("Slider", nil, f)
    bar:SetOrientation("VERTICAL")
    bar:SetPoint("TOPLEFT", f, "TOPRIGHT", 3, 0)
    bar:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", 3, 0)
    bar:SetWidth(6)
    bar:EnableMouse(true)
    bar:SetMinMaxValues(0, 0)
    bar:SetValue(0)
    S.Fill(bar, C.well):SetAllPoints()
    bar:SetThumbTexture(WHITE)
    local thumb = bar:GetThumbTexture()
    if thumb then
        thumb:SetSize(6, 40)
        thumb:SetVertexColor(RGBA(C.box))
    end
    bar:SetScript("OnValueChanged", function(_, v) f:SetVerticalScroll(v) end)
    bar:Hide()
    f.bar = bar
    function f:Fit()
        local range = math.max((self.child:GetHeight() or 0) - (self:GetHeight() or 0), 0)
        bar:SetMinMaxValues(0, range)
        bar:SetValue(math.min(bar:GetValue() or 0, range))
        bar:SetShown(range > 0)
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, d) bar:SetValue((bar:GetValue() or 0) - d * 3 * S.ROW) end)
    f:SetScript("OnSizeChanged", function(self, w)
        if type(w) == "number" and w > 1 then self.child:SetWidth(w) end
        self:Fit()
    end)
    f.child:SetScript("OnSizeChanged", function() f:Fit() end)
    return f
end

-- a box for text of many lines. area.input is the edit box; the view follows its cursor.
function S.Area(parent, w)
    local f = S.Well(parent)
    local e = CreateFrame("EditBox", nil, f)
    e:SetMultiLine(true)
    e:SetAutoFocus(false)
    e:SetFontObject(ChatFontNormal)
    local scroll = S.Scroll(f, e)
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -14, 6)
    e:SetWidth(w - 20)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function() f:SetBox(nil, C.accent) end)
    e:SetScript("OnEditFocusLost", function() f:SetBox(nil, C.line) end)
    e:SetScript("OnCursorChanged", function(_, _, y, _, h)
        local top, room, at = -y, scroll:GetHeight() or 0, scroll.bar:GetValue() or 0
        scroll:Fit()
        if top < at then scroll.bar:SetValue(top)
        elseif top + h > at + room then scroll.bar:SetValue(top + h - room) end
    end)
    f:EnableMouse(true)
    f:SetScript("OnMouseDown", function() e:SetFocus() end)   -- click anywhere in it to type
    f.input, f.scroll = e, scroll
    return f
end

-- a small colored label. tag:Set(text, color of the text, color behind it)
function S.Tag(parent)
    local f = S.Box(CreateFrame("Frame", nil, parent), C.button, C.button)
    f.text = S.Text(f)
    f.text:SetPoint("CENTER")
    f:SetSize(40, 16)
    function f:Set(text, color, fill)
        self.text:SetText(text)
        self.text:SetTextColor(RGBA(color))
        self:SetBox(fill, fill)
        local w = self.text:GetStringWidth()
        self:SetWidth(math.ceil(type(w) == "number" and w or 40) + 12)
    end
    return f
end

-- a thin progress bar. bar:Set(value, max, tick): tick is a gold mark at that value, or nil
function S.Progress(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w or 200, h or 10)
    S.Box(f, C.well, C.line)
    local done, tick = S.Fill(f, C.accent, "ARTWORK"), S.Fill(f, C.tick, "OVERLAY")
    done:SetPoint("TOPLEFT", 1, -1)
    done:SetPoint("BOTTOMLEFT", 1, 1)
    tick:SetSize(2, (h or 10) + 6)
    function f:Set(value, max, at)
        local room = (self:GetWidth() or 0) - 2
        local function Part(v) return max > 0 and math.min(math.max(v / max, 0), 1) or 0 end
        done:SetWidth(math.max(room * Part(value), 0.01))
        done:SetShown(value > 0)
        tick:SetShown(at ~= nil)
        if at then
            tick:ClearAllPoints()
            tick:SetPoint("CENTER", self, "LEFT", 1 + room * Part(at), 0)
        end
    end
    return f
end

-- a small diamond, for the game's skill colors: its shape keeps them apart from the colors of texts
function S.Diamond(parent, size)
    local h = (size or 10) / 2
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(WHITE)
    t:SetSize(h * 2, h * 2)
    if t.SetVertexOffset then                             -- each corner moves to the middle of a side
        t:SetVertexOffset(1, h, 0)
        t:SetVertexOffset(2, 0, h)
        t:SetVertexOffset(3, 0, -h)
        t:SetVertexOffset(4, -h, 0)
    end
    function t:SetSkill(name) self:SetVertexColor(RGBA(S.skill[name] or S.skill.gray)) end
    return t
end

-- a box that asks for attention. n.title and n.body are its two texts.
function S.Notice(parent)
    local f = S.Box(CreateFrame("Frame", nil, parent), C.selected, C.accent)
    f.title = S.Text(f, "normal", C.white)
    f.title:SetPoint("TOPLEFT", 10, -7)
    f.title:SetPoint("RIGHT", -10, 0)
    f.body = S.Text(f)
    f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.body:SetPoint("RIGHT", -10, 0)
    return f
end

---------------------------------------------------------------------------------------------- windows

-- The right and bottom edge and the corner between them change the window's size. sizes: the saved table it is kept in.
local function Resizable(f, o)
    local min = o.min
    f:SetResizable(true)
    f:SetResizeBounds(min[1], min[2])
    local kept = o.sizes and o.sizes[o.name]
    if type(kept) == "table" and tonumber(kept[1]) and tonumber(kept[2]) then
        f:SetSize(math.max(math.min(kept[1], S.Wide(UIParent, 4000)), min[1]), math.max(math.min(kept[2], UIParent:GetHeight() or 4000), min[2]))
    end
    local function Grip(point)
        local g = CreateFrame("Button", nil, f)
        g:SetFrameLevel(f:GetFrameLevel() + 20)           -- above what is in the window
        local function Stop(self)
            if not self.sizing then return end
            self.sizing = false
            self:SetScript("OnUpdate", nil)
            f:StopMovingOrSizing()
            if o.sizes then o.sizes[o.name] = { math.floor(f:GetWidth() + 0.5), math.floor(f:GetHeight() + 0.5) } end
            if o.resized then o.resized(f) end
            if o.moved then o.moved(f) end
        end
        g:SetScript("OnMouseDown", function(self, button)
            if button and button ~= "LeftButton" then return end
            self.sizing, self.wait = true, 0
            f:StartSizing(point)
            self:SetScript("OnUpdate", function(_, elapsed)   -- what's inside follows while you drag
                self.wait = self.wait + elapsed
                if self.wait < 0.05 then return end
                self.wait = 0
                if o.resized then o.resized(f) end
            end)
        end)
        g:SetScript("OnMouseUp", Stop)
        g:SetScript("OnHide", Stop)
        return g
    end
    f.grips = { Grip("RIGHT"), Grip("BOTTOM"), Grip("BOTTOMRIGHT") }
    local right, bottom, corner = f.grips[1], f.grips[2], f.grips[3]
    right:SetPoint("TOPRIGHT", 0, -S.TITLE)
    right:SetPoint("BOTTOMRIGHT", 0, 14)
    right:SetWidth(5)
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT", -14, 0)
    bottom:SetHeight(5)
    for _, g in ipairs({ right, bottom }) do
        local glow = S.Fill(g, C.accent, "ARTWORK")
        glow:SetAllPoints()
        glow:Hide()
        function g:Hover(on) glow:SetShown(on) end
        Hoverable(g)
    end
    corner:SetPoint("BOTTOMRIGHT", -1, 1)
    corner:SetSize(14, 14)
    local marks = {}
    for i = 1, 3 do for k = 1, i do                        -- a small triangle of dots
        local dot = S.Fill(corner, C.box, "ARTWORK")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", -2 - (k - 1) * 4, 2 + (3 - i) * 4)
        marks[#marks + 1] = dot
    end end
    function corner:Hover(on) for _, dot in ipairs(marks) do dot:SetColorTexture(RGBA(on and C.accent or C.box)) end end
    Hoverable(corner)
end

-- The background, title bar and, if asked, footer. f.body is the space between them.
-- o: { name =, parent =, w =, h =, title =, footer = true, strata =, fixed = true (can't be dragged, no Escape),
--      moved = function(f) end (after a drag),
--      min = { w, h } (its size can be changed, down to this), sizes = a saved table to keep the size in, by name,
--      resized = function(f) end (while and after the size changes, for what doesn't follow by its anchors) }
function S.Window(o)
    local f = CreateFrame("Frame", o.name, o.parent or UIParent)
    f:SetSize(o.w, o.h)
    if o.strata or not o.parent then f:SetFrameStrata(o.strata or "HIGH") end
    f:EnableMouse(true)
    if not o.fixed then f:SetToplevel(true) end           -- a click brings all of it in front of the other windows
    S.Box(f, C.window, C.border)
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(S.TITLE)
    if not o.fixed then bar:SetScript("OnShow", function() f:Raise() end) end   -- and so does opening it
    S.Fill(bar, C.title):SetAllPoints()
    S.Line(bar, "BOTTOM")
    local logo = S.Icon(bar, 18)
    logo:SetIcon(ICON, C.accent)
    logo:SetPoint("LEFT", 8, 0)
    f.titleText = S.Text(bar, "normal", C.white)
    f.titleText:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    f.titleText:SetPoint("RIGHT", -30, 0)
    f.titleText:SetWordWrap(false)
    function f:SetTitle(text) self.titleText:SetText(text) end
    f:SetTitle(o.title or "")
    f.close = S.Close(f)
    f.close:SetPoint("TOPRIGHT", -4, -4)
    f.close:SetFrameLevel(bar:GetFrameLevel() + 5)
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", 0, -S.TITLE - 1)
    f.body:SetPoint("BOTTOMRIGHT", 0, o.footer and S.FOOTER + 1 or 1)
    if o.footer then
        f.footer = CreateFrame("Frame", nil, f)
        f.footer:SetPoint("BOTTOMLEFT", 1, 1)
        f.footer:SetPoint("BOTTOMRIGHT", o.min and -9 or -1, 1)   -- its buttons leave the corner free
        f.footer:SetHeight(S.FOOTER)
        local back, line = S.Fill(f, C.footer), S.Fill(f, C.line, "BORDER")
        back:SetPoint("BOTTOMLEFT", 1, 1)
        back:SetPoint("BOTTOMRIGHT", -1, 1)
        back:SetHeight(S.FOOTER)
        line:SetPoint("BOTTOMLEFT", 1, S.FOOTER)
        line:SetPoint("BOTTOMRIGHT", -1, S.FOOTER)
        Thin(line, "SetHeight")
    end
    if not o.fixed then
        f:SetPoint("CENTER")
        f:SetClampedToScreen(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            if o.moved then o.moved(self) end
        end)
        if o.name then tinsert(UISpecialFrames, o.name) end
        if o.min then Resizable(f, o) end
    end
    f:Hide()
    return f
end
