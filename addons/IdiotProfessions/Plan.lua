-- A shopping plan: "make 5 of this", started at the profession window and kept for every character. It shares out what
-- is needed once, so each character is told exactly what to send and nothing is asked for twice.
--
-- IdiotStashDB.plans = { { guid = who crafts, recipe, name, want, made, mats = { { id, need = for one } } }, ... }
-- IdiotStashDB.chars[GUID].own = { [itemID] = count }: what a crafter has of the plan's materials, soulbound included
local _, ns = ...

local GREEN, AMBER, GRAY, TEAL, GOLD = "|cff40d060", "|cffffb040", "|cff9a9a9a", "|cff33cc99", "|cffffd100"
local W, H, PAD = 330, 400, 12
local win

---------------------------------------------------------------------------------------------- plans

local function Find(guid, recipe)
    for i, p in ipairs(IdiotStashDB.plans) do
        if p.guid == guid and p.recipe == recipe then return p, i end
    end
end

function ns.PlanFor(recipe) return Find(UnitGUID("player"), recipe) end
function ns.PlanLeft(p) return math.max(p.want - p.made, 0) end

-- Plans `times` more of a recipe on this character; an existing plan for it is changed
function ns.StartPlan(recipe, times, name)
    local mats = ns.Materials(recipe)
    if #mats == 0 then return end
    local p = ns.PlanFor(recipe)
    if not p then
        p = { guid = UnitGUID("player"), recipe = recipe, made = 0 }
        table.insert(IdiotStashDB.plans, p)
    end
    p.name, p.mats, p.want = name or p.name or "?", mats, p.made + times
    ns.RecordBags()
    ns.RecordOwn()
    ns.NotifySoon()
end

function ns.EndPlan(p)
    for i, q in ipairs(IdiotStashDB.plans) do
        if q == p then table.remove(IdiotStashDB.plans, i); break end
    end
    ns.NotifySoon()
end

function ns.EndPlansOf(guid)
    for i = #IdiotStashDB.plans, 1, -1 do
        if IdiotStashDB.plans[i].guid == guid then table.remove(IdiotStashDB.plans, i) end
    end
end

-- What this character holds for its own plans, straight from the game
function ns.RecordOwn()
    local guid = UnitGUID("player")
    local me = IdiotStashDB.chars[guid]
    if not me then return end
    local own
    for _, p in ipairs(IdiotStashDB.plans) do
        if p.guid == guid then
            own = own or {}
            for _, m in ipairs(p.mats) do
                local bags, bank = ns.Mine(m.id)
                own[m.id] = bags + bank
            end
        end
    end
    me.own = own
end

---------------------------------------------------------------------------------------------- sharing out

local PLACES = { "bound", "bags", "bank", "mail" }

-- Takes up to n from what a character has left. bound is what only they can use themselves.
local function Take(pool, n, self)
    local got = { n = 0 }
    for _, place in ipairs(PLACES) do
        if place ~= "bound" or self then
            local t = math.min(pool[place], n - got.n)
            pool[place], got[place], got.n = pool[place] - t, t, got.n + t
        end
    end
    return got
end

-- Every plan you can do something for here, with who gives what:
-- { { plan, char, left, items = { { id, name, need, own, mail, from = { { guid, name, n, bags, bank, mail } }, get } } } }
function ns.ShareOut()
    local realm, faction = GetRealmName(), (UnitFactionGroup("player"))
    local pools, out = {}, {}
    local function Pool(guid, item)
        local key = guid .. ":" .. item
        if not pools[key] then
            local c = IdiotStashDB.chars[guid]
            local p = { bound = 0, bags = c.bags[item] or 0, bank = c.bank and c.bank[item] or 0,
                        mail = c.mail and c.mail[item] or 0 }
            local own = c.own and c.own[item]
            if own then
                -- the game's own count beats the bank as last seen
                p.bound = math.max(own - p.bags - p.bank, 0)
                p.bank = math.min(p.bank, math.max(own - p.bags, 0))
            end
            pools[key] = p
        end
        return pools[key]
    end
    -- first everyone keeps what they need themselves, so two crafters don't mail the same thing back and forth
    for _, plan in ipairs(IdiotStashDB.plans) do
        local c = IdiotStashDB.chars[plan.guid]
        if c and c.realm == realm and c.faction == faction then
            local e = { plan = plan, char = c, left = ns.PlanLeft(plan), items = {} }
            for _, m in ipairs(plan.mats) do
                local need = m.need * e.left
                local got = Take(Pool(plan.guid, m.id), need, true)
                e.items[#e.items + 1] = { id = m.id, name = ns.ItemName(m.id), need = need, own = got.n - got.mail,
                                          mail = got.mail, from = {}, get = need - got.n }
            end
            out[#out + 1] = e
        end
    end
    for _, e in ipairs(out) do
        for _, it in ipairs(e.items) do
            local givers = {}
            for guid, c in pairs(it.get > 0 and IdiotStashDB.chars or {}) do
                if guid ~= e.plan.guid and c.realm == realm and c.faction == faction then
                    local p = Pool(guid, it.id)
                    local n = p.bags + p.bank + p.mail
                    if n > 0 then givers[#givers + 1] = { guid = guid, name = c.name or "?", pool = p, total = n } end
                end
            end
            table.sort(givers, function(a, b)               -- fewest mails: whoever has most goes first
                if a.total ~= b.total then return a.total > b.total end
                return a.name < b.name
            end)
            for _, g in ipairs(givers) do
                if it.get > 0 then
                    local got = Take(g.pool, it.get, false)
                    it.get = it.get - got.n
                    got.guid, got.name = g.guid, g.name
                    it.from[#it.from + 1] = got
                end
            end
        end
    end
    return out
end

-- What the character you're on has to send: { { guid, name, items = { { id, name, n, bags, bank, mail } } }, ... }
function ns.ToSend(shares)
    local me, out, by = UnitGUID("player"), {}, {}
    for _, e in ipairs(shares or ns.ShareOut()) do
        for _, it in ipairs(e.items) do
            for _, g in ipairs(it.from) do
                if g.guid == me then
                    local to = by[e.plan.guid]
                    if not to then
                        to = { guid = e.plan.guid, name = e.char.name or "?", items = {}, byItem = {} }
                        by[e.plan.guid], out[#out + 1] = to, to
                    end
                    local s = to.byItem[it.id]
                    if not s then
                        s = { id = it.id, name = it.name, n = 0, bags = 0, bank = 0, mail = 0 }
                        to.byItem[it.id], to.items[#to.items + 1] = s, s
                    end
                    for _, k in ipairs({ "n", "bags", "bank", "mail" }) do s[k] = s[k] + g[k] end
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------------------------- in words

local function List(items)
    local out = {}
    for _, it in ipairs(items) do out[#out + 1] = ("%d %s"):format(it.n, it.name) end
    return table.concat(out, ", ")
end

-- " (2 in your bank, 1 in your mailbox)" for what has to be fetched before it can be sent
local function Fetch(s)
    local out = {}
    if s.bank > 0 then out[1] = s.bank .. " in your bank" end
    if s.mail > 0 then out[#out + 1] = s.mail .. " in your mailbox" end
    return #out > 0 and (" %s(%s)|r"):format(AMBER, table.concat(out, ", ")) or ""
end

-- The rows of the plan window: { { text, plan = for the End button, gap }, ... }
function ns.PlanRows()
    local shares, me, out = ns.ShareOut(), UnitGUID("player"), {}
    local function Add(text, plan) out[#out + 1] = { text = text, plan = plan } end
    local writing = ns.mailOpen and SendMailFrame and SendMailFrame:IsShown()
    local attached = writing and ns.Attached() or {}
    for i, to in ipairs(ns.ToSend(shares)) do
        local lines = { ("%sSend to %s|r"):format(GOLD, to.name) }
        for _, s in ipairs(to.items) do
            local line = ("%d  %s%s"):format(s.n, s.name, Fetch(s))
            local n = i == 1 and attached[s.id]
            if n then
                line = line .. "  " .. (n == s.n and GREEN .. n .. " attached|r"
                    or n < s.n and AMBER .. n .. " attached|r" or ("|cffff5050%d attached, %d too many|r"):format(n, n - s.n))
            end
            lines[#lines + 1] = line
        end
        Add(table.concat(lines, "\n"))
    end
    for _, e in ipairs(shares) do
        local mine = e.plan.guid == me
        local who = mine and "You" or e.char.name or "?"
        local lines = { ("%s%d x %s|r"):format(GOLD, e.plan.want, e.plan.name),
            ("%s%s, %d made|r"):format(GRAY, mine and "You craft it" or who .. " crafts it", e.plan.made) }
        for _, it in ipairs(e.items) do
            local there = it.own + it.mail
            lines[#lines + 1] = ("%s  %s%d / %d|r"):format(it.name, there >= it.need and GREEN or AMBER, there, it.need)
            if it.mail > 0 then
                lines[#lines + 1] = ("    %s%d of them in %s mailbox|r"):format(TEAL, it.mail, mine and "your" or "their")
            end
            for _, g in ipairs(it.from) do
                lines[#lines + 1] = ("    %s%s|r"):format(TEAL, g.guid == me and "You send " .. g.n
                    or ("%s sends %d (%s)"):format(g.name, g.n, ns.Split(g)))
            end
            if it.get > 0 then
                local vendor = ns.VendorText(ns.Sellers(it.id))
                lines[#lines + 1] = ("    %sStill to get: %d|r%s"):format(AMBER, it.get, vendor and ". Vendor: " .. vendor or "")
            end
        end
        Add(table.concat(lines, "\n"), e.plan)
    end
    if #shares == 0 then
        Add("No plan yet. Open a profession, pick a recipe, set how many you want and press Start plan.")
        return out
    end
    local unseen, realm, faction = {}, GetRealmName(), (UnitFactionGroup("player"))
    for _, c in pairs(IdiotStashDB.chars) do
        if c.realm == realm and c.faction == faction and not c.bank then unseen[#unseen + 1] = c.name or "?" end
    end
    if #unseen > 0 then
        table.sort(unseen)
        Add(("%sBanks not counted yet, open them once: %s|r"):format(GRAY, table.concat(unseen, ", ")))
    end
    return out
end

-- One chat line after logging in, or nil
function ns.Reminder()
    local shares, me, out = ns.ShareOut(), UnitGUID("player"), {}
    for _, to in ipairs(ns.ToSend(shares)) do
        out[#out + 1] = ("send %s to %s"):format(List(to.items), to.name)
    end
    for _, e in ipairs(shares) do
        if e.plan.guid == me then
            local short, mail = false, 0
            for _, it in ipairs(e.items) do
                short, mail = short or it.own + it.mail < it.need, mail + it.mail
            end
            if mail > 0 then out[#out + 1] = ("materials for %s are in your mailbox"):format(e.plan.name) end
            if not short then out[#out + 1] = ("you have everything for %d x %s"):format(e.left, e.plan.name) end
        end
    end
    return #out > 0 and "shopping plan: " .. table.concat(out, "; ") .. ". Details: /iprof plan" or nil
end

---------------------------------------------------------------------------------------------- the window

local function Row(i)
    local r = win.rows[i]
    if not r then
        r = CreateFrame("Frame", nil, win.child)
        r:SetWidth(W - 56)
        r.text = r:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        r.text:SetPoint("TOPLEFT")
        r.text:SetWidth(W - 56)
        r.text:SetJustifyH("LEFT")
        r.text:SetSpacing(3)
        r.done = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
        r.done:SetSize(48, 18)
        r.done:SetPoint("TOPRIGHT", 0, 3)
        r.done:SetText("End")
        r.done:SetScript("OnClick", function() ns.EndPlan(r.plan) end)
        r.done:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine("End this plan")
            GameTooltip:AddLine("Only the plan goes away. Mail you already sent stays sent.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        r.done:SetScript("OnLeave", function() GameTooltip:Hide() end)
        win.rows[i] = r
    end
    r:Show()
    return r
end

local function Build()
    win = CreateFrame("Frame", "IdiotStashPlan", UIParent, "BasicFrameTemplateWithInset")
    ns.planWin = win
    win.rows = {}
    win:SetSize(W, H)
    local at = IdiotStashDB.planAt
    if at then win:SetPoint(at[1], UIParent, at[2], at[3], at[4]) else win:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 420, -110) end
    win:SetFrameStrata("HIGH")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rel, x, y = self:GetPoint()
        IdiotStashDB.planAt = { p, rel, x, y }
    end)
    win:Hide()
    tinsert(UISpecialFrames, "IdiotStashPlan")
    local title = win:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Shopping plan")
    local scroll = CreateFrame("ScrollFrame", nil, win, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", PAD, -32)
    scroll:SetPoint("BOTTOMRIGHT", -32, 40)
    win.child = CreateFrame("Frame", nil, scroll)
    win.child:SetSize(W - 50, 10)
    scroll:SetScrollChild(win.child)
    win.hint = win:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    win.hint:SetPoint("BOTTOMLEFT", PAD + 2, 16)
    win.fill = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.fill:SetSize(130, 22)
    win.fill:SetPoint("BOTTOMRIGHT", -12, 11)
    win.fill:SetText("Fill in the mail")
    win.fill:SetScript("OnClick", function() ns.FillNext() end)
    win.fill:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Fill in the mail")
        GameTooltip:AddLine("Writes the name and attaches exactly what is asked for from your bags, splitting a stack if it has to. "
            .. "You check it and press Send.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    win.fill:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win:SetScript("OnShow", function() ns.RefreshPlan() end)
end

-- The first character that something in your bags is meant for
local function Next()
    for _, to in ipairs(ns.ToSend()) do
        local items = {}
        for _, s in ipairs(to.items) do
            if s.bags > 0 then items[#items + 1] = { id = s.id, n = s.bags } end
        end
        if #items > 0 then return to, items end
    end
end

function ns.FillNext()
    local to, items = Next()
    if to then ns.FillMail(to.name, items) end
end

function ns.RefreshPlan()
    if not win or not win:IsShown() then return end
    local rows, y = ns.PlanRows(), 4
    for i, d in ipairs(rows) do
        local r = Row(i)
        r.plan = d.plan
        r.text:SetText(d.text)
        r.text:SetWidth(d.plan and W - 108 or W - 56)     -- room for the End button
        r.done:SetShown(d.plan ~= nil)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 4, -y)
        local h = r.text:GetStringHeight()
        r:SetHeight(h)
        y = y + h + 14
    end
    for i = #rows + 1, #win.rows do win.rows[i]:Hide() end
    win.child:SetHeight(y)
    local sending = #ns.ToSend() > 0
    win.fill:SetShown(sending and ns.mailOpen or false)
    win.fill:SetEnabled(Next() ~= nil)
    win.hint:SetText(sending and not ns.mailOpen and "Go to a mailbox to send." or "")
end

function ns.TurnOnPlan(on)
    IdiotStashDB.shopPlan = on
    if not on and win then win:Hide() end
    ns.NotifySoon()
end

function ns.TogglePlan(show)
    if IdiotStashDB.shopPlan == false then return IdiotSuiteButton.SayOff("The shopping plan") end
    if not win then Build() end
    if show == nil then show = not win:IsShown() end
    win:SetShown(show)
end

function ns.MailOpened()
    if IdiotStashDB.shopPlan == false then return end
    local wanted = #ns.ToSend() > 0
    for _, e in ipairs(ns.ShareOut()) do
        if e.plan.guid == UnitGUID("player") then
            for _, it in ipairs(e.items) do wanted = wanted or it.mail > 0 end
        end
    end
    if wanted and not (win and win:IsShown()) then
        ns.TogglePlan(true)
        ns.planByMail = true
    end
end

function ns.MailClosed()
    if ns.planByMail and win then win:Hide() end
    ns.planByMail = false
end

ns.OnUpdate(function()
    if ns.ready then ns.RecordOwn() end
    ns.RefreshPlan()
end)

---------------------------------------------------------------------------------------------- progress

local f, lastCast = CreateFrame("Frame"), nil
ns.planEvents = f
f:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
f:SetScript("OnEvent", function(_, event, a, b, c)
    if not (IdiotStashDB and IdiotStashDB.plans) then return end
    if event == "PLAYER_ENTERING_WORLD" then
        if b or #IdiotStashDB.plans == 0 then return end  -- a /reload
        C_Timer.After(5, function()
            if ns.reminded then return end
            if IdiotStashDB.shopPlan == false then return end
            ns.reminded = true
            ns.RecordOwn()
            local text = ns.Reminder()
            if text then ns.Print(text) end
        end)
    elseif a == "player" and not ns.issecret(c) and not ns.issecret(b) and b ~= lastCast then
        local p = ns.PlanFor(c)                           -- a recipe's id is the spell that crafts it
        if not p then return end
        lastCast = b
        p.made = p.made + 1
        if p.made >= p.want then
            if IdiotStashDB.shopPlan ~= false then ns.Print(("plan finished: %d x %s."):format(p.want, p.name)) end
            ns.EndPlan(p)
        end
        ns.NotifySoon()
    end
end)
