-module(no_nested_try_catch_good).
-export([f/1]).

f(X) ->
    try g(X)
    catch
        error:_ -> error
    end.

g(X) ->
    try X() of
        V -> V
    catch
        error:_ -> error
    end.
