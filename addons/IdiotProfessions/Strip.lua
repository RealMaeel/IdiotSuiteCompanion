-- The next leveling step on the profession window itself: a line along its edge that opens the whole guide. It needs no
-- room beside the window, so it shows wherever that window was moved.
local _, ns = ...

local H, INSIDE = 28, 20
local strip
local line                -- the profession it shows

-- Above the window, else below it, else on its title bar: never over the recipes
local function Place()
    local win = ProfessionsFrame
    local scale = win:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local top, bottom = win:GetTop(), win:GetBottom()
    local side = "above"
    if top and bottom and (top + H + 8) * scale > UIParent:GetHeight() then
        side = (bottom - H - 4) * scale >= 0 and "below" or "inside"
    end
    if side == strip.side then return end
    strip.side = side
    strip:ClearAllPoints()
    if side == "above" then
        strip:SetPoint("BOTTOMLEFT", win, "TOPLEFT", 0, 8)
        strip:SetPoint("BOTTOMRIGHT", win, "TOPRIGHT", 0, 8)
    elseif side == "below" then
        strip:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 0, -4)
        strip:SetPoint("TOPRIGHT", win, "BOTTOMRIGHT", 0, -4)
    else
        strip:SetPoint("TOPLEFT", win, "TOPLEFT", 62, -1)
        strip:SetPoint("TOPRIGHT", win, "TOPRIGHT", -52, -1)
    end
    strip:SetHeight(side == "inside" and INSIDE or H)
    strip.button:SetHeight(side == "inside" and 16 or 20)
end

local function Build()
    local S = IdiotSuiteStyle
    strip = CreateFrame("Button", nil, ProfessionsFrame)
    ns.strip = strip
    S.Box(strip, S.color.window, S.color.accent)
    strip:SetFrameLevel(600)                              -- over the window's title bar, if it has to go there
    strip.button = S.Button(strip, "Leveling guide", 110, 20, true)
    strip.button:SetPoint("RIGHT", -4, 0)
    strip.text = S.Text(strip, "small", S.color.white)
    strip.text:SetPoint("LEFT", 10, 0)
    strip.text:SetPoint("RIGHT", strip.button, "LEFT", -8, 0)
    strip.text:SetWordWrap(false)
    for _, b in ipairs({ strip, strip.button }) do
        b:SetScript("OnClick", function() ns.OpenGuide(line) end)
        S.Tip(b, "Profession leveling guide", function() return strip.tip end)
    end
    strip:SetScript("OnUpdate", function(self, elapsed)   -- the window can be dragged
        self.wait = (self.wait or 0) + elapsed
        if self.wait < 0.2 then return end
        self.wait = 0
        Place()
    end)
end

-- only: work it out again only if another profession was opened
function ns.RefreshStrip(only)
    if not ProfessionsFrame or not ProfessionsFrame:IsVisible() then return end
    if not ns.GuideOn() then
        if strip then strip:Hide() end
        line = nil
        return
    end
    if InCombatLockdown and InCombatLockdown() then return end
    local now = ns.OpenLine()
    if not now or not ns.Skill(now) then                  -- the overview of all professions, or somebody else's
        local mine = ns.MyProfessions()
        now = nil
        for _, p in ipairs(mine) do if not now and ns.HasRoute(p.line) then now = p.line end end
        now = now or mine[1] and mine[1].line
    end
    if only and strip and strip:IsShown() and now == line then return end
    line = now
    local text, tip
    if line then text, tip = ns.NextStep(line) end
    if not text then
        if strip then strip:Hide() end
        return
    end
    if not strip then Build() end
    strip.text:SetText(text)
    strip.tip = tip
    strip.button:SetText(ns.GuideShown() and "Close guide" or "Leveling guide")
    Place()
    strip:Show()
end
ns.OnUpdate(function() ns.RefreshStrip() end)
