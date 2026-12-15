---
name: erl-zen-review
description: Manual read-only review of Erlang/OTP changes (a branch, commit range, PR, or the working tree) against the erl-zen rules. Reports ranked findings with rule IDs; never edits files or posts comments.
disable-model-invocation: true
argument-hint: "[branch | commit range | PR number/URL]"
---

# erl-zen-review

Review an Erlang/OTP diff against the erl-zen rules and report findings. Target: `$ARGUMENTS` (may be empty).

## Read-only contract

- Never modify tracked files, never create commits, never post PR comments or reviews, never push. `gh pr diff` and other reads are fine.
- Never run tests unless the user asks.
- Compile, xref, Dialyzer and elvis run only on the checked-out tree (step 3). Building runs repo code (Makefile, rebar plugins) and may create untracked outputs (`_build`, a PLT). Run `git status --porcelain` before and after; if a tracked file changed, report it.

## 1. Resolve the diff

Default branch `<default>`: `git symbolic-ref --short refs/remotes/origin/HEAD`; if unset, `main`, else `master`. If none exists or `git merge-base` fails, ask the user for the base.

Target type: all digits or a GitHub PR URL is a PR; contains `..` is a range; anything else is a branch. Use `git diff --no-color --no-ext-diff` for every diff.

| Target | Diff |
|---|---|
| empty | `git diff $(git merge-base HEAD <default>)` (committed and working-tree changes) |
| branch | `git diff $(git merge-base <default> <branch>)..<branch>` |
| range | `git diff <range>` |
| PR | `gh pr diff <n>`; if `gh` is unavailable or unauthenticated, say so and ask for a branch |

Changed lines are the new-side hunk ranges: get them from `git diff -U0` (for `gh pr diff`, count from the `@@ -a,b +c,d @@` headers). Untracked files (`git ls-files --others --exclude-standard`) in the empty-target case are reviewed whole.

Keep `.erl`, `.hrl`, `.app.src`, `rebar.config`, `erlang.mk`, `sys.config`, `elvis.config` hunks; skip `_build/`, `deps/`, `_checkouts/` and generated files. If only config or `.app.src` files changed, review them against the TL entries; stop only if no Erlang-related file changed.

## 2. Read the rules

Read `../erl-zen/SKILL.md` (relative to this file's directory): OTP detection (VER-01), project conventions win, core rules. Detect the target OTP the same way and gate findings by `../erl-zen/references/otp-versions.md`. Repo `AGENTS.md`/`CLAUDE.md`, `elvis.config` and neighbouring code override plugin defaults: do not flag what the repo deliberately does. Read the repo's `.erl-zen.config` and the user's `~/.config/erl-zen/config` if present (format in `../erl-zen/SKILL.md` section 2): never report an ID either one disables, and add its `extra_rules` files to the references walked in step 4. Never edit that file here.

## 3. Checks on the checked-out tree

Run these only when the target is what is checked out: no argument, or a branch equal to the current branch. For a PR, another branch or a range, skip them, review from the diff alone, and say so in the output.

- Elvis (TL-05, `../erl-zen/references/tooling.md`), from the project root, on each changed `.erl`/`.hrl`: `elvis rock --output-format plain --config <config> <file>`. Config: the repo's `elvis.config`, else the plugin's `config/elvis.config`, which is `../../config/elvis.config` relative to this file's directory (`${CLAUDE_PLUGIN_ROOT}/config/elvis.config` when set). If that file does not exist (skills-only install), use the repo's own `elvis.config`, or skip elvis and say so. `ERL_ZEN_ELVIS` overrides the elvis binary. The hook needs elvis built from master at or after commit 4aa2540 (release 6.0.0 fails with `--output-format parsable`); if missing or failing, say so and continue.
- Compile: the repo's own command (`rebar3 compile`, `make`; TL-01), only if dependencies are already fetched; never trigger downloads.
- xref (TL-04): when `xref_checks` is configured or the erlang.mk xref target exists.
- Dialyzer: only when a PLT already exists (TL-03).

Keep only findings on changed lines; the rest are pre-existing. Never run tests; if behaviour changed, name the narrow suite to run (TST-09).

## 4. Walk every reference against the diff

Read each file in `../erl-zen/references/` and check the changed lines: `style.md`, `efficiency.md`, `otp-design.md`, `concurrency.md`, `distribution.md`, `testing.md`, `tooling.md`, `debugging.md`, `otp-versions.md`. Include the pitfall entries in `otp-design.md`, `concurrency.md` and `distribution.md` even when the diff looks small. Cite only IDs that exist as headings there or in an `extra_rules` file; a finding with no fitting rule uses `-` as RULE-ID.

## 5. Report

Findings only for lines the diff introduces or changes, one line each:

`file:line — RULE-ID — why — suggested fix`

Severities, one section each, omit empty ones:

- **Blocker**: crash, data loss, deadlock, unbounded growth, or compile/xref/Dialyzer failure introduced by the diff.
- **Major**: violates a rule with a real runtime or maintenance cost (supervision, error handling, race, hot-path cost).
- **Minor**: violates a rule with limited impact (spec, naming, structure thresholds).
- **Nit**: style the repo's own config allows but the references advise against.

Then `Pre-existing (not introduced by this diff)`: a short list of `file:line — RULE-ID`, no fixes.

Open with one line: target, diff base, OTP version used, checks run or skipped (and why), and the IDs skipped by the rule config, if any. Close with counts per severity. If there are no findings, say so. If there are findings, end with one line: `Turn a rule off: /erl-zen:rules off <ID>`.
