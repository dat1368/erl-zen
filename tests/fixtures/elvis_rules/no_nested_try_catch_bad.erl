-module(no_nested_try_catch_bad).
-export([f/1]).

f(X) ->
    try
        try X()
        catch
            error:_ -> error
        end
    catch
        throw:_ -> thrown
    end.
