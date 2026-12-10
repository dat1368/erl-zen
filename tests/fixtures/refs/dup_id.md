# Fixture

Covers a test fixture.
Read it never.
Project conventions override these rules.

### STY-01 First
- **Rule:** Keep nesting shallow.
- **Why:** Deep nesting hides control flow.
- **Source:** [Erlang Programming Rules](https://www.erlang.org/doc/system/programming_rules.html) (nesting)
- **Min OTP:** 25
- **Elvis:** `no_deep_nesting`

BAD:
```erlang
f(A, B, C) ->
    case A of
        1 ->
            case B of
                1 ->
                    case C of
                        1 -> ok;
                        _ -> error
                    end;
                _ -> error
            end;
        _ -> error
    end.
```

GOOD:
```erlang
f(1, 1, 1) -> ok;
f(_, _, _) -> error.
```

### STY-01 Second
- **Rule:** Keep nesting shallow.
- **Why:** Deep nesting hides control flow.
- **Source:** [Erlang Programming Rules](https://www.erlang.org/doc/system/programming_rules.html) (nesting)
- **Min OTP:** 25
- **Elvis:** `no_deep_nesting`

BAD:
```erlang
f(A, B, C) ->
    case A of
        1 ->
            case B of
                1 ->
                    case C of
                        1 -> ok;
                        _ -> error
                    end;
                _ -> error
            end;
        _ -> error
    end.
```

GOOD:
```erlang
f(1, 1, 1) -> ok;
f(_, _, _) -> error.
```

