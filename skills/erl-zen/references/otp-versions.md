# OTP versions

Covers how to find the OTP version a project targets, and the first OTP release that has each feature the other references recommend, so you do not write syntax or call modules the project cannot run.
Read it at the start of a task and whenever you are about to use a feature listed here.
Project conventions override these rules.

Each entry's `Min OTP` is the first release with the feature; for features older than OTP 25 it is 25, the lowest release this skill supports, and the rule names the real first release. Gate by the lowest OTP the project supports, not by the one installed on the machine.

### VER-01 Detect the OTP version in this order
- **Rule:** Take the target version from the first of these that exists: `minimum_otp_vsn` in `rebar.config`; `.tool-versions` (asdf, line `erlang <version>`); `.erlang-version`; the OTP versions in the CI configuration (use the lowest of a matrix). If none exists, ask the shell: `erl -noshell -eval 'io:format("~s",[erlang:system_info(otp_release)]),halt().'`. Then gate every feature below against it.
- **Why:** The installed OTP is what ran on one machine, not what production and CI run. `minimum_otp_vsn` makes rebar3 refuse to build on an older release, so it is the strongest statement of the floor. The shell answer is only the fallback and may be newer than the real target.
- **Source:** [rebar3 configuration](https://rebar3.org/docs/configuration/configuration/) (minimum_otp_vsn)
- **Min OTP:** 25

Example:
```bash
grep -E 'minimum_otp_vsn' rebar.config
cat .tool-versions .erlang-version 2>/dev/null
erl -noshell -eval 'io:format("~s",[erlang:system_info(otp_release)]),halt().'
```

### VER-02 `maybe`: OTP 25 with feature and runtime flag, OTP 26 feature only, OTP 27 default
- **Rule:** Use `maybe ... ?= ... end` freely on OTP 27 and later. On OTP 25 and 26 use it only if the repo already enables `maybe_expr`; never turn it on yourself there. On OTP 25 the feature also has to be enabled in the runtime (`erl -enable-feature maybe_expr`) to load such a module; OTP 26 removed that need. Below OTP 25 do not use it.
- **Why:** Before OTP 27 the compiler rejects `maybe` unless the module has `-feature(maybe_expr, enable).` (or an `erlc` flag). On 25 a module compiled that way also fails to load without the runtime flag. In the shell the runtime flag is still needed on later releases.
- **Source:** [Features](https://www.erlang.org/doc/system/features.html) (Features, maybe_expr)
- **Min OTP:** 25

Example:
```text
%% OTP 25 and 26 only, when the repo already does this:
-feature(maybe_expr, enable).
%% OTP 25 also starts the node with: erl -enable-feature maybe_expr
%% OTP 27 and later: nothing needed
```

### VER-03 Map comprehensions need OTP 26
- **Rule:** Use `#{K => V || K := V0 <- Map}` (and `#{K => V || X <- List}`) only when the project's floor is OTP 26 or later. Below that, build the map with `maps:from_list/1` over a list comprehension, or with `maps:map/2` or `maps:filter/2`.
- **Why:** Earlier releases fail to compile the `=> ... ||` form. The `maps` functions give the same result on every supported release.
- **Source:** [Expressions](https://www.erlang.org/doc/system/expressions.html) (Map Comprehensions)
- **Min OTP:** 26

Example:
```erlang
double_26(M) -> #{K => V * 2 || K := V <- M}.
double_25(M) -> maps:map(fun(_K, V) -> V * 2 end, M).
```

### VER-04 `-moduledoc` and `-doc` attributes need OTP 27
- **Rule:** Write documentation with `-moduledoc` and `-doc` attributes only when the floor is OTP 27 or later and the repo already documents that way. Otherwise keep the repo's existing `%% @doc` EDoc comments. Do not convert existing documentation.
- **Why:** The attributes were added in OTP 27 and older compilers reject them. Mixing two documentation styles in one repo makes both harder to maintain.
- **Source:** [Documentation](https://www.erlang.org/doc/system/documentation.html) (Documentation attributes)
- **Min OTP:** 27

Example:
```erlang
-moduledoc "Price calculations.".

-doc "Sum of the line prices.".
-spec total([non_neg_integer()]) -> non_neg_integer().
total(Prices) -> lists:sum(Prices).
```

### VER-05 Sigils (`~"..."`, `~s`, `~b`, `~S`, `~B`) need OTP 27
- **Rule:** Use sigils only when the floor is OTP 27 or later. `~"text"` is a UTF-8 binary, `~s` a string, and the capital letters (`~S`, `~B`) take the content verbatim, with no escapes. Below OTP 27 write `<<"text"/utf8>>` or `"text"`.
- **Why:** The syntax does not exist in older releases, so the module fails to compile.
- **Source:** [Data Types](https://www.erlang.org/doc/system/data_types.html) (Sigils)
- **Min OTP:** 27

Example:
```erlang
pattern_27() -> ~B"\d+".
pattern_25() -> <<"\\d+">>.
```

### VER-06 Triple-quoted strings need OTP 27
- **Rule:** Use `"""` strings for multi-line text (SQL, templates, test input) only when the floor is OTP 27 or later. The text between the quotes is verbatim, and the whitespace before the closing `"""` is removed from every line. Below OTP 27 use a normal string or a binary built from lines.
- **Why:** Older compilers cannot parse the syntax. The indentation rule means every content line must be indented at least as much as the closing delimiter, otherwise it is a syntax error.
- **Source:** [Data Types](https://www.erlang.org/doc/system/data_types.html) (Triple-Quoted Strings)
- **Min OTP:** 27

Example:
```erlang
query() ->
    """
    SELECT id
      FROM orders
     WHERE status = 'open'
    """.
```

### VER-07 The `json` module needs OTP 27
- **Rule:** Use `json:encode/1` and `json:decode/1` only when the floor is OTP 27 or later and the repo has no JSON library. If the repo already uses one (`jsx`, `jiffy`, `thoas`, ...), keep using it. Do not add a library, and do not switch libraries, as part of another task.
- **Why:** `json` was added to stdlib in OTP 27, so it is not available on older releases. Two JSON libraries in one repo have different data shapes (for example keys as binaries or atoms), which leads to bugs at the boundaries.
- **Source:** [json](https://www.erlang.org/doc/apps/stdlib/json.html) (encode/1, decode/1)
- **Min OTP:** 27

Example:
```erlang
roundtrip(Term) -> json:decode(iolist_to_binary(json:encode(Term))).
```

### VER-08 `tprof` needs OTP 27 (experimental there)
- **Rule:** Profile with `tprof` only on OTP 27 or later; its documentation calls it experimental in 27.0. On older releases use `eprof` or `fprof` (EFF-21).
- **Why:** The module does not exist before OTP 27. Being experimental means its interface may still change in later releases.
- **Source:** [tprof](https://www.erlang.org/doc/apps/tools/tprof.html) (tprof)
- **Min OTP:** 27

Example:
```erlang
profile(Fun) -> tprof:profile(Fun, #{type => call_time}).
```

### VER-09 `peer` needs OTP 25
- **Rule:** Start test nodes with `peer:start_link/1` (OTP 25 and later). Do not use `slave` or `ct_slave`. See DST-10 for a test that kills a peer.
- **Why:** `peer` is the supported replacement and exists from OTP 25, which is this skill's floor. `slave` is deprecated. The origin node must itself be distributed (`-sname`/`-name`, or `net_kernel:start/2`), otherwise `peer:start_link/1` fails with `not_alive`; DST-10 shows a complete test.
- **Source:** [peer](https://www.erlang.org/doc/apps/stdlib/peer.html) (start_link/1)
- **Min OTP:** 25

Example:
```erlang
with_peer(Fun) ->
    {ok, Peer, Node} = peer:start_link(#{name => peer:random_name()}),
    try Fun(Node) after peer:stop(Peer) end.
```

### VER-10 `erpc` is available since OTP 23
- **Rule:** Use `erpc:call/5` and `erpc:cast/4` instead of `rpc` for new code; every release this skill supports has them. See DST-04 for the timeout and error handling.
- **Why:** `erpc` raises real errors instead of returning `{badrpc, _}` terms, which are easy to mix up with normal results. The target node must run OTP 23 or later; a map as the timeout argument of `call` and `multicall` needs OTP 28.
- **Source:** [erpc](https://www.erlang.org/doc/apps/kernel/erpc.html) (call/5, cast/4)
- **Min OTP:** 25

Example:
```erlang
remote_time(Node) -> erpc:call(Node, erlang, system_time, [second], 5000).
```

### VER-11 `pg` is available since OTP 23
- **Rule:** Use `pg` for process groups; it exists on every release this skill supports. See OTP-17 for the usage. Do not use `pg2`.
- **Why:** `pg` was added in OTP 23 as the replacement for `pg2`, which has been removed.
- **Source:** [pg](https://www.erlang.org/doc/apps/kernel/pg.html) (pg)
- **Min OTP:** 25

Example:
```erlang
subscribe(Scope, Group) -> pg:join(Scope, Group, self()).
```

### VER-12 Process aliases are available since OTP 24
- **Rule:** Use `alias/1` (or the `{alias, _}` option of `monitor/3`) for hand-written request and reply protocols, so a reply that comes in after a timeout is dropped before it reaches the mailbox. Prefer `gen_server:call/3` or `send_request` when you talk to a `gen_server` (CON-02).
- **Why:** An alias is a reference that works as a receiver address. After `unalias/1`, or with the `reply` option once a reply was received, messages sent to it are dropped, so a late reply cannot pile up in the mailbox. A reply can still arrive just before `unalias/1` runs, so flush it with a zero-timeout `receive` as in the example.
- **Source:** [erlang:alias/1](https://www.erlang.org/doc/apps/erts/erlang.html#alias/1) (alias/1)
- **Min OTP:** 25

Example:
```erlang
ask(Pid, Req, Timeout) ->
    Alias = alias([reply]),
    Pid ! {request, Alias, Req},
    receive {reply, Alias, Res} -> {ok, Res}
    after Timeout ->
        unalias(Alias),
        receive {reply, Alias, _Late} -> ok after 0 -> ok end,
        {error, timeout}
    end.
```

### VER-13 `gen_server:send_request` is available since OTP 23, with collections since OTP 25
- **Rule:** Use `gen_server:send_request/2` with `wait_response/2` (OTP 23) to run several calls at once. Use `send_request/4` with `reqids_new/0` and `reqids_add/3` (OTP 25) to collect many requests; `receive_response/2` is OTP 24. All are available on every release this skill supports.
- **Why:** The caller sends all requests first and then waits, so the servers work in parallel instead of one after another. The same API exists for other behaviours such as `gen_statem`.
- **Source:** [gen_server](https://www.erlang.org/doc/apps/stdlib/gen_server.html) (send_request/2, wait_response/2)
- **Min OTP:** 25

Example:
```erlang
ask(Pid, Req) ->
    ReqId = gen_server:send_request(Pid, Req),
    case gen_server:wait_response(ReqId, 5000) of
        {reply, Reply} -> {ok, Reply};
        timeout -> {error, timeout};
        {error, {Reason, _ServerRef}} -> {error, Reason}
    end.
```

### VER-14 Strict generators and zip generators need OTP 28
- **Rule:** Use `<:-` and `<:=` (strict generators, which fail instead of skipping elements that do not match the pattern) and `&&` (zip generators) only when the floor is OTP 28 or later. Below that, a plain generator `<-` silently skips non-matching elements; use a function with explicit clauses when a mismatch must fail.
- **Why:** The syntax was added in OTP 28 and fails to compile on older releases. With `<-`, an element that does not match the pattern is dropped, which hides bad data.
- **Source:** [Expressions](https://www.erlang.org/doc/system/expressions.html) (Strict generators, Zip generators)
- **Min OTP:** 28

Example:
```erlang
%% nocompile
pairs(Ps, Qs) -> [{P, Q} || P <:- Ps && Q <:- Qs].
ok_values(Rs) -> [V || {ok, V} <:- Rs].    % crashes on {error, _}
```

### VER-15 `is_integer/3` range guard needs OTP 29
- **Rule:** Write `is_integer(X, Low, High)` for an integer range check in a guard only when the floor is OTP 29 or later. Below that, write `is_integer(X), X >= Low, X =< High`.
- **Why:** The guard BIF was added in OTP 29.0; older compilers treat it as a call to an undefined local function and reject it in guards. It returns `false` for a non-integer `X`, but raises `badarg` if a bound is not an integer.
- **Source:** [erlang:is_integer/3](https://www.erlang.org/doc/apps/erts/erlang.html#is_integer/3) (is_integer/3)
- **Min OTP:** 29

Example:
```erlang
%% nocompile
port_29(P) when is_integer(P, 1, 65535) -> {ok, P}.
port_25(P) when is_integer(P), P >= 1, P =< 65535 -> {ok, P}.
```

### VER-16 Multi-valued comprehensions need OTP 29
- **Rule:** Emit several elements per iteration with `[A, B || X <- L]` only when the floor is OTP 29 or later. Below that, return a list per element and flatten one level with `lists:append/1`, or use `lists:flatmap/2`.
- **Why:** Multi-valued comprehensions (EEP 78) were added in OTP 29.0, and older compilers fail to parse a comma before `||`. `lists:flatmap/2` gives the same result on every supported release.
- **Source:** [Erlang/OTP 29.0](https://www.erlang.org/news/188) (New language features); [List Comprehensions](https://www.erlang.org/doc/system/list_comprehensions.html) (Simple Examples)
- **Min OTP:** 29

Example:
```erlang
%% nocompile
signs_29(L) -> [-I, I || I <- L].
signs_25(L) -> lists:flatmap(fun(I) -> [-I, I] end, L).
```

### VER-17 `erlang:exit_signal/2,3` needs OTP 29
- **Rule:** To send an exit signal to another process (for example `kill` in a test or a timeout path), write `exit_signal(Pid, Reason)` only when the floor is OTP 29 or later. Below that, keep `exit(Pid, Reason)`. Do not rewrite existing `exit/2` calls outside the task. `exit/1`, which raises an exception in the calling process, is unchanged.
- **Why:** `exit_signal/2,3` were added in OTP 29.0, and older compilers reject the unqualified call as an undefined function. The OTP 29 docs list `exit/2,3` as deprecated old forms that keep a quirk (a process sending `normal` to itself exits), and the release notes plan a compiler deprecation warning for them in OTP 30.
- **Source:** [erlang:exit_signal/2](https://www.erlang.org/doc/apps/erts/erlang.html#exit_signal/2) (exit_signal/2, Deprecated functions); [OTP 29.0 README](https://erlang.org/download/otp_src_29.0.readme) (OTP-20069)
- **Min OTP:** 29

Example:
```erlang
%% nocompile
stop_29(Pid) -> exit_signal(Pid, kill).
stop_25(Pid) -> exit(Pid, kill).
```
