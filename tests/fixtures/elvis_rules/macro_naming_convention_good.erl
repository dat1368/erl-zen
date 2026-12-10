-module(macro_naming_convention_good).
-export([f/0]).

-define(MAX_SIZE, 10).

f() -> ?MAX_SIZE.
