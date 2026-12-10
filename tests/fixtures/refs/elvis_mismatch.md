# Fixture

Covers a test fixture.
Read it never.
Project conventions override these rules.

### STY-01 Elvis mismatch
- **Rule:** r
- **Why:** w
- **Source:** [Erlang](https://www.erlang.org/doc/) (x)
- **Min OTP:** 25
- **Elvis:** `no_catch_expressions`

BAD:
```erlang
f(X) -> X.
```

GOOD:
```erlang
g(X) -> catch X.
```
