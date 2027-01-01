---
name: erl-zen
description: Use when writing, editing, refactoring or reviewing Erlang/OTP code or project files (.erl, .hrl, .app.src, rebar.config, erlang.mk, sys.config, elvis.config), or when the task involves OTP behaviours (gen_server, gen_statem, supervisor, application), supervision trees, processes, messages, links and monitors, ETS or Mnesia, distributed Erlang, performance of BEAM code, EUnit or Common Test suites, Dialyzer, xref, elvis or rebar3 setup, debugging Erlang crashes, crash dumps, mailbox growth or memory leaks, or choosing which OTP-version features (maybe, sigils, json, tprof) are safe to use, or turning erl-zen rules off or on for a repo or a user (.erl-zen.config, /erl-zen:rules). Also use for slow or overloaded Erlang nodes, high latency, scheduler or memory problems. Not for Elixir-only code (.ex/.exs). Callable as /erl-zen:erl-zen (plugin install) or /erl-zen (skills-only install).
---

# erl-zen

Rules for writing Erlang/OTP that is flat, typed, supervised and measurable. Each rule has an ID; the full rule (threshold, reason, source, example) lives in `references/`.

## 1. Detect the OTP version first

Before using any version-dependent feature, find the target OTP in this order (VER-01):

1. `minimum_otp_vsn` in `rebar.config`
2. `.tool-versions`, then `.erlang-version`
3. the lowest OTP in the CI configuration
4. else `erl -noshell -eval 'io:format("~s",[erlang:system_info(otp_release)]),halt().'`

Gate syntax and library use by `references/otp-versions.md`. The installed OTP is only the fallback.

## 2. Project conventions win

Repo `AGENTS.md`/`CLAUDE.md`, the repo's `elvis.config`, erlfmt config and neighbouring modules override this skill. Match what the surrounding code does. Do not add tools, flags or config the repo does not use (TL-09).

### Rule config: `.erl-zen.config`

The repo may have `.erl-zen.config` (Erlang terms) next to `rebar.config` or higher up, up to the git root:

```erlang
{disable, ["STY-05", "OTP-15"]}.          % erl-zen rule IDs this repo does not follow
{extra_rules, ["docs/erl-zen-team.md"]}.  % team rules, same format as references/*.md
```

- The user may also have `~/.config/erl-zen/config` (same format) for their own choices. A rule is off when either file disables it.
- Read them before applying rules. Never apply or cite a disabled ID. Read every `extra_rules` file (paths relative to the config file) as one more reference; its IDs use the team's own prefix.
- When the user asks to turn a rule off or on ("turn off STY-05 here"), run `../../scripts/rules.sh off STY-05` (or `on`; relative to this file's directory) from the project root, adding `--user` when it is only for them; it is what `/erl-zen:rules` runs. Then put the user's reason in a `%` comment after the ID. If the script is missing, edit the file yourself: create it at the project root, keep existing entries and comments. Edit it only when asked; this is the one exception to TL-09.
- `disable` turns off team rules from `extra_rules` files the same way as erl-zen rules. If an ID in `disable` is not a heading in `references/` or in an `extra_rules` file, tell the user once and ignore it.

## 3. Core rules (always apply, unless disabled in `.erl-zen.config`)

- STY-01: at most 2 levels of nested `case`/`if`/`receive`/`try`/`fun` in a function body; flatten with function heads, helpers or `maybe`.
- STY-03: a chain of 2+ fallible `{ok, _}`/`{error, _}` steps uses `maybe` with `?=`. OTP 27+: freely; OTP 25-26: only if the repo already enables `maybe_expr`, never add the feature attribute or flag yourself; below 25: never (VER-02).
- STY-02: pattern match in function heads instead of `case` on an argument.
- STY-04: `if` only for up to 3 guard branches; no `true ->` ladders.
- STY-05: functions stay within 30 lines; split before adding branches.
- EFF-03 / EFF-06: build binaries by appending or as iolists; send and write iolists, never `lists:flatten` them first.
- Do not touch code outside the task. Do not fix pre-existing lint or style in lines you did not change.

## 4. Routing: read the file before you write

| Situation | Read | Key IDs |
|---|---|---|
| Any non-trivial function, specs, records, errors, naming | `references/style.md` | STY-07, STY-15, STY-21, STY-24 |
| Hot path, binaries, lists, maps, ETS/Mnesia cost, profiling | `references/efficiency.md` | EFF-08, EFF-13, EFF-16, EFF-21 |
| New process, supervisor, gen_server, gen_statem, application | `references/otp-design.md` | OTP-01, OTP-02, OTP-09, OTP-10, OTP-11 |
| spawn, `receive`, links, monitors, `trap_exit`, names | `references/concurrency.md` | CON-03, CON-05, CON-06, CON-07 |
| Several nodes, `erpc`/`rpc`, `global`, `pg`, netsplits | `references/distribution.md` | DST-04, DST-05, DST-07 |
| Writing or running tests (EUnit, Common Test, PropEr) | `references/testing.md` | TST-03, TST-05, TST-09 |
| Compile flags, Dialyzer, xref, elvis, erlfmt, build tool, hooks | `references/tooling.md` | TL-01, TL-05, TL-09, TL-10 |
| Crash, hang, memory growth, mailbox growth, restart loop | `references/debugging.md` | DBG-01, DBG-04, DBG-06, DBG-09 |
| Whether a feature exists on the target OTP | `references/otp-versions.md` | VER-01, VER-02 |

Read only the files the task touches. Several can apply at once.

## 5. Hook findings

The plugin hooks lint each edited `.erl`/`.hrl` with elvis and, when the turn ends, compile the project and run xref when configured (rebar3 `xref_checks`; erlang.mk projects are compiled only); Dialyzer only with `ERL_ZEN_DIALYZER=1` and an existing PLT; tests never run. The hook needs elvis 6.0.1 or newer (inaka/elvis#617), because release 6.0.0 fails with `--output-format parsable`; see the README. The repo's `elvis.config` replaces the plugin default. Set `ERL_ZEN_DISABLE_ELVIS=1` / `ERL_ZEN_DISABLE_BUILD=1` in the Claude Code process environment before starting it to turn a hook off; TL-10 lists every variable.

- Fix findings your change introduced.
- Never add `-elvis(...)` suppression attributes and never edit `elvis.config` unless the user asks. Rules disabled in `.erl-zen.config` are already dropped from hook findings.
- Pre-existing findings are not the task: leave them.
- If you keep a finding on purpose (false positive, out of scope), say why in one line in your reply and move on.

## 6. Before saying done

1. If the hooks are not active, run elvis by hand on each changed `.erl`/`.hrl` file (TL-05, `references/tooling.md`). Default config: the plugin's `config/elvis.config` (two directories above this SKILL.md; `${CLAUDE_PLUGIN_ROOT}/config/elvis.config` when that variable is set). If that file does not exist (skills-only install), use the repo's own `elvis.config`, or skip elvis and say so.
2. Self-check the diff against section 3 and the rules in the files you read.
3. Run the narrowest relevant tests, not the whole suite (TST-09, `references/testing.md`).

For review requests, report findings without editing code; the user can run `/erl-zen:erl-zen-review` (plugin) or `/erl-zen-review`.
