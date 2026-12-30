---
description: Have Gemini (Antigravity CLI, agy) review the current changes for UI/wording problems, rule breaks and bugs
argument-hint: [what to focus on]
allowed-tools: Bash(git diff:*), Bash(git show:*), Bash(git status:*), Bash(agy:*)
---
Get a second opinion from Gemini on the uncommitted changes (or, if there are none, the last commit).

Run, from the repo root, sending the request and the diff together as the prompt:

( echo "Review this Idiot Suite change (rules in AGENTS.md). Look for confusing UI or wording, unsafe defaults, broken AGENTS.md rules, and bugs. Most important first, each with a fix. Don't change any files. Focus: $ARGUMENTS"; echo; git diff HEAD ) | agy

(If `git diff HEAD` is empty, use `git show HEAD` instead.)
If `agy` isn't found or isn't signed in, say so in one line and do the review yourself.
Then fix what Gemini got right, run both test suites, and tell the owner in a few lines what you changed and what
you disagreed with.
