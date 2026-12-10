-module(no_single_match_maybe_bad).
-export([f/1]).

f(X) ->
    maybe
        {ok, A} ?= g(X)
    end.

g(X) -> {ok, X}.
