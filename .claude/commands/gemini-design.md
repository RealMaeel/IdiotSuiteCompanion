---
description: Ask Gemini (Antigravity CLI, agy) for the player-facing design of a feature before building it
argument-hint: <feature to design>
allowed-tools: Bash(agy:*)
---
Ask Gemini for a design proposal, then summarise it for the owner and say how you'd build it.

Run, from the repo root (Antigravity loads AGENTS.md and GEMINI.md itself):

agy -p "Design the player-facing side of this feature for the Idiot Suite (see AGENTS.md): $ARGUMENTS. What the player sees and does, exact labels and wording, defaults, and what to leave out. Short bullet lists. Don't write code and don't change any files."

If `agy` isn't found or isn't signed in, say so in one line and offer your own design instead.
Then: list the parts of Gemini's proposal you'd use, anything you'd change and why, and wait for the owner's go-ahead
before building.
