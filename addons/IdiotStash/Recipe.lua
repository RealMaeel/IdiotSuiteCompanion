-- Next to the profession window: what the chosen recipe still needs, and where to get it.
local _, ns = ...

local GREEN, AMBER, GRAY, TEAL = "|cff40d060", "|cffffb040", "|cff9a9a9a", "|cff33cc99"
local W, PAD, SHOWN = 280, 12, 3
local panel, form
local times = 1          -- how many of the recipe to count for

---------------------------------------------------------------------------------------------- what is missing

-- What `times` of this recipe need: { { id, name, need, have, missing, bank, others, vendors }, ... }
-- have is what the game itself would let you craft with; bank is what it leaves out.
function ns.Needs(recipeID, times)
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
            m.need = m.need + slot.quantityRequired * times
        end
    end
    for _, m in ipairs(out) do
        local bags, bank = ns.Mine(m.id)
        local usable = ItemUtil and ItemUtil.GetCraftingReagentCount and ItemUtil.GetCraftingReagentCount(m.id) or bags
        m.name, m.have = ns.ItemName(m.id), usable
        m.missing = math.max(m.need - usable, 0)
        m.bank = usable > bags and 0 or bank
        m.others, m.vendors = ns.Others(m.id), ns.Sellers(m.id)
    end
    return out
end

-- The lines under a missing item
function ns.SourceLines(m)
    local lines = {}
    if m.bank > 0 then lines[#lines + 1] = ("%sYour bank:|r %d"):format(GREEN, m.bank) end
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
            GameTooltip:SetItemByID(self.item.id)
            ns.listingVendors = false
            if #list > 1 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Vendors")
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

local function Build(parent)
    panel = CreateFrame("Frame", "IdiotStashRecipe", parent, "BackdropTemplate")
    ns.panel = panel
    panel.rows = {}
    panel:SetSize(W, 100)
    -- beside the window's own side tabs
    panel:SetPoint("TOPLEFT", ProfessionsFrame, "TOPRIGHT", 58, -4)
    panel:SetClampedToScreen(true)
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
        ns.Print("recipe panel hidden. Turn it back on in /istash.")
    end)
    panel.less = Step("-", -1, "Fewer")
    panel.less:SetPoint("TOPLEFT", PAD, -32)
    panel.count = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    panel.count:SetPoint("LEFT", panel.less, "RIGHT", 6, 0)
    panel.more = Step("+", 1, "More")
    panel.more:SetPoint("LEFT", panel.count, "RIGHT", 6, 0)
end

function ns.RefreshRecipe()
    if not form then return end
    local info = form:GetRecipeInfo()
    if info and info.recipeID ~= ns.recipe then ns.recipe, times = info.recipeID, 1 end
    local needs = IdiotStashDB.panel and info and ns.Needs(info.recipeID, times)
    if not needs or #needs == 0 then
        if panel then panel:Hide() end
        return
    end
    if not panel then Build(form:GetParent()) end
    panel.count:SetText("To make " .. times)
    panel.less:SetEnabled(times > 1)
    local y = 60
    for i, m in ipairs(needs) do
        local r = Row(i)
        r.item = m
        local text = ("%s  %s%d / %d|r"):format(m.name, m.missing == 0 and GREEN or AMBER, m.have, m.need)
        if m.missing > 0 then text = text .. "\n" .. table.concat(ns.SourceLines(m), "\n") end
        r.text:SetText(text)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", PAD, -y)
        local h = r.text:GetStringHeight()
        r:SetHeight(h)
        y = y + h + 8
    end
    for i = #needs + 1, #panel.rows do panel.rows[i]:Hide() end
    panel:SetHeight(y + 4)
    panel:Show()
end
ns.OnUpdate(function() if form and form:IsVisible() then ns.RefreshRecipe() end end)

function ns.HookRecipes()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if form or not (page and page.SchematicForm) then return end
    form = page.SchematicForm
    -- Init runs whenever a recipe is chosen or the window opens
    hooksecurefunc(form, "Init", function() pcall(ns.RefreshRecipe) end)
end
