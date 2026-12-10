-module(fn_lines).
-export([start/0, handle_call/3]).

start() ->
    Pid = spawn(fun() -> ok end),
    {ok, Pid}.

handle_call(ping, _From, State) ->
    {reply, pong, State};
handle_call(stop, _From, State) ->
    {stop, normal, ok, State}.

'quoted name'(X) ->
    X.
