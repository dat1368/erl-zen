-module(no_catch_expressions_good).
-export([f/1]).

f(X) ->
    try X() of
        V -> V
    catch
        error:Reason -> {error, Reason}
    end.
