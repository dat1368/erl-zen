-module(no_receive_without_timeout_bad).
-export([f/0]).

f() ->
    receive
        Msg -> Msg
    end.
