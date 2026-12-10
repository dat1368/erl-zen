-module(macro_naming_convention_bad).
-export([f/0]).

-define(maxSize, 10).

f() -> ?maxSize.
