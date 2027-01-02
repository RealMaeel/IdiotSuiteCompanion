-- Where the items come from that a quest asks for: which mob, object or vendor has them and where, which quest gives them, or who
-- makes them. Shown on the quest's tooltip in the quest log and the tracker, on the item itself, in the guide window, and in the
-- next-stop box when you are where one can be had.
--
-- The answers come from QuestieDB at run time. Crafted items come from Idiot Professions when it's there (IdiotSuiteButton.makers).
-- What neither knows is learned from play: IdiotPrepDB.found = { [itemID] = { [who had it] = { how = "drop", "object" or "talk", name, zone } } }
local _, ns = ...

local S = {}
ns.Sources = S

local MANY = 40          -- dropped by more kinds of mobs than this: it drops all over the world
local KEEP = 20          -- seconds the list of items to mark is kept
local STALE = 600        -- seconds an answer is kept, unless a quest it depends on moves on
local WAYS = 2           -- ways shown for one item

-- What no data lists as having a source, and the game itself doesn't say. Short, by hand, from common knowledge of Classic.
local BY_HAND = {}
local function Hand(text, ids) for id in ids:gmatch("%d+") do BY_HAND[tonumber(id)] = text end end
Hand("from disenchanting gear (Enchanting)", [[10940 11083 11137 11176 16204 10938 10939 10998 11082 11134 11135 11174 11175 16202 16203
  10978 11084 11138 11139 11177 11178 14343 14344 20725]])
Hand("a fish, caught with Fishing", "5095 6717 6718 12238 13422 13755 13757 13890 19805 19806 19807")
Hand("skinned from The Beast inside Blackrock Spire", "12731")
Hand("skinned from Core Hounds inside Molten Core", "17012")
Hand("skinned from high-level scorpids", "15408")
Hand("from plants in Felwood", "11951 11952")
Hand("from a Warlock's Drain Soul", "6265")
for id = 22349, 22372 do BY_HAND[id] = "from bosses inside Naxxramas" end
Hand("from battlegrounds", "20558 20559 20560 19322 19725 20256 274895")

local function Done(id) return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false end
local function On(id) return C_QuestLog.IsOnQuest(id) and true or false end
local function Side() return (UnitFactionGroup("player") or ""):sub(1, 1) end
local function Zone(area) return area and area > 0 and C_Map.GetAreaInfo(area) or nil end
local function Count(item, bank) return C_Item.GetItemCount and C_Item.GetItemCount(item, bank) or 0 end

---------------------------------------------------------------------------------------------- where something stands

-- { zone = its name, home = in the quest's own zone, inside, x, y (only when it stands in one place) }, or nil
local function Stands(entity, id, home)
    local best
    for area, list in pairs(entity.spawns(id) or {}) do
        local at, parent = list[1], ns.ParentZone(area)
        local inside = at and at[1] and at[1] <= 0 or false
        local p = { zone = Zone(inside and area or parent) or Zone(parent), home = parent == home or area == home, n = #list, inside = inside, area = area }
        if at and not inside and #list == 1 then p.x, p.y = at[1], at[2] end
        if p.zone and (not best or p.home and not best.home or p.home == best.home and (p.n > best.n or p.n == best.n and area < best.area)) then best = p end
    end
    return best
end

local function At(p)
    if not p then return "" end
    return (p.inside and " inside " or " in ") .. p.zone .. (p.x and (" (%.0f, %.0f)"):format(p.x, p.y) or "")
end

-- of several that have it, the best one or two in the same place: { name, place, rate }
local function Best(entity, ids, item, home)
    local list, side = {}, Side()
    local mob = entity == ns.lib.Npc
    for i, id in ipairs(ids) do
        if i > 3 * MANY then break end
        -- of very many, only those of the quest's own zone: looking at all would be felt
        local at = i > MANY and mob and entity.zoneID(id)
        if i > MANY and not (at and home and ns.ParentZone(at) == home) then id = nil end
        local friends = id and mob and entity.friendlyToFaction(id)
        local p, name = id and Stands(entity, id, home), id and entity.name(id)
        if name and not (friends and friends:find(side, 1, true)) then
            local rank, rate = mob and entity.rank(id) or 0, mob and ns.Route.DropRate(item, id) or nil
            local score = (p and 2 or 0) + (p and p.home and 4 or 0) + ((rank == 0 or rank == 4) and 1 or 0) + (rate or 0.35) * 3
            list[#list + 1] = { id = id, name = name, place = p, rate = rate, score = score }
        end
    end
    table.sort(list, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
    local a = list[1]
    if not a then return nil end
    for i = 2, #list do
        local b = list[i]
        if b.name ~= a.name and a.place and b.place and b.place.zone == a.place.zone and b.score >= a.score - 1 then
            a.name = a.name .. " or " .. b.name
            a.place.x = nil
            break
        end
    end
    return a
end

---------------------------------------------------------------------------------------------- the ways to get an item

local Ways

-- The quest that gives it: who has that one and where, what comes before it, and what it asks for itself
local function FromQuest(item, quest, home, deep, out)
    local lib, me = ns.lib, ns.Character(ns.lib)
    local Q, best = lib.Quest, nil
    for _, id in ipairs(lib.Item.questRewards(item) or {}) do
        if ns.InMask(Q.requiredRaces(id), me.race) and ns.InMask(Q.requiredClasses(id), me.class) then
            local start, who = Q.startedBy(id) or {}, nil
            for _, npc in ipairs(start[1] or {}) do
                local friends = lib.Npc.friendlyToFaction(npc)
                if not who and (not friends or friends:find(Side(), 1, true)) then who = { lib.Npc.name(npc), Stands(lib.Npc, npc, home) } end
            end
            for _, o in ipairs(start[2] or {}) do who = who or { lib.Object.name(o), Stands(lib.Object, o, home) } end
            local score = (On(id) and 8 or 0) + (Done(id) and 0 or 4) + (who and 2 or 0)
            if not best or score > best.score or score == best.score and id < best.id then best = { id = id, who = who, score = score } end
        end
    end
    if not best then return end
    local way = { kind = "quest", quest = best.id, text = ("reward of the quest \"%s\""):format(Q.name(best.id) or "?") }
    if On(best.id) then way.text = way.text .. ", which is in your log"
    elseif Done(best.id) then way.text = way.text .. ", which you have done"
    else
        if best.who and best.who[1] then way.text, way.place = way.text .. ", from " .. best.who[1] .. At(best.who[2]), best.who[2] end
        local first = ns.Earlier(lib, best.id)
        if first and first ~= quest and not Done(first) and Q.name(first) then way.text = way.text .. ". Do first: \"" .. Q.name(first) .. "\"" end
    end
    if not deep and not Done(best.id) then                                  -- what that one asks for, one step down
        way.more = {}
        for _, e in ipairs((Q.objectives(best.id) or {})[3] or {}) do
            local w = e[1] ~= item and Ways(e[1], best.id, true)[1]
            if w then way.more[#way.more + 1] = ("It takes %s: %s"):format(ns.ItemName(e[1]), w.text) end
        end
    end
    out[#out + 1] = way
end

local function FromMakers(item, out)
    local ask = IdiotSuiteButton and IdiotSuiteButton.makers
    local ok, m = pcall(ask or function() end, item)
    if not ok or type(m) ~= "table" then return end
    local text
    if m.mine then text = "you can make it" .. (m.line and " (" .. m.line .. ")" or "")
    elseif #m.names > 0 then text = table.concat(m.names, " or ", 1, math.min(#m.names, 2)) .. " can make it" .. (m.line and " (" .. m.line .. ")" or "")
    elseif #m.maybe > 0 then text = ("%s may be able to make it%s"):format(m.maybe[1], m.line and " (" .. m.line .. ")" or "")
    else text = "made with " .. (m.line or "a profession") .. (m.skill and m.skill > 1 and " " .. m.skill or "") end
    table.insert(out, (m.mine or #m.names > 0) and 1 or #out + 1, { kind = "make", text = text })
end

local function FromPlay(item, out)
    local list = {}
    for _, f in pairs(IdiotPrepDB.found and IdiotPrepDB.found[item] or {}) do if type(f) == "table" and f.name then list[#list + 1] = f end end
    table.sort(list, function(a, b) return a.name < b.name end)
    local f = list[1]
    if f then
        out[#out + 1] = { kind = f.how, learned = true, place = f.zone and { zone = f.zone } or nil,
            text = (f.how == "talk" and "given by " or f.how == "object" and "found in " or "dropped by ") .. f.name .. (f.zone and " in " .. f.zone or "") .. " (you got it there before)" }
    end
end

-- All known ways, the best first: { { kind, text, place, more }, ... }. Empty when nothing is known.
function Ways(item, quest, deep)
    local lib, out = ns.lib, {}
    local I, Q = lib.Item, lib.Quest
    local sort = Q.zoneOrSort(quest) or 0
    local home = sort > 0 and ns.ParentZone(sort) or nil
    if Q.sourceItemId(quest) == item then out[1] = { kind = "given", text = "given to you with the quest" } end
    local things = I.objectDrops(item)
    local o = things and Best(lib.Object, things, item, home)
    if o then
        local same = o.name == lib.Item.name(item)
        out[#out + 1] = { kind = "object", place = o.place, text = (same and "lies there to pick up" or "from " .. o.name) .. At(o.place) }
    end
    local mobs = I.npcDrops(item)
    local m = mobs and Best(lib.Npc, mobs, item, home)
    if m then
        out[#out + 1] = { kind = "drop", place = m.place, text = #mobs > MANY and ("dropped by many mobs, such as %s%s"):format(m.name, At(m.place))
            or "dropped by " .. m.name .. At(m.place) .. (m.rate and m.rate <= 0.05 and ", a rare drop" or "") }
        if m.place and m.place.home and not (o and o.place and o.place.home) and #out > 1 then table.insert(out, 1, table.remove(out)) end
    end
    local shops = ns.Vendors(lib, item, home)
    local v = shops[1]
    if v then table.insert(out, 1, { kind = "vendor", place = { zone = v.zoneName }, text = ("sold by %s in %s%s"):format(v.name, v.zoneName, v.x and (" (%.0f, %.0f)"):format(v.x, v.y) or "") }) end
    FromQuest(item, quest, home, deep, out)
    if not deep then
        for _, box in ipairs(I.itemDrops(item) or {}) do                    -- in something that has to be found first
            if #out >= WAYS then break end
            local w = box ~= item and Ways(box, quest, true)[1]
            out[#out + 1] = { kind = "box", place = w and w.place, text = "in " .. ns.ItemName(box) .. (w and ", " .. w.text or "") }
        end
    end
    FromMakers(item, out)
    if #out == 0 and BY_HAND[item] then out[1] = { kind = "hand", text = BY_HAND[item] } end
    if #out == 0 then FromPlay(item, out) end
    return out
end

-- Without any source: what can still be said, honestly
local function Unknown(item, quest, icon)
    local Q = ns.lib.Quest
    if icon == 5 then                                                       -- the sign of talking to someone
        local who = ((Q.finishedBy(quest) or {})[1] or {})[1]
        local name = who and ns.lib.Npc.name(who)
        if name then return { kind = "guess", text = "not in the quest data. It's probably given by " .. name .. At(Stands(ns.lib.Npc, who)) .. ": talk to them" } end
    end
    return { kind = "none", text = "where it comes from isn't known yet" .. (ns.Tradable(item) and ". It can be traded, so look on the auction house" or "") }
end

---------------------------------------------------------------------------------------------- a quest's items

local kept = {}          -- [questID] = { at, { { id, name, ways, known }, ... } }
-- all of it, or only what hangs on other quests, on who can make it or on what was learned
function S.Forget(all)
    for id, k in pairs(kept) do if all or k.moves then kept[id] = nil end end
end
function S.Ready(quest) local k = kept[quest]; return k ~= nil and GetTime() - k.at <= STALE end

-- { { id, name, want, have, enough, bank, known, ways = { { kind, text, place, more } } }, ... }: every item a quest asks for
function S.Of(quest)
    local lib = ns.Library()
    if not lib then return {} end
    local k = kept[quest]
    if not S.Ready(quest) then
        k = { at = GetTime(), text = lib.Quest.objectivesText(quest), items = {} }
        for _, e in ipairs((lib.Quest.objectives(quest) or {})[3] or {}) do
            local ways = Ways(e[1], quest)
            k.items[#k.items + 1] = { id = e[1], known = #ways > 0, ways = #ways > 0 and ways or { Unknown(e[1], quest, e[3]) } }
            for _, w in ipairs(ways) do k.moves = k.moves or w.kind == "quest" or w.kind == "make" or w.learned end
            k.moves = k.moves or #ways == 0
        end
        kept[quest] = k
    end
    for _, it in ipairs(k.items) do
        it.name, it.want = ns.ItemName(it.id), ns.Wanted({ id = quest, text = k.text }, it.id) or 1
        it.have = Count(it.id)
        it.enough = it.have >= it.want
        it.bank = not it.enough and Count(it.id, true) >= it.want
    end
    return k.items
end

-- One line per item that is still missing (or every item, with all): { { item, text, more }, ... }
function S.Lines(quest, all)
    local T, out = IdiotSuiteStyle.text, {}
    for _, it in ipairs(S.Of(quest)) do
        if all or not it.enough then
            local text, more = it.bank and "in your bank" or it.ways[1].text, {}
            if not it.bank then
                for i = 2, math.min(#it.ways, WAYS) do more[#more + 1] = "or " .. it.ways[i].text end
                for _, m in ipairs(it.ways[1].more or {}) do more[#more + 1] = m end
            end
            out[#out + 1] = { item = it.id, more = more, known = it.known,
                text = ("%s%s|r%s: %s%s|r"):format(T.accent, it.name, it.want > 1 and (" %d/%d"):format(math.min(it.have, it.want), it.want) or "", it.known and "" or T.dim, text) }
        end
    end
    return out
end

-- The quests in your log that still miss items: { { id, name }, ... }. One that isn't looked up yet waits for its turn
-- (Warm): all of them at once would be felt.
function S.Log()
    local out, lib, L, late = {}, ns.Library(), C_QuestLog, nil
    if not lib or not (L.GetNumQuestLogEntries and L.GetInfo) then return out end
    for i = 1, L.GetNumQuestLogEntries() or 0 do
        local q = L.GetInfo(i)
        if q and not q.isHeader and q.questID and not L.ReadyForTurnIn(q.questID) then
            if not S.Ready(q.questID) then late = late or q.questID else
                for _, it in ipairs(S.Of(q.questID)) do
                    if not it.enough then out[#out + 1] = { id = q.questID, name = q.title or lib.Quest.name(q.questID) or "?" } break end
                end
            end
        end
    end
    return out, late
end

-- Looks up the quests of the log one per frame, then done()
function S.Warm(done)
    local _, late = S.Log()
    if not late then return done and done() end
    pcall(S.Of, late)
    if S.Ready(late) then C_Timer.After(0, function() S.Warm(done) end) end
end

-- For the next-stop box: what can be had in the place you're in, for quests the route doesn't take you to. skip[questID]: it does.
-- The quest the player picked to follow on the map says all it misses.
function S.Here(skip)
    local T, out, here = IdiotSuiteStyle.text, {}, GetRealZoneText and GetRealZoneText()
    local follow = C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID and ns.Read(C_SuperTrack.GetSuperTrackedQuestID)
    for _, q in ipairs(S.Log()) do
        if not skip[q.id] then
            if q.id == follow then
                table.insert(out, 1, T.gold .. "For|r " .. q.name .. ":")
                for i, l in ipairs(S.Lines(q.id)) do if i <= 4 then table.insert(out, i + 1, l.text) end end
            else
                for _, it in ipairs(S.Of(q.id)) do
                    for _, w in ipairs(it.enough and {} or it.ways) do
                        if w.place and w.place.zone == here and w.kind ~= "quest" and #out < 6 then
                            out[#out + 1] = ("%sHere:|r %s, %s%s, for %s|r"):format(T.gold, it.name, T.dim, w.text, q.name)
                            break
                        end
                    end
                end
            end
        end
    end
    for i = #out, 7, -1 do out[i] = nil end
    return out
end

---------------------------------------------------------------------------------------------- on the game's own tooltips

function S.AddTo(tooltip, quest)
    local lines = S.Lines(quest)
    if #lines == 0 then return false end
    local T = IdiotSuiteStyle.text
    tooltip:AddLine(" ")
    tooltip:AddLine(T.gold .. "Where to get it|r")
    for _, l in ipairs(lines) do
        tooltip:AddLine(l.text, 1, 1, 1, true)
        for _, m in ipairs(l.more) do tooltip:AddLine("   " .. T.dim .. m .. "|r", 1, 1, 1, true) end
    end
    return true
end

local function InQuestLog(_, _, quest)
    if quest and On(quest) and S.AddTo(GameTooltip, quest) then GameTooltip:Show() end
end

-- the tracker has a tooltip only in a group: outside of one, ours is all there is
local function InTracker(_, block, quest, grouped)
    if not quest or not block or #S.Lines(quest) == 0 then return end
    if not grouped then
        GameTooltip:ClearAllPoints()
        GameTooltip:SetPoint("TOPRIGHT", block, "TOPLEFT", 0, 0)
        GameTooltip:SetOwner(block, "ANCHOR_PRESERVE")
        GameTooltip:AddLine(ns.lib.Quest.name(quest) or "Quest")
    end
    S.AddTo(GameTooltip, quest)
    GameTooltip:Show()
end

-- on the item: which quest in the log wants it and where more of it is
local wanted, wantedAt = {}, nil
function S.OnItem(tooltip, item)
    if not wantedAt or GetTime() - wantedAt > KEEP then
        wanted, wantedAt = {}, GetTime()
        for _, q in ipairs(S.Log()) do for _, it in ipairs(S.Of(q.id)) do wanted[it.id] = wanted[it.id] or q end end
    end
    local q = wanted[item]
    for _, l in ipairs(q and S.Lines(q.id) or {}) do
        if l.item == item then
            tooltip:AddLine(IdiotSuiteStyle.text.gold .. "For " .. q.name .. "|r", 1, 1, 1, true)
            tooltip:AddLine(l.text, 1, 1, 1, true)
        end
    end
end

if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("QuestMapLogTitleButton.OnEnter", function(...) pcall(InQuestLog, ...) end, S)
    EventRegistry:RegisterCallback("OnQuestBlockHeader.OnEnter", function(...) pcall(InTracker, ...) end, S)
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        local id = data and ns.Plain(data.id)
        if id and tooltip == GameTooltip and not InCombatLockdown() then pcall(S.OnItem, tooltip, id) end
    end)
end

---------------------------------------------------------------------------------------------- learning what the data doesn't know

-- Every item of the log's quests without a source is counted. When one goes up just after looting, or while talking to someone,
-- that is where it came from. Mail, trades and the bank move items around, so they don't count.
local counts, from, talk = {}, {}, nil

local function Note(item, who, how, name)
    if not name then return end
    IdiotPrepDB.found = IdiotPrepDB.found or {}
    local f = IdiotPrepDB.found[item] or {}
    f[who] = { how = how, name = name, zone = GetRealZoneText and ns.Read(GetRealZoneText) or nil }
    IdiotPrepDB.found[item] = f
    S.Forget()
end

local function Look()
    local before = counts
    counts = {}
    for _, q in ipairs(S.Log()) do
        for _, it in ipairs(S.Of(q.id)) do
            if not it.known or it.ways[1].learned then counts[it.id] = Count(it.id, true) end
        end
    end
    for item, had in pairs(before) do                                       -- also the last one a quest needed, which takes it off the list
        local f = from[item]
        if Count(item, true) > had then
            if f and GetTime() - f.at < 10 then Note(item, f.who, f.how, f.name)
            elseif talk and (talk.open or GetTime() - talk.at < 3) then Note(item, talk.who, "talk", talk.name) end
        end
    end
end
S.Look = Look

local function Looted()
    if not (GetNumLootItems and GetLootSourceInfo and GetLootSlotLink) then return end
    for slot = 1, ns.Read(GetNumLootItems) or 0 do
        local link, guid = ns.Read(GetLootSlotLink, slot), ns.Read(GetLootSourceInfo, slot)
        local item = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if item and counts[item] and type(guid) == "string" then
            local npc = ns.NpcIdFromGUID(guid)
            local thing = not npc and tonumber(guid:match("^GameObject%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
            local entity = npc and ns.lib.Npc or ns.lib.Object
            local ok, name = pcall(entity.name, npc or thing or 0)
            name = ok and name or npc and ns.Read(UnitGUID, "target") == guid and ns.Read(UnitName, "target") or nil
            if npc or thing then from[item] = { who = (npc and "npc" or "object") .. (npc or thing), how = npc and "drop" or "object", name = name, at = GetTime() } end
        end
    end
end

local function Talks()
    local npc = ns.NpcIdFromGUID(ns.Read(UnitGUID, "npc"))
    talk = npc and { who = "npc" .. npc, name = ns.Read(UnitName, "npc"), open = true, at = GetTime() } or nil
end
local function Quiet() if talk then talk.open, talk.at = false, GetTime() end end

ns.On("LOOT_OPENED", Looted)
ns.On("GOSSIP_SHOW", Talks)
ns.On("GOSSIP_CLOSED", Quiet)
for _, e in ipairs({ "MAIL_SHOW", "TRADE_SHOW", "BANKFRAME_OPENED", "MERCHANT_SHOW" }) do ns.On(e, function() talk = nil end) end

local soon
local function LookSoon()
    if soon or InCombatLockdown() then return end   -- after a fight it is asked again
    soon = true
    C_Timer.After(1, function() soon = nil; if ns.Library() then S.Warm(Look) end end)
end
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED" }) do ns.On(e, LookSoon) end
for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN" }) do ns.On(e, function() S.Forget(); wantedAt = nil; LookSoon() end) end
