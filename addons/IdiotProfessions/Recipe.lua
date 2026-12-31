-- Next to the profession window: how to learn the chosen recipe, what it still needs, and where to get it.
local _, ns = ...

local GREEN, AMBER, GRAY, TEAL = "|cff40d060", "|cffffb040", "|cff9a9a9a", "|cff33cc99"
local W, PAD, SHOWN = 280, 12, 3
local TABS, GAP = 58, 4   -- the window's own side tabs on its right, and the space left on its left
local panel, form
local times = 1          -- how many of the recipe to count for
local planned            -- what the plan for it had left when last shown

---------------------------------------------------------------------------------------------- what is missing

-- The materials one of this recipe needs: { { id, need }, ... }
function ns.Materials(recipeID)
    local schematic = C_TradeSkillUI.GetRecipeSchematic(recipeID, false)
    local out, byItem = {}, {}
    for _, slot in ipairs(schematic and schematic.reagentSlotSchematics or {}) do
        local r = slot.reagents and slot.reagents[1]
        if slot.required and slot.reagentType == Enum.CraftingReagentType.Basic and r and r.itemID then
            local m = byItem[r.itemID]
            if not m then
                m = { id = r.itemID, need = 0 }
                byItem[r.itemID], out[#out + 1] = m, m
            end
            m.need = m.need + slot.quantityRequired
        end
    end
    return out, schematic
end

-- What `times` of this recipe need: { { id, name, need, have, missing, bank, others, vendors }, ... }
-- have is what the game itself would let you craft with; bank is what it leaves out.
function ns.Needs(recipeID, times)
    local out = ns.Materials(recipeID)
    for _, m in ipairs(out) do
        m.need = m.need * times
        local bags, bank = ns.Mine(m.id)
        local usable = ItemUtil and ItemUtil.GetCraftingReagentCount and ItemUtil.GetCraftingReagentCount(m.id) or bags
        m.name, m.have = ns.ItemName(m.id), usable
        m.missing = math.max(m.need - usable, 0)
        m.bank = usable > bags and 0 or bank
        local me = IdiotStashDB.chars[UnitGUID("player")]
        m.mail = me and me.mail and me.mail[m.id] or 0
        m.others, m.vendors = ns.Others(m.id), ns.Sellers(m.id)
    end
    return out
end

-- The lines under a missing item
function ns.SourceLines(m)
    local lines = {}
    if m.bank > 0 then lines[#lines + 1] = ("%sYour bank:|r %d"):format(GREEN, m.bank) end
    if m.mail > 0 then lines[#lines + 1] = ("%sYour mailbox:|r %d"):format(GREEN, m.mail) end
    for i = 1, math.min(#m.others, SHOWN) do
        local c = m.others[i]
        lines[#lines + 1] = ("%s%s:|r %s%s%s|r"):format(TEAL, c.name, ns.Split(c), GRAY, ns.Ago(c.seen))
    end
    if #m.others > SHOWN then lines[#lines + 1] = ("%s+%d more characters|r"):format(GRAY, #m.others - SHOWN) end
    local vendor = ns.VendorText(m.vendors)
    if vendor then lines[#lines + 1] = AMBER .. "Vendor:|r " .. vendor end
    if #lines == 0 then
        lines[1] = GRAY .. (ns.Library() and "Not on your other characters, and no vendor known.|r"
            or "Not on your other characters.|r")
    end
    return lines
end

---------------------------------------------------------------------------------------------- the panel

local function Row(i)
    local r = panel.rows[i]
    if not r then
        r = CreateFrame("Frame", nil, panel)
        r:SetWidth(W - 2 * PAD)
        r:EnableMouse(true)
        r.text = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        r.text:SetPoint("TOPLEFT")
        r.text:SetWidth(W - 2 * PAD)
        r.text:SetJustifyH("LEFT")
        r.text:SetSpacing(2)
        r:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            local list = self.item.vendors
            ns.listingVendors = #list > 1                 -- the list below says it already
            if self.item.id then
                GameTooltip:SetItemByID(self.item.id)
            elseif #list > 1 then
                GameTooltip:AddLine("Where to learn it")
            else
                return GameTooltip:Hide()
            end
            ns.listingVendors = false
            if #list > 1 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Everyone who has it")
                for n = 1, math.min(#list, 8) do
                    GameTooltip:AddDoubleLine(list[n].name, ns.Place(list[n]), 1, 1, 1, 0.8, 0.8, 0.8)
                end
                if #list > 8 then GameTooltip:AddLine(("and %d more"):format(#list - 8), 0.6, 0.6, 0.6) end
            end
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.rows[i] = r
    end
    r:Show()
    return r
end

local function Step(label, by, tip)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(22, 20)
    b:SetText(label)
    b:SetScript("OnClick", function()
        times = math.max(1, times + by * (IsShiftKeyDown() and 5 or 1))
        ns.RefreshRecipe()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(tip)
        GameTooltip:AddLine("Shift-click: 5 at a time.", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

-- Beside the profession window, on the side with room: right, else left. Players and other addons move that window, and
-- the panel must never cover it, or its recipes can't be clicked. False if neither side has room.
function ns.Dock(panel, W)
    local win = ProfessionsFrame
    local scale = win:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local left, right = win:GetLeft(), win:GetRight()
    if not left or not right then return false end        -- not on screen yet
    local side
    if (right + TABS + W) * scale <= UIParent:GetWidth() then
        side = "right"
    elseif (left - GAP - W) * scale >= 0 then
        side = "left"
    end
    if side and side ~= panel.side then
        panel:ClearAllPoints()
        if side == "right" then
            panel:SetPoint("TOPLEFT", win, "TOPRIGHT", TABS, -4)
        else
            panel:SetPoint("TOPRIGHT", win, "TOPLEFT", -GAP, -4)
        end
    end
    panel.side = side
    return side ~= nil
end

local function Build(parent)
    panel = CreateFrame("Frame", "IdiotStashRecipe", parent, "BackdropTemplate")
    ns.panel = panel
    panel.rows = {}
    panel:SetSize(W, 100)
    -- the window can be dragged while the panel is open
    panel:SetScript("OnUpdate", function(self, elapsed)
        self.wait = (self.wait or 0) + elapsed
        if self.wait < 0.2 then return end
        self.wait = 0
        if not ns.Dock(self, W) then self:Hide() end
    end)
    panel:EnableMouse(true)
    panel:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    panel:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
    panel.title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", PAD, -PAD)
    panel.title:SetText("Where to get it")
    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        IdiotStashDB.panel = false
        ns.RefreshRecipe()
        ns.NotifySoon()
        ns.Print("recipe panel hidden. Turn it back on in /iprof.")
    end)
    panel.swap = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.swap:SetSize(104, 20)
    panel.swap:SetText("Leveling guide")
    panel.swap:SetPoint("TOPRIGHT", -26, -4)
    panel.swap:SetScript("OnClick", function()
        ns.planning = true
        ns.RefreshRecipe()
    end)
    panel.swap:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Leveling guide")
        GameTooltip:AddLine("The cheapest route to level this profession, step by step. What you and your other characters "
            .. "already have counts as free.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    panel.swap:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.less = Step("-", -1, "Fewer")
    panel.less:SetPoint("TOPLEFT", PAD, -32)
    panel.count = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    panel.count:SetPoint("LEFT", panel.less, "RIGHT", 6, 0)
    panel.more = Step("+", 1, "More")
    panel.more:SetPoint("LEFT", panel.count, "RIGHT", 6, 0)
    panel.plan = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.plan:SetSize(92, 20)
    panel.plan:SetPoint("TOPRIGHT", -PAD, -32)
    panel.plan:SetScript("OnClick", function()
        local p = ns.PlanFor(ns.recipe)
        if not p or ns.PlanLeft(p) ~= times then ns.StartPlan(ns.recipe, times, ns.recipeName) end
        ns.TogglePlan(true)
        ns.RefreshRecipe()
    end)
    panel.plan:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Shopping plan")
        GameTooltip:AddLine("Remembers what you want to make here. Every character you log in to is told exactly what to send, "
            .. "and what is already in the mail isn't asked for again.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    panel.plan:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function ns.RefreshRecipe()
    if not form then return end
    local info = form:GetRecipeInfo()
    if info and info.recipeID ~= ns.recipe then
        local p = ns.PlanFor(info.recipeID)
        ns.recipe, ns.recipeName, times = info.recipeID, info.name, p and math.max(ns.PlanLeft(p), 1) or 1
        planned = nil
    end
    local p = ns.recipe and ns.PlanFor(ns.recipe)
    local left = p and ns.PlanLeft(p)
    if left and planned == times then times = left end    -- crafting one counts the number down
    planned = left
    if IdiotStashDB.panel and info and ns.planning and ns.GuideOn() then
        if panel then panel:Hide() end
        if not ns.DockGuide(form:GetParent()) then ns.TellNoRoom() end
        return
    end
    if ns.guidePanel then ns.guidePanel:Hide() end
    local needs = IdiotStashDB.panel and info and ns.Needs(info.recipeID, times)
    local learn = needs and ns.LearnRows(info) or {}
    if not needs or #needs + #learn == 0 then
        if panel then panel:Hide() end
        return
    end
    if not panel then Build(form:GetParent()) end
    panel.count:SetText("To make " .. times)
    panel.less:SetEnabled(times > 1)
    panel.plan:SetShown(#needs > 0 and IdiotStashDB.shopPlan ~= false)
    panel.swap:SetShown(ns.GuideOn())
    panel.plan:SetText(not p and "Start plan" or left ~= times and "Update plan" or "Show plan")
    local y = 60
    for i, m in ipairs(needs) do
        m.text = ("%s  %s%d / %d|r"):format(m.name, m.missing == 0 and GREEN or AMBER, m.have, m.need)
        if m.missing > 0 then m.text = m.text .. "\n" .. table.concat(ns.SourceLines(m), "\n") end
        learn[#learn + 1] = m
    end
    for i, m in ipairs(learn) do
        local r = Row(i)
        r.item = m
        r.text:SetText(m.text)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", PAD, -y)
        local h = r.text:GetStringHeight()
        r:SetHeight(h)
        y = y + h + 8
    end
    for i = #learn + 1, #panel.rows do panel.rows[i]:Hide() end
    panel:SetHeight(y + 4)
    local room = ns.Dock(panel, W)
    panel:SetShown(room)
    if not room then ns.TellNoRoom() end
end

function ns.TellNoRoom()
    if not ns.toldNoRoom then
        ns.toldNoRoom = true
        ns.Print("no room beside the profession window for the recipe panel. Move the window, or point at a material instead.")
    end
end
ns.OnUpdate(function() if form and form:IsVisible() then ns.RefreshRecipe() end end)

-- The skill line of the profession that is open
function ns.OpenLine()
    local base = C_TradeSkillUI.GetBaseProfessionInfo and C_TradeSkillUI.GetBaseProfessionInfo()
    local id = base and base.professionID
    if id and ns.Tiers[id] then return id end
    return ns.recipe and (ns.RecipeFacts(ns.recipe)) or nil
end

function ns.HookRecipes()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if form or not (page and page.SchematicForm) then return end
    form = page.SchematicForm
    -- Init runs whenever a recipe is chosen or the window opens
    hooksecurefunc(form, "Init", function() pcall(ns.RefreshRecipe) end)
end
