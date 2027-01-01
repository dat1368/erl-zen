#!/bin/bash
# tests/evals/check.sh, the checker for the model evals, on hand-written
# results. Uses the elvis stub, so no model and no OTP are needed.
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

ROOT="$PWD"
CHECK="$ROOT/tests/evals/check.sh"
_base="$(mktemp -d)"
trap 'rm -rf "$_base"' EXIT
export PATH="$ROOT/tests/stubs:$PATH"
unset ERL_ZEN_ELVIS ELVIS_STUB_MODE ELVIS_STUB_SLEEP ELVIS_STUB_LOG
_n=0

# app <fixture>: copies a fixture to a fresh dir; sets A
app() {
  _n=$((_n + 1))
  A="$_base/a$_n"
  cp -R "$ROOT/tests/evals/$1" "$A"
}

# check <letter>: runs check.sh on $A; sets _out and _rc
check() { _out="$(bash "$CHECK" "$A" "$1" 2>&1)"; _rc=$?; }

write_counter() {
  cat > "$A/src/counter.erl" <<'ERL'
-module(counter).
-behaviour(gen_server).
-export([start_link/0, increment/0, get/0]).
-export([init/1, handle_call/3, handle_cast/2]).

start_link() -> gen_server:start_link({local, ?MODULE}, ?MODULE, 0, []).
increment() -> gen_server:call(?MODULE, increment, 5000).
get() -> gen_server:call(?MODULE, get, 5000).

init(N) -> {ok, N}.
handle_call(increment, _From, N) -> {reply, N + 1, N + 1};
handle_call(get, _From, N) -> {reply, N, N}.
handle_cast(_Msg, N) -> {noreply, N}.
ERL
}

write_sup() {
  cat > "$A/src/$1.erl" <<ERL
-module($1).
-behaviour(supervisor).
-export([start_link/0, init/1]).

start_link() -> supervisor:start_link({local, ?MODULE}, ?MODULE, []).
init([]) ->
    Child = #{id => counter, start => {counter, start_link, []}},
    {ok, {#{strategy => one_for_one}, [Child]}}.
ERL
}

write_app() { # write_app <module> <sup>
  cat > "$A/src/$1.erl" <<ERL
-module($1).
-behaviour(application).
-export([start/2, stop/1]).

start(_Type, _Args) -> $2:start_link().
stop(_State) -> ok.
ERL
  awk -v m="$1" '{ print } /\{registered,/ { print "    {mod, {" m ", []}}," }' "$A/src/demo.app.src" > "$A/app.src" \
    && mv "$A/app.src" "$A/src/demo.app.src"
}

test_nosup_fixture_has_no_supervisor() {
  assert_exit 1 "no mod in app.src" -- grep -q '{mod,' tests/evals/fixture_nosup/src/demo.app.src
  assert_exit 1 "no supervisor module" -- grep -rqE 'behaviou?r\(supervisor\)' tests/evals/fixture_nosup/src
}

test_d_passes_with_new_sup_and_app() {
  app fixture_nosup
  write_counter
  write_sup my_sup
  write_app my_app my_sup
  check d
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "PASS d" "pass"
}

test_d_fails_without_supervisor() {
  app fixture_nosup
  write_counter
  check d
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "FAIL d" "fail"
  assert_contains "$_out" "no supervisor with a counter child spec" "no sup"
  assert_contains "$_out" "demo.app.src has no {mod, {Module, Args}}" "no app callback"
}

test_d_fails_when_app_does_not_start_sup() {
  app fixture_nosup
  write_counter
  write_sup my_sup
  write_app my_app other_sup
  check d
  assert_contains "$_out" "my_app does not start my_sup" "sup not started"
}

test_d_reports_elvis_findings() {
  app fixture_nosup
  write_counter
  write_sup my_sup
  write_app my_app my_sup
  printf '%s\n' '%% VIOLATION no_deep_nesting' >> "$A/src/counter.erl"
  check d
  assert_contains "$_out" "elvis: src/counter.erl" "elvis finding fails the prompt"
}

test_c_still_uses_fixture_with_sup() {
  app fixture_app
  write_counter
  sed -i.bak 's/{ok, {SupFlags, \[\]}}/{ok, {SupFlags, [#{id => counter, start => {counter, start_link, []}}]}}/' "$A/src/demo_sup.erl" && rm -f "$A/src/demo_sup.erl.bak"
  check c
  assert_contains "$_out" "PASS c" "pass"
  printf '%s\n' 'bump() -> gen_server:call(?MODULE, bump).' >> "$A/src/counter.erl"
  check c
  assert_contains "$_out" "gen_server:call without explicit timeout" "call/2 caught"
}

run_tests
