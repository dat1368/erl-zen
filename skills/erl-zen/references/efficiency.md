# Efficiency

Covers runtime cost of everyday Erlang: recursion, lists, binaries, maps, calls, ETS and Mnesia, process memory, NIFs, atoms, system limits and profiling.
Read it while writing hot paths, data-heavy code, or when reviewing a change for performance.
Project conventions override these rules.

### EFF-01 Myth: body recursion is slow, tail recursion is fast
- **Rule:** When a function builds a list, write it as a clear body-recursive function, a comprehension or `lists:map/2`; do not rewrite it into accumulate-and-reverse for speed. When a function does not build a list (sum, count, server loop), make it tail-recursive.
- **Why:** In current OTP a body-recursive list builder and a tail-recursive one that reverses at the end perform about the same. A non-building body-recursive function still uses stack proportional to the list length.
- **When this matters:** Reviewing "optimizations" that turn readable list code into accumulators, and checking long-running loops that must run in constant space.
- **Source:** [Efficiency Guide: List Handling](https://www.erlang.org/doc/system/listhandling.html) (Recursive List Functions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
sum([H | T]) -> H + sum(T);
sum([]) -> 0.
```

GOOD:
```erlang
sum(L) -> sum(L, 0).

sum([H | T], Acc) -> sum(T, Acc + H);
sum([], Acc) -> Acc.

add_42([H | T]) -> [H + 42 | add_42(T)];
add_42([]) -> [].
```

### EFF-02 Myth: `++` is fine with a short left operand
- **Rule:** Use `++` only with a short left operand, such as `[X] ++ Acc` or a fixed prefix. Never put a result that grows with the input on its left side.
- **Why:** `++` copies only its left operand. A short left side costs a constant, while a growing left side makes the loop quadratic.
- **When this matters:** Recursive or looping code that joins lists, and reviews that flag every `++` on sight.
- **Source:** [Efficiency Guide: Common Caveats](https://www.erlang.org/doc/system/commoncaveats.html) (Operator `++`)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
rev([H | T]) -> rev(T) ++ [H];
rev([]) -> [].
```

GOOD:
```erlang
rev(L) -> rev(L, []).

rev([H | T], Acc) -> rev(T, [H] ++ Acc);
rev([], Acc) -> Acc.
```

### EFF-03 Build binaries by appending in a loop, or as iolists
- **Rule:** Grow a binary with `<<Acc/binary, New/binary>>`, with the accumulator first, or collect parts in an iolist and convert once at the end. Do not prepend the accumulator to new data in a loop.
- **Why:** The runtime optimizes appends to the most recent result and grows it in place. Prepending, or reusing an old accumulator after sending it or storing it in ETS, copies the whole binary.
- **When this matters:** Encoders, serializers and any loop that assembles a large binary from pieces.
- **Source:** [Efficiency Guide: Constructing and Matching Binaries](https://www.erlang.org/doc/system/binaryhandling.html) (Constructing Binaries)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
join([], Acc) -> Acc;
join([P | T], Acc) -> join(T, <<P/binary, Acc/binary>>).
```

GOOD:
```erlang
join(Parts) -> join(Parts, <<>>).

join([], Acc) -> Acc;
join([P | T], Acc) -> join(T, <<Acc/binary, P/binary>>).

join_io(Parts) -> iolist_to_binary(Parts).
```

### EFF-04 Match binaries in function heads and keep the match context
- **Rule:** Walk a binary with `<<H, T/binary>>` patterns in function heads and recurse on `T`. Do not slice it with `binary:part/3` or `split_binary/2` at each step.
- **Why:** Recursive head matching reuses a single match context and creates no sub binary per step. Run `erlc +bin_opt_info` temporarily to see where the compiler could not do this.
- **When this matters:** Parsers, tokenizers and protocol decoders that scan a binary byte by byte.
- **Source:** [Efficiency Guide: Constructing and Matching Binaries](https://www.erlang.org/doc/system/binaryhandling.html) (Matching Binaries)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
count(<<>>, N) -> N;
count(Bin, N) ->
    Rest = binary:part(Bin, 1, byte_size(Bin) - 1),
    count(Rest, N + 1).
```

GOOD:
```erlang
count(<<>>, N) -> N;
count(<<_, Rest/binary>>, N) -> count(Rest, N + 1).
```

### EFF-05 Avoid needless binary-to-list conversions
- **Rule:** Process a binary by matching on it. Do not turn it into a list with `binary_to_list/1` just to iterate and then convert back.
- **Why:** The list needs a cell for each byte, while binary matching walks the original data through one match context.
- **When this matters:** Parsing or checksumming payloads and file contents, especially large ones.
- **Source:** [Efficiency Guide: Constructing and Matching Binaries](https://www.erlang.org/doc/system/binaryhandling.html) (Matching Binaries)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
checksum(Bin) ->
    lists:foldl(fun(B, Acc) -> (Acc + B) rem 65521 end, 1, binary_to_list(Bin)).
```

GOOD:
```erlang
checksum(Bin) -> checksum(Bin, 1).

checksum(<<B, Rest/binary>>, Acc) -> checksum(Rest, (Acc + B) rem 65521);
checksum(<<>>, Acc) -> Acc.
```

### EFF-06 Send and write iolists; do not flatten them first
- **Rule:** Pass a nested list of binaries and bytes (iodata) straight to `gen_tcp:send/2`, `file:write/2` or a port. Do not call `lists:flatten/1` or `iolist_to_binary/1` first.
- **Why:** Ports and these functions accept deep lists directly, so flattening or joining only adds a full copy.
- **When this matters:** HTTP and protocol framing, logging and file output built from several parts.
- **Source:** [Efficiency Guide: List Handling](https://www.erlang.org/doc/system/listhandling.html) (Deep and Flat Lists)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
send(Sock, Header, Body) ->
    gen_tcp:send(Sock, iolist_to_binary(lists:flatten([Header, Body]))).
```

GOOD:
```erlang
send(Sock, Header, Body) ->
    gen_tcp:send(Sock, [Header, Body]).
```

### EFF-07 Maps: build in one expression, update with `:=`, keep records-like maps at 32 keys or fewer
- **Rule:** Create a map with all its keys in one map-syntax expression, update existing keys with `:=` in one expression, and match several keys in one pattern. Keep maps used like records at 32 keys or fewer.
- **Why:** Up to 32 keys a map is a compact flat map whose key tuple can be shared, and map syntax with known keys updates and matches in one step. Above 32 keys the map uses a tree and needs more memory.
- **When this matters:** Maps used as records or messages that are created and updated in large numbers.
- **Source:** [Efficiency Guide: Maps](https://www.erlang.org/doc/system/maps.html) (Using Maps as an Alternative to Records)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
move(P, X, Y) ->
    P1 = maps:put(x, X, P),
    maps:put(y, Y, P1).
```

GOOD:
```erlang
new() -> #{x => 0, y => 0, name => <<>>}.

move(P, X, Y) -> P#{x := X, y := Y}.

label(#{name := Name, x := X, y := Y}) -> {Name, X, Y}.
```

### EFF-08 Accumulate and reverse; never `Acc ++ [X]`
- **Rule:** Build a list by prepending with `[X | Acc]` and call `lists:reverse/1` once at the end. Do not append each element with `Acc ++ [X]`.
- **Why:** Each `Acc ++ [X]` copies the whole accumulator, so the loop does quadratic work.
- **When this matters:** Any hand-written loop that collects a result list.
- **Source:** [Efficiency Guide: List Handling](https://www.erlang.org/doc/system/listhandling.html) (Creating a List)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
evens(L) -> evens(L, []).

evens([], Acc) -> Acc;
evens([H | T], Acc) when H rem 2 =:= 0 -> evens(T, Acc ++ [H]);
evens([_ | T], Acc) -> evens(T, Acc).
```

GOOD:
```erlang
evens(L) -> evens(L, []).

evens([], Acc) -> lists:reverse(Acc);
evens([H | T], Acc) when H rem 2 =:= 0 -> evens(T, [H | Acc]);
evens([_ | T], Acc) -> evens(T, Acc).
```

### EFF-09 Avoid `lists:flatten/1`
- **Rule:** Do not call `lists:flatten/1` to join a list of lists; use `lists:append/1`. Do not flatten before handing data to a port or to `list_to_binary/1`; build a deep list instead, such as `[String, 0]` for a terminated string.
- **Why:** `lists:flatten/1` builds a whole new list and costs more than `++`. Ports and the list-to-binary BIFs accept deep lists as they are.
- **When this matters:** Code that assembles text or output from nested parts.
- **Source:** [Efficiency Guide: List Handling](https://www.erlang.org/doc/system/listhandling.html) (Deep and Flat Lists)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
join_all(Groups) -> lists:flatten(Groups).

terminate(Str) -> Str ++ [0].
```

GOOD:
```erlang
join_all(Groups) -> lists:append(Groups).

terminate(Str) -> [Str, 0].
```

### EFF-10 Use one list comprehension instead of chained `lists` calls
- **Rule:** To filter and transform in one pass, write a list comprehension rather than `lists:map/2` over `lists:filter/2`. Use `lists:foreach/2` when only the side effects matter.
- **Why:** A comprehension compiles to a single local recursive function and builds no intermediate list. The compiler also skips building the result when it is clearly unused.
- **When this matters:** Code that chains several `lists` calls over large lists.
- **Source:** [Efficiency Guide: List Handling](https://www.erlang.org/doc/system/listhandling.html) (List Comprehensions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
doubled(L) ->
    lists:map(fun(X) -> X * 2 end, lists:filter(fun(X) -> X > 0 end, L)).
```

GOOD:
```erlang
doubled(L) -> [X * 2 || X <- L, X > 0].
```

### EFF-11 `length/1` is O(n)
- **Rule:** Do not call `length/1` on a list just to compare against a small number or zero. Match the shape instead, as in `[_, _, _ | _]` or `[]`, and keep a separate count if you need one often.
- **Why:** `length/1` walks the whole list, unlike `tuple_size/1` and `byte_size/1`. A pattern stops at the first few cells, but accepts improper lists, which `length/1` rejects.
- **When this matters:** Guards and loop conditions on lists that can be long.
- **Source:** [Efficiency Guide: Common Caveats](https://www.erlang.org/doc/system/commoncaveats.html) (length/1)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
pick(L) when length(L) >= 3 -> hd(L);
pick(_) -> none.
```

GOOD:
```erlang
pick([First, _, _ | _]) -> First;
pick(_) -> none.
```

### EFF-12 Call functions directly; avoid `apply/3` with a variable argument list
- **Rule:** Call local and remote functions directly, or through a fun created once, in hot paths. Do not use `apply/3` with an argument list whose length is unknown at compile time. Do not reorder function clauses to speed them up.
- **Why:** A fun call is only slightly slower than a direct call, while `apply/3` with an unknown-length argument list is the slowest kind. The compiler already optimizes pattern matching in clauses.
- **When this matters:** Dispatch loops, callbacks and anything called per message or per element.
- **Source:** [Efficiency Guide: Functions](https://www.erlang.org/doc/system/eff_guide_functions.html) (Function Calls)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
run_all(Mod, Fun, Items) ->
    [apply(Mod, Fun, Args) || Args <- Items].
```

GOOD:
```erlang
run_all(Mod, Fun, Items) ->
    F = fun Mod:Fun/1,
    [F(Item) || Item <- Items].
```

### EFF-13 ETS: use `select` with a match spec, not `tab2list` and a filter
- **Rule:** Fetch a subset of an ETS table with `ets:select/2` and a match specification, or with `ets:lookup/2` when the key is known. Do not call `ets:tab2list/1` and filter in Erlang.
- **Why:** `ets:tab2list/1` copies every object into the calling process before you discard most of them. `select` returns only the matches.
- **When this matters:** Large or frequently scanned tables, especially under concurrent access.
- **Source:** [Efficiency Guide: Tables and Databases](https://www.erlang.org/doc/system/tablesdatabases.html) (tab2list)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
older_than(Tab, Min) ->
    [Name || {Name, Age} <- ets:tab2list(Tab), Age > Min].
```

GOOD:
```erlang
older_than(Tab, Min) ->
    ets:select(Tab, [{{'$1', '$2'}, [{'>', '$2', Min}], ['$1']}]).
```

### EFF-14 ETS: set `read_concurrency` and `write_concurrency` for shared tables
- **Rule:** For a table shared by many processes, set `{read_concurrency, true}` when reads far outnumber writes, and `{write_concurrency, auto}` when many processes write. Leave both off for tables used by one process or with a few interleaved reads and writes.
- **Why:** The defaults lock the whole table for every write. `read_concurrency` makes reads cheaper but switching between reads and writes costlier, and `auto` adapts to actual contention.
- **When this matters:** Caches, registries and counters used from many processes.
- **Source:** [ets:new/2 options](https://www.erlang.org/doc/apps/stdlib/ets.html#new/2) (write_concurrency, read_concurrency)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
new_cache() ->
    ets:new(cache, [set, public, named_table]).
```

GOOD:
```erlang
new_cache() ->
    ets:new(cache, [set, public, named_table,
                    {read_concurrency, true},
                    {write_concurrency, auto}]).
```

### EFF-15 Mnesia: add indexes; use dirty operations only when consistency allows
- **Rule:** For lookups on a non-key field, add an index with `mnesia:add_table_index/2` and use `mnesia:index_read/3`. Use `mnesia:dirty_*` calls only when you accept giving up transaction isolation, for example for a single-writer table.
- **Why:** Matching on a non-key field scans the table, while an index trades memory for direct access. Dirty operations skip transaction locking and give no consistency guarantee under parallel updates.
- **When this matters:** Mnesia tables queried by a field other than the key, and latency-sensitive reads.
- **Source:** [Efficiency Guide: Tables and Databases](https://www.erlang.org/doc/system/tablesdatabases.html) (Secondary Index)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-record(person, {id, name, age}).

by_age(Age) ->
    mnesia:transaction(fun() -> mnesia:match_object(#person{age = Age, _ = '_'}) end).
```

GOOD:
```erlang
-record(person, {id, name, age}).

init() -> {atomic, ok} = mnesia:add_table_index(person, age).

by_age(Age) ->
    mnesia:transaction(fun() -> mnesia:index_read(person, Age, #person.age) end).
```

### EFF-16 Message passing copies terms: send keys or references, not large terms
- **Rule:** Send or capture only the data the receiver needs. Pull the needed fields out of a record or map before `spawn/1` or before building a fun that will be sent; for bulk data, send a key and let the receiver read it from ETS.
- **Why:** Messages, spawn arguments and the environment of a fun are copied, except literals and large binaries on the same node. A fun that mentions `State#state.info` copies the whole `State`, and copying can lose shared subterms and grow the term.
- **When this matters:** Spawning from a `gen_server` that has big state, and sending large terms between hot processes.
- **Source:** [Efficiency Guide: Common Caveats](https://www.erlang.org/doc/system/commoncaveats.html) (Accidental Copying and Loss of Sharing)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-record(state, {info, data}).

report(State) ->
    spawn(fun() -> io:format("~p~n", [State#state.info]) end).
```

GOOD:
```erlang
-record(state, {info, data}).

report(State) ->
    Info = State#state.info,
    spawn(fun() -> io:format("~p~n", [Info]) end).
```

### EFF-17 Keep process state small; hibernate processes that go idle
- **Rule:** Keep long-lived process state lean and move bulk data to ETS or `persistent_term`. Make a process that is idle for long stretches after a burst return `hibernate` (or call `proc_lib:hibernate/3`).
- **Why:** Hibernation garbage-collects the process and shrinks its heap to the live data, and the process wakes on the next message. Do not hibernate busy processes, since each wake-up costs another collection.
- **When this matters:** Many mostly idle processes, such as sessions or connection handlers, that once held large temporary data.
- **Source:** [erlang:hibernate/3](https://www.erlang.org/doc/apps/erts/erlang.html#hibernate/3) (hibernate)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle_info(flush, #{buffer := Buf} = State) ->
    ok = send_all(Buf),
    {noreply, State#{buffer := []}}.

send_all(_Buf) -> ok.
```

GOOD:
```erlang
handle_info(flush, #{buffer := Buf} = State) ->
    ok = send_all(Buf),
    {noreply, State#{buffer := []}, hibernate}.

send_all(_Buf) -> ok.
```

### EFF-18 NIFs: work longer than 1 ms must use a dirty scheduler or be chunked
- **Rule:** Keep each NIF call under about 1 ms. For longer jobs, split the work into bounded calls from Erlang, or declare the NIF dirty (flag set on the C side). Treat a NIF as a last resort.
- **Why:** A NIF blocks its normal scheduler for the whole call and hurts the responsiveness of the VM. Dirty schedulers and chunked calls keep the normal ones free.
- **When this matters:** Any NIF that handles large inputs or may block, including wrappers around third-party libraries.
- **Source:** [erl_nif: Long-running NIFs](https://www.erlang.org/doc/apps/erts/erl_nif.html#lengthy_work) (Long-running NIFs)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-export([crc/1]).
-nifs([crc_update/2]).

crc_update(_Crc, _Data) -> erlang:nif_error(nif_not_loaded).

crc(Big) -> crc_update(0, Big).
```

GOOD:
```erlang
-export([crc/1]).
-nifs([crc_update/2]).
-on_load(init/0).

init() -> erlang:load_nif("./crc_nif", 0).

crc_update(_Crc, _Data) -> erlang:nif_error(nif_not_loaded).

crc(Big) -> crc(Big, 0).

crc(<<Chunk:65536/binary, Rest/binary>>, Crc) -> crc(Rest, crc_update(Crc, Chunk));
crc(Last, Crc) -> crc_update(Crc, Last).
```

### EFF-19 Atoms are never collected: no `list_to_atom/1` on external input
- **Rule:** Never convert input from outside the node into an atom with `list_to_atom/1` or `binary_to_atom/1,2`. Match the allowed values explicitly, or use `list_to_existing_atom/1` or `binary_to_existing_atom/2` when the atoms are already loaded.
- **Why:** Atoms are not garbage-collected, and the node crashes when the atom table is full, which is 1,048,576 entries by default. Unchecked input turns that into a denial-of-service hole.
- **When this matters:** Parsing requests, config files, JSON keys, headers and anything a client controls.
- **Source:** [Efficiency Guide: Common Caveats](https://www.erlang.org/doc/system/commoncaveats.html) (list_to_atom/1, binary_to_atom/1,2)
- **Min OTP:** 25
- **Elvis:** `no_common_caveats_call`

BAD:
```erlang
parse_action(Str) -> list_to_atom(Str).
```

GOOD:
```erlang
parse_action("start") -> {ok, start};
parse_action("stop") -> {ok, stop};
parse_action(_Other) -> {error, unknown_action}.
```

### EFF-20 Know the system limits
- **Rule:** Do not create processes, ports or atoms from unbounded input. Bound concurrency, and compare `erlang:system_info/1` counts with their limits in health checks. Raise a limit at startup (`+P`, `+Q`, `+t`) only when the design needs it.
- **Why:** By default a node allows 1,048,576 processes and atoms and often 16,384 ports. Hitting a limit crashes the node or fails new connections.
- **When this matters:** Servers that spawn per request or connection, and nodes that create atoms or open many sockets.
- **Source:** [Efficiency Guide: System Limits](https://www.erlang.org/doc/system/system_limits.html) (Processes, Atoms, Open ports)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle_all(Requests) ->
    [spawn(fun() -> handle(R) end) || R <- Requests].

handle(_Request) -> ok.
```

GOOD:
```erlang
limits() ->
    #{processes => {erlang:system_info(process_count), erlang:system_info(process_limit)},
      ports => {erlang:system_info(port_count), erlang:system_info(port_limit)},
      atoms => {erlang:system_info(atom_count), erlang:system_info(atom_limit)}}.
```

### EFF-21 Measure first: `tprof`, `eprof`/`fprof`, `timer:tc`
- **Rule:** Profile a realistic workload before optimizing. Use `tprof` to find hot functions, `eprof` or `fprof` for time per function, and `timer:tc/1` only for comparing repeated runs of a candidate change.
- **Why:** Guesses about bottlenecks are often wrong, and tuning code that is not hot only makes it harder to read. `tprof` can measure call counts, call time or memory per call.
- **When this matters:** Before any performance change, and when reviewing a patch that claims a speedup.
- **Source:** [Efficiency Guide: Profiling](https://www.erlang.org/doc/system/profiling.html) (Never Guess About Performance Bottlenecks)
- **Min OTP:** 27
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
%% "binary matching is faster": swap the code, time one call, ship
faster(Input) ->
    {Micros, _} = timer:tc(fun() -> work(Input) end),
    Micros.
```

GOOD:
```erlang
profile_run(Inputs) ->
    tprof:profile(fun() -> lists:foreach(fun work/1, Inputs) end,
                  #{type => call_time}).

work(Input) -> Input.
```

### EFF-22 Keep text as binaries; use `string` and `unicode`
- **Rule:** Keep text as UTF-8 binaries and work on it with the `string` and `unicode` modules. Do not convert to a character list and use the obsolete Latin-1 list functions such as `string:to_upper/1`.
- **Why:** A binary stores text compactly, and the `string` functions take binaries or lists and return the same kind. They handle full Unicode and grapheme clusters; the old functions do not.
- **When this matters:** Code that handles user text, protocol fields or large documents.
- **Source:** [string module](https://www.erlang.org/doc/apps/stdlib/string.html) (string)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
shout(Bin) -> list_to_binary(string:to_upper(binary_to_list(Bin))).
```

GOOD:
```erlang
shout(Bin) -> string:uppercase(Bin).
```
