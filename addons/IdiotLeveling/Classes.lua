-- Leveling guide: talents and spells per class, in our own words.
-- The level 60 builds are WoWSims Forever's (MIT License, LICENSE-WoWSims.txt). The order in which to take the points
-- and the advice were put together for leveling, checked against the trees' own rules (addon-tests/leveling).
-- talents: { tree, name, points }, in the order to take them. spells: { spell ID of the first rank, level, when to use it,
-- until = the level from which something better replaces it, talent = true when it is learned from a talent }.
local _, ns = ...

ns.CLASSES = {
    PALADIN = {
        -- which spec's page opens, by the tree with the most points (0: none yet)
        pages = { [0] = "retribution", "holy", "protection", "retribution" },
        order = { "retribution", "protection", "holy" },
        always = {
            { 498, 6, "In trouble: nothing hurts you for a few seconds. Use it to get a heal off." },
            { 853, 8, "Stuns. Use it on a mob that runs or casts, or to heal in peace." },
            { 633, 10, "Heals you fully and takes all your mana. Save it for the fight you would lose." },
            { 642, 34, "Like Divine Protection, but longer." },
        },
        retribution = {
            name = "Retribution", about = "The easiest way to level a paladin alone. Use the slowest, hardest-hitting two-handed weapon you can get.",
            before = {
                { 465, 1, "Your aura until Retribution Aura.", ["until"] = 16 },
                { 7294, 16, "Your aura for leveling: hurts everything that hits you." },
                { 19740, 4, "Your blessing until Kings.", ["until"] = 20 },
                { 20217, 20, "Your blessing from here on: all stats up." },
            },
            fight = {
                { 20154, 1, "Keep this seal on you, and put it up before you pull.", ["until"] = 20 },
                { 20375, 20, "Your seal with a slow two-hander. With a fast weapon or a lot of spell power, stay with Seal of Righteousness.", talent = true },
                { 20271, 4, "Every time it's ready, also while running in. It doesn't use up your seal." },
                { 679, 6, "Every time it's ready." },
                { 24275, 44, "As soon as the mob is below 20% health." },
                { 26573, 20, "With two or more mobs on you, or when you have mana to spare. It costs a lot." },
                { 879, 20, "Only works on undead and demons. Good for pulling them." },
                { 2812, 50, "For groups of undead or demons." },
            },
            notes = { { 41, "With Unsealed Wrath, switch between Seal of Command and Seal of Righteousness: change seal when three Echoes have stacked up." } },
            talents = {
                { 3, "Benediction", 5 }, { 3, "Conviction", 3 }, { 3, "Improved Judgement", 2 }, { 3, "Seal of Command", 1 },
                { 3, "Pursuit of Justice", 2 }, { 3, "Sanctified Judgement", 3 }, { 3, "Two-Handed Weapon Specialization", 3 },
                { 3, "Sacred Arbiter", 1 }, { 3, "Repentance", 1 }, { 3, "Vengeance", 3 }, { 3, "Unyielding Faith", 1 },
                { 3, "Champion of the Light", 5 }, { 3, "Unsealed Wrath", 1 },
                { 1, "Divine Strength", 5 }, { 1, "Improved Seals", 5 }, { 1, "Holy Conduit", 2 },
                { 2, "Divine Intellect", 5 }, { 2, "Precision", 3 },
            },
            build = "050050002-503-05233011201301351",
        },
        protection = {
            name = "Protection", about = "For tanking dungeons while leveling, with a one-hander and a shield. Alone, Retribution is faster, most of all before 30.",
            before = {
                { 465, 1, "Your aura until Retribution Aura.", ["until"] = 16 },
                { 7294, 16, "Your aura for leveling and dungeons: hurts everything that hits you, which also holds it on you." },
                { 25780, 16, "On in a group when you tank. Off when you don't." },
                { 19740, 4, "Your blessing until Kings.", ["until"] = 20 },
                { 20217, 20, "Your blessing from here on: all stats up." },
            },
            fight = {
                { 20154, 1, "Keep this seal on you until Seal of Fury, and later when nothing needs holding.", ["until"] = 10 },
                { 1311649, 10, "Your tanking seal. Judgement taunts while it's up." },
                { 20271, 4, "Every time it's ready. With Seal of Fury up, keep it for a mob that runs to someone else." },
                { 26573, 20, "At the start of every pull with more than one mob, as long as your mana allows." },
                { 20925, 42, "Keep it up while several mobs hit you.", talent = true },
                { 679, 6, "Every time it's ready." },
                { 879, 20, "Only works on undead and demons." },
            },
            notes = { { 37, "Swift Judgement is a second taunt for when Judgement isn't ready." } },
            talents = {
                { 3, "Deflection", 5 }, { 3, "Conviction", 3 }, { 3, "Improved Judgement", 2 }, { 3, "Pursuit of Justice", 2 },
                { 2, "Redoubt", 5 }, { 2, "Precision", 3 }, { 2, "Sacred Duty", 2 }, { 2, "Templar's Bulwark", 1 },
                { 2, "Shield Specialization", 2 }, { 2, "Toughness", 2 }, { 2, "Swift Judgement", 1 },
                { 2, "Improved Righteous Fury", 3 }, { 2, "Anticipation", 1 }, { 2, "Holy Shield", 1 }, { 2, "Reckoning", 5 },
                { 2, "Iron Creed", 3 }, { 2, "Toughness", 1 }, { 2, "Shieldsworn", 1 }, { 2, "Anticipation", 4 },
                { 3, "Sanctified Judgement", 3 }, { 3, "Sacred Arbiter", 1 },
            },
            build = "-05302102313501531-50233000201",
        },
        holy = {
            name = "Holy", about = "For healing dungeons while leveling. The first points still go into Retribution, so that fighting alone isn't slow.",
            before = {
                { 465, 1, "Your aura until Retribution Aura.", ["until"] = 16 },
                { 7294, 16, "Your aura for fighting alone. In a group, use what the others don't." },
                { 19740, 4, "On yourself while alone, until Kings.", ["until"] = 20 },
                { 19742, 14, "For you and other healers and casters in a group." },
                { 20217, 20, "When you aren't sure which blessing: this one." },
            },
            fight = {
                { 20154, 1, "Alone: keep this seal on you." },
                { 20271, 4, "Alone: every time it's ready." },
                { 679, 6, "Alone: every time it's ready." },
                { 26573, 20, "Alone: with several mobs on you and mana to spare." },
                { 19750, 20, "In a group: your main heal, cheap and quick." },
                { 635, 1, "In a group: the big heal, for when someone takes a lot of damage." },
                { 1311604, 42, "Heals at once, also while you move. It costs a lot, so for emergencies.", talent = true },
                { 1310909, 52, "Put it on someone, then cast Holy Shock on them: that heals the whole group.", talent = true },
            },
            notes = {},
            talents = {
                { 3, "Benediction", 5 }, { 3, "Conviction", 3 }, { 3, "Improved Judgement", 2 }, { 3, "Pursuit of Justice", 2 },
                { 1, "Spiritual Focus", 5 }, { 1, "Healing Light", 3 }, { 1, "Reverence", 2 }, { 1, "Illumination", 5 },
                { 1, "Divine Favor", 1 }, { 1, "Infusion of Light", 2 }, { 1, "Divine Precision", 2 }, { 1, "Holy Shock", 1 },
                { 1, "Boundless Light", 2 }, { 1, "Consecrated Ground", 2 }, { 1, "Holy Power", 5 }, { 1, "Light's Vigil", 1 },
                { 1, "Improved Seals", 5 }, { 1, "Oath of Light", 1 }, { 1, "Holy Conduit", 2 },
            },
        },
    },
}
