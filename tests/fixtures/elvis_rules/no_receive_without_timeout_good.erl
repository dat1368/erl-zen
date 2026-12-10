-module(no_receive_without_timeout_good).
-export([f/0]).

f() ->
    receive
        Msg -> Msg
    after 5000 ->
        timeout
    end.
