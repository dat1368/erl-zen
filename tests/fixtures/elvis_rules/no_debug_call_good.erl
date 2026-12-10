-module(no_debug_call_good).
-export([f/1]).
-include_lib("kernel/include/logger.hrl").

f(X) ->
    ?LOG_INFO("got ~p", [X]),
    ok.
