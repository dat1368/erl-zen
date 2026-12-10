-module(no_invalid_dynamic_calls_bad).
-export([f/2]).

f(Mod, X) ->
    Mod:run(X).
