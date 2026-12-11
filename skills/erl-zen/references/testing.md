# Testing

Covers writing and running EUnit, Common Test and PropEr tests: which framework to use, suite setup, determinism, mocking, supervisor recovery, cleanup, and which suite to run before finishing.
Read it while adding or changing tests, or before you report a change as done.
Project conventions override these rules.

### TST-01 Follow the repo's test frameworks and helpers
- **Rule:** Look at `test/`, `rebar.config` (test profile and deps) and the neighbouring tests, and write new tests in the same framework, naming scheme and helper style. Do not add a framework (PropEr, meck) or a new test layout to a repo that does not use it.
- **Why:** A test that looks like the existing ones gets run by the existing commands and is maintained by the people who know them. A second framework adds a dependency, a CI step and a style nobody asked for.
- **Source:** [Rebar3: Common Test](https://rebar3.org/docs/testing/ct/) (where tests live)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
test/
  orders_SUITE.erl     <- repo uses Common Test
  orders_tests.erl     <- new file, same module under a second layout
  prop_orders.erl      <- new PropEr dependency nobody asked for
```

GOOD:
```text
test/
  orders_SUITE.erl     <- add a test case to the existing suite
```

### TST-02 Use EUnit for pure functions
- **Rule:** Cover pure functions (no processes, no files, no network) with EUnit: a `_test()` function per behaviour, `?assertEqual` for values, `?assertMatch` for shapes, `?assertError` or `?assertException` for crashes. Put the tests in a `<module>_tests` module under `test/` unless the repo keeps them in the module under `-ifdef(TEST)`.
- **Why:** EUnit tests run in milliseconds with no setup. The assert macros give clearer failure messages, and `?assertMatch` checks a shape (a pattern with guards) without comparing the whole value.
- **Source:** [EUnit](https://www.erlang.org/doc/apps/eunit/chapter.html) (Assert macros, Writing simple test functions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
parse_test() ->
    {ok, #{port := 80}} = conf_parser:parse(<<"port=80">>).
```

GOOD:
```erlang
-include_lib("eunit/include/eunit.hrl").

parse_port_test() ->
    ?assertMatch({ok, #{port := 80}}, conf_parser:parse(<<"port=80">>)).

parse_rejects_garbage_test() ->
    ?assertEqual({error, bad_line}, conf_parser:parse(<<"???">>)).
```

### TST-03 Start the application once in `init_per_suite`, not in every case
- **Rule:** In a Common Test suite, start the application (and its dependencies) in `init_per_suite/1` with `application:ensure_all_started/1`, return the `Config` list with what you need to clean up, and stop them in `end_per_suite/1`. Use `init_per_testcase/2` and `end_per_testcase/2` only for state that each case must start fresh.
- **Why:** Starting the app per case is slow and, when an assertion fails halfway, the stop call is skipped and the next case sees a running app. `ensure_all_started/1` returns `{ok, Started}`, so the suite can stop exactly what it started. If `init_per_suite` fails, Common Test skips every case of the suite.
- **Source:** [Common Test: Writing Test Suites](https://www.erlang.org/doc/apps/common_test/write_test_chapter.html) (Test suite init and end per suite)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-include_lib("common_test/include/ct.hrl").

all() -> [adds_item].

adds_item(_Config) ->
    ok = application:start(shop),
    ok = shop:add(apple),
    ok = application:stop(shop).
```

GOOD:
```erlang
-include_lib("common_test/include/ct.hrl").

all() -> [adds_item].

init_per_suite(Config) ->
    {ok, Started} = application:ensure_all_started(shop),
    [{started, Started} | Config].

end_per_suite(Config) ->
    lists:foreach(fun application:stop/1,
                  lists:reverse(?config(started, Config))).

adds_item(_Config) ->
    ok = shop:add(apple).
```

### TST-04 Write property tests for parsers and encoders when the repo uses PropEr
- **Rule:** When the repo already depends on PropEr, test an encoder/decoder pair or a parser with a property such as `decode(encode(X)) =:= X`, using generators for the input domain. Keep a few example-based tests next to it for the known edge cases. Do not add PropEr to a repo that does not have it.
- **Why:** A property explores many inputs, including shapes you did not think of, and shrinks a failure to a small counterexample. It does not replace an example test that documents one exact expected output.
- **Source:** [PropEr User Guide](https://proper-testing.github.io/userguide.html) (properties and generators)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
%% one hand-picked input; the round trip is only checked for it
roundtrip_test() ->
    ?assertEqual({ok, [1, 2]}, codec:decode(codec:encode([1, 2]))).
```

GOOD:
```erlang
%% nocompile
-include_lib("proper/include/proper.hrl").

prop_roundtrip() ->
    ?FORALL(Items, list(integer()),
            {ok, Items} =:= codec:decode(codec:encode(Items))).
```

### TST-05 Make tests deterministic: wait on messages and monitors, not on `timer:sleep`
- **Rule:** Wait for the event itself: a message, a `'DOWN'` from a monitor, or a reply with a timeout. Use `receive ... after Timeout` to bound the wait and fail with a clear reason. Where nothing signals the event (for example a supervisor restart), poll a condition until a deadline instead of one fixed sleep.
- **Why:** A fixed sleep is either too short on a loaded CI machine, so the test is flaky, or too long on every run. Waiting on the signal returns as soon as the event happens and still fails after a bounded time.
- **Source:** [erlang:monitor/2](https://www.erlang.org/doc/apps/erts/erlang.html#monitor/2) (monitor)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
stops_on_request(Pid) ->
    Pid ! stop,
    timer:sleep(100),
    false = is_process_alive(Pid).
```

GOOD:
```erlang
stops_on_request(Pid) ->
    Ref = monitor(process, Pid),
    Pid ! stop,
    receive
        {'DOWN', Ref, process, Pid, normal} -> ok
    after 5000 ->
        error({not_stopped, Pid})
    end.
```

### TST-06 Mock only external boundaries
- **Rule:** Replace only what is outside the code under test and slow, costly or non-deterministic: an HTTP client, a payment gateway, the clock. Keep your own modules real. When the repo already uses meck, mock the thin wrapper around the boundary, set the expectation in a fixture and unload it in cleanup.
- **Why:** A mock of your own module tests the mock, and it breaks every time you refactor. A mock of a wrapper around the external service keeps the test fast and still runs your real logic. An expectation that is not unloaded leaks into the next test.
- **Source:** [EUnit](https://www.erlang.org/doc/apps/eunit/chapter.html) (Fixtures)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
%% mocks the module under test: the assertion only proves the mock works
alert_test() ->
    ok = meck:new(notifier),
    ok = meck:expect(notifier, alert, fun(_) -> ok end),
    ?assertEqual(ok, notifier:alert(<<"disk full">>)).
```

GOOD:
```erlang
-include_lib("eunit/include/eunit.hrl").

alert_test_() ->
    {setup,
     fun() ->
         ok = meck:new(http_client),
         ok = meck:expect(http_client, post, fun(_Url, _Body) -> {ok, 202} end)
     end,
     fun(_) -> meck:unload(http_client) end,
     fun(_) -> [?_assertEqual(ok, notifier:alert(<<"disk full">>))] end}.
```

### TST-07 Test supervisor recovery by killing children
- **Rule:** To test that a supervised process is restarted, find its pid, monitor it, kill it with `exit(Pid, kill)`, wait for the `'DOWN'` message, then wait until a new process is registered or listed by the supervisor. Keep the number of kills within the supervisor's `intensity` and `period`.
- **Why:** Only a real crash exercises the restart strategy, the child's `init` and any state rebuilding. Killing more often than the intensity allows makes the supervisor itself terminate, which is a different test.
- **Source:** [Supervisor Behaviour](https://www.erlang.org/doc/system/sup_princ.html) (Restart Strategy, Maximum Restart Intensity and Period)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
%% checks the child spec, never the restart
worker_is_listed_test() ->
    ?assertMatch([{worker, _, worker, _}], supervisor:which_children(shop_sup)).
```

GOOD:
```erlang
-spec kill_and_wait(atom()) -> pid().
kill_and_wait(Name) ->
    Old = whereis(Name),
    Ref = monitor(process, Old),
    exit(Old, kill),
    receive {'DOWN', Ref, process, Old, killed} -> ok
    after 5000 -> error({not_killed, Name})
    end,
    wait_restart(Name, Old, erlang:monotonic_time(millisecond) + 5000).

wait_restart(Name, Old, Deadline) ->
    case whereis(Name) of
        New when is_pid(New), New =/= Old -> New;
        _ ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true -> receive after 20 -> wait_restart(Name, Old, Deadline) end;
                false -> error({not_restarted, Name})
            end
    end.
```

### TST-08 Clean up ETS tables and registered names between tests
- **Rule:** Give each test a clean state: start the process that owns the table or name in a `setup` or `foreach` fixture (or `init_per_testcase/2`) and stop it in the cleanup (or `end_per_testcase/2`). Do not let a test leave a registered name, a named table or a running process behind.
- **Why:** A registered name or a named table is global to the node. A leftover from one test makes the next one fail with `badarg` or read stale data, and the failure depends on test order.
- **Source:** [EUnit](https://www.erlang.org/doc/apps/eunit/chapter.html) (Fixtures)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-include_lib("eunit/include/eunit.hrl").

first_test() -> true = register(worker, spawn(fun idle/0)).
second_test() -> true = register(worker, spawn(fun idle/0)).

idle() -> receive stop -> ok end.
```

GOOD:
```erlang
-include_lib("eunit/include/eunit.hrl").

cache_test_() ->
    {foreach,
     fun() -> {ok, Pid} = cache:start_link(), Pid end,
     fun(Pid) -> ok = gen_server:stop(Pid) end,
     [fun(_) -> ?_assertEqual(miss, cache:get(k)) end,
      fun(_) -> ?_assertEqual(ok, cache:put(k, 1)) end]}.
```

### TST-09 Run the narrowest relevant suite before finishing
- **Rule:** Before saying a change is done, run the tests that cover it: one module, suite, group or case, not the whole repo and not nothing. Take the commands from the repo's docs or CI. The erl-zen hooks compile, and run xref when `xref_checks` is configured; they never run tests.
- **Why:** A compile check cannot tell you that behaviour still holds. A narrow run finishes in seconds, so there is no reason to skip it, and a full run belongs to CI or the final gate.
- **Source:** [Rebar3: EUnit](https://rebar3.org/docs/testing/eunit/) (Options)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```text
"Compiled cleanly, so the change is done."
```

GOOD:
```bash
# rebar3
rebar3 eunit --module=conf_parser
rebar3 ct --suite=test/shop_SUITE --group=cart --case=adds_item

# erlang.mk
make eunit t=conf_parser
make ct-shop t=cart:adds_item
```

### TST-10 Treat coverage as a signal, not a target
- **Rule:** Use a coverage report to find code that no test reaches, then decide whether it needs a test. Do not write assertion-free tests, or tests of trivial accessors, to raise the number.
- **Why:** Coverage shows which lines ran, not which behaviour was checked. A high number reached by tests that assert nothing gives false confidence.
- **Source:** [cover](https://www.erlang.org/doc/apps/tools/cover.html) (cover)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
%% runs the lines, checks nothing
covers_everything_test() ->
    _ = order:total([{apple, 2, 100}]),
    _ = order:total([]).
```

GOOD:
```erlang
-include_lib("eunit/include/eunit.hrl").

total_test_() ->
    [?_assertEqual(200, order:total([{apple, 2, 100}])),
     ?_assertEqual(0, order:total([]))].
```
