-module(no_catch_expressions_bad).
-export([f/1]).

f(X) ->
    catch X().
