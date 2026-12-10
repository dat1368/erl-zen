-module(no_common_caveats_call_good).
-export([f/1]).

f(Pid) ->
    gen_server:call(Pid, ping, 5000).
