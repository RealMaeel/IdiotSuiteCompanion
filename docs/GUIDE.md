# Player guide

How to use the Idiot Suite addons and the companion app. To install them, see the [front page](../README.md#install).

**Start here:** [First steps](#first-steps) · [Choosing what you use](#choosing-what-you-use)

**The addons:** [Idiot Chat](#idiot-chat) · [Idiot Combat](#idiot-combat) · [Idiot Gear](#idiot-gear) · [Idiot Leveling](#idiot-leveling) · [Idiot Professions](#idiot-professions) · [Coming from the seven earlier addons](#coming-from-the-seven-earlier-addons)

**The companion:** [How it works](#how-the-companion-works) · [Tabs](#the-tabs) · [Your other addons](#your-other-addons) · [Optional AI model](#the-optional-ai-model) · [Several computers](#playing-on-several-computers) · [WoW's log files](#wows-log-files) · [Fixing problems](#fixing-problems)

## First steps

1. **Install** the companion, pick your addons in the setup, and start WoW.
2. **Get the helper addons** you want: QuestieDB for the leveling guide, Pawn for gear, Auctionator for prices, What's Training? for where to learn recipes, TomTom for the arrow. You install these yourself. Each one is optional, but what it's for won't work without it.
3. **Log in to each character once**, open its bank, and open each profession's window. The addons can only tell you about things they have seen.
4. **Scan the auction house** with Auctionator now and then, so the prices are right.
5. **For gear advice**, press **Download or update sim engine** on the companion's Gear tab once. Then log out, and log back in when it's done.

Then try these:

| You want to | Do this |
|---|---|
| Know where to quest | `/ilevel guide`, then **Show next stop** |
| Level a profession | Open its window and click the line with the next step |
| Know what gear to get | `/igear next` |
| Clean up your bags | Open them and look for the small icons |
| Teach the chat filter | `/if` |
| See why you died | The companion's **Play** tab, after you log out |

The minimap button opens the in-game windows too.

## Choosing what you use

**Which addons:** setup asks which of the five you want. To change it later, close WoW, tick or untick them on the companion's **Addons** tab and press the button below the list. An addon you remove keeps its settings and what the companion learned for it, so nothing is lost if you want it back.

**Which parts:** in the game, open Options > AddOns > **Idiot Suite** (or type `/isuite options`). Each addon has two to four switches there, for its main parts. Everything is on to begin with. A part that's off shows nothing, and keeps what it has saved.

**Windows:** drag a window by its title bar. To resize it, drag its right edge, bottom edge or bottom right corner; it keeps that size. Small boxes have a fixed size.

## Idiot Chat

Two parts: a chat filter and notes on players.

### The chat filter

It watches General and Trade chat. When it's sure a message is junk it hides it, and when it isn't sure it shows it in dark gray. Trade posts, group calls, links and questions are protected, so they're only fully hidden if you flag them yourself.

**Teach it:**

- Right-click a player's name in chat and open **Idiot Chat** to flag the last message as junk, say it's not junk, give it a topic, or whitelist the player.
- Type `/if` to open the window. The Review tab lists the messages waiting for you; **Confirm** or **Rescue** settles that exact message for good.

![The chat filter's Review tab, with why each message was hidden or dimmed](images/chat-filter.png)

**Words with two meanings** are read from the words around them. "Head dropping in 5" is the Onyxia buff and gets through; "she gave me good head" is a joke and is hidden. If it could be either, what the channel was just talking about decides, and if that doesn't help it is shown in dark gray. The filter knows about 20 such words, like tip, wood, rod, mount and trash. No single word can hide a longer message, even one it learned.

**Topics** hide whole subjects. Politics, guild recruitment and sexual jokes are on; religion, real-world news and sports are off. You can add your own.

It also limits repeated ads: the same ad from the same player shows at most once every 5 minutes. All of this can be changed in Options > AddOns > Idiot Chat - Filter.

| Command | What it does |
|---|---|
| `/if` or `/idiot` | Open the window |
| `/idiot settings` | Open the settings |
| `/idiot on`, `/idiot off` | Turn filtering on or off |
| `/idiot channel <name>` | Start or stop watching a channel |
| `/idiot channels` | List your channels |
| `/idiot junk <name>`, `/idiot fine <name>` | Teach it about a player's last message |
| `/idiot stats` | Show a summary in chat |

### Player notes

Right-click a player and choose **Player Notes** to give them a category and a note. Avoid, Spammer, Caution, Trusted and Friend are there to start with, and you can add your own.

Marked players get an icon in chat and above their nameplate, and your note in their tooltip. You get a warning when someone from a category with alerts joins your group or applies to it. Categories can also hide a player's chat.

To see icons above friendly players, WoW's own friendly nameplates must be on. The addon's settings have a switch for it.

Notes go by first and last name, so a note with only a first name won't show up.

| Command | What it does |
|---|---|
| `/pnotes` | Open your list |
| `/pnotes add <name> [category] [note]` | Add a note |
| `/pnotes remove <name>` | Remove a note |
| `/pnotes categories` | Edit your categories |
| `/pnotes share`, `/pnotes import` | Share your list as text, or load someone else's |

Imported lists only mark and warn. They never hide anyone.

## Idiot Combat

Range bars for your spells, crowd control bars, and Mob Stats for what you're fighting.

### Range

One bar per spell sits under your target's nameplate or target frame: green when the spell can reach, red when it can't. It covers attacks, melee and heals. Out of combat it also lists class buffs you're missing or about to lose.

| Command | What it does |
|---|---|
| `/icrange` | Open the settings and pick your spells |
| `/icrange test` | Preview everything for 12 seconds |
| `/icrange move`, `/icrange lock` | Unlock the frames to drag them, or lock them |
| `/icrange reset` | Put the frames back |

### Crowd control

Each crowd control spell you know (Polymorph, Shackle Undead, Fear and so on) has a bar with the mob it's on and the time left. Click the bar to cast it on that mob again; your target doesn't change. Right-click or Shift-click moves it to your current target. The first click makes the mob your focus, and you can only have one, so one mob at a time can be recast this way.

![Crowd control bars before, during and after a Polymorph](images/crowd-control.png)

To move the bars, drag the strip above them while you're out of combat. They show when you target an enemy, and until you've moved them once they also stay for 20 seconds after a fight.

If the bar says **not your focus**, target the mob and right-click the bar once.

### Mob Stats

Around the target frame you see HP and mana numbers, the mob's level, type and ID, and icons for what it resists and what it can do (enrage, fear, stun, heal and more). Hover an icon for the details. Faded icons with a **?** are guesses until you've fought the mob enough.

**KILLED YOU** or **HITS HARD** appears above mobs that have been dangerous to this character. This warning needs the companion.

If other HP numbers show on the same bars, Mob Stats hides them while its own are on. To keep the others instead, turn off **Hide Other HP and Mana Numbers** in its settings.

| Command | What it does |
|---|---|
| `/icmob` | What it knows about your target |
| `/icmob status` | Check that learning works |
| `/icmob on`, `/icmob off` | Turn the display on or off |
| `/icmob settings` | Open the settings |

More detail is in the [addon's own page](../addons/IdiotCombat/README.md).

## Idiot Gear

1. In the companion's **Gear** tab, press **Download or update sim engine** once and agree to the download.
2. Log in with a character. The addon saves your gear and talents by itself.
3. Log out. The companion simulates your character.
4. Log back in, or type `/reload`. The weights are in Pawn as **Idiot Gear: your spec**, and upgrades are marked in item tooltips.

Do this once per character on each computer. Healer and tank specs aren't simulated yet, so they get the recommended gear without damage numbers.

| Command | What it does |
|---|---|
| `/igear` | What's saved, and which weights are loaded |
| `/igear next` | What to get next, in order |
| `/igear save` | Save your gear right away |
| `/igear sets` | Turn set bonus scores in tooltips on or off |
| `/igear options` | Open the settings |

### Selling tips in your bags

A small icon in the corner of an item says what to do with it, and the item's tooltip says why. The icons follow along as you loot. They work in the game's own bags and bank and in Baganator, its bank view included. In the bank they show while it is open.

If you also use ItemTree, which puts its own icons in the corners, these sit at the middle of the right edge instead, always in the same place.

| Icon | What it means |
|---|---|
| Coin | Sell it to a vendor: a gray item, or soulbound gear that's no upgrade for you and that nothing needs, something that hardly earns more at the auction house, or profession materials nobody needs |
| Gold letters **AH** | Auction it: that pays more than a vendor by at least your limit, after the auction house's cut |
| Letter | An upgrade for another of your characters on this realm, or a material they need for a profession: mail it to them |
| Key | Keep it: you need it to level a profession or for a shopping plan, a quest still needs it, it's part of a set, it has a "Use:" effect, or a known Forever secret needs it |

No icon means it can't tell, so decide yourself. That goes for trinkets, food and potions. Don't agree? Hold **Alt and right-click** the item: once to always keep it, twice to always sell it, three times to let the addon decide again.

**Profession materials.** With Idiot Professions installed, the tips also know what your professions need: the leveling route of every character, and your shopping plans. The tooltip says what for, such as *Needed for leveling Blacksmithing (40, from skill 75)*. Your own needs come first, then your other characters'. It counts what you have in bags and bank. Materials for recipes further on are kept as well, all of them, even if you haven't learned those recipes or the route doesn't use them; the tooltip names one. Only when every recipe that takes them is gray for your characters do they get a coin or **AH**. The auction limit goes by everything you have left over. Things a vendor sells are never sent. Ore counts when one of your characters can smelt it into bars somebody needs. Each character has to log in once before the others know its professions, and until all of them have, materials get no coin or **AH**.

**Recipes, patterns, plans, schematics and formulas.** Also with Idiot Professions. A key means you can learn it, now or once your skill is high enough. A letter means another of your characters can. If everyone with the profession knows it, or nobody has the profession, it gets a coin or **AH**. One copy per character is enough; more can go. The game only tells which recipes a character knows while its profession window is open, so open each one once per character. Until then the tooltip says which one is missing.

When your bags are full, a window offers to delete the least valuable thing in them that has a coin. Nothing is deleted until you press **Delete it**, and rare items are never offered. If Scrap already does this for you, the window stays away.

The auction limit (10 silver at first) and that window are in Options > AddOns > Idiot Gear. Log in once with each character so the others know what it wears. The tips use Pawn for upgrades, Auctionator for prices (scan the auction house now and then) and QuestieDB for quests. New secrets are found all the time, so a missing key icon is no promise that nothing needs an item.

More detail is in the [addon's own page](../addons/IdiotGear/README.md).

### One hand or two?

Pawn only compares a weapon with the kind you hold, so with a two-hander on it says nothing about one-handers, shields and off-hands. Idiot Gear adds lines to the tooltip that compare everything you'd hold, before and after:

- *With Round Shield from your bags: no upgrade, your Great Axe is 29% better.*
- *31% better than your Sharp Axe + Round Shield.*

For a one-hander or off-hand it picks the best thing in your bags to go with it. Closer than 3% counts as about the same. Damage specs that hit harder with a two-hander (retribution paladins and warriors) get that counted in: the companion sims it for your character. Without the companion it is a rough estimate. Protection is always told to stay with a one-hander and a shield.

The same comparison is used for the bag tips, for gear you can craft and for quest rewards in the leveling guide. Your other characters are compared with what they wear, as their bags can't be seen. A weapon of the other kind is never marked to sell, in case you want it for tanking. The switch is **Upgrades in Item Tooltips** in Options > AddOns > Idiot Suite.

## Idiot Leveling

### The leveling guide

![The Route tab of the leveling guide](images/leveling-guide.png)

Type `/ilevel guide`. The Route tab says where to quest next and why, with the zones after it. It goes by your level, class, talents, gear, the quests you've done and what you know about the mobs there. Quests that give something you'd wear count extra. Click a zone for its rewards and stops. Rather go somewhere else? Pick a zone under **Also good now** and press **Go here first**.

The route starts from where you stand and follows you: quests you come past on the way are done first, and when you walk somewhere else the next stop changes with you. If you start questing in another good zone, the guide goes on there.

**Not in this route, and why**, under a zone's stops, names the quests the guide left out and the reason: too low, too high for now, slower than killing mobs, only with a group, starts from an item a mob may drop, and so on. Errands to another zone are taken along when you're next to the quest giver. Click a line that ends in "and 4 more" to see all of them.

**Quests that need reputation** stay out of the route until you have it. *Not in this route, and why* says which reputation and how much is missing, such as "Need Friendly with Timbermaw Hold (2,100 to go)", and the lists of dungeon and important quests say it too. When you get there, the quests join by themselves. If someone doesn't offer you a quest the guide sent you for, it tells you and goes on without it.

**What to buy first.** Some quests only need items you can buy. Zones that have them say **Buy first** in the route, and the zone's page starts with the items. **Open shopping list** shows the full list for that zone. The next-stop box has a **To buy** button as long as something is missing.

**Quests for a group** aren't in the route by themselves. When you're at someone who gives one, and the route goes to that place anyway, the box says "With a group, also take ...". Take it, and it joins the route.

**Important quests and dungeon quests.** The list at the top left of the Route tab says what the route is for:

- **All quests, for leveling** is the normal route. Class quests, mounts and keys that are open to you stand at the top under *Do these first*, and are marked in the route.
- **Important quests** lists your class quests, mounts, and the keys that open a dungeon or another place, with the level each one starts at. Click one for the way to it, with every quest that comes before it. Each one says what it's for: the spell it teaches, the item it gives, the riding skill, or the key and what it opens. The quests on the way there say what they lead to, in the route and the next-stop box too.
- **Dungeon quests**: pick a dungeon. You see each of its quests, who gives it and where, and what has to be done first. The route takes only what is needed, in order, then goes into the dungeon and hands everything in. It works at any level, so a level 60 can still get the quests for Shadowfang Keep.

The next-stop box and the arrow follow what you picked. **Back to leveling** returns to the normal route.

The guide also shows **how much of a zone you've done**, as a percentage with a bar; the small next-stop box has the same number in its title bar. It counts the quests it would send you to there, so dungeon, group and skipped quests don't hold it back.

**Show next stop** (or `/ilevel next`) puts a small box on your screen with what to do next: which quests to take, what to kill, where to hand in. It counts along while you play, such as **1/3**, and each line says what to do: **Kill** a mob, **Loot** something from a mob it names, **Pick up** something from the ground or an object, or **Use** something. When the next step is far away it says how to get there, for example which flight master to talk to, and the arrow goes to the flight master first. **Skip** leaves out a stop you can't or don't want to do; the guide window can bring it back.

**Work is grouped.** The guide tries several orders and takes the one that earns the most for your time. So it does what lies in one area for all your quests, then hands them in together, unless an earlier hand-in opens something worth the walk.

**Quests that lead to another zone** become a trip in the route when that's worth your time, together with what follows there and the way back. Those that aren't worth a trip now are named under **Hand in later**, so nothing is forgotten.

**Did it your own way?** The guide goes by your quest log. Finished quests you didn't hand in, quests you took early, group quests you finished with friends and old low-level quests are picked up from where they are. It says so when a quest failed and has to be taken again, and when your quest log is full, which quest to drop.

**Where quest items come from.** Point at a quest in your quest log or in the tracker to see where each item it still needs comes from: who drops it, where it lies, who sells it, which other quest gives it, or which of your characters can make it (with Idiot Professions). The item's own tooltip says the same, and the guide window lists quests in your log that wait for items the route doesn't get. In the next-stop box, a **Here:** line tells you when something you need can be had where you are, and the quest you follow on the map lists all it misses. The answers come from QuestieDB. When nobody knows where an item comes from, it says so, and remembers it for your other characters once you find it.

**TomTom arrow.** Tick it at the bottom of the guide, or type `/ilevel arrow`, and TomTom's arrow always points to your next stop and moves on by itself, with or without the box. Click any stop in the list to point it there instead. Without the TomTom addon, the game's map pin is used. When there is something to kill, loot or pick up, the **area** to be in is shaded blue on your minimap instead of a dot, and the arrow says you've arrived anywhere inside it. People to talk to get a small dot. If the addon Questie Automatic Arrow is on, it keeps taking the arrow; the guide says so, and a click turns it off.

**Something wrong with a step?** Press **...** beside it in the next-stop box and say what: it isn't here, it's here where you stand, too hard, takes too long, already done, or leave it out. The route changes at once. The same menu undoes your last pick, and the **Bring back** button in the guide window undoes all of them. With a local AI model that reads notes well enough, **Something else...** lets you type it in your own words.

**It learns from how you play.** It times your kills to judge how long quests take your character. When a quest turned out to be somewhere else, or a quest it left out paid well after all, it corrects that for your other characters too.

Good to know: times are estimates. Quests for a group or a dungeon aren't part of the route, but the guide lists them with the others it left out. The route needs the QuestieDB addon.

### Talents and spells

The second tab (`/ilevel class`) says which talent points to take next, counting the ones you have, and what to cast before and during a fight at your level. Pick another spec at the top right. Every class and spec has a page; druids have one for Cat and one for Bear.

**On the talent window itself.** Open the game's own talents (N): the talent to take next has a blue border. With points to spend it says "Take" and how many; without, it says at which level. The marks move on as you place points. The button at the bottom left shows which spec is followed; click it for another. You always spend the points yourself. With dual spec, each set of talents remembers its own choice.

**Another guide's talents.** Do you prefer a guide on the web? In the companion's Leveling tab, pick your class and spec, and open the guide in your browser. Press Ctrl+A and Ctrl+C there, then **Paste copied page** in the companion: if the guide shows its talents in a calculator the companion can read, the order, class, spec and link are filled in. **Saved page...** does the same with a page you saved. Otherwise give the guide's link and click its talents in order, or paste or type them. Press **Use this order**, then type `/reload` in the game. The talent window and the Talents and spells page follow it and say which site it's from. The companion doesn't open the page itself: **Open guide** shows it in your browser. The order stays on that PC, and **Back to the built-in order** undoes it.

![The companion's Leveling tab with a talent order](images/own-talent-order.png)

### Quest mobs

With enemy nameplates on (V), a small sign marks the mobs your quests still need: crossed swords for a kill, a bag for something they drop. It goes away once that part of the quest is done. Health bars show only on your target and on mobs fighting you, so they don't block the view; the other mobs keep just their names: red for hostile, yellow for neutral, grey when someone else has tagged them. The tick **Health bars only in combat** in the leveling guide window switches that. If nameplates are off while a quest needs mobs, the addon offers to turn them on.

`/ilevel bars crowd` hides bars and names when many mobs are around instead, `/ilevel bars always` hides both all the time, and `/ilevel bars show` shows everything. The icon's size and what counts as a crowd are in Options > AddOns > Idiot Leveling.

A character you escort gets a bigger one, a shield, until the quest is done or failed; for that, the addon turns on WoW's friendly NPC nameplates during the escort and off again afterwards. While quest signs are on, nameplates show from as far away as WoW allows, unless you set a distance yourself. WoW's floating names can still show before that. None of this works inside instances.

### Shopping lists

Press **Shopping list** in the leveling guide, or type `/ilevel`. Pick a zone on the left to see its quests and the items you can bring along. Click the level range button to look further ahead.

At first it lists only quests that are done as soon as you hand in the items, and leaves items a vendor sells off your shopping list. Untick **Instant turn-ins only** or **Skip vendor items** to change that. For vendor items it names a vendor and where they stand.

With Idiot Professions on, an item one of your characters can make shows both ways below it with their cost: **buy it**, or have that character make it, down to the ore. The cheapest is filled in and a click changes it, the same as on the [shopping plan](#buy-it-or-make-it). Who makes what, and in which order, is at the end of the list.

**Send Zone** makes an Auctionator shopping list for that zone, and **Send All Zones** makes one list for all of them. It never buys anything.

The lists need the QuestieDB addon, and Auctionator for prices and lists.

| Command | What it does |
|---|---|
| `/ilevel guide` | Open the leveling guide |
| `/ilevel class` | Open talents and spells for your class |
| `/ilevel next` | Show or hide the next stop |
| `/ilevel arrow` | Turn the arrow to the next stop on or off |
| `/ilevel` | Open the shopping lists |
| `/ilevel bars` | Hide nameplate bars, or show them again |
| `/ilevel bars combat`, `crowd`, `always`, `show` | Health bars only in combat, bars and names hidden in crowds, always, or never |
| `/ilevel options` | Open the settings |

## Idiot Professions

### Finding materials

Open a profession and pick a recipe. A panel beside the window, on the side that has room, lists each material, how many you have, and where to get what is missing: your own bank or mailbox, another character's bags or bank, or a vendor and where they stand. Press **+** to count for more than one.

The same lines show in every item's tooltip, so it also works for quest items. Type `/iprof` to search everything your characters have, or to turn the panel or the tooltip lines off.

### Shopping plan

Making several, with the materials spread over your characters? Set the number and press **Start plan**. From then on every character you log in to is told exactly what to send, and nothing is asked for twice:

- A chat line at login says what this character should send, or that materials are waiting in the mail.
- At a mailbox the plan opens by itself. **Fill in the mail** writes the name and attaches the exact number from your bags, splitting a stack if it has to. Check it and press Send yourself. If you attach items by hand, the plan says when it's too many.
- What you sent counts as on its way, until the crafter takes it out of the mail. Crafting counts the number down, and the plan goes away when you're done.
- To change the number, set a new one at the recipe and press **Update plan**. **End** in the plan window stops it. You can have several plans at once.

**Still to buy** at the top of the plan adds up what this character needs to buy for its plans, what it costs and which vendor has it. **Auctionator list** puts the rest on Auctionator's Shopping tab. If making a material is cheaper than buying it, such as bolts from cloth, the plan asks for the cloth instead. A recipe you still have to buy is on the list too when you plan a gear upgrade.

Characters on different WoW accounts don't see each other's plans; those on your other computers do if you share between them.

To fill it, log in to each character once and open its bank once. After that it keeps itself up to date. It leaves out soulbound items, and characters of another realm or faction, because those can't be mailed.

**Don't know the recipe yet?** Pick it and the panel says how to learn it: the skill it needs, the trainer, vendor, quest or enemy it comes from and where, whether another character of yours has it, and what Auctionator last saw it listed for.

### Buy it or make it

When a shopping list needs something one of your characters can make, it shows both ways with their cost: buy it, or have that character make it. Say you need 100 Bronze Bar: a miner can smelt them, and the list then asks for the copper and tin ore instead. It works for every profession and goes all the way down. What you already have counts as free.

The cheapest way is filled in, and buying wins if making saves less than 5%. Click another to change it. Your choice is remembered and counts on the shopping plan, for gear upgrades and in the leveling guide. The plan then tells each character what to send, and what to make for whom.

Open each profession window, Smelting included, once on every character: that's how the addon learns what they can make. Until then it only knows their skill. It then shows them as an option that isn't sure and doesn't pick them by itself. Things with a cooldown of days, such as transmutes, are never suggested.

Click an item you make, in the plan, the lists or the gear upgrades, to open its recipe. If another character makes it, a chat line says who.

### Leveling a profession

A line on the profession window always says what to craft next, how many, and what is missing. Click it to show that recipe, ready to craft. **Leveling guide** beside it opens the whole route (`/iprof level` does too). It shows the cheapest route from where you are to 300, step by step: what to craft, about how many, and what it costs. Click a step to go to its recipe, in the profession window; that opens if it was closed. The step opens too, with the details: what to mail over from which character, what to buy, what to make, and where to learn the recipe. Point at a recipe's icon for its tooltip. When it's time for the next skill tier, a box at the top says what it needs and where to get it.

If the step you're on needs things you don't have, **Buy first** above the steps lists them and says which ones a vendor sells. **Auctionator list** makes a shopping list of them.

**Shopping list**, next to **Steps**, adds up everything the route still needs, patterns included: to the skill you can reach now, or all the way to 300. It leaves out what you already own, and makes an Auctionator list with one click. Skill-ups are partly luck, so you'll need a bit more or less in the end.

The button beside it chooses what the route saves. **Cheapest** spends the least gold. **Fastest** spends the least time crafting, as long as a minute saved costs no more than about 10 gold (less at low skill). The shopping list follows your choice.

Some recipes can only be made beside a campfire with something special set up, such as a loom or a tanning rack. The guide may use them, says so at the step, and puts the item on the shopping list if you don't have one. Tick **Avoid campfire items like looms** to leave those recipes out. That can cost more, or leave a few points without a recipe.

The guide compares whole routes with every recipe you know or can get from a trainer, a vendor or the auction house. A pattern only comes up if it saves clearly more than it costs by the time you reach 300. Open the profession's window once per character, because the game only tells the addon which recipes you know then.

Everything you and your other characters already have counts as free, so the route changes with what you own. Prices come from Auctionator, so scan the auction house and visit the vendors now and then. A `~` means that part of the price is a guess, because Auctionator hasn't seen it yet. The number of crafts is an estimate, because the game doesn't tell the exact chance of a skill-up. The guide counts your own crafts, on all your characters, and corrects its numbers as you go: a few lucky ones change little, many change more. Open a step to see your results for that recipe. **Shopping plan** opens your plan, or makes one of the first step.

### Gear upgrades you can craft

![Gear upgrades you can craft, with buttons to plan them](images/craftable-upgrades.png)

Recipes that make something better than what you wear are marked in the game's own recipe list: green with how much better it is (*+12%*) if you can craft and wear it now, orange if you first need a level, more skill or the recipe. **Gear upgrades** on the profession window lists the best ones for each slot, with what is missing. Press **-** and **+** there to look 0 to 20 levels ahead (5 to start with). Click one to show its recipe. `/iprof upgrades` lists all your professions together. **Plan** beside an upgrade puts it on your shopping plan, and **Plan all for now** adds everything you can craft and wear today. It needs Idiot Gear and the Pawn addon, and goes by the scales you have turned on in Pawn.

Recipes you don't know count if a trainer or vendor has them, one of your characters does, or Auctionator has seen them, and if you can have the skill in that time, at five points a level. A one-hander is compared with a two-hander you wear (and the other way round) as described under [One hand or two?](#one-hand-or-two)

### Where the data comes from

Vendors come from the QuestieDB addon, who teaches or sells a recipe and where from What's Training?, and auction prices from Auctionator. Without them, everything else still works.

| Command | What it does |
|---|---|
| `/iprof` | Open the window |
| `/iprof silk` | Search for something |
| `/iprof plan` | Open the shopping plan |
| `/iprof level` | The leveling guide for your professions |
| `/iprof upgrades` | The gear upgrades you can craft |
| `/iprof forget Name` | Forget a character you deleted or moved |

## Coming from the seven earlier addons

Before version 0.17 the suite was seven addons. Now it is five:

| Before | Now in |
|---|---|
| Idiot Filter, Idiot Filter Notes | Idiot Chat |
| Idiot Check - Range, Idiot Check - Mob Stats | Idiot Combat |
| Idiot Check - Gear | Idiot Gear |
| Idiot Prep, and Mob Stats' quest icons and nameplate bars | Idiot Leveling |
| Idiot Stash | Idiot Professions |

The companion moves them for you while WoW is closed. Your settings, notes, saved characters and everything it learned come along, and all the old commands (`/icgear`, `/iprep`, `/istash` and the rest) still work. If you had only one half of a new addon, the other half starts turned off. A backup of the old addons and their saved data is in `%LOCALAPPDATA%\IdiotSuiteCompanion\backup`.

If you copied addons by hand, delete the old folders: old and new must not be on together.

## How the companion works

Addons can't read files or run simulations, so the companion does that outside the game:

1. While you play, WoW writes log files, and saves your addons' data when you log out.
2. Then the companion reads them and learns.
3. The addons load the results at your next login or `/reload`.

In **Settings** you can have it run while you play instead, or only when you press **Run now**.

If you use the local LLM, **Settings** also has a choice for each part that uses it (chat, the leveling guide with your quest notes, gear questions): as you play, after you log out, or off.

Closing the window keeps it running in the tray. To quit, right-click the tray icon, or tick *Closing the window quits the companion and stops Ollama* in Settings.

## The tabs

| Tab | What's there |
|---|---|
| **Home** | What happened in your last play session, the one thing to work on next, and the state of each part |
| **Chat Filter** | Which channels to learn from, and the latest report |
| **Mob Stats** | What it has learned about mobs |
| **Gear** | Your characters, their stat weights and what to get next, with a box to ask about an item, a dungeon or a slot |
| **Leveling** | Follow the talent order of a guide you like |
| **Play** | Tips, death recaps and the danger list |
| **Addons** | The Idiot Suite addons, all your other addons, and a checkup that finds addons doing the same job. Its **Fix for me** turns the extra ones off after showing you the list, and can be undone |
| **Settings** | WoW folder, when to run, the AI model, sharing between computers |
| **Activity** | A log of what the app did |
| **About** | Your version, and **Check for updates** |

On the **Play** tab, **Comment** tells the app why you do something on purpose, so it stops counting it. **Dismiss** hides a tip. The combat log doesn't show key presses or why a cast was stopped, so read the tips as hints.

## Your other addons

![The Addons tab](images/addons-tab.png)

On the **Addons** tab, **All addons** lists every addon you have. Pick one in the list to work with it.

- **Remove** takes an addon out and keeps a copy. **Put back** brings it back, or returns to the version you had before an update. Its settings stay either way.
- **Check for updates** and **Update** work for addons whose authors publish them on GitHub; those say *GitHub* in the list. Tick the box at the bottom to have this done once a day. For another addon on GitHub, press **Add from GitHub** and paste its address. Only add addons from authors you trust.
- The rest say *Update elsewhere*: they update where you got them. The companion can't download from CurseForge, because its rules don't allow other addon managers, so keep its app for those.

Close WoW before you remove or update an addon.

## The optional AI model

Everything except the Chat Filter tab's own learning works without it, and Idiot Chat still learns from your clicks. With it:

- **Chat Filter** reads the conversation around hidden and dimmed messages and leaves only the unsure ones for you.
- **Gear** understands questions in your own words, like "something for my feet, but I can't raid". The answer still comes from the simulations.
- **The leveling guide** checks quests you dropped, and reads the notes you type at a step. Only some models read notes well enough; the list in Settings says which.

The model runs on your PC through [Ollama](https://ollama.com), and your chat never leaves your computer for it.

**Which model:** setup looks at your graphics card, your memory and WoW's graphics settings, and recommends a model and whether it can work while you play. In Settings, **What suits this PC?** does the same later, for example after you change your graphics settings. It only reads, and nothing is downloaded until you say so.

**Let the companion set it up:** in Settings, tick **Use a local LLM** and **Let the companion download and install Ollama and AI models**, then press **Install Ollama / download the model**. Ollama is about 1 GB and the model a few GB more. Ollama comes from its official release and is only installed if its checksum and signature are right. Like any Ollama install, it starts with Windows.

**Or do it yourself:** install Ollama, run `ollama pull phi4-mini` (or the model recommended for your PC), and press **Check Ollama** in Settings.

## Playing on several computers

In Settings, under **Share between your computers**, pick a folder that Google Drive, OneDrive or similar syncs. Pick the same folder on each computer. Start with the one whose filter you like best.

Shared: your filter's rules, topics, settings and what it learned, the text of messages you confirmed or rescued, player notes with names, mob data, play tip counts with your comments, the switches and settings of all Idiot Suite addons, what the leveling and profession guides learned, and your characters' gear, bags and bank, so bag tips and materials know all of them. What was learned on different computers is put together; if the same thing changed on two of them, the newest counts. Not shared: the chat log, who said something, your WoW folder and account, window places, and simmed stat weights.

**The same addons everywhere:** on the Addons tab, under **All addons**, press **Same addons on all PCs** on each PC. Missing addons, newer versions and settings are then copied through your shared folder while WoW is closed. What gets replaced is backed up. Where your windows are, their size and their scale stay as they are on each PC, because your screens can differ. If settings differ, you pick once which PC's to keep. If you remove an addon on one PC, the others ask before they do the same. Let your sync app finish before you play on the other PC.

Did versions 0.20 to 0.22 move your windows around? The Addons tab then offers **Put the windows back**.

**Or pick them yourself:** press **Compare my computers** on each PC. The list then shows what's missing, older or newer on the others. With **Same settings on all PCs** you pick the addons whose settings should match. Close WoW on one computer and let your sync app finish before you play on the other. If the settings changed on both, the companion asks which to keep. Addons that save your chat, like Prat, are left out.

Everyone who can open that folder can read this, so use a private one. Keep the companion on the same version on all your computers.

## WoW's log files

The companion learns from two files in `World of Warcraft\_forever_\Logs`. The addons turn them on at login:

| File | Turned on by | Turn it off |
|---|---|---|
| `WoWChatLog.txt` | Idiot Chat | Options > AddOns > Idiot Chat - Filter > **Turn On Chat Logging at Login** |
| `WoWCombatLog-….txt` | Idiot Combat | Options > AddOns > Idiot Combat - Mob Stats > **Turn On Combat Logging at Login** |

The chat log holds all your chat, whispers and guild chat included. It stays on your PC, and the companion learns only from the channels you picked.

These files grow. Once the companion has read them and WoW is closed, it deletes the chat log at 10 MB and the combat logs at 50 MB. Change the limits on the Chat Filter and Mob Stats tabs; 0 means never. A part that is turned off doesn't clean up its log. Chat Filter only runs with the AI model on, so without it, delete the chat log yourself now and then or turn chat logging off.

## Fixing problems

**An addon doesn't show up in the game.** Check on the Addons tab that it's installed, then close WoW fully and start it again. `/reload` isn't enough for new files.

**An addon isn't up to date.** The companion can't replace addons while WoW is open. Close WoW and wait a moment, or press the button on the Addons tab.

**The Play tab is empty, or mob data doesn't grow.** Type `/icmob status` in the game to see whether the combat log is on. Play for a while, log out, then press **Run now**.

**No gear weights.** The sim engine must be installed (Gear tab) and Pawn must be on. Type `/igear` to see what's missing.

**No icon next to a player I marked.** The note needs the player's first and last name. Open `/pnotes` and edit it.

**Update now doesn't do anything.** Versions 0.3.7 and 0.3.8 had this problem. Download the newest setup from the [releases page](https://github.com/RealMaeel/IdiotSuiteCompanion/releases/latest) and run it over the old one. Your settings stay.

**Something else?** The Activity tab says what the app did. [Open an issue](https://github.com/RealMaeel/IdiotSuiteCompanion/issues) with what you see there, and leave out other players' names.

## Uninstall

Remove Idiot Suite Companion in Windows Settings. The addons stay in your WoW folder; delete their folders in `_forever_\Interface\AddOns` if you don't want them. The companion's own data is in `%LOCALAPPDATA%\IdiotSuiteCompanion`.
