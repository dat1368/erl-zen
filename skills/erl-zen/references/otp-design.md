# OTP Design

Covers OTP process design: choosing behaviours, supervision trees, restart settings, `gen_server` call patterns and callbacks, applications, process groups and ETS ownership.
Read it while designing or reviewing a process, a supervisor, a `gen_server` or an application module.
Project conventions override these rules.

### OTP-01 Choose `gen_server`, `gen_statem` or a `proc_lib` special process on purpose
- **Rule:** Use `gen_server` for request/response servers and `gen_statem` when the logic is a state machine (per-state handling, postponed events, state timeouts). Write a `proc_lib` special process only when no behaviour fits, and then handle system messages and the parent's exit yourself.
- **Why:** A behaviour gives you sys debugging, code upgrade, crash reports and supervisor integration for free. A hand-rolled loop gets none of that unless you rebuild it.
- **Source:** [gen_statem Behavior](https://www.erlang.org/doc/system/statem.html) (Event-Driven State Machines)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start() -> spawn_link(fun() -> loop(0) end).

loop(N) ->
    receive
        {inc, From} -> From ! {ok, N + 1}, loop(N + 1)
    end.
```

GOOD:
```erlang
-behaviour(gen_server).
-export([start_link/0, inc/0]).
-export([init/1, handle_call/3, handle_cast/2]).

-spec start_link() -> gen_server:start_ret().
start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, 0, []).
-spec inc() -> pos_integer().
inc() -> gen_server:call(?MODULE, inc, 5000).

init(N) -> {ok, N}.
handle_call(inc, _From, N) -> {reply, N + 1, N + 1}.
handle_cast(Msg, N) -> {stop, {unexpected_cast, Msg}, N}.
```

### OTP-02 Supervise every long-lived process
- **Rule:** Start every long-lived process with `start_link` from a supervisor. Do not call `gen_server:start/3,4` or bare `spawn` for processes that should live as long as the application.
- **Why:** An unsupervised process that dies stays dead, and nothing restarts it or shuts it down with the application.
- **Source:** [Supervisor Behaviour](https://www.erlang.org/doc/system/sup_princ.html) (Supervision Principles)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start() ->
    {ok, _Pid} = gen_server:start({local, cache}, cache, [], []),
    ok.
```

GOOD:
```erlang
-behaviour(supervisor).
-export([start_link/0, init/1]).

start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).

init([]) ->
    Child = #{id => cache, start => {cache, start_link, []}},
    {ok, {#{strategy => one_for_one}, [Child]}}.
```

### OTP-03 Pick the supervisor strategy from how the children fail together
- **Rule:** Use `one_for_one` when children are independent. Use `rest_for_one` when later children depend on earlier ones, and `one_for_all` only when every child is invalid without the others.
- **Why:** The strategy decides how far one crash spreads. Too wide a strategy restarts healthy processes and loses their state, too narrow leaves dependents holding dead references.
- **Source:** [Supervisor Behaviour](https://www.erlang.org/doc/system/sup_princ.html) (Restart Strategy)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
init([]) ->
    %% mailer and metrics do not depend on each other
    Flags = #{strategy => one_for_all},
    Children = [#{id => mailer, start => {mailer, start_link, []}},
                #{id => metrics, start => {metrics, start_link, []}}],
    {ok, {Flags, Children}}.
```

GOOD:
```erlang
init([]) ->
    Flags = #{strategy => one_for_one},
    Children = [#{id => mailer, start => {mailer, start_link, []}},
                #{id => metrics, start => {metrics, start_link, []}}],
    {ok, {Flags, Children}}.
```

### OTP-04 Set restart intensity and period deliberately
- **Rule:** Set `intensity` and `period` in the supervisor flags to the number of crashes you can tolerate. The default is 1 restart in 5 seconds. Keep the values small enough that a crash loop reaches the parent supervisor.
- **Why:** When more than `intensity` restarts happen within `period` seconds, the supervisor terminates all its children and itself, and its parent decides what happens next. A huge limit hides crash loops, and the default is often too tight for a supervisor with many children.
- **Source:** [supervisor](https://www.erlang.org/doc/apps/stdlib/supervisor.html) (Supervisor flags: intensity and period)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
init([]) ->
    Flags = #{strategy => one_for_one, intensity => 1000, period => 1},
    {ok, {Flags, children()}}.

children() -> [#{id => poller, start => {poller, start_link, []}}].
```

GOOD:
```erlang
init([]) ->
    Flags = #{strategy => one_for_one, intensity => 5, period => 30},
    {ok, {Flags, children()}}.

children() -> [#{id => poller, start => {poller, start_link, []}}].
```

### OTP-05 Choose `permanent`, `transient` or `temporary` per child
- **Rule:** Use `permanent` for services that must always run (the default), `transient` for jobs that may finish normally and should be restarted only after a crash, and `temporary` for processes that must never be restarted.
- **Why:** A `permanent` child that exits normally is restarted anyway, so a one-shot job loops until the supervisor gives up. A `transient` child is not restarted after the exit reasons `normal`, `shutdown` or `{shutdown, Term}`.
- **Source:** [supervisor](https://www.erlang.org/doc/apps/stdlib/supervisor.html) (Child specification: restart)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
import_child(File) ->
    %% restart defaults to permanent: a finished import is started again
    #{id => import, start => {import_job, start_link, [File]}}.
```

GOOD:
```erlang
import_child(File) ->
    #{id => import,
      start => {import_job, start_link, [File]},
      restart => transient}.
```

### OTP-06 Write child specs as maps and set `shutdown` to match cleanup time
- **Rule:** Write child specs as maps. Mark supervisor children with `type => supervisor`, which gives them `shutdown` of `infinity`. Workers default to 5000 ms, so raise it if cleanup takes longer, and use `brutal_kill` only when no cleanup is needed.
- **Why:** The supervisor waits `shutdown` ms for the child to exit and then kills it. A supervisor child treated as a worker is killed after 5 seconds and cuts its subtree off mid-shutdown. Only `id` and `start` are required in the map.
- **Source:** [supervisor](https://www.erlang.org/doc/apps/stdlib/supervisor.html) (Child specification: shutdown, type)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
session_child() ->
    %% type defaults to worker, so shutdown defaults to 5000
    #{id => session_sup, start => {session_sup, start_link, []}}.
```

GOOD:
```erlang
session_child() ->
    #{id => session_sup,
      start => {session_sup, start_link, []},
      type => supervisor,
      shutdown => infinity}.
```

### OTP-07 Start dynamic children under a supervisor
- **Rule:** Start children created at runtime with `supervisor:start_child`, never with bare `spawn`. For many identical, anonymous children (connections, jobs) use a `simple_one_for_one` supervisor with a `temporary` or `transient` template and call `start_child(Sup, ExtraArgs)`. When you must find, restart or delete a child by id, use `one_for_one` and pass a full child spec with a term id such as `{session, UserId}`.
- **Why:** A spawned process outside the tree is never restarted or shut down with the application. The supervisor also gives you the list of live children and a bounded shutdown.
- **Source:** [Supervisor Behaviour](https://www.erlang.org/doc/system/sup_princ.html) (simple_one_for_one supervisors)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start_conn(Socket) ->
    spawn(fun() -> conn:run(Socket) end).
```

GOOD:
```erlang
-behaviour(supervisor).
-export([start_conn/1, init/1]).

-spec start_conn(gen_tcp:socket()) -> supervisor:startchild_ret().
start_conn(Socket) -> supervisor:start_child(?MODULE, [Socket]).

init([]) ->
    Child = #{id => conn, start => {conn, start_link, []}, restart => temporary},
    {ok, {#{strategy => simple_one_for_one}, [Child]}}.
```

### OTP-08 `call` for results and back-pressure, `cast` for fire-and-forget; no call cycles
- **Rule:** Use `gen_server:call` when the caller needs a result or the server must be able to slow the caller down. Use `cast` only for messages that may be dropped without harm. Never let two servers call each other synchronously.
- **Why:** A `cast` returns at once, so a fast producer can grow a slow server's mailbox without bound. If A calls B while B calls A, both wait on each other until the call times out and exits.
- **Source:** [gen_server Behaviour](https://www.erlang.org/doc/system/gen_server_concepts.html) (Synchronous Requests - Call, Asynchronous Requests - Cast)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
enqueue(Jobs) ->
    lists:foreach(fun(Job) -> gen_server:cast(worker, {job, Job}) end, Jobs).
```

GOOD:
```erlang
enqueue(Jobs) ->
    lists:foreach(fun(Job) -> ok = gen_server:call(worker, {job, Job}, 5000) end, Jobs).
```

### OTP-09 Give every `call` an explicit timeout
- **Rule:** Pass a timeout to `gen_server:call/3` and `gen_statem:call/3` chosen for that operation. Do not rely on the 5000 ms of the two-argument forms.
- **Why:** The default is rarely derived from how long the server needs, and writing the value forces the decision. On timeout the caller exits with `{timeout, _}`, but the server still works through the request, and from OTP 24 its late reply is dropped.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (call/3)
- **Min OTP:** 25
- **Elvis:** `no_common_caveats_call`

BAD:
```erlang
lookup(Key) ->
    gen_server:call(cache, {lookup, Key}).
```

GOOD:
```erlang
lookup(Key) ->
    gen_server:call(cache, {lookup, Key}, 2000).
```

### OTP-10 Do not block in `handle_call`; defer the reply with `gen_server:reply/2`
- **Rule:** When a request needs slow work, return `{noreply, State}` and let a monitored helper answer with `gen_server:reply(From, Reply)`. Cap the number of helpers, or use a supervised worker pool, and handle the helper's `'DOWN'`.
- **Why:** The server handles one message at a time, so slow work in `handle_call` stalls every other caller. A helper per request without a cap trades that for overload, and an unmonitored one leaves the caller waiting if it crashes.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (Module:handle_call/3, reply/2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle_call({query, Q}, _From, State) ->
    {reply, run_query(Q), State}.

run_query(Q) ->
    timer:sleep(2000), %% stands in for slow work
    {ok, Q}.
```

GOOD:
```erlang
handle_call({query, Q}, From, #{jobs := Jobs} = State) when map_size(Jobs) < 50 ->
    {_, Ref} = spawn_monitor(fun() -> gen_server:reply(From, lists:sort(Q)) end),
    {noreply, State#{jobs := Jobs#{Ref => From}}};
handle_call({query, _Q}, _From, State) ->
    {reply, {error, busy}, State}.

handle_info({'DOWN', Ref, process, _, Why}, #{jobs := Jobs} = State)
  when is_map_key(Ref, Jobs) ->
    {From, Rest} = maps:take(Ref, Jobs),
    Why =:= normal orelse gen_server:reply(From, {error, Why}),
    {noreply, State#{jobs := Rest}};
handle_info(Info, State) ->
    logger:warning("unexpected message: ~p", [Info]),
    {noreply, State}.
```

### OTP-11 End `handle_info` with a catch-all clause that logs
- **Rule:** When you define `handle_info/2`, finish it with a clause that logs the unexpected message and returns `{noreply, State}`.
- **Why:** Without a catch-all, one stray message (a monitor `'DOWN'`, a raw `Pid ! Msg` from a non-OTP caller, an `'EXIT'` once you trap exits) raises `function_clause` and kills the server. Only the default `handle_info/2`, used when you define none, logs and drops unknown messages.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (Module:handle_info/2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle_info(tick, State) ->
    {noreply, State}.
```

GOOD:
```erlang
-include_lib("kernel/include/logger.hrl").

handle_info(tick, State) ->
    {noreply, State};
handle_info(Info, State) ->
    ?LOG_WARNING(#{what => unexpected_info, info => Info}),
    {noreply, State}.
```

### OTP-12 `terminate/2` needs `trap_exit`; do not rely on it for critical cleanup
- **Rule:** If `terminate/2` must run when the supervisor stops the server, call `process_flag(trap_exit, true)` in `init/1`. Treat `terminate/2` as best effort and persist data that must not be lost when it changes, not at shutdown.
- **Why:** `terminate/2` runs on a `{stop, ...}` return, on a crash in a callback, and on an exit signal from the parent when the process traps exits (any `shutdown` except `brutal_kill`, `infinity` included). It never runs on `kill`, on `brutal_kill`, or when the node dies. Once you trap exits, exits of other linked processes arrive as `'EXIT'` messages in `handle_info/2`.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (Module:terminate/2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
init(Buf) ->
    {ok, Buf}.

%% Not called when the supervisor shuts the server down:
%% it does not trap exits.
terminate(_Reason, Buf) ->
    flush(Buf).

flush(_Buf) -> ok.
```

GOOD:
```erlang
init(Buf) ->
    process_flag(trap_exit, true),
    {ok, Buf}.

%% Best effort only: kill and node crashes skip it.
terminate(_Reason, Buf) ->
    flush(Buf).

flush(_Buf) -> ok.
```

### OTP-13 Keep `init/1` fast; do heavy work in `handle_continue`
- **Rule:** Do only cheap setup and validation in `init/1`. Return `{ok, State, {continue, Step}}` and do the slow loading in `handle_continue/2`.
- **Why:** `start_link` does not return until `init/1` does, and a supervisor starts its children one after another, so slow init delays everything after it. The trade-off is that a failure in `handle_continue/2` happens after `start_link` returned `{ok, Pid}`, so it shows as a crash and restart instead of a failed start, and calls sent meanwhile wait until loading is done.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (Module:init/1, Module:handle_continue/2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
init(Path) ->
    {ok, Bin} = file:read_file(Path),
    {ok, #{data => Bin}}.
```

GOOD:
```erlang
init(Path) ->
    {ok, #{path => Path}, {continue, load}}.

handle_continue(load, #{path := Path} = State) ->
    {ok, Bin} = file:read_file(Path),
    {noreply, State#{data => Bin}}.
```

### OTP-14 Keep server state small and bounded
- **Rule:** Keep in the state only what the callbacks need on every message. Cap anything that grows with traffic (a `queue` works for capped history) and move bulk or shared data to ETS or a database. For idle servers see EFF-17.
- **Why:** The state is copied by garbage collection and appears in crash reports and `sys:get_state/1`. An unbounded list in a long-lived process is a slow memory leak.
- **Source:** [Efficiency Guide](https://www.erlang.org/doc/system/eff_guide_processes.html) (Processes)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle_cast({event, Ev}, #{history := History} = State) ->
    {noreply, State#{history := [Ev | History]}}.
```

GOOD:
```erlang
handle_cast({event, Ev}, #{recent := Q, size := N} = State) when N >= 100 ->
    {noreply, State#{recent := queue:in(Ev, queue:drop(Q))}};
handle_cast({event, Ev}, #{recent := Q, size := N} = State) ->
    {noreply, State#{recent := queue:in(Ev, Q), size := N + 1}}.
```

### OTP-15 Implement `code_change/3` when the state shape changes
- **Rule:** If you ship hot code upgrades and a release changes the shape of a server's state, add `code_change/3` clauses that convert the old state to the new one and back. It is called for an appup `{update, Module, {advanced, Extra}}` instruction; if you always restart instead, you do not need it.
- **Why:** During an upgrade the running process keeps its old state term, and the new code's callbacks crash on it. `OldVsn` is `{down, Vsn}` on a downgrade, so that direction needs its own clause.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (Module:code_change/3)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% v2 added `limit`; a running v1 process still holds {state, Count}.
-record(state, {count = 0, limit = 100}).

handle_call(count, _From, #state{count = Count} = State) ->
    {reply, Count, State}.
```

GOOD:
```erlang
-record(state, {count = 0, limit = 100}).

%% Upgrade from v1, whose state was {state, Count}.
code_change(_OldVsn, {state, Count}, _Extra) ->
    {ok, #state{count = Count}};
%% Downgrade back to v1.
code_change({down, _Vsn}, #state{count = Count}, _Extra) ->
    {ok, {state, Count}}.
```

### OTP-16 Keep the application callback `start/2` minimal
- **Rule:** `Module:start/2` starts the top supervisor and returns `{ok, Pid}`. Keep any other work to light setup (a config check, a logger handler) and put processes and tables in the supervision tree.
- **Why:** A process or table started in `start/2` outside the tree is unsupervised and has no defined start order. The callback is meant to build the tree.
- **Source:** [Applications](https://www.erlang.org/doc/system/applications.html) (Callback Module)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start(_Type, _Args) ->
    _ = ets:new(settings, [named_table, public]),
    _ = spawn(fun poller/0),
    my_app_sup:start_link().

poller() -> ok.
```

GOOD:
```erlang
-behaviour(application).
-export([start/2, stop/1]).

-spec start(application:start_type(), []) -> {ok, pid()}.
start(_Type, []) -> my_app_sup:start_link().

-spec stop([]) -> ok.
stop([]) -> ok.
```

### OTP-17 Use `pg` for process groups
- **Rule:** To track a set of processes (subscribers, a worker pool) use `pg`: start a named scope in your supervision tree, then `pg:join/3`, `pg:leave/3` and `pg:get_members/2` with that scope. Senders must tolerate a dead pid in the list. A pid map you monitor yourself is fine when you need per-subscriber data.
- **Why:** `pg` removes a member shortly after it exits, asynchronously, and groups span connected nodes with eventual consistency. A hand-kept list without monitors holds dead pids forever. A named scope also avoids the default `pg` scope that Kernel can start.
- **Source:** [pg](https://www.erlang.org/doc/apps/kernel/pg.html) (pg)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle_call({subscribe, Pid}, _From, #{subs := Subs} = State) ->
    %% a pid that dies stays in the list
    {reply, ok, State#{subs := [Pid | Subs]}}.
```

GOOD:
```erlang
pg_child() ->
    #{id => my_scope, start => {pg, start_link, [my_scope]}}.

subscribe(Topic) -> pg:join(my_scope, Topic, self()).

publish(Topic, Msg) ->
    lists:foreach(fun(Pid) -> Pid ! Msg end, pg:get_members(my_scope, Topic)).
```

### OTP-18 Give an ETS table a stable owner and set an `heir`
- **Rule:** Create a shared table in a small process that does little else, started before the processes that use it. Set `{heir, Pid, HeirData}` when losing the table on a crash would hurt.
- **Why:** The table is deleted when its owner terminates unless an heir is set (`{heir, none}` is the default). The heir must be a local process, and it receives an `'ETS-TRANSFER'` message carrying `HeirData`.
- **Source:** [ets](https://www.erlang.org/doc/apps/stdlib/ets.html) (new/2, heir option)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% Busy worker: the table dies whenever the worker crashes.
init(_Args) ->
    _ = ets:new(sessions, [named_table, public]),
    {ok, #{}}.
```

GOOD:
```erlang
%% Dedicated owner that only holds the table.
init({HeirPid, HeirData}) ->
    _ = ets:new(sessions, [named_table, public, {heir, HeirPid, HeirData}]),
    {ok, no_state}.
```

### OTP-19 Order children by dependency; no circular dependencies
- **Rule:** List the children in the order they must start: a child comes after every sibling its `init/1` uses. Use `rest_for_one` so dependents restart with what they depend on. Never make two processes need each other to initialize.
- **Why:** A supervisor starts children left to right and stops them right to left. A child that uses a sibling listed after it finds it not yet started, and two children that call each other in `init/1` can never both finish starting.
- **Source:** [Supervisor Behaviour](https://www.erlang.org/doc/system/sup_princ.html) (Child Specification)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
init([]) ->
    %% consumer:init/1 calls the pool, which is not started yet
    Children = [#{id => consumer, start => {consumer, start_link, []}},
                #{id => pool, start => {pool, start_link, []}}],
    {ok, {#{strategy => one_for_one}, Children}}.
```

GOOD:
```erlang
init([]) ->
    Children = [#{id => pool, start => {pool, start_link, []}},
                #{id => consumer, start => {consumer, start_link, []}}],
    {ok, {#{strategy => rest_for_one}, Children}}.
```

### OTP-20 Register local names only for singletons
- **Rule:** Use `{local, Name}` only for a process of which exactly one runs per node. For many instances, start the process without a name and keep its pid, or track it in a `pg` group.
- **Why:** A local name is a node-wide slot that makes a second start fail, and names built from runtime data create atoms that are never collected.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (start_link/4)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start_link(Id) ->
    Name = list_to_atom("session_" ++ Id),
    gen_server:start_link({local, Name}, ?MODULE, Id, []).
```

GOOD:
```erlang
%% Singleton: one per node.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

%% Many instances: the caller keeps the pid.
start_link(Id) ->
    gen_server:start_link(?MODULE, Id, []).
```
