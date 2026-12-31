-- What you did on your other computers, brought by the Idiot Suite Companion (only if you turned sharing on there).
-- Its Synced files list changes: "this place in the saved data was this, make it that". A change whose "was" doesn't fit
-- any more is skipped, because then you changed it here meanwhile. Each list is taken over only once.
-- The same file is in every addon that uses it; edit the one in addon-shared.
local _, ns = ...

local function Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

local function Fits(entry, match)
    for k, v in pairs(match) do if type(entry) ~= "table" or entry[k] ~= v then return false end end
    return true
end

-- db.list is a list; the entry with these fields was `was`
local function InList(db, c)
    db[c.list] = db[c.list] or {}
    local list, at = db[c.list], nil
    for i, entry in ipairs(list) do if Fits(entry, c.match) then at = i break end end
    if not Same(at and list[at], c.was) then return end
    if c.now == nil then table.remove(list, at) else list[at or #list + 1] = c.now end
end

local function AtPath(db, c)
    local t, n = db, #c.path
    for i = 1, n - 1 do
        local next = t[c.path[i]]
        if next == nil and c.was == nil and c.now ~= nil then next = {}; t[c.path[i]] = next end
        if type(next) ~= "table" then return end
        t = next
    end
    if Same(t[c.path[n]], c.was) then t[c.path[n]] = c.now end
end

-- Call it with an addon's saved data before anything else uses it. S: what the Synced file holds, or nil.
function ns.TakeSynced(db, S)
    -- which saved data this is, so the companion can tell a fresh start from things you removed
    db.born = db.born or time() .. "-" .. GetTime()
    if type(S) ~= "table" or type(S.changes) ~= "table" or S.stamp == db.synced then return end
    if S.born ~= db.born then return end                 -- meant for another account on this computer
    db.synced = S.stamp
    for _, c in ipairs(S.changes) do
        if c.list then InList(db, c) elseif c.path then AtPath(db, c) end
    end
end
