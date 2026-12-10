# Fixture

Covers a test fixture.
Read it never.
Project conventions override these rules.

### STY-01 Keep nesting to two levels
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

### STY-02 Console sessions are ignored
- **Rule:** Shell sessions use a non-erlang fence.
- **Why:** They are not modules.
- **Source:** [Rebar3](https://rebar3.org/docs/) (intro)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
f( ->
```

GOOD:
```console
1> lists:seq(1, 3).
[1,2,3]
```
