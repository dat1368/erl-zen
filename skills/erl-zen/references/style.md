# Style

Covers everyday Erlang code style: control flow, function size, specs and types, error handling, naming, records, messages and logging.
Read it while writing or reviewing any Erlang function or module.
Project conventions override these rules.

### STY-01 Keep nesting to two levels
- **Rule:** Nest `case`, `if`, `receive`, `try` and `fun` at most two deep. Move the inner part into a named function or flatten it with function heads.
- **Why:** Each extra level adds a branch the reader must keep in mind. Named helpers also give the inner logic a name and a testable entry point.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Avoid deep nesting)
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

### STY-02 Prefer function heads over `case` on an argument
- **Rule:** When a function only does a `case` on one of its arguments, match in the function heads instead. Use guards for conditions that patterns cannot express.
- **Why:** Clauses read as a table of inputs and results, and the compiler checks each head. It also saves one level of nesting.
- **Source:** [Erlang Reference Manual: Functions](https://www.erlang.org/doc/system/ref_man_functions.html) (Function Declaration Syntax)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
describe(Shape) ->
    case Shape of
        {circle, R} -> {round, R};
        {square, S} -> {angular, S};
        _ -> unknown
    end.
```

GOOD:
```erlang
describe({circle, R}) -> {round, R};
describe({square, S}) -> {angular, S};
describe(_) -> unknown.
```

### STY-03 Use `maybe` for `{ok, _}` / `{error, _}` chains
- **Rule:** Chain two or more fallible steps with `maybe` and `?=` instead of nested `case`. Do not write a `maybe` with a single `?=`; use a plain `case`.
- **Why:** A non-matching value becomes the result of the `maybe`, or goes to its `else` clauses; with `else` but no matching clause it raises `else_clause`. The error path needs no extra code.
  Version gate: OTP 25 needs `-feature(maybe_expr, enable).` plus the runtime flag, OTP 26 needs only the attribute, OTP 27+ has it on by default.
- **Source:** [EEP-49: Value-Based Error Handling Mechanisms](https://www.erlang.org/eeps/eep-0049) (Specification)
- **Min OTP:** 25
- **Elvis:** `no_single_match_maybe`

BAD:
```erlang
fetch(Req) ->
    maybe
        {ok, _User} ?= find_user(Req)
    end.

find_user(_Req) -> {ok, user}.
```

GOOD:
```erlang
place(Req) ->
    maybe
        {ok, User} ?= find_user(Req),
        {ok, Cart} ?= load_cart(User),
        {ok, {User, Cart}}
    end.

find_user(_Req) -> {ok, user}.
load_cart(_User) -> {ok, cart}.
```

### STY-04 Use `if` only for up to three guard branches
- **Rule:** Use `if` only for up to three guard branches. Do not build longer chains, especially ladders ending in a `true ->` catch-all; use function clauses with guards instead.
- **Why:** An `if` cannot match on shape, and a long chain ending in `true ->` hides the default case. Clauses with guards read better and nest less.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Avoid if expressions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% nocompile
grade(Score) ->
    if
        Score >= 90 -> a;
        Score >= 80 -> b;
        Score >= 70 -> c;
        Score >= 60 -> d;
        true -> f
    end.
```

GOOD:
```erlang
grade(Score) when Score >= 90 -> a;
grade(Score) when Score >= 80 -> b;
grade(Score) when Score >= 70 -> c;
grade(Score) when Score >= 60 -> d;
grade(_Score) -> f.
```

### STY-05 Keep functions to 30 lines
- **Rule:** Keep each function at 30 lines or fewer, not counting comments and blank lines. Split longer ones into named steps.
- **Why:** Long functions mix several jobs and are hard to read and test. The bundled Elvis config fails functions over 30 lines.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Keep functions small)
- **Min OTP:** 25
- **Elvis:** `max_function_length`

BAD:
```erlang
summary(Order) ->
    Id = maps:get(id, Order),
    Name = maps:get(name, Order),
    Email = maps:get(email, Order),
    Street = maps:get(street, Order),
    City = maps:get(city, Order),
    Zip = maps:get(zip, Order),
    Country = maps:get(country, Order),
    Items = maps:get(items, Order),
    Count = length(Items),
    Prices = [maps:get(price, I) || I <- Items],
    Total = lists:sum(Prices),
    Tax = Total * 0.2,
    Shipping = 5,
    Grand = Total + Tax + Shipping,
    Label = {Id, Name},
    Contact = {Email, Street},
    Place = {City, Zip, Country},
    Lines = [{maps:get(sku, I), maps:get(qty, I)} || I <- Items],
    Paid = maps:get(paid, Order, false),
    Status = case Paid of
        true -> paid;
        false -> open
    end,
    Note = maps:get(note, Order, none),
    Gift = maps:get(gift, Order, false),
    Flags = {Gift, Note},
    Totals = {Total, Tax, Shipping, Grand},
    Meta = {Label, Contact, Place},
    Body = {Lines, Count},
    Result = {Meta, Body, Totals},
    {Status, Flags, Result}.
```

GOOD:
```erlang
summary(Order) ->
    Items = maps:get(items, Order),
    {status(Order), totals(Items), maps:get(id, Order)}.

status(#{paid := true}) -> paid;
status(_Order) -> open.

totals(Items) ->
    Total = lists:sum([maps:get(price, I) || I <- Items]),
    {Total, Total * 0.2}.
```

### STY-06 Prefer small functions over large `case` bodies
- **Rule:** When a `case` clause body grows past a few lines, move it into a helper function named for what it does. Leave only a short call in the `case`.
- **Why:** The `case` then shows the decision, and each helper holds one outcome. Large clause bodies bury the other branches.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (More, smaller functions over case expressions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle(Key, Cache) ->
    case maps:find(Key, Cache) of
        {ok, #{expires := Exp, value := V}} ->
            Age = max(Exp - erlang:system_time(second), 0),
            Entry = #{value => V, age => Age},
            {hit, Entry};
        error ->
            Stamp = erlang:system_time(second),
            Entry = #{value => none, stamp => Stamp},
            {miss, Entry}
    end.
```

GOOD:
```erlang
handle(Key, Cache) ->
    case maps:find(Key, Cache) of
        {ok, Found} -> hit(Found);
        error -> miss()
    end.

hit(#{expires := Exp, value := V}) ->
    {hit, #{value => V, age => max(Exp - erlang:system_time(second), 0)}}.

miss() -> {miss, #{value => none, stamp => erlang:system_time(second)}}.
```

### STY-07 Put `-spec` on every exported function
- **Rule:** Write a `-spec` for every exported function, right above its definition. Add specs to important internal functions too.
- **Why:** Specs document the contract and feed Dialyzer. They also keep the exported API explicit.
- **Source:** [Erlang Reference Manual: Types and Function Specifications](https://www.erlang.org/doc/system/typespec.html) (Specifications for Functions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-export([area/2]).

area(W, H) -> W * H.
```

GOOD:
```erlang
-export([area/2]).

-spec area(number(), number()) -> number().
area(W, H) -> W * H.
```

### STY-08 Use precise types in exported specs
- **Rule:** Describe exported arguments and results with concrete types, such as `pos_integer()`, `binary()`, atom unions or named types. Use `term()` or `any()` only for data that is truly opaque to the function.
- **Why:** Broad types give Dialyzer and readers nothing to check. A precise type also documents what callers may pass.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Types in exported functions)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-export([retry/2]).

-spec retry(term(), term()) -> term().
retry(Fun, Times) -> {Fun, Times}.
```

GOOD:
```erlang
-export([retry/2]).

-spec retry(fun(() -> {ok, Value} | {error, Reason}), pos_integer()) ->
    {ok, Value} | {error, Reason}.
retry(Fun, 1) -> Fun();
retry(Fun, Times) ->
    case Fun() of
        {ok, _} = Ok -> Ok;
        {error, _} -> retry(Fun, Times - 1)
    end.
```

### STY-09 Give record fields types
- **Rule:** Declare a type for every record field, and a default when the field has a sensible one. Include `undefined` in the type of fields that start unset.
- **Why:** Typed fields let Dialyzer catch wrong values at construction and update sites. They also document the record without a separate comment.
- **Source:** [Erlang Reference Manual: Records](https://www.erlang.org/doc/system/ref_man_records.html) (Defining Records)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-record(user, {id, name, email}).
```

GOOD:
```erlang
-record(user, {
    id :: pos_integer(),
    name :: binary(),
    email :: binary() | undefined
}).
```

### STY-10 Do not use `-import`
- **Rule:** Call functions with their module prefix, such as `lists:map/2`. Do not add `-import` attributes.
- **Why:** An unqualified call hides where the function lives, so a reader cannot tell it from a local one. Imports also break when two modules define the same name.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Don't import)
- **Min OTP:** 25
- **Elvis:** `no_import`

BAD:
```erlang
-import(lists, [map/2]).

double(L) -> map(fun(X) -> X * 2 end, L).
```

GOOD:
```erlang
double(L) -> lists:map(fun(X) -> X * 2 end, L).
```

### STY-11 Do not use `export_all` outside test modules
- **Rule:** List exports explicitly with `-export`. Use `-compile(export_all)` only inside test modules.
- **Why:** `export_all` makes every helper public API and silences unused-function warnings, so dead code goes unnoticed.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Don't export_all)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-compile(export_all).

area(W, H) -> W * H.
helper(X) -> X.
```

GOOD:
```erlang
-export([area/2]).

area(W, H) -> W * H.
```

### STY-12 Do not use `catch Expr`
- **Rule:** Handle errors with `try ... catch`, naming the class and pattern you expect. Do not write `catch Expr`.
- **Why:** `catch` returns raised errors and exit reasons as ordinary values, so a failure can look like a result. The `try` form keeps the class, reason and stacktrace apart. From OTP 29 the compiler warns on every `catch Expr` (turn off with `nowarn_deprecated_catch`), so with `warnings_as_errors` it breaks the build.
- **Source:** [compile](https://www.erlang.org/doc/apps/compiler/compile.html) (nowarn_deprecated_catch); [OTP 29.0 release notes](https://github.com/erlang/otp/releases/tag/OTP-29.0) (Highlights)
- **Min OTP:** 25
- **Elvis:** `no_catch_expressions`

BAD:
```erlang
parse(Bin) ->
    case catch binary_to_integer(Bin) of
        {'EXIT', _} -> {error, bad_number};
        N -> {ok, N}
    end.
```

GOOD:
```erlang
parse(Bin) ->
    try binary_to_integer(Bin) of
        N -> {ok, N}
    catch
        error:badarg -> {error, bad_number}
    end.
```

### STY-13 Do not nest `try ... catch`
- **Rule:** Do not put a `try` inside the body or a handler of another `try`. Move the inner one into a function.
- **Why:** Nested handlers make it unclear which one catches which failure. A named function gives the inner protected call a clear name.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Avoid nested try...catches)
- **Min OTP:** 25
- **Elvis:** `no_nested_try_catch`

BAD:
```erlang
convert(Bin) ->
    try
        try {ok, binary_to_integer(Bin)}
        catch error:badarg -> {ok, binary_to_float(Bin)}
        end
    catch
        error:badarg -> {error, bad_number}
    end.
```

GOOD:
```erlang
convert(Bin) ->
    try {ok, to_number(Bin)}
    catch error:badarg -> {error, bad_number}
    end.

to_number(Bin) ->
    try binary_to_integer(Bin)
    catch error:badarg -> binary_to_float(Bin)
    end.
```

### STY-14 Use `throw` only inside one module
- **Rule:** Use `throw/1` only as a last resort to leave deep recursion early within one module, and catch it in that module's entry function. Never let a `throw` escape an exported function; return a normal value or `{error, Reason}` instead.
- **Why:** A throw that escapes into callers is an undeclared return value that specs and Dialyzer cannot describe. Keeping both ends in one module keeps the jump easy to follow.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Avoid non-local returns)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-export([find_negative/1]).

find_negative({node, L, R}) -> find_negative(L), find_negative(R);
find_negative(N) when N < 0 -> throw({found, N});
find_negative(_) -> ok.
```

GOOD:
```erlang
-export([find_negative/1]).

find_negative(Tree) ->
    try walk(Tree), none
    catch throw:{found, N} -> {ok, N}
    end.

walk({node, L, R}) -> walk(L), walk(R);
walk(N) when N < 0 -> throw({found, N});
walk(_) -> ok.
```

### STY-15 Return `{error, Reason}` for expected failures; let bugs crash
- **Rule:** Return `{error, Reason}` for failures callers should handle, such as missing input or a busy resource. Do not catch your own bugs, such as `function_clause`; let the process crash. Catching `badarg` from converting external input is fine.
- **Why:** Callers can match on expected failures in their own code. A crash on a bug keeps the fault visible and lets the supervisor restart the process.
- **Source:** [Erlang Reference Manual: Errors and Error Handling](https://www.erlang.org/doc/system/errors.html) (Handling of Run-time Errors in Erlang)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
lookup(Key, Map) ->
    try maps:get(Key, Map)
    catch _:_ -> undefined
    end.
```

GOOD:
```erlang
-spec lookup(term(), map()) -> {ok, term()} | {error, not_found}.
lookup(Key, Map) ->
    case maps:find(Key, Map) of
        {ok, _} = Found -> Found;
        error -> {error, not_found}
    end.
```

### STY-16 Do not make dynamic calls on unvalidated input
- **Rule:** Never turn external input into a module, function or atom name and then call it. Map the input to a fixed set of known targets, or use `binary_to_existing_atom/2` against a whitelist, and reject anything else.
- **Why:** Calling arbitrary modules lets outside data pick the code that runs, and `binary_to_atom/2` on input can exhaust the atom table. A module variable passed in by trusted code, such as a callback module, is a normal OTP pattern, but the rule will still flag that `Mod:f()`, so accept or suppress the finding deliberately.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Avoid dynamic calls)
- **Min OTP:** 25
- **Elvis:** `no_invalid_dynamic_calls`

BAD:
```erlang
run(Name, Arg) ->
    Mod = binary_to_atom(Name, utf8),
    Mod:handle(Arg).
```

GOOD:
```erlang
run(<<"json">>, Arg) -> json_handle(Arg);
run(<<"xml">>, Arg) -> xml_handle(Arg);
run(_Other, _Arg) -> {error, unknown_format}.

json_handle(Arg) -> {json, Arg}.
xml_handle(Arg) -> {xml, Arg}.
```

### STY-17 Use atoms or options instead of boolean parameters
- **Rule:** Do not pass a bare `true` or `false` as an argument. Use a descriptive atom per mode, or an options list or map.
- **Why:** `render(Doc, true)` says nothing at the call site. A named atom or option reads on its own and can grow past two modes.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Avoid boolean parameters)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
render(Doc, true) -> {pretty, Doc};
render(Doc, false) -> {compact, Doc}.

show(Doc) -> render(Doc, true).
```

GOOD:
```erlang
render(Doc, pretty) -> {pretty, Doc};
render(Doc, compact) -> {compact, Doc}.

show(Doc) -> render(Doc, pretty).
```

### STY-18 Never use a `_Var` after binding it
- **Rule:** A variable that starts with an underscore means "unused". If you read the value, give it a normal name.
- **Why:** The underscore silences the compiler's unused-variable warning, so reading it later misleads the reader and hides real mistakes.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Don't use _Ignored variables)
- **Min OTP:** 25
- **Elvis:** `no_used_ignored_variables`

BAD:
```erlang
double(_Value) -> _Value * 2.
```

GOOD:
```erlang
double(Value) -> Value * 2.

first(Value, _Unused) -> Value.
```

### STY-19 Use the process dictionary only for metadata
- **Rule:** Do not keep program state in the process dictionary with `put/2` and `get/1`. Pass state through arguments or process state; use logger process metadata for request-scoped context.
- **Why:** Dictionary values are hidden global state per process, which makes functions impure and hard to test. Logger metadata is the supported way to attach context to log events.
- **Source:** [Erlang Reference Manual: Processes](https://www.erlang.org/doc/system/ref_man_processes.html) (Process Dictionary)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
next() ->
    N = case get(counter) of undefined -> 0; V -> V end,
    put(counter, N + 1),
    N.
```

GOOD:
```erlang
next(N) -> {N, N + 1}.

tag_request(Id) ->
    logger:update_process_metadata(#{request_id => Id}).
```

### STY-20 Name macros in upper case and do not wrap module names
- **Rule:** Write macro names in `UPPER_SNAKE_CASE`. Do not define a macro whose only job is to stand for a module name in calls; write the module out. The predefined `?MODULE` is fine.
- **Why:** Upper case marks macros at a glance. A macro standing in for a module name makes readers expand it to see what is called.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Uppercase macros)
- **Min OTP:** 25
- **Elvis:** `macro_naming_convention`

BAD:
```erlang
-define(utils, lists).

sorted(L) -> ?utils:sort(L).
```

GOOD:
```erlang
-define(TIMEOUT_MS, 5000).

sorted(L) -> lists:sort(L).

wait() -> timer:sleep(?TIMEOUT_MS).
```

### STY-21 Keep records private to their module
- **Rule:** Define a record in the one module that owns it, and expose it through an opaque type plus accessor functions. Do not share records through `.hrl` files, and do not put types in shared headers.
- **Why:** A shared record ties every user to its field layout, so any change breaks all of them. Types in headers get duplicated and drift.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Don't share your records)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% account.hrl, included by account.erl and billing.erl
-record(account, {id :: pos_integer(), balance :: integer()}).

%% billing.erl: depends on the field layout
charge(#account{balance = B} = A, Amount) ->
    A#account{balance = B - Amount}.
```

GOOD:
```erlang
-export([balance/1, debit/2]).
-record(account, {id :: pos_integer(), balance :: integer()}).
-opaque account() :: #account{}.
-export_type([account/0]).

-spec balance(account()) -> integer().
balance(#account{balance = B}) -> B.

-spec debit(account(), integer()) -> account().
debit(#account{balance = B} = A, Amount) -> A#account{balance = B - Amount}.
```

### STY-22 Use maps for open data and records for fixed state
- **Rule:** Use a map for data with optional or open-ended keys, such as options or decoded JSON. Use a record for a fixed set of fields that one module owns, such as server state.
- **Why:** Records give compile-time field checks and fast access but are rigid. Maps take any key set but give up those checks, so each tool fits its own case.
- **Source:** [Erlang Reference Manual: Data Types](https://www.erlang.org/doc/system/data_types.html) (Map and Record)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
-record(opts, {timeout, retries, verbose}).

init(#opts{retries = Retries}) -> {ok, Retries}.
```

GOOD:
```erlang
-record(state, {socket :: gen_tcp:socket() | undefined, retries :: non_neg_integer()}).

init(Opts) ->
    Retries = maps:get(retries, Opts, 3),
    {ok, #state{socket = undefined, retries = Retries}}.
```

### STY-23 Follow the naming conventions
- **Rule:** Write atoms, function names and variables in the conventional case: `snake_case` for atoms and functions, `CamelCase` for variables. Name modules in `snake_case` too, with one convention per project.
- **Why:** Predictable names let readers tell variables from atoms at a glance. The bundled Elvis config checks the atom, function and variable naming rules.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Naming)
- **Min OTP:** 25
- **Elvis:** `atom_naming_convention`, `function_naming_convention`, `variable_naming_convention`

BAD:
```erlang
getUser(User_Id) ->
    {userFound, User_Id}.
```

GOOD:
```erlang
get_user(UserId) ->
    {user_found, UserId}.
```

### STY-24 Wrap `gen_server:call` and `cast` in API functions
- **Rule:** Put every `gen_server:call/2,3` and `gen_server:cast/2` in an exported function of the server's own module. Callers use that function and never see the message format.
- **Why:** The message shape can then change in one file. The API function is also the place for specs and timeouts.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Encapsulate OTP server APIs)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% In a caller module
lookup(Key) ->
    gen_server:call(cache, {lookup, Key}, 5000).
```

GOOD:
```erlang
-export([lookup/1]).

-spec lookup(atom()) -> {ok, binary()} | {error, not_found}.
lookup(Key) ->
    gen_server:call(?MODULE, {lookup, Key}, 5000).
```

### STY-25 Make messages atoms or tagged tuples
- **Rule:** Send messages that are an atom or a tuple whose first element is an atom tag, such as `{set_limit, 10}`. Do not send bare numbers, strings or untagged tuples.
- **Why:** A tag lets each `receive` or `handle_*` clause pick its message by pattern. It also makes traces and crash logs readable.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Use atoms or tagged tuples for messages)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
set_limit(Pid, N) ->
    Pid ! {N, 10}.
```

GOOD:
```erlang
set_limit(Pid, N) ->
    Pid ! {set_limit, N}.
```

### STY-26 Prefer higher-order functions to hand-written recursion
- **Rule:** When a loop just maps, filters or folds a list, use `lists:map/2`, `lists:filter/2`, `lists:foldl/3` or a list comprehension. Keep explicit recursion for cases those do not fit.
- **Why:** The intent shows from the function name and the loop plumbing disappears. Explicit recursion is still right for early exit or several accumulators.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Favor higher-order functions over manual use of recursion)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
double([]) -> [];
double([H | T]) -> [H * 2 | double(T)].
```

GOOD:
```erlang
double(List) -> [X * 2 || X <- List].
```

### STY-27 Do not use `length/1` to test for emptiness
- **Rule:** Test for an empty list by matching `[]` or comparing with `=:= []`. Use `[_ | _]` to test for a non-empty list.
- **Why:** `length/1` walks the whole list, so it costs O(n) for a yes-or-no question. Matching a pattern is constant time.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (Avoid unnecessary calls to length/1)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
first(List) when length(List) > 0 -> hd(List);
first(_List) -> none.
```

GOOD:
```erlang
first([Head | _]) -> Head;
first([]) -> none.
```

### STY-28 Do not leave `io:format` or debug calls in production code
- **Rule:** Remove `io:format`, `io:fwrite`, `erlang:display` and similar debug output before merging. Use `logger` for output that must remain; deliberate CLI or escript output, and `io:format(Device, ...)` to an explicit device, are fine.
- **Why:** Raw output ignores log levels, handlers and formatting, and it can flood the console or block on slow standard output.
- **Source:** [Erlang Guidelines](https://github.com/inaka/erlang_guidelines) (No debug calls)
- **Min OTP:** 25
- **Elvis:** `no_debug_call`

BAD:
```erlang
process(Item) ->
    io:format("processing ~p~n", [Item]),
    {done, Item}.
```

GOOD:
```erlang
-include_lib("kernel/include/logger.hrl").

process(Item) ->
    ?LOG_DEBUG(#{what => processing, item => Item}),
    {done, Item}.
```

### STY-29 Make errors loud: log with context at the right level
- **Rule:** Log an error where it is finally handled, once, not at every layer it passes through. Include identifiers and the reason, not whole payloads, and pick the `logger` macro by impact: `?LOG_ERROR` for failures, `?LOG_WARNING` for recoverable oddities, `?LOG_INFO` or `?LOG_DEBUG` for normal flow.
- **Why:** A swallowed error leaves nothing to debug later, while repeated logging buries it in duplicates. The right level keeps real problems visible and lets you filter the noise.
- **Source:** [Erlang Logger User's Guide](https://www.erlang.org/doc/apps/kernel/logger_chapter.html) (Logger API)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
handle(Req) ->
    case process(Req) of
        {ok, Result} -> Result;
        {error, _} -> error
    end.

process(_Req) -> {ok, done}.
```

GOOD:
```erlang
-include_lib("kernel/include/logger.hrl").

%% Final handler: logs the failure and returns a value the caller does not log again.
handle(#{id := Id} = Req) ->
    case process(Req) of
        {ok, Result} -> Result;
        {error, Reason} ->
            ?LOG_ERROR(#{what => request_failed, id => Id, reason => Reason}),
            skipped
    end.

process(_Req) -> {ok, done}.
```

### STY-30 Use `andalso` and `orelse`, not `and` and `or`
- **Rule:** Combine boolean expressions with `andalso` and `orelse`, and in guards prefer `,` and `;`. Do not write `and` or `or` in new code, and do not rewrite existing uses outside the task.
- **Why:** `and` and `or` always evaluate both sides, so the right side runs, and can crash, even when the left side already decides the result. They also bind tighter than comparisons, so `A > 0 and B > 0` is a syntax error unless each side is in parentheses. OTP 29 calls them legacy, rewrote its own code to drop them, and added the opt-in `warn_obsolete_bool_op` compiler warning for them. In a guard, `;` is not the same as `orelse`: if a guard in a sequence raises an exception, that guard fails and the next guard after `;` is tried, while an exception inside an `orelse` fails the whole guard. So `f(X) when is_atom(element(3, X)); true -> 42` returns 42 for `X = 99`, and the `orelse true` version raises `function_clause`.
- **Source:** [Erlang Reference Manual](https://www.erlang.org/doc/system/expressions.html#guard-sequences) (Guard Sequences); [compile](https://www.erlang.org/doc/apps/compiler/compile.html) (warn_obsolete_bool_op); [OTP 29.0 README](https://erlang.org/download/otp_src_29.0.readme) (OTP-19918, OTP-19744)
- **Min OTP:** 25
- **Elvis:** not lintable

BAD:
```erlang
%% Evaluates is_valid(Item) even when Enabled is false.
should_send(Enabled, Item) -> Enabled and is_valid(Item).

is_valid(Item) -> is_map(Item).
```

GOOD:
```erlang
should_send(Enabled, Item) -> Enabled andalso is_valid(Item).

is_valid(Item) -> is_map(Item).

in_range(X) when is_integer(X), X >= 0, X =< 9 -> true;
in_range(_) -> false.

is_id(X) when is_integer(X); is_binary(X) -> true;
is_id(_) -> false.
```
