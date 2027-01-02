# Idiot Gear

Stat weights simmed on **your own** gear and talents, shown in Pawn.

1. Out of combat, the addon saves your class, level, talents and equipped gear.
2. After you log out, the Idiot Suite Companion sims your character with WoWSims Forever: once as geared, then once per stat with a little extra of it. The DPS differences are your weights.
3. At your next login (or `/reload`), the weights appear in Pawn as the **"Idiot Gear: <your spec>"** scale (listed under "Idiot Gear"), so Pawn's tooltips and upgrade arrows use them.

4. It also looks for upgrades: gear WoWSims Forever currently recommends for your spec, and good items for your level, each simmed on your character. They get an "Idiot Gear upgrade" line in item tooltips, and `/igear next` lists them, in the order to get them.

5. In your bags and bank, small icons say what to sell, auction, keep or send to another character. See the [guide](../../docs/GUIDE.md#idiot-gear).

In tooltips it also compares one-handed weapons, shields and off-hands with a two-hander, both hands together, which Pawn doesn't do.

Needs **Pawn** for the weights in tooltips. Without Pawn, the companion's Gear tab still shows the weights and a Pawn scale tag you can import later.

Options > AddOns > **Idiot Gear** shows what's saved and the loaded weights, with a Save button, a Show-in-Pawn checkbox, and checkboxes for showing one-handed and two-handed weapon upgrades (Pawn's own setting for this scale). `/igear` prints the same in chat, `/igear save` saves right away, and `/igear options` opens the panel.

Damage specs only for now: the sim measures damage, so healer and tank specs aren't simmed yet; they get the recommended gear without a gain. For the same reason the sim gives Stamina, Armor and resistances no value; set your own survival weights in the companion's Gear tab and they're added to the scale.

Credits: the Forever talent string code is from [WowSimsExporter](https://github.com/wowsims/exporter) (MIT, see LICENSE-WowSimsExporter.txt). Sims by [WoWSims Forever](https://github.com/wowsims/forever) (MIT).
