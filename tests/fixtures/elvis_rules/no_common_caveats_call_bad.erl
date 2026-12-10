-module(no_common_caveats_call_bad).
-export([f/1]).

f(Pid) ->
    gen_server:call(Pid, ping).
