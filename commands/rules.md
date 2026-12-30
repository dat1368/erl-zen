---
description: List erl-zen rules turned off, or turn rules off or on for this repo or just for you
argument-hint: "[off|on <ID>... [--user]]"
allowed-tools: Bash(${CLAUDE_PLUGIN_ROOT}/scripts/rules.sh:*)
---

Result of `/erl-zen:rules $ARGUMENTS`:

!`${CLAUDE_PLUGIN_ROOT}/scripts/rules.sh $ARGUMENTS`

Show the user this result as it is, in a few lines. Do not edit any file and do not run anything else.

- After `off` or `on` without `--user`, add that committing `.erl-zen.config` turns the rule off or on for the whole team, and that `--user` changes it only for them, in `~/.config/erl-zen/config`.
- If the result says an ID does not exist, point them to the rule index at https://dat1368.github.io/erl-zen/rules.html.
- Usage: `/erl-zen:rules` lists, `/erl-zen:rules off STY-05 OTP-15` turns rules off, `/erl-zen:rules on STY-05` turns one back on, and `--user` applies the change only to them.
