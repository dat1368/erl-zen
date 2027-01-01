<div align="center">

<img src="assets/banner.svg" alt="erl-zen: Claude Code skills and hooks for writing and reviewing Erlang/OTP code" width="100%">

# erl-zen

**Claude Code skills and hooks for writing and reviewing Erlang/OTP code.**

[![Release](https://img.shields.io/github/v/release/dat1368/erl-zen?label=release&color=e5484d)](https://github.com/dat1368/erl-zen/releases/latest)
[![CI](https://github.com/dat1368/erl-zen/actions/workflows/ci.yml/badge.svg)](https://github.com/dat1368/erl-zen/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![OTP](https://img.shields.io/badge/OTP-25%2B%20%C2%B7%20hooks%2027%2B-a90533?logo=erlang&logoColor=white)](#requirements)
[![Claude Code](https://img.shields.io/badge/Claude%20Code-plugin-d97757)](#install)
[![Stars](https://img.shields.io/github/stars/dat1368/erl-zen?style=flat&logo=github&color=e5484d)](https://github.com/dat1368/erl-zen/stargazers)
[![Sponsor](https://img.shields.io/badge/Sponsor-%E2%99%A5-ea4aaa?logo=githubsponsors&logoColor=white)](https://github.com/sponsors/datnguyen-tt)

**[Website](https://dat1368.github.io/erl-zen/)** · [Why](#why-erl-zen) · [Install](#install) · [Usage](#usage) · [Hooks](#hooks) · [Rule index](#rule-index) · [FAQ](#faq) · [Releases](https://github.com/dat1368/erl-zen/releases)

</div>

---

erl-zen is a Claude Code plugin that helps Claude write and review Erlang/OTP code: processes, `gen_server`, supervisors, ETS, error handling, performance and the OTP 27/28 `maybe` expression. It works with rebar3 and erlang.mk projects on the BEAM.

The rules are short, with IDs, thresholds and sources. Two hooks lint each edit with elvis and check that the project still builds at the end of a turn.

![Animated terminal: Claude edits src/user.erl, the elvis hook reports no_deep_nesting with rule STY-01, Claude flattens the case, then elvis, rebar3 compile and xref pass](assets/demo.svg)

<p align="center"><img src="assets/flow.svg" alt="Flow diagram: Claude edits an Erlang file, the elvis lint hook reports the one violation the edit added, and Claude fixes it" width="100%"></p>

## Install

In Claude Code:

```text
/plugin marketplace add dat1368/erl-zen
/plugin install erl-zen@erl-zen
```

That's it. Run `/reload-plugins` or start a new session. From a shell: `claude plugin marketplace add dat1368/erl-zen`, then `claude plugin install erl-zen@erl-zen`.

Optional: install elvis to turn on the lint hook (see [Hooks](#hooks)). Without it, the skills and the build check still work.

## Why erl-zen

- **It checks your OTP release before it writes.** Claude reads `minimum_otp_vsn`, `.tool-versions`, `.erlang-version` or the CI matrix, then uses `maybe`, sigils or the `json` module only where that release has them ([VER-01 to VER-14](skills/erl-zen/references/otp-versions.md)).
- **It covers what a linter can't see.** 127 of the 141 rules have no elvis check, for example unsupervised processes ([OTP-02](skills/erl-zen/references/otp-design.md)), slow work inside `handle_call` ([OTP-10](skills/erl-zen/references/otp-design.md)) and a `handle_info` with no catch-all clause ([OTP-11](skills/erl-zen/references/otp-design.md)).
- **Every rule cites the Erlang docs.** Each of the 141 rules has an ID, a threshold and a link to its source, such as the Efficiency Guide or the `gen_server` docs, so a review finding points to the docs ([rule index](https://dat1368.github.io/erl-zen/rules.html)).
- **Legacy code stays quiet.** The lint hook runs elvis before and after each edit and reports only what that edit added, matched by rule and function ([`hooks/elvis-check.sh`](hooks/elvis-check.sh)). The review skill keeps findings to changed lines.
- **Your repo's rules win.** Claude never edits your `elvis.config`, never adds `-elvis` suppressions or new tools, and leaves code outside the task alone ([TL-09](skills/erl-zen/references/tooling.md), [`SKILL.md`](skills/erl-zen/SKILL.md)).

## Usage

No command is needed. Claude loads the `erl-zen` skill by itself when you write, edit or debug Erlang/OTP code, or work on `rebar.config`, `erlang.mk` or `elvis.config`.

- `/erl-zen:erl-zen-review [branch | commit range | PR number/URL]`: reviews a diff and lists findings with rule IDs. Read-only: it never edits files or posts comments. It runs only when you call it.
- `/erl-zen:erl-zen`: runs the main skill by hand. Rarely needed.
- `/erl-zen:rules [off|on <ID>... [--user]]`: lists the rules turned off, or turns rules off or on. See [Turn rules off or add team rules](#turn-rules-off-or-add-team-rules).

Plugin commands are named `plugin:skill`. The plugin and its main skill are both called `erl-zen`, hence `/erl-zen:erl-zen`.

## Hooks

### Lint on edit (elvis)

Runs elvis before and after every `Edit`, `Write` or `MultiEdit` on a `.erl` or `.hrl` file, and reports only what the edit added. Findings are compared by rule and function, not line number, so moved lines do not count. The same finding (file, rule, function) is reported at most twice per session. Claude sees the list and fixes it.

- The project's own `elvis.config` wins. It is looked up from the project root up to the git top level; without one, the plugin's `config/elvis.config` is used.
- Files under `_build`, `_checkouts` and `deps` are skipped.
- It never blocks you: a missing or crashing elvis gives a one-time note, a timeout a short note.

Optional: install elvis 6.0.1 or newer (needs OTP 27 or newer) to turn this hook on. Release 6.0.0 fails with `--output-format parsable`, which the hook uses (fixed in inaka/elvis#617, released in 6.0.1).

```bash
git clone --branch 6.0.1 https://github.com/inaka/elvis
cd elvis
rebar3 escriptize
export PATH=${PWD}/_build/default/bin:${PATH}   # add to your shell profile
```

Or point `ERL_ZEN_ELVIS` at the binary.

### Build check at end of turn

Runs when Claude finishes a turn (`Stop`), only if an `.erl`, `.hrl`, `.app.src` or `rebar.config` file was edited.

- Compiles the project. For rebar3, also runs xref when `xref_checks` is set. erlang.mk projects are compiled only (`make xref` would fetch a tool).
- Dialyzer runs only with `ERL_ZEN_DIALYZER=1` and an existing PLT; the hook never builds one. It never runs tests.
- Errors with a `file:line` go back to Claude to fix, at most 3 times per turn. After that, or when the failure has no `file:line` (deps, network, config), it only leaves a note.
- One 120 s budget (`ERL_ZEN_BUILD_TIMEOUT`) covers the whole check; steps left when it runs out are skipped with a note. A missing build tool or a timeout never blocks.

### Settings

Set these in the environment Claude Code is started with. Switches take exactly `1`.

| Variable | Default | Effect |
|---|---|---|
| `ERL_ZEN_DISABLE_ELVIS` | unset | `1` turns the elvis hook off |
| `ERL_ZEN_DISABLE_BUILD` | unset | `1` turns the build check off |
| `ERL_ZEN_DIALYZER` | unset | `1` adds Dialyzer to the build check, only if a PLT exists |
| `ERL_ZEN_ELVIS` | `elvis` | elvis executable to run |
| `ERL_ZEN_CACHE` | `~/.cache/erl-zen` | per-session state (baselines, edited files) |
| `ERL_ZEN_ELVIS_TIMEOUT` | `5` | seconds per elvis run, then the file is skipped |
| `ERL_ZEN_BUILD_TIMEOUT` | `120` | seconds for the whole build check, then the remaining steps are skipped |

To turn everything off, disable the plugin in `/plugin`.

## Other install: skills only (`npx skills add`)

```bash
npx skills add dat1368/erl-zen
```

This copies the two skills only; commands are then `/erl-zen` and `/erl-zen-review`. To add the hooks, clone the repo and add them to `~/.claude/settings.json`, using the clone path in place of `${CLAUDE_PLUGIN_ROOT}`:

```bash
git clone https://github.com/dat1368/erl-zen ~/erl-zen
```

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Edit|Write|MultiEdit",
        "hooks": [
          { "type": "command", "command": "\"$HOME/erl-zen/hooks/elvis-check.sh\" pre" }
        ]
      }
    ],
    "PostToolUse": [
      {
        "matcher": "Edit|Write|MultiEdit",
        "hooks": [
          { "type": "command", "command": "\"$HOME/erl-zen/hooks/elvis-check.sh\" post" }
        ]
      }
    ],
    "Stop": [
      {
        "hooks": [
          { "type": "command", "command": "\"$HOME/erl-zen/hooks/build-check.sh\"", "timeout": 150 }
        ]
      }
    ]
  }
}
```

If `~/.claude/settings.json` already has a `hooks` section, add these entries to it.

Headless runs (`claude -p --plugin-dir <dir>`) of the review skill also need `--add-dir <dir>` so it can read the references.

## Updates

Rule changes are collected into a versioned release about once a week: when three or more rules were added, removed or changed, or after two weeks at the latest. A week with no rule changes has no release. A serious bug, such as a hook that breaks builds or a harmful rule, gets a patch release right away.

Claude Code does not update plugins from this marketplace by itself. To update:

```bash
claude plugin marketplace update erl-zen
claude plugin update erl-zen@erl-zen
```

Then restart Claude Code. Rules are instructions Claude follows and hooks are code that runs on your machine, so read what changed first: each [release](https://github.com/dat1368/erl-zen/releases) lists the rule IDs with the reason and links the full diff. To update without that step, turn on auto-update for erl-zen in `/plugin`, Marketplaces tab.

## What runs on your machine

- The hooks and `/erl-zen:rules` are the bash scripts in [`hooks/`](hooks) and [`scripts/`](scripts). They make no network requests of their own, send no telemetry and read no credentials.
- The build check runs your project's own `rebar3 compile` or `make`. As when you run them yourself, these execute the project's build code and may fetch missing dependencies. `ERL_ZEN_DISABLE_BUILD=1` turns it off.
- Apart from temporary files, the scripts write only to `~/.cache/erl-zen` and, when you turn rules off or on, to the [rule config files](#turn-rules-off-or-add-team-rules). Build tools write their usual output, such as `_build`.
- [CI](tests/test_trust.sh) fails when a rule, hook or script contains a network client, reads secrets, runs decoded or piped code, deletes folders or hides text. It cannot recognise a harmful rule written in plain words, so a person also reads the diff of every rule change before it is merged.

## Project config overrides

Project settings win over the plugin defaults: the repo's `elvis.config`, `CLAUDE.md` and `AGENTS.md`, the erlfmt config, and the style of neighbouring code. The skill does not add tools, flags or config the repository does not already use.

### Turn rules off or add team rules

Put `.erl-zen.config` at the project root (Erlang terms, commit it so the whole team shares it):

```erlang
{disable, ["STY-05", "OTP-15"]}.          % rule IDs this repo does not follow
{extra_rules, ["docs/erl-zen-team.md"]}.  % your own rules, same format as references/*.md
```

- **Command:** `/erl-zen:rules` lists the rules turned off, `/erl-zen:rules off STY-05 OTP-15` turns rules off, `/erl-zen:rules on STY-05` turns one back on.
- **Just for you:** add `--user` to write `~/.config/erl-zen/config` instead, which is not in the repo. A rule is off when either file turns it off.
- **From chat:** ask Claude "turn off STY-05 for this repo". It runs the same command and notes your reason in a comment. It changes these files only when you ask.
- **By hand:** edit the file; IDs are in the [rule index](#rule-index).
- **What it affects:** the skill skips disabled rules, `/erl-zen:erl-zen-review` does not report them, and the lint hook drops elvis findings whose rules are all disabled. Team rule IDs from `extra_rules` files turn off the same way. An unknown ID gives a one-time note.
- **Team rules:** each rule is a `### TEAM-01 Title` heading with `- **Rule:**` and `- **Why:**` lines, like the files in `skills/erl-zen/references/`. Claude applies them and the review cites their IDs.

## OTP versions

Rule content covers OTP 25 and newer. `references/otp-versions.md` lists the first OTP release of each feature, so Claude only uses what the project's target OTP supports. The target is read from `minimum_otp_vsn`, `.tool-versions`, `.erlang-version` or the CI config. Tested locally with OTP 27 and 28. The default elvis config targets the current `elvis_core`. Hook enforcement needs OTP 27 or newer on the host (elvis 6); the skill's guidance covers OTP 25 and newer.

## Requirements

- Claude Code.
- macOS or Linux. Hooks are bash scripts; Windows is not supported.
- Hooks need `bash` and `git`; the lint hook also needs elvis 6.0.1 or newer (see above) on `PATH` (optional).
- Build tools: rebar3 or erlang.mk.
- OTP 25 or newer for the skills; OTP 27 or newer for the lint hook (elvis 6).

## Rule index

Every rule lives in `skills/erl-zen/references/`. This table is generated by `tests/gen_rule_index.sh`, and a test checks that it is up to date. A searchable version is at [dat1368.github.io/erl-zen/rules.html](https://dat1368.github.io/erl-zen/rules.html), generated by `tests/gen_rules_page.py`.

A GitHub Action checks the rules against the OTP docs every day. When a rule should change it opens a pull request, and a person reviews the diff before it reaches `main`.
Last rule change: 2026-12-22, 1 added, 0 removed, 0 updated. See the [scan log](docs/rule-scan-log.md).

<!-- rule-index:start -->
| ID | Title | File |
|---|---|---|
| CON-01 | Start long-lived processes with `proc_lib` and link them to an owner | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-02 | Match replies to requests with a reference or `gen_server:send_request` | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-03 | Give every reply `receive` an `after` clause | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-04 | Keep selective receives cheap: create the reference just before the `receive` | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-05 | End a process's main receive loop with a clause for unexpected messages | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-06 | Link for shared fate, monitor to observe | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-07 | Trap exits only where exit signals must be handled | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-08 | Register names sparingly | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-09 | Do not spawn a process for every tiny computation | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-10 | Use ETS for shared read-mostly state, not as a lock | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-11 | Reply to an alias so a late reply cannot reach the caller | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| CON-12 | Know when a send is silently dropped | [concurrency.md](skills/erl-zen/references/concurrency.md) |
| DBG-01 | Read the exit reason and the top of the stack trace first | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-02 | Open `erl_crash.dump` with `crashdump_viewer` | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-03 | Inspect a live node with `observer`, or `observer_cli` in a terminal | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-04 | Find the culprit with `recon:proc_count/2`, `recon:bin_leak/1` and `recon:info/1` | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-05 | Trace production with `recon_trace` and a rate limit; use `dbg` only off production | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-06 | Diagnose mailbox growth: find the process, then the cause | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-07 | Suspect refc binary leaks when memory grows and the heaps are small | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-08 | Check scheduler utilisation with `scheduler:utilization/1` and `msacc` | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-09 | Read supervisor reports to find a restart loop | [debugging.md](skills/erl-zen/references/debugging.md) |
| DBG-10 | Never stop a remote node from a remote shell | [debugging.md](skills/erl-zen/references/debugging.md) |
| DST-01 | Use short or long node names consistently | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-02 | Treat the cookie as a shared password and use TLS on untrusted networks | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-03 | Monitor nodes instead of polling them | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-04 | Call remote nodes with `erpc` and an explicit timeout | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-05 | Monitor remote processes and handle `noconnection` | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-06 | Use `global` sparingly; prefer `pg` for groups | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-07 | Design for netsplits | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-08 | Keep distributed messages small | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-09 | Do not send local funs between nodes with different code | [distribution.md](skills/erl-zen/references/distribution.md) |
| DST-10 | Test node failures with `peer` | [distribution.md](skills/erl-zen/references/distribution.md) |
| EFF-01 | Myth: body recursion is slow, tail recursion is fast | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-02 | Myth: `++` is always bad | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-03 | Build binaries by appending in a loop, or as iolists | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-04 | Match binaries in function heads and keep the match context | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-05 | Avoid needless binary-to-list conversions | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-06 | Send and write iolists; do not flatten them first | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-07 | Maps: build in one expression, update with `:=`, keep records-like maps at 32 keys or fewer | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-08 | Accumulate and reverse; never `Acc ++ [X]` | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-09 | Avoid `lists:flatten/1` | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-10 | Use one list comprehension instead of chained `lists` calls | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-11 | `length/1` is O(n) | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-12 | Call functions directly; avoid `apply/3` with a variable argument list | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-13 | ETS: use `select` with a match spec, not `tab2list` and a filter | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-14 | ETS: set `read_concurrency` and `write_concurrency` for shared tables | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-15 | Mnesia: add indexes; use dirty operations only when consistency allows | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-16 | Message passing copies terms: send only what the receiver needs | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-17 | Keep process state small; hibernate processes that go idle | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-18 | NIFs: work longer than 1 ms must use a dirty scheduler, yield or be chunked | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-19 | Atoms are never collected: no `list_to_atom/1` on external input | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-20 | Know the system limits | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-21 | Measure first: `tprof`, `eprof`/`fprof`, `timer:tc` | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| EFF-22 | Keep text as binaries; use `string` and `unicode` | [efficiency.md](skills/erl-zen/references/efficiency.md) |
| OTP-01 | Choose `gen_server`, `gen_statem` or a `proc_lib` special process on purpose | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-02 | Supervise every long-lived process | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-03 | Pick the supervisor strategy from how the children fail together | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-04 | Set restart intensity and period deliberately | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-05 | Choose `permanent`, `transient` or `temporary` per child | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-06 | Write child specs as maps and set `shutdown` to match cleanup time | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-07 | Start dynamic children under a supervisor | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-08 | `call` for results and back-pressure, `cast` for fire-and-forget; no call cycles | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-09 | Give every `call` an explicit timeout | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-10 | Do not block in `handle_call`; defer the reply with `gen_server:reply/2` | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-11 | End `handle_info` with a catch-all clause that logs | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-12 | `terminate/2` needs `trap_exit`; do not rely on it for critical cleanup | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-13 | Keep `init/1` fast; do heavy work in `handle_continue` | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-14 | Keep server state small and bounded | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-15 | Implement `code_change/3` when the state shape changes | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-16 | Keep the application callback `start/2` minimal | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-17 | Use `pg` for process groups | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-18 | Give an ETS table a stable owner and set an `heir` | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-19 | Order children by dependency; no circular dependencies | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| OTP-20 | Register local names only for singletons | [otp-design.md](skills/erl-zen/references/otp-design.md) |
| VER-01 | Detect the OTP version in this order | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-02 | `maybe`: OTP 25 with feature and runtime flag, OTP 26 feature only, OTP 27 default | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-03 | Map comprehensions need OTP 26 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-04 | `-moduledoc` and `-doc` attributes need OTP 27 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-05 | Sigils (`~"..."`, `~s`, `~b`, `~S`, `~B`) need OTP 27 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-06 | Triple-quoted strings need OTP 27 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-07 | The `json` module needs OTP 27 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-08 | `tprof` needs OTP 27 (experimental there) | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-09 | `peer` needs OTP 25 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-10 | `erpc` is available since OTP 23 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-11 | `pg` is available since OTP 23 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-12 | Process aliases are available since OTP 24 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-13 | `gen_server:send_request` is available since OTP 23, with collections since OTP 25 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-14 | Strict generators and zip generators need OTP 28 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-15 | `is_integer/3` range guard needs OTP 29 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-16 | Multi-valued comprehensions need OTP 29 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| VER-17 | `erlang:exit_signal/2,3` needs OTP 29 | [otp-versions.md](skills/erl-zen/references/otp-versions.md) |
| STY-01 | Keep nesting to two levels | [style.md](skills/erl-zen/references/style.md) |
| STY-02 | Prefer function heads over `case` on an argument | [style.md](skills/erl-zen/references/style.md) |
| STY-03 | Use `maybe` for `{ok, _}` / `{error, _}` chains | [style.md](skills/erl-zen/references/style.md) |
| STY-04 | Use `if` only for up to three guard branches | [style.md](skills/erl-zen/references/style.md) |
| STY-05 | Keep functions to 30 lines | [style.md](skills/erl-zen/references/style.md) |
| STY-06 | Prefer small functions over large `case` bodies | [style.md](skills/erl-zen/references/style.md) |
| STY-07 | Put `-spec` on every exported function | [style.md](skills/erl-zen/references/style.md) |
| STY-08 | Use precise types in exported specs | [style.md](skills/erl-zen/references/style.md) |
| STY-09 | Give record fields types | [style.md](skills/erl-zen/references/style.md) |
| STY-10 | Do not use `-import` | [style.md](skills/erl-zen/references/style.md) |
| STY-11 | Do not use `export_all` outside test modules | [style.md](skills/erl-zen/references/style.md) |
| STY-12 | Do not use `catch Expr` | [style.md](skills/erl-zen/references/style.md) |
| STY-13 | Do not nest `try ... catch` | [style.md](skills/erl-zen/references/style.md) |
| STY-14 | Use `throw` only inside one module | [style.md](skills/erl-zen/references/style.md) |
| STY-15 | Return `{error, Reason}` for expected failures; let bugs crash | [style.md](skills/erl-zen/references/style.md) |
| STY-16 | Do not make dynamic calls on unvalidated input | [style.md](skills/erl-zen/references/style.md) |
| STY-17 | Use atoms or options instead of boolean parameters | [style.md](skills/erl-zen/references/style.md) |
| STY-18 | Never use a `_Var` after binding it | [style.md](skills/erl-zen/references/style.md) |
| STY-19 | Use the process dictionary only for metadata | [style.md](skills/erl-zen/references/style.md) |
| STY-20 | Name macros in upper case and do not wrap module names | [style.md](skills/erl-zen/references/style.md) |
| STY-21 | Keep records private to their module | [style.md](skills/erl-zen/references/style.md) |
| STY-22 | Use maps for open data and records for fixed state | [style.md](skills/erl-zen/references/style.md) |
| STY-23 | Follow the naming conventions | [style.md](skills/erl-zen/references/style.md) |
| STY-24 | Wrap `gen_server:call` and `cast` in API functions | [style.md](skills/erl-zen/references/style.md) |
| STY-25 | Make messages atoms or tagged tuples | [style.md](skills/erl-zen/references/style.md) |
| STY-26 | Prefer higher-order functions to hand-written recursion | [style.md](skills/erl-zen/references/style.md) |
| STY-27 | Do not use `length/1` to test for emptiness | [style.md](skills/erl-zen/references/style.md) |
| STY-28 | Do not leave `io:format` or debug calls in production code | [style.md](skills/erl-zen/references/style.md) |
| STY-29 | Make errors loud: log with context at the right level | [style.md](skills/erl-zen/references/style.md) |
| STY-30 | Use `andalso` and `orelse`, not `and` and `or` | [style.md](skills/erl-zen/references/style.md) |
| TST-01 | Follow the repo's test frameworks and helpers | [testing.md](skills/erl-zen/references/testing.md) |
| TST-02 | Use EUnit for pure functions | [testing.md](skills/erl-zen/references/testing.md) |
| TST-03 | Start the application once in `init_per_suite`, not in every case | [testing.md](skills/erl-zen/references/testing.md) |
| TST-04 | Write property tests for parsers and encoders when the repo uses PropEr | [testing.md](skills/erl-zen/references/testing.md) |
| TST-05 | Make tests deterministic: wait on messages and monitors, not on `timer:sleep` | [testing.md](skills/erl-zen/references/testing.md) |
| TST-06 | Mock only external boundaries | [testing.md](skills/erl-zen/references/testing.md) |
| TST-07 | Test supervisor recovery by killing children | [testing.md](skills/erl-zen/references/testing.md) |
| TST-08 | Clean up ETS tables and registered names between tests | [testing.md](skills/erl-zen/references/testing.md) |
| TST-09 | Run the narrowest relevant suite before finishing | [testing.md](skills/erl-zen/references/testing.md) |
| TST-10 | Treat coverage as a signal, not a target | [testing.md](skills/erl-zen/references/testing.md) |
| TL-01 | Detect the build tool and use its commands | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-02 | Know the recommended compile flags, and do not add them unasked | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-03 | Run Dialyzer with the repo's flags and cache the PLT | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-04 | Run xref and fix undefined calls | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-05 | Run elvis on a changed file by hand when the hook is not installed | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-06 | Use erlfmt only if the repo uses it | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-07 | Commit lock files and pin dependencies | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-08 | Run local checks in the order CI runs them | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-09 | Do not add tools or configuration unasked | [tooling.md](skills/erl-zen/references/tooling.md) |
| TL-10 | Know the hook environment variables | [tooling.md](skills/erl-zen/references/tooling.md) |
<!-- rule-index:end -->

## FAQ

### What is erl-zen?

A Claude Code plugin with two skills and two hooks for Erlang/OTP. The skills hold 141 short rules for writing and reviewing code. The hooks run elvis after each edit and check the build at the end of a turn.

### Does erl-zen work with Elixir?

No. It is for Erlang only and does not apply to `.ex` or `.exs` files.

### Do I need elvis?

No, it is optional. The skills and the build check work without it. For the lint hook, use elvis 6.0.1 or newer, because release 6.0.0 fails with `--output-format parsable`.

### Which OTP versions does it support?

The rules cover OTP 25 and newer, and Claude only uses features your project's target OTP has. The hooks need OTP 27 or newer on the host. It was tested locally with OTP 27 and 28.

### Does it work with rebar3 and erlang.mk?

Yes. The build check compiles both kinds of project. It also runs xref for rebar3 when `xref_checks` is set; erlang.mk projects are compiled only.

### How do I turn a hook off?

Set `ERL_ZEN_DISABLE_ELVIS=1` for the lint hook or `ERL_ZEN_DISABLE_BUILD=1` for the build check in the environment Claude Code starts with. See [Settings](#settings).

## Prior art and license

Existing Erlang skills and guides were studied for ideas and topic coverage. Text is not copied, except where the license allows it, and then with attribution in `NOTICE`.

| Source | License | What erl-zen takes |
|---|---|---|
| [inaka/erlang_guidelines](https://github.com/inaka/erlang_guidelines) | Apache-2.0 | Style rules listed under `style.md`; many already map to elvis rules |
| [hivellm/rulebook](https://github.com/hivellm/rulebook) | Apache-2.0 | Quality gate ideas for `tooling.md`: compile flags, Dialyzer warnings, xref, supervised processes, CI-matching check order |
| [TheBushidoCollective/han](https://github.com/TheBushidoCollective/han) (`plugins/languages/erlang`) | FSL-1.1-ALv2 | Topic list and pitfalls only, rewritten from official docs; nothing copied |
| `lang-erlang-dev` (via claude-skill-registry) | Unknown | Topic coverage check; nothing copied |

erl-zen is licensed under the Apache License 2.0. See `LICENSE` and `NOTICE`.
