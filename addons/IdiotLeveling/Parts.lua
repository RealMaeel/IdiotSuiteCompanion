-- The parts of Idiot Leveling, for the page Options > AddOns > Idiot Suite.
local _, ns = ...

IdiotSuiteButton.AddPart({ addon = "IdiotLeveling", key = "guide", name = "Leveling Guide",
    tip = "Where to quest next, the next stop on your screen, and talents and spells for your class (/ilevel guide).",
    get = function() return IdiotPrepDB.guide ~= false end, set = ns.TurnOnGuide })
IdiotSuiteButton.AddPart({ addon = "IdiotLeveling", key = "questicons", name = "Quest Icons on Nameplates",
    tip = "A small icon on mobs your quests still need. Their size, and hiding nameplate bars, are in the Idiot Leveling options.",
    get = function() return not IdiotPrepDB.marks or IdiotPrepDB.marks.questIcons end,
    set = function(on) IdiotPrepDB.marks.questIcons = on; ns.Plates.Refresh() end })
IdiotSuiteButton.AddPart({ addon = "IdiotLeveling", key = "shopping", name = "Shopping Lists by Zone",
    tip = "Quest items you can buy or gather before you go to a zone (/ilevel).",
    get = function() return IdiotPrepDB.shopping ~= false end, set = ns.TurnOnShopping })
