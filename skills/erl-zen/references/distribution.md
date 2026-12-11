# Distribution

Covers distributed Erlang: node names, cookies and TLS, node and remote-process monitoring, `erpc`, `global` and `pg`, netsplits, message size on the distribution link, funs across nodes, and testing with `peer`.
Read it while writing or reviewing code that talks to other nodes, forms a cluster, or starts a node with `erl -name` or `-sname`.
Project conventions override these rules.

### DST-01 Use short or long node names consistently
- **Rule:** Start every node of a cluster with the same naming mode: `-sname` for all, or `-name` for all. Use long names (`-name`, fully qualified host names) for anything that spans hosts, and short names only for one machine or a flat network where the short host name resolves. The cookie comes from `~/.erlang.cookie` or another file-based mechanism, not the command line (DST-02).
- **Why:** A node started with a short name cannot communicate with a node started with a long name, so the mix fails with no useful hint. Long names also need the host part to resolve the same way on every node.
- **Source:** [Distributed Erlang](https://www.erlang.org/doc/system/distributed.html) (Nodes, Node Connections)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
$ erl -sname web
$ erl -name worker@db1.example.org
```

GOOD:
```console
$ erl -name web@app1.example.org
$ erl -name worker@db1.example.org
```

### DST-02 Treat the cookie as a shared password and use TLS on untrusted networks
- **Rule:** Give every cluster its own random cookie, keep it out of the repository and out of command lines (use the mode-400 `~/.erlang.cookie` file or the deployment's secret store), and run distribution over TLS with `-proto_dist inet_tls` and `verify_peer` unless the network is fully trusted. Firewall epmd (port 4369) and the distribution port range to the cluster's hosts.
- **Why:** The cookie only checks that two nodes belong together; it does not encrypt anything. Without TLS the traffic is plaintext and the handshake is weak, so anyone who learns the cookie, or can sniff and guess it, can connect and run any code on every node. Over `inet_tls` the TLS handshake authenticates the peer, and the cookie is checked afterwards. TLS protects the distribution connection, not who can reach epmd or the listening ports, so restrict those at the network level.
- **Source:** [Using TLS for Erlang Distribution](https://www.erlang.org/doc/apps/ssl/ssl_distribution.html) (Specifying Distribution Module for net_kernel, Specifying TLS Options)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```console
$ erl -name app@app1.example.org -setcookie secret
```

GOOD:
```console
$ erl -name app@app1.example.org -proto_dist inet_tls \
      -ssl_dist_optfile /etc/myapp/ssl_dist.conf
```

The option file holds `server` and `client` options (read at startup, so keep it readable only by the node's user):
```text
[{server, [{certfile, "/etc/myapp/node.pem"},
           {cacertfile, "/etc/myapp/ca.pem"},
           {verify, verify_peer},
           {fail_if_no_peer_cert, true}]},
 {client, [{certfile, "/etc/myapp/node.pem"},
           {cacertfile, "/etc/myapp/ca.pem"},
           {verify, verify_peer}]}].
```

### DST-03 Monitor nodes instead of polling them
- **Rule:** To react to nodes joining or leaving, call `net_kernel:monitor_nodes(true)` and handle `{nodeup, Node}` and `{nodedown, Node}`. For one specific node use `monitor_node(Node, true)`. Subscribe first, then read `nodes()`, so no change is missed.
- **Why:** The runtime already tracks connections and tells you about each change. A `net_adm:ping/1` loop only samples, can miss a flap, and may open connections you did not want. By default only visible nodes are reported; pass `#{node_type => all}` as options to include hidden ones (the messages then carry an extra `Info` element).
- **Source:** [net_kernel](https://www.erlang.org/doc/apps/kernel/net_kernel.html) (monitor_nodes/1,2)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
watch(Node) ->
    case net_adm:ping(Node) of
        pong -> timer:sleep(1000), watch(Node);
        pang -> {error, node_down}
    end.
```

GOOD:
```erlang
-include_lib("kernel/include/logger.hrl").

init([]) ->
    ok = net_kernel:monitor_nodes(true),
    {ok, #{up => sets:from_list(nodes())}}.

handle_info({nodeup, Node}, #{up := Up} = State) ->
    {noreply, State#{up := sets:add_element(Node, Up)}};
handle_info({nodedown, Node}, #{up := Up} = State) ->
    {noreply, State#{up := sets:del_element(Node, Up)}};
handle_info(Msg, State) ->
    ?LOG_WARNING("unexpected message: ~p", [Msg]),
    {noreply, State}.
```

### DST-04 Call remote nodes with `erpc` and an explicit timeout
- **Rule:** Use `erpc:call/5` and pass a finite timeout (`erpc:call/4` defaults to `infinity`) instead of `rpc:call`. Handle the failures you can act on by matching the specific reasons: `error:{erpc, timeout}`, `error:{erpc, noconnection}`, and a remote runtime error `error:{exception, Reason, Stack}`.
- **Why:** `erpc` (OTP 23+) raises exceptions with the original class instead of returning `{badrpc, _}` terms that look like normal results. After a timeout or lost connection the function may or may not have run, and a late result is dropped, so make the call idempotent or check its effect. A remote `throw` is re-raised as a `throw`, a remote `exit` as `exit:{exception, Reason}` or `exit:{signal, Reason}`; other `{erpc, _}` reasons (`badarg`, `system_limit`, `notsup`) are left to crash the caller.
- **Source:** [erpc](https://www.erlang.org/doc/apps/kernel/erpc.html) (call/5)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
release(Node) ->
    rpc:call(Node, erlang, system_info, [otp_release]).
```

GOOD:
```erlang
-spec release(node()) -> {ok, string()} | {error, timeout | noconnection | {remote, term()}}.
release(Node) ->
    try erpc:call(Node, erlang, system_info, [otp_release], 5000) of
        Release -> {ok, Release}
    catch
        error:{erpc, timeout} -> {error, timeout};
        error:{erpc, noconnection} -> {error, noconnection};
        error:{exception, Reason, _Stack} -> {error, {remote, Reason}}
    end.
```

### DST-05 Monitor remote processes and handle `noconnection`
- **Rule:** When you wait on a process on another node, monitor it and match `{'DOWN', Ref, process, Pid, Reason}`; treat `noconnection` as "unknown", not as "dead". Keep the `after` timeout as well, and use an alias (CON-11) so a late reply after the timeout is dropped. See CON-06 for monitor against link.
- **Why:** If the link to the node breaks, every monitor on that node fires with reason `noconnection`, while the remote process may still be running and may even have handled the request. A caller that only has a timeout cannot tell a lost node from a slow reply. With `noproc` the process did not exist when the monitor was set.
- **Source:** [erlang:monitor/2](https://www.erlang.org/doc/apps/erts/erlang.html#monitor/2) (Info)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
ask(Pid, Req) ->
    Pid ! {request, self(), Req},
    receive {reply, R} -> {ok, R}
    after 5000 -> {error, timeout}
    end.
```

GOOD:
```erlang
-spec ask(pid(), term()) -> {ok, term()} | {error, term()}.
ask(Pid, Req) ->
    %% Ref is also an alias: the server replies with `Ref ! {reply, Ref, R}`
    Ref = erlang:monitor(process, Pid, [{alias, reply_demonitor}]),
    Pid ! {request, Ref, Req},
    receive
        {reply, Ref, Reply} -> {ok, Reply};
        %% Reason is noproc, noconnection, or the process's exit reason
        {'DOWN', Ref, process, Pid, Reason} -> {error, Reason}
    after 5000 -> erlang:demonitor(Ref, [flush]), {error, timeout}
    end.
```

### DST-06 Use `global` sparingly; prefer `pg` for groups
- **Rule:** Reserve `global:register_name/2,3` for the few names that must be unique in the whole cluster, and register them rarely. For sets of processes, subscribers or workers on many nodes use `pg` (OTP-17) and prefer `pg:get_local_members/2` when a local one will do. Do not register one global name per session or request (OTP-20 covers local names).
- **Why:** A `global` registration is synchronous across all connected nodes and takes a cluster-wide lock, and the name tables are re-synchronised whenever nodes join or a partition heals. Name clashes after a heal are settled by a resolve function; the default `random_exit_name/3` keeps one pid and kills the other, so pass an external `fun Module:Function/3` to `register_name/3` if that is wrong for you. `pg` is local-first with eventual consistency, so it scales better and never takes a cluster lock.
- **Source:** [global](https://www.erlang.org/doc/apps/kernel/global.html) (register_name/3)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
start_session(Id) ->
    {ok, Pid} = session:start_link(Id),
    yes = global:register_name({session, Id}, Pid),
    {ok, Pid}.
```

GOOD:
```erlang
%% The pg scope my_scope must be started in the supervision tree (OTP-17).
-spec join(term()) -> ok.
join(Topic) -> pg:join(my_scope, Topic, self()).

-spec pick(term()) -> {ok, pid()} | {error, no_members}.
pick(Topic) ->
    case pg:get_local_members(my_scope, Topic) of
        [Pid | _] -> {ok, Pid};
        [] -> {error, no_members}
    end.
```

### DST-07 Design for netsplits
- **Rule:** Assume a node can become unreachable while still running. React to `nodedown`, keep operations on shared state idempotent, and decide how each side reconciles when `nodeup` returns (merge by a deterministic rule, or let one side win). Leave `prevent_overlapping_partitions` at its default of `true`.
- **Why:** Distributed Erlang gives you connections and notifications, not consensus, so after a split both sides may have accepted writes. Since OTP 25, `global` disconnects nodes that report lost connections so that fully connected partitions form instead of overlapping ones; the docs strongly advise against disabling it, and it must be set the same on all nodes.
- **Source:** [global](https://www.erlang.org/doc/apps/kernel/global.html) (prevent_overlapping_partitions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% A write is applied locally and the other side is never reconciled.
handle_cast({put, K, V}, #{data := Data} = State) ->
    {noreply, State#{data := Data#{K => V}}}.
```

GOOD:
```erlang
%% Values are {Version, Value}; after a heal both sides send their entries
%% and keep the larger tuple per key, so they converge on the same result.
%% One small cast per key (DST-08); a cast to a name not yet registered is dropped.
handle_info({nodeup, Node}, #{data := Mine} = State) ->
    maps:foreach(fun(K, V) ->
                     ok = erpc:cast(Node, gen_server, cast, [?MODULE, {merge, K, V}])
                 end, Mine),
    {noreply, State}.

handle_cast({merge, K, V}, #{data := Mine} = State) ->
    Merged = maps:update_with(K, fun(Old) -> max(Old, V) end, V, Mine),
    {noreply, State#{data := Merged}}.
```

### DST-08 Keep distributed messages small
- **Rule:** Do not send large terms between nodes in one message. Send a key or a small descriptor, send bounded chunks, or let the receiver fetch what it needs. Do not raise `+zdbbl` or set `process_flag(async_dist, true)` to hide the problem. For the local copying cost see EFF-16.
- **Why:** Two nodes share one connection, so a big message occupies the link and delays the other messages between them. When the outgoing buffer reaches the busy limit (`+zdbbl`, 1024 KB by default) a sender blocks until it drains. With `async_dist` enabled sends never block and the runtime enforces no flow control, so you would have to provide it yourself.
- **Source:** [erl: +zdbbl](https://www.erlang.org/doc/apps/erts/erl_cmd.html) (+zdbbl)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% one message of the whole file, perhaps hundreds of MB
send_file(Pid, Path) ->
    {ok, Bin} = file:read_file(Path),
    Pid ! {file, Path, Bin}.
```

GOOD:
```erlang
%% bounded chunks, so other traffic on the link is not held up for long
-spec push(pid(), binary()) -> ok.
push(Pid, Data) -> push(65536, Pid, Data).

push(Size, Pid, Data) when byte_size(Data) > Size ->
    <<Chunk:Size/binary, Rest/binary>> = Data,
    Pid ! {chunk, Chunk},
    push(Size, Pid, Rest);
push(_Size, Pid, Last) ->
    Pid ! {last_chunk, Last},
    ok.
```

### DST-09 Do not send local funs between nodes with different code
- **Rule:** Between nodes, pass `{Module, Function, Args}` or an external fun (`fun Module:Function/Arity`) and make sure the module is exported and loaded on the target. Do not send a `fun (...) -> ... end` unless every node runs exactly the same build of the defining module.
- **Why:** A local fun is tied to the version of the module that created it. On a node whose version of that module differs, calling it fails: through `erpc` the caller gets `error:{exception, {badfun, Fun}, Stack}` (a bad fun, not an `undef`; this is what current OTP raises, not a documented contract). During a rolling upgrade this breaks exactly when nodes disagree. An external fun is resolved by name on the receiver, so it calls whatever version is loaded there.
- **Source:** [Reference Manual: Expressions](https://www.erlang.org/doc/system/expressions.html) (Fun Expressions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
bump(Node, Counts) ->
    erpc:call(Node, lists, map, [fun(N) -> N + 1 end, Counts], 5000).
```

GOOD:
```erlang
-export([incr/1]).

bump(Node, Counts) ->
    erpc:call(Node, lists, map, [fun ?MODULE:incr/1, Counts], 5000).

incr(N) -> N + 1.
```

### DST-10 Test node failures with `peer`
- **Rule:** Test distribution code against real nodes started with `peer:start_link/1` (OTP 25+), kill them with `erlang:halt/0`, and assert on `nodedown`, `noconnection` or your reconnect path. Stop the node with `peer:stop/1` at the end. Do not use `slave` or `ct_slave`.
- **Why:** Mocks cannot show how code behaves when a connection breaks. `peer` starts a clean node from the test, returns its name, and cleans it up; `slave` is deprecated. The test node must itself be distributed (started with `-sname`/`-name`, or via `net_kernel:start/2`), and `peer_down => continue` keeps the control process alive after the node is killed (the default `stop` makes it exit normally), so the final `peer:stop/1` still has a process to talk to instead of failing with `noproc`.
- **Source:** [peer](https://www.erlang.org/doc/apps/stdlib/peer.html) (start_link/1, stop/1)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
%% only simulates the failure message; the real code path is never run
nodedown_test() ->
    self() ! {nodedown, 'fake@host'},
    ?assertEqual(ok, my_cluster:handle_down('fake@host')).
```

GOOD:
```erlang
-spec nodedown_after_halt() -> {nodedown, node()} | timeout.
nodedown_after_halt() ->
    {ok, Peer, Node} = peer:start_link(#{name => peer:random_name(),
                                         peer_down => continue}),
    true = monitor_node(Node, true),
    _ = erpc:cast(Node, erlang, halt, []),
    Result = receive {nodedown, Node} -> {nodedown, Node}
             after 10000 -> timeout
             end,
    ok = peer:stop(Peer),
    Result.
```
