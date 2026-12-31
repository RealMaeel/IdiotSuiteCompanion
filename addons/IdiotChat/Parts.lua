-- The parts of Idiot Chat, for the page Options > AddOns > Idiot Suite.
local _, suite = ...
local filter, notes = suite.Filter, suite.Notes

IdiotSuiteButton.AddPart({ addon = "IdiotChat", key = "filter", name = "Chat Filter",
  tip = "Hides or grays out spam in the channels you choose. What it has learned is kept while it's off.",
  get = function() return not filter.IsOff() end, set = filter.TurnOn })
IdiotSuiteButton.AddPart({ addon = "IdiotChat", key = "notes", name = "Player Notes",
  tip = "Your notes and icons on other players, in chat, tooltips and above their heads. Your notes are kept while it's off.",
  get = function() return not notes.IsOff() end, set = notes.UI.TurnOn })
