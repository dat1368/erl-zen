-module(no_used_ignored_variables_good).
-export([f/1]).

f(X) ->
    {_Ignored, Y} = X,
    Y.
