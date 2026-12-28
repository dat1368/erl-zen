# Contributing to erl-zen

Thanks for helping. Bug reports, rule ideas and fixes are all welcome.

## Report a problem

Open an issue and pick a template:

- **Wrong or noisy finding:** a rule, the elvis hook or the build check flagged code that is fine, or missed code that is not.
- **Rule proposal:** a new rule, or a change to an existing one.
- **Bug:** a hook fails, hangs or prints something it should not.

Include your OTP version, your build tool (rebar3 or erlang.mk), and the smallest code sample that shows the problem.

## Add or change a rule

Rules live in `skills/erl-zen/references/*.md`, one file per area. Each rule is a `### ID Title` heading followed by these fields:

```text
### OTP-21 Short imperative title
- **Rule:** What to do, in one or two sentences.
- **Why:** The reason, in one or two sentences.
- **Source:** [Link text](https://...) (section)
- **Min OTP:** 25
- **Elvis:** `rule_name`   (only when an elvis rule reports it)
```

Then add a `BAD:` and a `GOOD:` example in ```erlang blocks. Keep these points in mind:

- Use the next free ID in the file. IDs are never reused.
- Cite an official or well-known source (erlang.org, OTP docs, inaka guidelines, and similar).
- Every ```erlang block must compile. Start a block with `%% nocompile` only for a BAD example that is broken on purpose.
- If you set `Elvis:`, the rule must fire on BAD and not on GOOD.
- Do not copy text from other guides unless their license allows it; credit them in `NOTICE`.

After editing a reference, regenerate the two rule indexes:

```bash
bash tests/gen_rule_index.sh                       # prints the table for README.md
python3 tests/gen_rules_page.py > docs/rules.html  # rebuilds the searchable page
```

Paste the printed table between the `rule-index` markers in `README.md`. A test fails if either index is out of date.

If the rule count changes, update the number in `README.md`, `docs/index.html`, `docs/llms.txt` and `.claude-plugin/plugin.json`.

## Run the checks

```bash
bash tests/run.sh              # unit tests
bash tests/check_references.sh # rule format, sources, examples compile
bash tests/integration.sh      # needs elvis and rebar3 on PATH
```

Some unit tests need `erl` and `erlc` on `PATH`. CI runs everything on OTP 27, 28 and 29.

## Pull requests

- Keep each pull request to one change.
- Prefix the title with the area, as in the history: `[skill]`, `[hooks]`, `[tests]`, `[docs]` or `[repo]`.
- Say what changes for someone using the plugin.

## Releases

A pull request that changes what users get (a new or changed rule, a hook fix, a new skill feature) bumps `version` in `.claude-plugin/plugin.json` and in `docs/index.html`, and adds a `## [x.y.z]` section to `CHANGELOG.md`. Use a patch bump for fixes and rule wording, a minor bump for new rules or features. When it merges and CI passes on `main`, the [release workflow](.github/workflows/release.yml) tags `vx.y.z` and publishes a GitHub release with that CHANGELOG section. A merge that keeps the version releases nothing, and so do the daily rule-scan commits.

By contributing, you agree that your work is licensed under the Apache License 2.0.
