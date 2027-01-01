# Eval results

- Date: 2026-12-11
- Claude Code: 2.1.341
- Model: `sonnet` alias, `--max-turns 30`, `--permission-mode acceptEdits`
- OTP: 27; elvis 6.0.0 (elvis_core 6.0.0)
- Five model runs in total (a with, a without, b, c twice), each in a fresh copy of `fixture_app` under `<scratch>`.
  Single runs per case, so treat them as a smoke check, not a measurement.

| Prompt | Plugin | check.sh |
|---|---|---|
| a `register_user/1` | with | PASS |
| b `encode_rows/1` | with | PASS |
| c `counter` gen_server | with | PASS (second run, fixture seeded with `demo_app`/`demo_sup`) |
| a `register_user/1` | without | PASS |

Saved outputs were re-checked with the tightened `check.sh` (elvis errors fail,
`maybe` or two helpers required for a, child-spec shape required for c): the
results above are unchanged.

## Notes

- Open gap: with the plugin, the first (c) run did not add a supervisor on its
  own; it only did so once the fixture had one to extend. Whether the skill
  makes the model create a supervisor in an app without one is untested.
  Prompt d (2027-01-01) now covers this case with `fixture_nosup`, and
  `tests/test_eval_check.sh` tests its checker. It has not been run against a
  model yet, so there is no result for it here.

- b: one list comprehension of binary segments wrapped in `iolist_to_binary`;
  no `++`, no `lists:flatten`; elvis clean.
- c: the first run FAILed (`no supervisor with a counter child spec`) because
  the fixture had no supervisor; the model offered to add one instead. The
  fixture now has a minimal `demo_app` and `demo_sup` (empty children) and
  `{mod, {demo_app, []}}`. Second run: exported wrappers (`increment`, `get`,
  `reset`), `gen_server:call/3` with a timeout, and a counter child spec added
  to `demo_sup`; elvis clean. Prompt a and b ran on the earlier fixture (the
  new modules do not affect them).

## Prompt a, with vs without the plugin

Both runs passed. Both used `maybe` with three `?=` steps, small helper
functions, an exported `-spec`, and ETS with `insert_new`, with no elvis
findings. Differences were minor: the plugin run used no `try`/`catch` and
added specs with a `when` constraint on the error type; the plain run wrapped
`ets:new` in `try ... catch error:badarg`. The prompt does not separate the two
arms strongly, so a harder prompt (more steps, an OTP 25 target) would be
needed to show the skill's effect on nesting.

Limitation: the "without" arm drops only `--plugin-dir`; user-level skills and
settings still load, so it is not a clean baseline. Next time use
`--setting-sources` (or `--bare`) to isolate settings.
