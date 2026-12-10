-module(no_used_ignored_variables_bad).
-export([f/1]).

f(X) ->
    {_Ignored, _} = X,
    _Ignored.
