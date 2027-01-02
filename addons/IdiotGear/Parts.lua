-- The parts of Idiot Gear, for the page Options > AddOns > Idiot Suite.
local _, ns = ...

IdiotSuiteButton.AddPart({ addon = "IdiotGear", key = "upgrades", name = "Upgrades in Item Tooltips",
    tip = "Says when an item is an upgrade the companion found for you. /igear next still lists them all. Also compares one-handed weapons with a two-hander, which Pawn doesn't.",
    get = function() return IdiotCheckGearDB.upgrades ~= false end,
    set = function(on) IdiotCheckGearDB.upgrades = on end })
IdiotSuiteButton.AddPart({ addon = "IdiotGear", key = "sets", name = "Set Bonuses in Item Tooltips",
    tip = "The set bonuses you'd gain or lose, scored with your weights. They also count in the Idiot Gear score in Pawn.",
    get = function() return IdiotCheckGearDB.setBonuses ~= false end,
    set = function(on)
        IdiotCheckGearDB.setBonuses = on
        if ns.SetBonusGearChanged then ns.SetBonusGearChanged() end
    end })
IdiotSuiteButton.AddPart({ addon = "IdiotGear", key = "bags", name = "Selling Tips in Your Bags",
    tip = "Small icons on what to sell, auction, keep or send to another character, and why in the tooltip. Never sells or mails anything.",
    get = function() return ns.Bags.IsOn() end,
    set = function(on) ns.Bags.TurnOn(on) end })
IdiotSuiteButton.AddPart({ addon = "IdiotGear", key = "crafted", name = "Gear Upgrades You Can Craft",
    tip = "On the profession window: which recipes make something better than what you wear, now and in your next levels. Needs Idiot Professions and Pawn.",
    get = function() return IdiotCheckGearDB.crafted ~= false end,
    set = function(on) IdiotCheckGearDB.crafted = on; ns.CraftedChanged() end })
