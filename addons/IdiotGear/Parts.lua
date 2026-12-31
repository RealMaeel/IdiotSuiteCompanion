-- The parts of Idiot Gear, for the page Options > AddOns > Idiot Suite.
local _, ns = ...

IdiotSuiteButton.AddPart({ addon = "IdiotGear", key = "upgrades", name = "Upgrades in Item Tooltips",
    tip = "Says when an item is an upgrade the companion found for you. /igear next still lists them all.",
    get = function() return IdiotCheckGearDB.upgrades ~= false end,
    set = function(on) IdiotCheckGearDB.upgrades = on end })
IdiotSuiteButton.AddPart({ addon = "IdiotGear", key = "sets", name = "Set Bonuses in Item Tooltips",
    tip = "The set bonuses you'd gain or lose, scored with your weights. They also count in the Idiot Gear score in Pawn.",
    get = function() return IdiotCheckGearDB.setBonuses ~= false end,
    set = function(on)
        IdiotCheckGearDB.setBonuses = on
        if ns.SetBonusGearChanged then ns.SetBonusGearChanged() end
    end })
