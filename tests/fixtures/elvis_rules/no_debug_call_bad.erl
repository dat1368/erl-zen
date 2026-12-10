-module(no_debug_call_bad).
-export([f/1]).

f(X) ->
    io:format("got ~p~n", [X]),
    ok.
