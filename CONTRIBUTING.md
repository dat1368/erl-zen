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

A pull request that changes what users get (a new or changed rule, a hook fix, a new skill feature) adds its entry to `CHANGELOG.md`. A release bumps `version` in `.claude-plugin/plugin.json` and in `docs/index.html` and gives those entries a `## [x.y.z]` section. Installed users see nothing until the version changes. Use a patch bump for fixes and rule wording, a minor bump for new rules or features.

When to release:

- About once a week, when three or more rules were added, removed or changed since the last release.
- After two weeks at the latest when fewer changes are waiting. With no changes, do not release.
- Right away, as a patch, for a serious bug: a hook that breaks builds, or a rule that causes harm.

For each rule, the CHANGELOG section gives the ID, whether it was added, changed or removed, and why. List a removed rule as deprecated; its ID is never used again. The scan does not edit `CHANGELOG.md`, so take the IDs since the last tag from [docs/rule-scan-log.md](docs/rule-scan-log.md).

Before merging a rule change, read its whole diff. Rules are instructions that Claude follows on users' machines, and new installs take `main` as it is. `tests/test_trust.sh` blocks known dangerous patterns, but not a harmful rule in plain words.

When the version bump merges and CI passes on `main`, the [release workflow](.github/workflows/release.yml) tags `vx.y.z` and publishes a GitHub release with that CHANGELOG section and a compare link. A merge that keeps the version releases nothing. Never move or delete a published tag; fix it with a new patch version.

The [daily rule scan](.github/workflows/rule-scan.yml) never pushes to `main`. It collects its changes on `rule-scan/pending` and opens one pull request, which stays open until someone merges or closes it.

By contributing, you agree that your work is licensed under the Apache License 2.0.
