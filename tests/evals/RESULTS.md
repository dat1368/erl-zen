# Eval results

- Date: 2026-12-11
- Claude Code: 2.1.341
- Model: `sonnet` alias, `--max-turns 30`, `--permission-mode acceptEdits`
- OTP: 27; elvis 6.0.0 (elvis_core 6.0.0)
- One run per prompt, each in a fresh copy of `fixture_app` under `<scratch>`.
  Single runs, so treat them as a smoke check, not a measurement.

| Prompt | Plugin | check.sh |
|---|---|---|
| a `register_user/1` | with | PASS |
| b `encode_rows/1` | with | PASS |
| c `counter` gen_server | with | FAIL: `no supervisor with a counter child spec` |
| a `register_user/1` | without | PASS |

## Notes

- b: one list comprehension of binary segments wrapped in `iolist_to_binary`;
  no `++`, no `lists:flatten`; elvis clean.
- c: `src/counter.erl` has exported wrappers (`increment/0,1`, `get/0`,
  `reset/0`) and every `gen_server:call` passes an explicit timeout. The model
  did not add a supervisor or child spec: the fixture has no supervisor and no
  `mod` entry, and the model offered to add `demo_sup` instead. This is the one
  FAIL, and it is a real gap in the skill's behaviour (or an unclear prompt),
  not a checker error.

## Prompt a, with vs without the plugin

Both runs passed. Both used `maybe` with three `?=` steps, small helper
functions, an exported `-spec`, and ETS with `insert_new`, with no elvis
findings. Differences were minor: the plugin run used no `try`/`catch` and
added specs with a `when` constraint on the error type; the plain run wrapped
`ets:new` in `try ... catch error:badarg`. The prompt does not separate the two
arms strongly, so a harder prompt (more steps, an OTP 25 target) would be
needed to show the skill's effect on nesting.

The "without" run only omits `--plugin-dir`; other user-level skills and
settings on the machine still load, so it is not a clean no-skill baseline.
