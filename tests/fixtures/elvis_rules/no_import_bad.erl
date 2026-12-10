-module(no_import_bad).
-export([f/1]).
-import(lists, [reverse/1]).

f(X) -> reverse(X).
