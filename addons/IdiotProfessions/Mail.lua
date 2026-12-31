-- What is on its way in the mail, and filling in a mail with exactly what a plan asks for.
-- A sent item is in nobody's bags until the other character takes it out, so it is counted here in between:
-- IdiotStashDB.chars[GUID].mail = { [itemID] = count }. Sending adds to it, and opening that character's mailbox
-- replaces it with what is really there.
local _, ns = ...
local issecret = ns.issecret

local SLOTS = ATTACHMENTS_MAX_SEND or 12
local TRIES, WAIT = 12, 0.4
local pending                                             -- the mail being sent: { char, items }

---------------------------------------------------------------------------------------------- counting

-- "Mira Vale", "mira-vale" and "Mira" (if you have only one Mira) all find her
local function Find(name)
    if type(name) ~= "string" or issecret(name) then return nil end
    local function Key(s) return (s:lower():gsub("[%s%-]+", " "):gsub("^ ", ""):gsub(" $", "")) end
    local key, realm, faction = Key(name), GetRealmName(), (UnitFactionGroup("player"))
    local found, first, firsts = nil, nil, 0
    for _, c in pairs(IdiotStashDB.chars) do
        if c.realm == realm and c.faction == faction and c.name then
            local k = Key(c.name)
            if k == key or k .. " " .. Key(realm) == key then found = c end
            if k:match("^%S+") == key then first, firsts = c, firsts + 1 end
        end
    end
    return found or (firsts == 1 and first or nil)
end

-- What is attached to the mail being written: { [itemID] = count }
function ns.Attached()
    local out, free = {}, 0
    for i = 1, SLOTS do
        local _, id, _, n = GetSendMailItem(i)
        if id and not issecret(id) and not issecret(n) then
            out[id] = (out[id] or 0) + (n or 1)
        else
            free = free + 1
        end
    end
    return out, free
end

local function Sending(to)
    pending = nil
    local cod = GetSendMailCOD and GetSendMailCOD() or 0
    local char, items = Find(to), ns.Attached()
    if char and cod == 0 and next(items) then pending = { char = char, items = items } end
end

local function Sent()
    if not pending then return end
    local mail = pending.char.mail or {}
    pending.char.mail = mail
    for id, n in pairs(pending.items) do mail[id] = (mail[id] or 0) + n end
    pending = nil
end

function ns.RecordMail()
    if not ns.mailOpen then return end
    local me = IdiotStashDB.chars[UnitGUID("player")]
    local shown, total = GetInboxNumItems()
    if not me or issecret(shown) or issecret(total) then return end
    local have = {}
    for i = 1, shown or 0 do
        local _, _, _, _, _, cod = GetInboxHeaderInfo(i)
        if issecret(cod) then return end
        if (cod or 0) == 0 then                           -- not yours until you pay
            for slot = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
                local _, id, _, n, _, _, currency = GetInboxItem(i, slot)
                if issecret(id) or issecret(n) then return end
                if id and not currency then have[id] = (have[id] or 0) + (n or 1) end
            end
        end
    end
    -- a very full mailbox only shows its first mails: don't forget the rest
    if (total or 0) > (shown or 0) then
        for id, n in pairs(me.mail or {}) do have[id] = math.max(have[id] or 0, n) end
    end
    me.mail = have
end

---------------------------------------------------------------------------------------------- filling in

local filling                                             -- waiting for a split stack: { tries, to, items }

local function Bags()
    local out = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0) do out[#out + 1] = bag end
    return out
end

local function EmptySlot(taken)
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local _, family = C_Container.GetContainerNumFreeSlots(bag)
        if (family or 0) == 0 then
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                if not C_Container.GetContainerItemInfo(bag, slot) and not taken[bag * 100 + slot] then
                    taken[bag * 100 + slot] = true
                    return bag, slot
                end
            end
        end
    end
end

-- Attaches what is still missing, whole stacks first. A stack that is too big is split into an empty bag slot; the
-- game needs a moment for that. True while there is something to wait for.
local function Attach()
    local have, free = ns.Attached()
    local taken, waiting = {}, false
    for _, it in ipairs(filling.items) do
        local left, stacks, locked = it.n - (have[it.id] or 0), {}, 0
        for _, bag in ipairs(Bags()) do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local s = C_Container.GetContainerItemInfo(bag, slot)
                if s and s.itemID == it.id and s.isLocked then
                    locked = locked + (s.stackCount or 1)
                elseif s and s.itemID == it.id and not s.isBound then
                    stacks[#stacks + 1] = { bag = bag, slot = slot, n = s.stackCount or 1 }
                end
            end
        end
        -- attached stacks are locked; any more than those is a split still on its way
        if left > 0 and locked > (have[it.id] or 0) then left, waiting = 0, true end
        table.sort(stacks, function(a, b)
            if a.n ~= b.n then return a.n > b.n end
            return a.bag * 100 + a.slot < b.bag * 100 + b.slot
        end)
        for _, s in ipairs(stacks) do
            if left > 0 and s.n <= left then
                if free == 0 then
                    ns.Print("this mail is full. Send it, then fill in the next one.")
                    return false
                end
                ClearCursor()
                C_Container.PickupContainerItem(s.bag, s.slot)
                ClickSendMailItemButton()
                left, free, s.n = left - s.n, free - 1, 0
            end
        end
        local small = stacks[#stacks]
        for i = #stacks, 1, -1 do
            if stacks[i].n > left then small = stacks[i]; break end
        end
        if left > 0 and small and small.n > left then
            local bag, slot = EmptySlot(taken)
            if not bag then
                ns.Print(("no empty bag slot to split off %d %s. Make room and try again."):format(left, ns.ItemName(it.id)))
                return false
            end
            ClearCursor()
            C_Container.SplitContainerItem(small.bag, small.slot, left)
            C_Container.PickupContainerItem(bag, slot)
            waiting = true
        end
    end
    return waiting
end

local function Continue()
    if not filling then return end
    filling.tries = filling.tries + 1
    if not ns.mailOpen or not SendMailFrame:IsShown() or SendMailNameEditBox:GetText() ~= filling.to
        or filling.tries > TRIES or not Attach() then
        filling = nil
    else
        C_Timer.After(WAIT, Continue)
    end
end

-- Writes the name and attaches the items ({ { id, n }, ... }). Never presses Send.
function ns.FillMail(to, items)
    if filling then return end
    if not ns.mailOpen or not MailFrame or not MailFrame:IsShown() then
        return ns.Print("this needs the game's own mail window.")
    end
    if InCombatLockdown() then return ns.Print("not while in combat.") end
    if not SendMailFrame:IsShown() then MailFrameTab_OnClick(nil, 2) end
    SendMailNameEditBox:SetText(to)
    filling = { tries = 1, to = to, items = items }
    if Attach() then C_Timer.After(WAIT, Continue) else filling = nil end
    ns.NotifySoon()
end

---------------------------------------------------------------------------------------------- events

local f = CreateFrame("Frame")
ns.mailEvents = f
for _, e in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS",
                     "MAIL_FAILED" }) do
    pcall(f.RegisterEvent, f, e)
end
f:SetScript("OnEvent", function(_, event)
    if not (IdiotStashDB and IdiotStashDB.chars) then return end
    if event == "MAIL_SHOW" then
        ns.mailOpen = true
        ns.MailOpened()
    elseif event == "MAIL_CLOSED" then
        ns.mailOpen, filling, pending = false, nil, nil
        ns.MailClosed()
    elseif event == "MAIL_INBOX_UPDATE" then
        ns.RecordMail()
    elseif event == "MAIL_SEND_SUCCESS" then
        Sent()
    elseif event == "MAIL_FAILED" then
        pending = nil
    end
    ns.NotifySoon()
end)
if SendMail then hooksecurefunc("SendMail", function(to) pcall(Sending, to) end) end
