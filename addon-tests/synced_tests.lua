-- IdiotSuiteSynced.lua: taking over what was changed on another computer (texlua / Lua 5.3)
local fails = 0
local function check(name, cond, extra)
  io.write((cond and "PASS " or "FAIL ") .. name .. (extra and ("  [" .. tostring(extra) .. "]") or "") .. "\n")
  if not cond then fails = fails + 1 end
end
time, GetTime = function() return 100 end, function() return 5.5 end
local ns = {}
assert(loadfile("addon-shared/IdiotSuiteSynced.lua"))("Any", ns)

local db = {}
ns.TakeSynced(db, nil)
check("saved data gets a mark of its own", db.born == "100-5.5" and db.synced == nil)
local function Take(changes, stamp, born) ns.TakeSynced(db, { stamp = stamp or tostring(changes), born = born or db.born, changes = changes }) end

local skip = { [7] = true }
db.guides, db.on = { me = { skip = skip } }, true
Take({ { path = { "learn", "me", 12 }, was = nil, now = { hard = 5 } }, { path = { "guides", "me", "skip", 7 }, was = true, now = nil },
       { path = { "on" }, was = true, now = false } }, "one")
check("new tables are made on the way", db.learn.me[12].hard == 5)
check("removed, in the same table as before", db.guides.me.skip == skip and next(skip) == nil)
check("a switch", db.on == false)
Take({ { path = { "on" }, was = false, now = true } }, "one")
check("a list is taken over once", db.on == false)
Take({ { path = { "on" }, was = true, now = "x" }, { path = { "learn", "me", 12 }, was = { hard = 5, long = true }, now = {} } })
check("changed here meanwhile: stays", db.on == false and db.learn.me[12].hard == 5)
Take({ { path = { "learn", "me", 12 }, was = { hard = 5 }, now = { hard = 6 } } }, "two", "another")
check("not for this account", db.learn.me[12].hard == 5)
db.flat = 3
Take({ { path = { "flat", "x" }, was = nil, now = 1 }, { path = { "gone", "x" }, was = 1, now = nil } })
check("a place that isn't there is left alone", db.flat == 3 and db.gone == nil)

Take({ { list = "plans", match = { guid = "a", recipe = 1 }, was = nil, now = { guid = "a", recipe = 1, want = 2 } },
       { list = "plans", match = { guid = "a", recipe = 2 }, was = nil, now = { guid = "a", recipe = 2, want = 9 } } })
check("added to a list", #db.plans == 2)
Take({ { list = "plans", match = { guid = "a", recipe = 1 }, was = { guid = "a", recipe = 1, want = 2 }, now = nil },
       { list = "plans", match = { guid = "a", recipe = 2 }, was = { guid = "a", recipe = 2, want = 8 }, now = nil },
       { list = "plans", match = { guid = "a", recipe = 3 }, was = { guid = "a", recipe = 3 }, now = nil } })
check("taken out of a list, unless it changed", #db.plans == 1 and db.plans[1].recipe == 2)
io.write(fails == 0 and "ALL PASSED\n" or (fails .. " FAILED\n"))
os.exit(fails == 0 and 0 or 1)
