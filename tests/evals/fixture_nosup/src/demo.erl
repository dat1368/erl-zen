-module(demo).

-export([double/1]).

-spec double(integer()) -> integer().
double(X) ->
    X * 2.
