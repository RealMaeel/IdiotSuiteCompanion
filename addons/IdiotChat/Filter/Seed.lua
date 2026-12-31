-- Idiot Chat: starter examples so it works before it has learned anything.
-- Built in memory at every load (never saved), each worth one manual flag.
-- Kept Teen-rated so the addon is fine to publish.
local ns = select(2, ...).Filter

local LINK = "|cff1eff00|Hitem:2589::::::::1:::::::|h[Linen Cloth]|h|r"

local JUNK = {
  "moo", "mooooo", "MOOOOOOO", "moo moo", "m00", "moo?", "MOO MOO MOO",
  "who else is mooing", "chuck norris can solo onyxia", "chuck norris doesnt need a mount",
  "go back to retail", "go back to classic", "ur mom", "your mom lol",
  "noob", "cry more", "l2p", "learn to play noob", "uninstall", "ez", "get rekt",
  "trash player", "imagine being this bad", "cope", "seethe", "ratio", "who asked",
  "nobody asked", "mad?", "lol noob", "kek", "ok boomer", "touch grass", "skill issue",
  "lmao get good", "you are so bad at this game", "biggest clown on the server",
  "spam the chat", "shut up nerd",
}

local FINE = {
  "WTS " .. LINK .. " 5g each", "WTB copper ore", "LF tank for deadmines", "LFM healer then go",
  "lf1m dps", "selling enchants tips appreciated", "anyone know where the quest giver is?",
  "how do i get to the barrens?", "does anyone have a portal to stormwind", "can someone help with this elite quest",
  "where is the flight master?", "is the world boss up?", "thanks for the help", "LF crafter for " .. LINK,
  "buying mageweave cloth", "what level do you get your mount?", "LFG scarlet monastery",
  "price check on " .. LINK, "ty", "lf group for the elite quest", "inv please",
  "rare spawned near the lake", "guild recruiting casual raiders, whisper me",
  -- everyday words that also show up in junk, so they don't count as junk on their own
  "lol thanks", "lol nice one", "haha lol that was close", "your guild is great", "you are a lifesaver",
  "ok see you there", "who is selling bags",
}

function ns.Seed()
  local layer = { junk = {}, fine = {}, nJunk = 0, nFine = 0 }
  ns.seedLayer = layer
  for _, text in ipairs(JUNK) do
    ns.Model.AddTo(layer, "junk", ns.Model.Prepare({ raw = text, t = 0 }), ns.Model.MANUAL_W)
  end
  for _, text in ipairs(FINE) do
    ns.Model.AddTo(layer, "fine", ns.Model.Prepare({ raw = text, t = 0 }), ns.Model.MANUAL_W)
  end
end
