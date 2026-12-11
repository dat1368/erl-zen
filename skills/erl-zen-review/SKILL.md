---
name: erl-zen-review
description: Manual read-only review of Erlang/OTP changes (a branch, commit range, PR, or the working tree) against the erl-zen rules. Reports ranked findings with rule IDs; never edits files or posts comments.
disable-model-invocation: true
argument-hint: "[branch | commit range | PR number/URL]"
---

# erl-zen-review

Review an Erlang/OTP diff against the erl-zen rules and report findings. Target: `$ARGUMENTS` (may be empty).

## Read-only contract

- Never edit or create files, never post PR comments or reviews, never push, never commit.
- `gh pr diff` and other reads are fine. Never run tests unless the user asks.
- Run the repo's compile, xref and Dialyzer only when already configured (step 4); never add config or tools.

## 1. Resolve the diff

| Target | Diff |
|---|---|
| empty | `git diff $(git merge-base HEAD <default>)` (committed and working-tree changes together) |
| branch | `git diff $(git merge-base HEAD <branch>)..<branch>` |
| range `a..b` / `a...b` | `git diff <range>` |
| PR number or URL | `gh pr diff <n>`; if `gh` is unavailable or unauthenticated, say so and ask for a branch |

`<default>` is the branch named by `git symbolic-ref --short refs/remotes/origin/HEAD`; if unset, `main`, else `master`. Note untracked `.erl`/`.hrl` files in the empty-target case and review them whole.

Keep `.erl`, `.hrl`, `.app.src`, `rebar.config`, `erlang.mk`, `sys.config`, `elvis.config` hunks. Skip `_build/`, `deps/`, `_checkouts/` and generated files. If no Erlang file changed, say so and stop.

## 2. Read the rules

Read `../erl-zen/SKILL.md` (relative to this file): OTP detection (VER-01), project conventions win, core rules. Detect the target OTP the same way and gate every finding by `../erl-zen/references/otp-versions.md`. Repo `AGENTS.md`/`CLAUDE.md`, `elvis.config` and neighbouring code override plugin defaults: do not flag what the repo deliberately does.

## 3. Lint the changed files

Run elvis by hand (TL-05, `../erl-zen/references/tooling.md`) on each changed `.erl`/`.hrl` file that exists in the working tree, from the project root, with `--output-format plain`. Config: the repo's `elvis.config`, else the plugin's `config/elvis.config`, which is `../../config/elvis.config` relative to this file (`${CLAUDE_PLUGIN_ROOT}/config/elvis.config` when that variable is set). Elvis 6.0.0 or newer; if elvis is missing or fails, say so and continue. For a PR or branch not checked out, skip elvis and say so.

Keep only elvis findings on lines the diff adds or changes; the rest are pre-existing.

## 4. Repo checks (only when already configured)

- Compile: the repo's own command (`rebar3 compile`, `make`; TL-01).
- xref (TL-04): when `xref_checks` is configured or the erlang.mk xref target exists.
- Dialyzer: only when a PLT already exists; skip otherwise (TL-03).

Report only warnings in changed lines. Never run tests; if the diff changes behaviour, say which narrow suite to run (TST-09).

## 5. Walk every reference against the diff

Read each file in `../erl-zen/references/` and check the changed lines against it: `style.md`, `efficiency.md`, `otp-design.md`, `concurrency.md`, `distribution.md`, `testing.md`, `tooling.md`, `debugging.md`, `otp-versions.md`. Include the pitfall entries in `otp-design.md` (OTP), `concurrency.md` (CON) and `distribution.md` (DST) even when the diff looks small. Cite only IDs that exist as headings in those files; if nothing fits, do not invent an ID.

## 6. Report

Findings only for lines the diff introduces or changes. One line each:

`file:line — RULE-ID — why — suggested fix`

Severities, one section each, omit empty ones:

- **Blocker**: crash, data loss, deadlock, unbounded growth, or compile/xref/Dialyzer failure introduced by the diff.
- **Major**: violates a rule with a real runtime or maintenance cost (supervision, error handling, race, hot-path cost).
- **Minor**: violates a rule with limited impact (spec, naming, structure thresholds).
- **Nit**: taste or elvis-level style the repo config would accept.

Then `Pre-existing (not introduced by this diff)`: a short list of `file:line — RULE-ID` for issues in untouched lines you noticed. No fixes, no detail.

Open with one line: target, diff base, OTP version used, which checks ran or were skipped. Close with counts per severity. If there are no findings, say so.
