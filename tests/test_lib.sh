#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh
. hooks/lib.sh

_tmp="$(mktemp -d)"
trap 'rm -rf "$_tmp"' EXIT

test_json_get_nested_with_space() {
  assert_eq "/a b/c.erl" "$(json_get '{"tool_input":{"file_path":"/a b/c.erl"}}' file_path)" "nested value"
}
test_json_get_escaped_quote() {
  assert_eq 'x"y' "$(json_get '{"k":"x\"y"}' k)" "escaped quote"
}
test_json_get_escaped_slash() {
  assert_eq "a/b" "$(json_get '{"k":"a\/b"}' k)" "escaped slash"
}
test_json_get_missing() {
  assert_eq "" "$(json_get '{"a":"b"}' nope)" "missing key"
}
test_json_get_first_wins_and_spaced_colon() {
  assert_eq "one" "$(json_get '{"a" : "one", "n":{"a":"two"}}' a)" "first occurrence"
}
test_json_get_key_as_value_skipped() {
  assert_eq "v" "$(json_get '{"x":"file_path","file_path":"v"}' file_path)" "key text inside value"
}
test_json_get_bool() {
  assert_eq "true" "$(json_get_bool '{"stop_hook_active": true}' stop_hook_active)" "true"
  assert_eq "false" "$(json_get_bool '{"stop_hook_active": false}' stop_hook_active)" "false"
  assert_eq "false" "$(json_get_bool '{}' stop_hook_active)" "absent is false"
}

test_project_root() {
  mkdir -p "$_tmp/p/apps/a/src" "$_tmp/g/src" "$_tmp/bare"
  : > "$_tmp/p/rebar.config"
  mkdir -p "$_tmp/g/.git"
  assert_eq "$_tmp/p" "$(project_root "$_tmp/p/apps/a/src/x.erl")" "rebar.config"
  assert_eq "$_tmp/g" "$(project_root "$_tmp/g/src/x.erl")" ".git"
  assert_eq "$_tmp/bare" "$(project_root "$_tmp/bare/y.erl")" "bare dir"
}

test_build_tool() {
  mkdir -p "$_tmp/b1" "$_tmp/b2" "$_tmp/b3"
  : > "$_tmp/b1/rebar.config"; : > "$_tmp/b2/erlang.mk"
  assert_eq rebar3 "$(build_tool "$_tmp/b1")" "rebar3"
  assert_eq erlang.mk "$(build_tool "$_tmp/b2")" "erlang.mk"
  assert_eq none "$(build_tool "$_tmp/b3")" "none"
}

test_is_vendored() {
  assert_exit 0 "_build" -- is_vendored "/x/p/_build/default/lib/x/src/a.erl"
  assert_exit 0 "deps" -- is_vendored "/x/p/deps/x/src/a.erl"
  assert_exit 0 "_checkouts" -- is_vendored "/x/p/_checkouts/x/src/a.erl"
  assert_exit 1 "plain" -- is_vendored "/x/p/src/a.erl"
  assert_exit 1 "similar name" -- is_vendored "/x/p/my_deps/src/a.erl"
}

test_cache_dir() {
  local d
  d="$(ERL_ZEN_CACHE="$_tmp/cache" cache_dir sess1)"
  assert_eq "$_tmp/cache/sess1" "$d" "path"
  assert_exit 0 "created" -- test -d "$_tmp/cache/sess1"
}

test_path_key() {
  local a b
  a="$(path_key "/x/my app/a.erl")"; b="$(path_key "/x/my app/b.erl")"
  assert_eq "$a" "$(path_key "/x/my app/a.erl")" "stable"
  assert_exit 1 "differs" -- test "$a" = "$b"
  case "$a" in *[!0-9a-f]*|"") _assert_fail "key not filename safe: $a" ;; esac
}

test_run_with_timeout_kills() {
  local start rc elapsed
  start=$(date +%s)
  run_with_timeout 1 sleep 3
  rc=$?
  elapsed=$(( $(date +%s) - start ))
  assert_eq 124 "$rc" "timeout code"
  [ "$elapsed" -le 2 ] || _assert_fail "took ${elapsed}s"
}
test_run_with_timeout_ok() {
  run_with_timeout 2 true
  assert_eq 0 "$?" "success code"
  run_with_timeout 2 sh -c 'exit 7'
  assert_eq 7 "$?" "propagates exit code"
}
test_run_with_timeout_output_and_cleanup() {
  local out
  out="$(run_with_timeout 2 sh -c 'echo out; echo err >&2' 2>&1)"
  assert_contains "$out" "out" "stdout kept"
  assert_contains "$out" "err" "stderr kept"
  # no leaked watcher: substitution must return promptly after a fast command
  local start; start=$(date +%s)
  out="$(run_with_timeout 5 true)"
  [ $(( $(date +%s) - start )) -le 1 ] || _assert_fail "watcher kept pipe open"
}
test_run_with_timeout_kills_child_process() {
  local pid
  run_with_timeout 1 sh -c 'echo $$ > "'"$_tmp"'/pid"; sleep 30' 2>/dev/null
  pid=$(cat "$_tmp/pid")
  sleep 0.3
  assert_exit 1 "command killed" -- kill -0 "$pid"
}
test_run_with_timeout_kills_grandchild() {
  local pid rc
  run_with_timeout 1 sh -c 'sh -c "echo \$\$ > \"'"$_tmp"'/gpid\"; sleep 30" & wait' 2>/dev/null
  rc=$?
  assert_eq 124 "$rc" "timeout code"
  pid=$(cat "$_tmp/gpid")
  sleep 0.3
  # The killed grandchild is an orphan. Where PID 1 does not reap orphans (some
  # containers), it stays a zombie, which kill -0 still finds, so check its state.
  case "$(ps -o stat= -p "$pid" 2>/dev/null)" in
    ''|Z*) ;;
    *) _assert_fail "grandchild killed: $pid still running" ;;
  esac
}
test_run_with_timeout_kills_term_ignorer() {
  local start rc
  start=$(date +%s)
  run_with_timeout 1 sh -c 'echo $$ > "'"$_tmp"'/ipid"; trap "" TERM; while :; do sleep 1; done' 2>/dev/null
  rc=$?
  assert_eq 124 "$rc" "timeout code"
  [ $(( $(date +%s) - start )) -le 4 ] || _assert_fail "TERM-ignorer outlived escalation"
  sleep 0.3
  assert_exit 1 "ignorer killed" -- kill -0 "$(cat "$_tmp/ipid")"
}

test_fn_at_line() {
  local f=tests/fixtures/fn_lines.erl
  assert_eq "-" "$(fn_at_line "$f" 1)" "module line"
  assert_eq "start" "$(fn_at_line "$f" 5)" "inside start"
  assert_eq "handle_call" "$(fn_at_line "$f" 11)" "second clause"
  assert_eq "quoted name" "$(fn_at_line "$f" 14)" "quoted atom"
}

test_system_message() {
  assert_eq '{"systemMessage": "a \"b\""}' "$(system_message 'a "b"')" "quotes"
  assert_eq '{"systemMessage": "a\\b"}' "$(system_message 'a\b')" "backslash"
  assert_eq '{"systemMessage": "l1\nl2"}' "$(system_message "$(printf 'l1\nl2')")" "newline"
}

test_system_message_tab_cr() {
  assert_eq '{"systemMessage": "a\tb"}' "$(system_message "$(printf 'a\tb')")" "tab"
  assert_eq '{"systemMessage": "a\rb"}' "$(system_message "a"$'\r'"b")" "cr"
}

test_source_has_no_side_effects() {
  local o
  o="$(bash -c 'set -u; before=$-; . hooks/lib.sh; [ "$before" = "$-" ] && echo same')"
  assert_eq same "$o" "shell options unchanged"
}

run_tests
