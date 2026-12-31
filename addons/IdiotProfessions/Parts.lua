-- The parts of Idiot Professions, for the page Options > AddOns > Idiot Suite.
-- Searching your characters' bags and banks (/iprof) is always there: the other parts work from it.
local _, ns = ...

IdiotSuiteButton.AddPart({ addon = "IdiotProfessions", key = "tooltips", name = "Item Tooltips",
    tip = "Which of your characters has an item, and which vendor sells it.",
    get = function() return IdiotStashDB.tooltip or IdiotStashDB.vendors end,
    set = function(on) IdiotStashDB.tooltip, IdiotStashDB.vendors = on, on; ns.NotifySoon() end })
IdiotSuiteButton.AddPart({ addon = "IdiotProfessions", key = "panel", name = "Panel at Recipes",
    tip = "Beside the profession window: what a recipe still needs and where to get it.",
    get = function() return IdiotStashDB.panel end,
    set = function(on) IdiotStashDB.panel = on; ns.NotifySoon() end })
IdiotSuiteButton.AddPart({ addon = "IdiotProfessions", key = "plan", name = "Shopping Plan",
    tip = "Tells each character what to send for the things you want to craft. Your plans are kept while it's off.",
    get = function() return IdiotStashDB.shopPlan ~= false end, set = ns.TurnOnPlan })
IdiotSuiteButton.AddPart({ addon = "IdiotProfessions", key = "guide", name = "Profession Leveling Guide",
    tip = "The cheapest route to level a profession, step by step.",
    get = function() return IdiotStashDB.guide ~= false end,
    set = function(on) IdiotStashDB.guide = on; ns.NotifySoon() end })
