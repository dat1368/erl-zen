-module(no_import_good).
-export([f/1]).

f(X) -> lists:reverse(X).
