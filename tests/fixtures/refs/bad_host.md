# Fixture

Covers a test fixture.
Read it never.
Project conventions override these rules.

### STY-01 Host not allowed
- **Rule:** Keep nesting shallow.
- **Why:** Deep nesting hides control flow.
- **Source:** [Blog](https://example.com/post) (x)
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

### STY-02 Wrong github owner
- **Rule:** Keep nesting shallow.
- **Why:** Deep nesting hides control flow.
- **Source:** [Repo](https://github.com/someoneelse/otp) (x)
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

