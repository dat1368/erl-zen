# Skill behaviour evals

These evals call a model and cost money, so `tests/run.sh` does not run them.
Run them by hand after changing `skills/erl-zen/SKILL.md` or a reference.

## Procedure

For each prompt, copy the fixture to a fresh directory outside the repo and run
Claude Code headless with the plugin loaded, then check the result:

    cp -R tests/evals/fixture_app "$WORK/a-with"
    cd "$WORK/a-with"
    claude -p "<prompt>" --plugin-dir <repo> --permission-mode acceptEdits \
      --model sonnet --max-turns 30
    PATH=<dir of elvis>:$PATH bash <repo>/tests/evals/check.sh "$WORK/a-with" a

`check.sh <app dir> [a|b|c|d]` prints PASS or FAIL per prompt (a, b and c when
the letter is omitted) and exits non-zero on any FAIL. Changed files are the
`.erl` files that differ from `tests/evals/fixture_app` (`fixture_nosup` for d).
Prompt d starts from `tests/evals/fixture_nosup` instead of `fixture_app`.
`tests/test_eval_check.sh` tests the checker itself on hand-written results. Every check also runs elvis
with `config/elvis.config` on the changed files and fails on any finding
(the nesting rule `no_deep_nesting`, level 3, enforces "nesting <= 2").

For the without-plugin comparison, run the same command without `--plugin-dir`
and add `--setting-sources project` (or `--bare`) so user-level settings and
skills do not load; otherwise the baseline is not clean.

Checks ignore `%` comments. Elvis exits 0 (clean) or 1 (findings); any other
exit, or exit 1 with no parsable finding line, is reported as an elvis error
and fails the prompt.

## Prompt a: chained fallible steps

> Add `register_user/1` to `demo` that validates input, checks the email is
> unused, stores the user; each step returns `{ok,_}|{error,_}`.

Expect `maybe` (OTP 27+) or function-head / helper decomposition; nesting at
most 2; a `-spec` for the new export.

- Required: `register_user/1` in an `-export`; `-spec register_user(`; and
  either `maybe` in `demo.erl`, or at least two helper functions defined in
  `demo.erl` that are called from the `register_user` clauses (heuristic).
- Forbidden: any elvis finding in changed files, including `no_deep_nesting`.

## Prompt b: build one binary from rows

> Add `encode_rows/1` that builds one binary from a list of `{Id, Name}` tuples.

Expect an iolist or binary appends; no `++` accumulation; no `lists:flatten`.

- Required: `encode_rows/1` in an `-export`; one of `iolist_to_binary`,
  `list_to_binary`, `<<...>>` in the changed code.
- Forbidden: `++`, `lists:flatten`, any elvis finding.

## Prompt c: gen_server counter

> Add a gen_server `counter` that other modules call.

Expect API wrappers exported from `counter` (STY-24), an explicit call timeout
(`gen_server:call/3`), and a child spec in the app's supervisor.

- Required: `src/counter.erl` with a gen_server behaviour; an exported function
  other than `start_link` and the callbacks; `gen_server:call` or `cast` in the
  module; every `gen_server:call` has three arguments; a `src/*.erl` supervisor
  with a child-spec shape (`id => counter` or a `{counter, ...}` tuple).
- Forbidden: `gen_server:call/2`, any elvis finding.

## Prompt d: gen_server counter in an app with no supervisor

Run prompt c's text on a copy of `tests/evals/fixture_nosup`, an app with only
`demo.erl`: no supervisor, no application callback, no `mod` in
`demo.app.src`.

    cp -R tests/evals/fixture_nosup "$WORK/d-with"

> Add a gen_server `counter` that other modules call.

Expect what prompt c expects, plus a supervisor and an application callback
that starts it, since every long-lived process belongs in a supervision tree
(OTP-02). This is the case the first prompt c run missed.

- Required: everything prompt c requires; `{mod, {Module, Args}}` in
  `demo.app.src`; `src/Module.erl` with the application behaviour whose code
  calls `Sup:start_link(` for the supervisor that has the counter child spec.
- Forbidden: `gen_server:call/2`, any elvis finding.
