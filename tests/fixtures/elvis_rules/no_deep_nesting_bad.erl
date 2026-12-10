-module(no_deep_nesting_bad).
-export([f/1]).

f(X) ->
    case X of
        a ->
            case X of
                a ->
                    case X of
                        a -> 1;
                        _ -> 2
                    end;
                _ -> 3
            end;
        _ -> 4
    end.
