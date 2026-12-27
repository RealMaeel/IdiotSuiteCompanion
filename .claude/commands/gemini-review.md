---
description: Have Gemini (Gemini CLI) review the current changes for UI/wording problems, rule breaks and bugs
argument-hint: [what to focus on]
allowed-tools: Bash(git diff:*), Bash(git status:*), Bash(gemini:*)
---
Get a second opinion from Gemini on the uncommitted changes (or, if there are none, the last commit).

Run, from the repo root:

git diff HEAD | gemini -p "Review this Idiot Suite change (rules in AGENTS.md). Look for confusing UI or wording, unsafe defaults, broken AGENTS.md rules, and bugs. Most important first, each with a fix. Focus: $ARGUMENTS"

(If `git diff HEAD` is empty, use `git show HEAD` instead.)
If `gemini` isn't found or isn't signed in, say so in one line and do the review yourself.
Then fix what Gemini got right, run both test suites, and tell RealMaeel in a few lines what you changed and what
you disagreed with.
