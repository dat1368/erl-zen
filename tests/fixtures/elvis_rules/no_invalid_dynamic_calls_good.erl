-module(no_invalid_dynamic_calls_good).
-export([f/1]).

f(X) ->
    lists:reverse(X).
