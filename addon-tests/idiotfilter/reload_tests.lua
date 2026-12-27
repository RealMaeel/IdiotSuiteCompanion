arg = { [1] = 'addons/IdiotFilter' }
dofile('addon-tests/idiotfilter/harness.lua'); dofile('addon-tests/idiotfilter/tests.lua')
local function check(n, c, x) print((c and "PASS " or "FAIL ") .. n .. (x and ("  [" .. x .. "]") or "")) end
EVENT_FRAME._OnEvent(EVENT_FRAME, "PLAYER_LOGOUT")
local db = IdiotFilterDB
check("session backup on logout", #db.snapshots >= 1, db.snapshots[#db.snapshots] and db.snapshots[#db.snapshots].trigger)
local before = db.autoDelta.junk["w:banana"]
local snaps = #db.snapshots
IdiotFilter_LearnedModel = { generated = "2026-12-18 00:10:52", nJunk = 3, nFine = 2, junk = { ["w:moo"] = 5 }, fine = {},
  topics = { politics = { senate = 2 } } }
local saved = IdiotFilter_LearnedModel
FILES[1] = nil -- don't reload the empty LearnedModel.lua over it
table.remove(FILES, 1)
LoadAddon()
db = IdiotFilterDB
check("pre-import backup made", db.snapshots[#db.snapshots].trigger == "Pre-Import Backup")
check("auto learning halved, not wiped", db.autoDelta.junk["w:banana"] and math.abs(db.autoDelta.junk["w:banana"] - before / 2) < 0.01,
  string.format("%s -> %s", tostring(before), tostring(db.autoDelta.junk["w:banana"])))
check("trainer layer loaded", ns.learned and ns.learned.junk["w:moo"] == 5)
check("manual flags kept", next(db.manualDelta.junk) ~= nil)
local now = db.autoDelta.junk["w:banana"]
LoadAddon()
check("same model not imported twice", IdiotFilterDB.autoDelta.junk["w:banana"] == now)
check("snapshot restore works", ns.RestoreSnapshot(1))
IdiotFilterDB = { settings = { threshold = 0.90, channels = { general = true } }, model = { junk = {}, fine = {}, nJunk = 1, nFine = 1 },
  senders = { ["Bob-Stone"] = { s = 2, t = 1 } }, filtered = {}, labels = {}, seeded = 1 }
LoadAddon()
local d = IdiotFilterDB
check("v1 upgrade", d.schema == 3 and d.model == nil and d.senders["bob stone"] and d.settings.threshold == 0.95 and d.settings.channels.trade == true)
check("topics created on upgrade", d.topics.politics and d.topics.politics.enabled == true and d.topics.sports.enabled == false)
