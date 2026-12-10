-module(no_single_match_maybe_good).
-export([f/1]).

f(X) ->
    maybe
        {ok, A} ?= g(X),
        {ok, B} ?= g(A),
        {ok, B}
    end.

g(X) -> {ok, X}.
