# Tooling

Covers build tools (rebar3, erlang.mk), compiler flags, Dialyzer, xref, elvis, erlfmt, dependency pinning, the order of local checks, and the environment variables of the erl-zen hooks.
Read it before running or changing a build, a check or a tool configuration, and when a hook reports a problem.
Project conventions override these rules.

### TL-01 Detect the build tool and use its commands
- **Rule:** Look in the project root: `rebar.config` means rebar3, `erlang.mk` (usually included by a `Makefile`) means erlang.mk. Use that tool's commands, and prefer a target or script the repo's docs or CI already name over the plain ones below.
- **Why:** Running `rebar3` in an erlang.mk project (or the reverse) builds into the wrong directory or fails. The hooks use the same detection, with `rebar.config` first.
- **Source:** [rebar3 commands](https://rebar3.org/docs/commands/) (commands)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```bash
# erlang.mk project (has erlang.mk and a Makefile, no rebar.config)
rebar3 compile
```

GOOD:
```text
task        rebar3                 erlang.mk
compile     rebar3 compile         make
xref        rebar3 xref            make xref
dialyzer    rebar3 dialyzer        make dialyze
eunit       rebar3 eunit           make eunit
ct          rebar3 ct              make ct
shell       rebar3 shell           make shell
```

### TL-02 Know the recommended compile flags, and do not add them unasked
- **Rule:** In a project that has none, suggest `debug_info` (needed by Dialyzer, xref on `.beam` files and many tools) and `warnings_as_errors` for CI; `warn_missing_spec` and `warn_unused_import` are stricter choices. Edit `erl_opts` only when the user asks or the task is about the build. Never add a flag just to silence or to create warnings.
- **Why:** Flags change what every developer sees: `warnings_as_errors` turns existing warnings into build failures. `debug_info` is on by default in rebar3 but not in plain `erlc`. Warnings such as unused variables are on by default and need no flag.
- **Source:** [compile](https://www.erlang.org/doc/apps/compiler/compile.html) (Options)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
%% rebar.config, edited unasked while fixing a bug
{erl_opts, [debug_info, warnings_as_errors, warn_missing_spec_all]}.
```

GOOD:
```text
%% rebar.config: the repo's own line stays as it is
{erl_opts, [debug_info]}.

%% when asked for stricter CI builds
{profiles, [{test, [{erl_opts, [debug_info, warnings_as_errors]}]}]}.
```

### TL-03 Run Dialyzer with the repo's flags and cache the PLT
- **Rule:** Run Dialyzer with the repo's own configuration (`{dialyzer, [...]}` in `rebar.config`, `DIALYZER_OPTS` in a Makefile). If it has none, the plain `rebar3 dialyzer` or `make dialyze` is enough. Warning flags you can suggest are `unmatched_returns` and `error_handling`; `underspecs` is noisy. The first run builds a PLT and takes minutes: let it finish, and keep the PLT between runs and in the CI cache.
- **Why:** A PLT holds the analysis of OTP and the dependencies, so it is built once and extended afterwards. Dialyzer reports only what the PLT and the flags allow, so different flags give different results. rebar3 keeps a base PLT per OTP release in `~/.cache/rebar3` by default and a project PLT under `_build`; erlang.mk writes a PLT file in the project directory (the hook looks for `.<dirname>.plt`; the guide names it after `$(PROJECT)`).
- **Source:** [dialyzer](https://www.erlang.org/doc/apps/dialyzer/dialyzer.html) (Warning options, PLT)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
%% noisy flags copied from another project, and a CI job that wipes _build
%% and the base PLT, so the PLT is rebuilt on every run
{dialyzer, [{warnings, [underspecs, unmatched_returns, extra_return, missing_return]}]}.
```

GOOD:
```text
%% rebar.config
{dialyzer, [{warnings, [unmatched_returns, error_handling]},
            {plt_extra_apps, [ssl]}]}.
```

### TL-04 Run xref and fix undefined calls
- **Rule:** Run `rebar3 xref` or `make xref` after changing function names, arities, exports or dependencies. Fix every `undefined_function_calls` and `undefined_functions` finding in code you touched. Do not add `xref_ignores` for them; list a function there only when it is called through a mechanism xref cannot see, and say so.
- **Why:** The compiler checks one module at a time, so a call to a removed or misspelled function in another module compiles and fails at run time with `undef`. `exports_not_used` and `locals_not_used` are hints, not errors, because exported functions of a library are used by other projects.
- **Source:** [xref](https://www.erlang.org/doc/apps/tools/xref.html) (Predefined analyses)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
%% rebar.config: hides a real undef instead of fixing the caller
{xref_ignores, [{shop_cart, old_total, 1}]}.
```

GOOD:
```text
%% rebar.config
{xref_checks, [undefined_function_calls, undefined_functions,
               deprecated_function_calls, deprecated_functions]}.
```

### TL-05 Run elvis on a changed file by hand when the hook is not installed
- **Rule:** From the project root, run `elvis rock --output-format plain --config <config> <file>` on each changed `.erl` or `.hrl` file. Use the repo's `elvis.config` when there is one, otherwise the plugin's `config/elvis.config` (`${CLAUDE_PLUGIN_ROOT}/config/elvis.config` when that variable is set; the default is two directories above the entry `SKILL.md`). If that file does not exist (skills-only install), use the repo's own `elvis.config`, or skip elvis and say so. The elvis hook needs elvis built from master at or after commit 4aa2540 (inaka/elvis#617); release 6.0.0 fails with `--output-format parsable`. Fix what your change introduced; leave pre-existing findings alone.
- **Why:** The edit hook does this automatically and reports only new findings. Without it the same check is your job before you say you are done. The hook itself uses `--output-format parsable`; `plain` is the readable form for a person. Exit status 1 means findings or a failed run, so compare the findings with the file's state before your edit.
- **Source:** [elvis_core](https://hexdocs.pm/elvis_core/) (rules and configuration)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```bash
elvis rock                       # whole repo: drowns the output in old findings
```

GOOD:
```bash
elvis rock --output-format plain --config elvis.config src/shop_cart.erl
```

### TL-06 Use erlfmt only if the repo uses it
- **Rule:** Run the formatter only when the repo uses erlfmt (the plugin in `project_plugins`, an `erlfmt` entry in `rebar.config`, or a `fmt --check` step in CI), and then only on the files you changed. Otherwise match the layout of the surrounding code by hand.
- **Why:** Formatting a whole file or a repo that is not formatted yet buries the real change in whitespace noise and makes review and `git blame` harder.
- **Source:** [erlfmt](https://github.com/WhatsApp/erlfmt) (Usage)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```bash
# rewrites every file, unasked (and needs the erlfmt plugin)
rebar3 fmt -w
```

GOOD:
```bash
rebar3 fmt --check  # in a repo whose CI already runs it
erlfmt -w src/shop_cart.erl
```

### TL-07 Commit lock files and pin dependencies
- **Rule:** Commit `rebar.lock` (or erlang.mk's `lock.mk` when the repo enables it). Pin a dependency to a tag, a commit or a Hex version, not to a branch. Update a dependency on purpose (`rebar3 upgrade <dep>`) and not as a side effect of another task.
- **Why:** The lock file is what makes two builds fetch the same code, and rebar3 reads it ahead of `rebar.config`. A branch moves, so a build that worked yesterday can break today.
- **Source:** [rebar3 dependencies](https://rebar3.org/docs/configuration/dependencies/) (Lock files)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
%% rebar.config
{deps, [{cowboy, {git, "https://github.com/ninenines/cowboy", {branch, "master"}}}]}.
```

GOOD:
```text
%% rebar.config
{deps, [{cowboy, "2.12.0"}]}.
%% rebar.lock is committed with it
```

### TL-08 Run local checks in the order CI runs them
- **Rule:** Read the CI definition (`.github/workflows`, `.gitlab-ci.yml`, a `Makefile` target such as `check`) and run the same steps in the same order before you finish, narrowed to what you changed. A typical order is compile, xref, Dialyzer, then tests. Stop at the first failing step and fix it.
- **Why:** A later step can hide or repeat an earlier failure, and a local run in a different order or with different flags says nothing about CI. The cheap steps first give the fastest feedback.
- **Source:** [rebar3 commands](https://rebar3.org/docs/commands/) (compile, xref, dialyzer, eunit, ct)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```bash
rebar3 ct && rebar3 dialyzer      # first feedback after the slowest step
```

GOOD:
```bash
rebar3 compile && rebar3 xref && rebar3 dialyzer && rebar3 eunit
```

### TL-09 Do not add tools or configuration unasked
- **Rule:** Do not add a plugin, a dependency, a formatter, a linter config, a new Makefile target or a CI step as part of an unrelated task. Do not edit the repo's `elvis.config`, add `-elvis(...)` suppressions or lower a Dialyzer or compiler setting to make a finding go away. If a tool is missing, say so and ask. When the user asks to turn an erl-zen rule off or on, edit `.erl-zen.config` (see SKILL.md section 2).
- **Why:** Tooling changes affect every contributor and every CI run, and reviewers expect a bug fix to contain the fix. A suppression hides a finding the owners did not agree to hide.
- **Source:** [elvis_core](https://github.com/inaka/elvis_core) (configuration)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
%% added while fixing an unrelated bug
{project_plugins, [rebar3_lint, erlfmt]}.
```

GOOD:
```text
%% change only the code; tell the user in one line:
%% "elvis flagged no_deep_nesting in untouched function old_fun/2; left as is"
```

### TL-10 Know the hook environment variables
- **Rule:** Control the erl-zen hooks only through these variables, set in the environment of the Claude Code process. Use exactly the value `1` for the switches. Report to the user which variable you would set; do not change the hooks or their config files.
- **Why:** The hooks read these variables and nothing else, so a typo or a value other than `1` leaves the hook on. The elvis hook needs elvis built from master at or after commit 4aa2540 (release 6.0.0 fails with `--output-format parsable`).
- **Source:** [elvis_core](https://github.com/inaka/elvis_core) (command line)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```bash
export ERL_ZEN_DISABLE_ELVIS=true     # only the value 1 disables the hook
```

GOOD:
```text
variable                  default             effect
ERL_ZEN_DISABLE_ELVIS     unset               1 turns the edit hook off
ERL_ZEN_DISABLE_BUILD     unset               1 turns the end-of-turn build check off
ERL_ZEN_DIALYZER          unset               1 adds Dialyzer to the build check, only if a PLT exists
ERL_ZEN_ELVIS             elvis               elvis executable to run
ERL_ZEN_CACHE             ~/.cache/erl-zen    per-session state (baselines, edited files)
ERL_ZEN_ELVIS_TIMEOUT     5                   seconds per elvis run, then the file is skipped
ERL_ZEN_BUILD_TIMEOUT     120                 seconds for the whole build check, then the rest is skipped
```

What the build check does: it runs when the turn ends (`Stop`), only if an `.erl`, `.hrl`, `.app.src` or `rebar.config` file was edited. It compiles the project; runs xref only for rebar3 when rebar.config sets `xref_checks` (erlang.mk projects are compiled only, since `make xref` would fetch a tool); runs Dialyzer only with `ERL_ZEN_DIALYZER=1` and an existing PLT; and never runs tests. It blocks at most 3 times per turn; after that, or when the failure has no `file:line` (deps, network, config), it only leaves a note. One 120 s budget covers the whole check.
