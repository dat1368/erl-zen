# Concurrency

Covers plain-process concurrency: spawning and linking, request/reply, selective receive, monitors and links, trapping exits, aliases, message-send semantics, and ETS as shared state.
Read it while writing or reviewing code that uses `spawn`, `receive`, `!`, `monitor`, `link` or `process_flag`, outside the ready-made `gen_server` callbacks.
Project conventions override these rules.

### CON-01 Start long-lived processes with `proc_lib` and link them to an owner
- **Rule:** Start a long-lived process that is not a behaviour with `proc_lib:start_link/3` (or `proc_lib:spawn_link/3`), and put it under a supervisor. Do not use bare `spawn/1` for it. Use `proc_lib:start_link` when the caller must wait until the process is initialised.
- **Why:** A `proc_lib` process records its ancestors and writes a crash report when it dies, and the link ties its life to its parent. A bare `spawn` has neither, so a crash leaves little trace and nothing stops or restarts the process. A process that is not a behaviour must also handle system messages and its parent's exit itself; OTP-01 and OTP-02 say when to use a behaviour instead.
- **Source:** [proc_lib](https://www.erlang.org/doc/apps/stdlib/proc_lib.html) (start_link/3, init_ack/2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start() -> spawn(fun() -> loop(#{}) end).

loop(State) ->
    receive
        stop -> ok;
        _Other -> loop(State)
    end.
```

GOOD:
```erlang
%% See OTP-01 for system messages and the parent's exit; this loop omits them.
-spec start_link() -> {ok, pid()}.
start_link() -> proc_lib:start_link(?MODULE, init, [self()]).

init(Parent) ->
    proc_lib:init_ack(Parent, {ok, self()}),
    loop().

loop() ->
    receive
        stop -> ok;
        Other -> logger:warning("unexpected message: ~p", [Other]), loop()
    end.
```

### CON-02 Match replies to requests with a reference or `gen_server:send_request`
- **Rule:** Tag every request with a unique reference (a monitor reference works, and also reports a dead server) and receive only the reply carrying that reference. When the server is a `gen_server`, use `gen_server:send_request/2` and `gen_server:receive_response/2` to issue several requests before waiting for any of them.
- **Why:** An untagged `{reply, R}` can be a leftover answer to an earlier, timed-out request. `receive_response/2` abandons the request on timeout, so a late reply is ignored (when the server's node supports aliases, OTP 24+), whereas `wait_response` and `check_response` keep it open. `send_request/2` is OTP 23+, `receive_response/2` OTP 24+, request-id collections (`reqids_new/0`, for many requests) OTP 25+. OTP-09 covers the blocking `gen_server:call`.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (send_request/2, receive_response/2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
ask(Pid, Req) ->
    Pid ! {request, self(), Req},
    receive
        {reply, R} -> {ok, R}
    after 5000 -> {error, timeout}
    end.
```

GOOD:
```erlang
-spec ask_both(gen_server:server_ref(), gen_server:server_ref(), term()) ->
          {ok, [term()]} | {error, failed}.
ask_both(A, B, Req) ->
    IdA = gen_server:send_request(A, Req),
    IdB = gen_server:send_request(B, Req),
    case {gen_server:receive_response(IdA, 5000),
          gen_server:receive_response(IdB, 5000)} of
        {{reply, RA}, {reply, RB}} -> {ok, [RA, RB]};
        _ -> {error, failed}
    end.
```

### CON-03 Give every reply `receive` an `after` clause
- **Rule:** A `receive` that waits for an answer from another process needs an `after` clause with a finite timeout, and the code after it must handle the timeout.
- **Why:** The other process can crash without a monitor, hang, or never get the request, and a bare `receive` then blocks the caller forever. Elvis reports this as `no_receive_without_timeout`. A main loop that waits for work indefinitely is the one place where no timeout is deliberate.
- **Source:** [Reference Manual: Expressions](https://www.erlang.org/doc/system/expressions.html) (Receive)
- **Min OTP:** 25
- **Elvis:** `no_receive_without_timeout`

BAD:
```erlang
fetch(Pid) ->
    Ref = make_ref(),
    Pid ! {get, self(), Ref},
    receive
        {Ref, Value} -> {ok, Value}
    end.
```

GOOD:
```erlang
fetch(Pid) ->
    Ref = make_ref(),
    Pid ! {get, self(), Ref},
    receive
        {Ref, Value} -> {ok, Value}
    after 5000 -> {error, timeout}
    end.
```

### CON-04 Keep selective receives cheap: create the reference just before the `receive`
- **Rule:** When you wait for one specific message, match on a reference that you create with `monitor/2` or `make_ref/0` in the same function, just before the `receive`. The optimisation applies only if every clause of the `receive` matches that reference (a `'DOWN'` message carrying the monitor reference counts); an unrelated or catch-all clause loses it. Check with `erlc +recv_opt_info`. Keep mailboxes short.
- **Why:** A `receive` scans from the oldest message, which is costly when the mailbox is long. When the reference is created just before the `receive`, no older message can match it, so the scan starts after that point. The Efficiency Guide describes this for `monitor/2`; the compiler reports the same optimisation for `make_ref/0` (seen with `+recv_opt_info`).
- **Source:** [Efficiency Guide: Processes](https://www.erlang.org/doc/system/eff_guide_processes.html) (Fetching Received Messages)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% A counter id is not known to be fresh: every call scans the whole mailbox.
call(Pid, Id, Req) ->
    Pid ! {request, self(), Id, Req},
    receive
        {reply, Id, R} -> {ok, R}
    after 5000 -> {error, timeout}
    end.
```

GOOD:
```erlang
%% The reference is created right before the receive, so older messages are skipped.
call(Pid, Req) ->
    Ref = make_ref(),
    Pid ! {request, self(), Ref, Req},
    receive
        {reply, Ref, R} -> {ok, R}
    after 5000 -> {error, timeout}
    end.
```

### CON-05 End a process's main receive loop with a clause for unexpected messages
- **Rule:** In a hand-written loop that serves messages for the life of the process, add a final clause that logs the unexpected message and continues the loop. Do not add it to a one-shot `receive` that waits for a reply and must leave other messages alone.
- **Why:** A message that no clause matches stays in the mailbox forever. Every later `receive` has to scan past it, and the queue grows until the process slows down or runs out of memory. The same holds for `gen_server`, see OTP-11.
- **Source:** [Reference Manual: Expressions](https://www.erlang.org/doc/system/expressions.html) (Receive)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
loop(Count) ->
    receive
        incr -> loop(Count + 1);
        {get, From} -> From ! {count, Count}, loop(Count)
    end.
```

GOOD:
```erlang
-include_lib("kernel/include/logger.hrl").

loop(Count) ->
    receive
        incr -> loop(Count + 1);
        {get, From} -> From ! {count, Count}, loop(Count);
        Other -> ?LOG_WARNING("unexpected message: ~p", [Other]), loop(Count)
    end.
```

### CON-06 Link for shared fate, monitor to observe
- **Rule:** Use `link` (or `spawn_link`) only between processes that should die together, such as a worker and its owner. Use `monitor` or `spawn_monitor` when you only want to know that another process ended.
- **Why:** An exit signal with a reason other than `normal` kills a linked process that does not trap exits, so linking a one-off job to a long-lived process lets the job crash the process. A monitor is one-way and only delivers a `{'DOWN', Ref, process, Pid, Reason}` message. For supervised children see OTP-02.
- **Source:** [Reference Manual: Processes](https://www.erlang.org/doc/system/ref_man_processes.html) (Links, Monitors)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
run(Job) ->
    %% if work/1 crashes, a caller that does not trap exits dies too
    spawn_link(fun() -> work(Job) end),
    ok.

work(Job) -> Job.
```

GOOD:
```erlang
run(Job) ->
    {Pid, Ref} = spawn_monitor(fun() -> work(Job) end),
    receive
        {'DOWN', Ref, process, Pid, normal} -> ok;
        {'DOWN', Ref, process, Pid, Why} -> {error, Why}
    after 5000 -> demonitor(Ref, [flush]), exit(Pid, kill), {error, timeout}
    end.

work(Job) -> Job.
```

### CON-07 Trap exits only where exit signals must be handled
- **Rule:** Call `process_flag(trap_exit, true)` only in a process that must react to exits or clean up, and then handle the `{'EXIT', Pid, Reason}` messages, including the one from its parent. Stop when the parent exits.
- **Why:** A trapping process turns exit signals into messages, so it no longer dies when a linked process dies. If its loop ignores `'EXIT'`, it outlives its parent as an orphan. A `kill` signal still cannot be trapped. See OTP-12 for `terminate/2`.
- **Source:** [Reference Manual: Processes](https://www.erlang.org/doc/system/ref_man_processes.html) (Receiving Exit Signals)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
init(Parent) ->
    process_flag(trap_exit, true),
    loop(Parent).

loop(Parent) ->
    receive
        _Ignored -> loop(Parent)
    end.
```

GOOD:
```erlang
init(Parent) ->
    process_flag(trap_exit, true),
    loop(Parent).

loop(Parent) ->
    receive
        {'EXIT', Parent, Reason} -> exit(Reason);
        {'EXIT', _Child, _Reason} -> loop(Parent);
        stop -> ok;
        Other -> logger:warning("unexpected message: ~p", [Other]), loop(Parent)
    end.
```

### CON-08 Register names sparingly
- **Rule:** Register a process under a local name only when it is a singleton that unrelated callers must find. Otherwise pass the pid, or a reference, to the processes that need it. Never build names from runtime data.
- **Why:** Registered names are a node-wide table, so a second registration of a name fails with `badarg`. A name made with `list_to_atom/1` creates an atom that is never collected, see EFF-19. OTP-20 covers the same rule for `gen_server`, and OTP-17 covers `pg` for finding many processes.
- **Source:** [erlang:register/2](https://www.erlang.org/doc/apps/erts/erlang.html#register/2) (register/2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start(Id) ->
    Pid = proc_lib:spawn_link(fun() -> receive stop -> ok end end),
    true = register(list_to_atom("worker_" ++ Id), Pid),
    Pid.
```

GOOD:
```erlang
%% The caller keeps the pid and sends to it directly.
-spec start() -> pid().
start() ->
    proc_lib:spawn_link(fun() -> receive stop -> ok end end).

stop(Pid) -> Pid ! stop, ok.
```

### CON-09 Do not spawn a process for every tiny computation
- **Rule:** Use a process for state, isolation or real parallel work, not to structure code. Run short computations in the calling process. When work is large enough to parallelise, split it into a bounded number of chunks.
- **Why:** A process is cheap but not free: a new one starts at 327 words of memory, and its arguments and result are copied between heaps. For tiny work that cost outweighs the work, and an unbounded spawn per item can exhaust memory (see EFF-20 for the process limit).
- **Source:** [Efficiency Guide: Processes](https://www.erlang.org/doc/system/eff_guide_processes.html) (Creating an Erlang Process)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
double_all(List) ->
    Self = self(),
    Pids = [spawn(fun() -> Self ! {self(), X * 2} end) || X <- List],
    [receive {Pid, R} -> R after 5000 -> exit(timeout) end || Pid <- Pids].
```

GOOD:
```erlang
double_all(List) ->
    [X * 2 || X <- List].
```

### CON-10 Use ETS for shared read-mostly state, not as a lock
- **Rule:** Put data that many processes read and few write into a `public` ETS table. Change it with one atomic call such as `ets:update_counter/4` or `ets:select_replace/2`. Do not read a value, compute and write it back, and do not build a lock out of a table: use a process or `global:trans/2` for mutual exclusion. `ets:insert_new/2` is fine for claim-once or de-duplication.
- **Why:** Each ETS call is atomic, but a lookup followed by an insert is not, so two processes can both read the old value and lose an update. An ETS "lock" (a key inserted with `insert_new/2`) is never released if its holder crashes and has no queueing or fairness. If updates must be ordered, send them to the process that owns the table. See EFF-14 for table options and OTP-18 for ownership.
- **Source:** [ets](https://www.erlang.org/doc/apps/stdlib/ets.html) (update_counter/4, Concurrency)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
incr(Tab, Key) ->
    N = case ets:lookup(Tab, Key) of
            [{Key, Old}] -> Old;
            [] -> 0
        end,
    ets:insert(Tab, {Key, N + 1}).
```

GOOD:
```erlang
incr(Tab, Key) ->
    ets:update_counter(Tab, Key, 1, {Key, 0}).
```

### CON-11 Reply to an alias so a late reply cannot reach the caller
- **Rule:** In a hand-written request/reply, create the reply address with `monitor(process, Pid, [{alias, reply_demonitor}])` and have the server send the reply to that alias (`Alias ! {reply, Alias, R}`). After a timeout, call `demonitor(Alias, [flush])` to deactivate the alias, then flush a reply that may have arrived just before with a zero-timeout `receive`.
- **Why:** Messages sent to a deactivated alias are dropped before they reach the mailbox, so a reply that arrives after `demonitor` cannot pollute it; one that arrived just before is removed by the zero-timeout `receive` (as in VER-12). Aliases are OTP 24+, and since OTP 24 `gen_server:call` uses them itself (see OTP-09). Both nodes must run OTP 24 or later.
- **Source:** [Reference Manual: Processes](https://www.erlang.org/doc/system/ref_man_processes.html) (Process Aliases)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
call(Pid, Req) ->
    Ref = make_ref(),
    Pid ! {request, self(), Ref, Req},
    receive
        {reply, Ref, R} -> {ok, R}
    after 5000 -> {error, timeout}   %% a late reply stays in the mailbox
    end.
```

GOOD:
```erlang
call(Pid, Req) ->
    Alias = monitor(process, Pid, [{alias, reply_demonitor}]),
    Pid ! {request, Alias, Req},
    receive
        {reply, Alias, R} -> {ok, R};
        {'DOWN', Alias, process, Pid, Why} -> {error, Why}
    after 5000 ->
        demonitor(Alias, [flush]),
        receive {reply, Alias, _} -> ok after 0 -> ok end,
        {error, timeout}
    end.
```

### CON-12 Know when a send is silently dropped
- **Rule:** Do not treat `Pid ! Msg` as proof of delivery. If the sender needs to know the message was handled, ask for a reply or acknowledgement and monitor the receiver. When a registered name may legitimately be absent, handle the `badarg` (crashing on a wrong name is often the right outcome).
- **Why:** A send to a pid whose process is gone, local or remote, succeeds and the message is dropped. A send to a registered name that does not exist raises `badarg` (a failure only for names, not pids). Signals sent over distribution can be lost if the connection goes down.
- **Source:** [Reference Manual: Processes](https://www.erlang.org/doc/system/ref_man_processes.html) (Delivery of Signals)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
notify(Name, Msg) ->
    %% badarg if Name is not registered; silent loss if the process just died
    Name ! Msg,
    ok.
```

GOOD:
```erlang
-spec notify(atom(), term()) -> ok | {error, not_registered}.
notify(Name, Msg) when is_atom(Name) ->
    try Name ! Msg of
        _ -> ok
    catch
        error:badarg -> {error, not_registered}
    end.
```
