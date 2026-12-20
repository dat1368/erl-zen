#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

ROOT="$PWD"
HOOK="$ROOT/hooks/build-check.sh"
_base="$(mktemp -d)"
trap 'rm -rf "$_base"' EXIT
_n=0
_ORIG_PATH="$PATH"

setup() {
  _n=$((_n + 1))
  T="$_base/t$_n"
  mkdir -p "$T/proj/src" "$T/cache"
  : > "$T/proj/rebar.config"
  export ERL_ZEN_CACHE="$T/cache"
  export PATH="$ROOT/tests/stubs:$_ORIG_PATH"
  export BUILD_STUB_LOG="$T/log"
  unset ERL_ZEN_DISABLE_BUILD ERL_ZEN_DIALYZER ERL_ZEN_BUILD_TIMEOUT
  unset STUB_COMPILE_OUT STUB_COMPILE_EXIT STUB_XREF_OUT STUB_XREF_EXIT
  unset STUB_DIALYZER_OUT STUB_DIALYZER_EXIT STUB_ALL_OUT STUB_ALL_EXIT
  unset STUB_DIALYZE_OUT STUB_DIALYZE_EXIT STUB_SLEEP
  unset STUB_FAIL_DIR BUILD_STUB_CWD
  : > "$BUILD_STUB_LOG"
  ED="$ERL_ZEN_CACHE/s1/edited"
  mkdir -p "$ERL_ZEN_CACHE/s1"
  : > "$ED"
}

# mk_erlangmk <dir>: makes <dir> an erlang.mk project with src/a.erl
mk_erlangmk() {
  mkdir -p "$1/src"
  : > "$1/erlang.mk"
}

# edit <file>...: records files as edited
edit() {
  local f
  for f in "$@"; do printf '%s\n' "$f" >> "$ED"; done
}

# out <name> <text>: writes a stub output file, prints its path
out() {
  printf '%s\n' "$2" > "$T/$1"
  printf '%s' "$T/$1"
}

# hook <active:true|false>: sets _rc, _out, _err
hook() {
  printf '{"session_id":"s1","stop_hook_active":%s,"cwd":"%s"}' "${1:-false}" "$T/proj" \
    | bash "$HOOK" >"$T/out" 2>"$T/err"
  _rc=$?
  _out="$(cat "$T/out")"
  _err="$(cat "$T/err")"
}

log() { cat "$BUILD_STUB_LOG"; }

test_no_edits_skips() {
  setup
  hook
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$(log)" "no tool ran"
}

test_rebar3_compile_error_blocks() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/a.erl:3:1: syntax error before: '.'")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/a.erl:3" "finding"
  assert_contains "$_err" "build check failed (rebar3 compile)" "header"
  assert_contains "$_err" "Fix these before finishing." "footer"
}

test_erlangmk_compile_error_blocks() {
  setup
  rm "$T/proj/rebar.config"
  mk_erlangmk "$T/proj"
  edit "$T/proj/src/a.erl"
  export STUB_ALL_EXIT=1
  export STUB_ALL_OUT="$(out c "src/a.erl:3:1: syntax error before: '.'")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/a.erl:3" "finding"
  assert_contains "$_err" "(make)" "tool step"
}

test_xref_only_when_configured() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_XREF_EXIT=1
  export STUB_XREF_OUT="$(out x "src/a.erl:7: Warning: a:foo/0 calls undefined function b:bar/0")"
  hook
  assert_eq 0 "$_rc" "exit without xref_checks"
  assert_not_contains "$(log)" "xref" "xref not run"
  echo "{xref_checks, [undefined_function_calls]}." > "$T/proj/rebar.config"
  edit "$T/proj/src/a.erl"
  hook
  assert_eq 2 "$_rc" "exit with xref_checks"
  assert_contains "$_err" "a:foo/0" "xref finding"
  assert_contains "$_err" "(rebar3 xref)" "tool step"
}

test_erlangmk_compile_only() {
  setup
  rm "$T/proj/rebar.config"
  mk_erlangmk "$T/proj"
  edit "$T/proj/src/a.erl"
  export STUB_XREF_EXIT=1
  export STUB_XREF_OUT="$(out x "a:foo/0 calls undefined function b:bar/0")"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_not_contains "$(log)" "xref" "no xref probe or run"
  assert_eq "" "$(cat "$ED")" "edited cleared"
}

test_xref_unrelated_module_passes() {
  setup
  echo "{xref_checks, [undefined_function_calls]}." > "$T/proj/rebar.config"
  edit "$T/proj/src/a.erl"
  export STUB_XREF_EXIT=1
  export STUB_XREF_OUT="$(out x "src/other.erl:7: Warning: other:foo/0 calls undefined function bab:bar/0")"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_contains "$(log)" "xref" "xref ran"
}

test_xref_progress_line_not_a_finding() {
  setup
  echo "{xref_checks, [undefined_function_calls]}." > "$T/proj/rebar.config"
  edit "$T/proj/src/a.erl"
  export STUB_XREF_OUT="$(out x "===> Compiling a")"
  hook
  assert_eq 0 "$_rc" "rebar3 progress line naming the module is not a finding"
}

test_preexisting_warning_not_blocking() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_OUT="$(out c "src/old.erl:5:1: Warning: variable 'X' is unused")"
  hook
  assert_eq 0 "$_rc" "exit"
}

test_edited_warning_blocks() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_OUT="$(out c "src/a.erl:5:1: Warning: variable 'X' is unused")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/a.erl:5:1" "warning shown"
}

test_rich_error_parsed() {
  setup
  edit "$T/proj/src/demo.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_error.txt"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/demo.erl:10: syntax error before: ','" "file:line: message"
  assert_not_contains "$_err" $'\033' "no ANSI escapes"
  assert_not_contains "$_err" "┌─" "no box characters"
}

test_rich_error_parsed_c_locale() {
  setup
  edit "$T/proj/src/demo.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_error.txt"
  LC_ALL=C hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/demo.erl:10: syntax error before: ','" "file:line: message"
}

# OTP 27+ under a non-UTF-8 locale: rebar3 prints the box as \x{2502} etc.
# (captured from OTP 27.3 + rebar3 3.24 with LC_ALL=C).
test_rich_error_escaped_box_c_locale() {
  setup
  edit "$T/proj/src/demo.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_error_c_locale.txt"
  LC_ALL=C hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/demo.erl:10: syntax error before: ','" "file:line: message"
  assert_not_contains "$_err" "\\x{" "no escapes"
}

test_rich_warning_escaped_box_c_locale() {
  setup
  edit "$T/proj/src/demo.erl"
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_warning_c_locale.txt"
  LC_ALL=C hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/demo.erl:9: Warning: function bad/1 is unused" "first box"
  assert_contains "$_err" "src/demo.erl:10: Warning: variable 'Y' is unused" "second box"
}

test_rich_warning_escaped_box_other_file_not_blocking() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_warning_c_locale.txt"
  LC_ALL=C hook
  assert_eq 0 "$_rc" "exit"
}

test_rich_warning_in_edited_file_blocks() {
  setup
  edit "$T/proj/src/demo.erl"
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_warning.txt"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/demo.erl:7: Warning: variable 'Y' is unused" "warning shown"
  assert_not_contains "$_err" $'\033' "no ANSI escapes"
}

test_rich_warning_in_other_file_not_blocking() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_warning.txt"
  hook
  assert_eq 0 "$_rc" "exit"
}

test_rich_error_in_other_file_still_reported() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$ROOT/tests/fixtures/rebar3_rich_error.txt"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/demo.erl:10: syntax error before: ','" "error in other file kept"
}

test_rich_several_markers_in_one_box() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  local e=$'\033' t
  t="$e[0;31m===> $e[1mCompiling src/a.erl failed$e[0m
    ┌─ src/a.erl:
    │
 4 │      foo(X) -> $e[1;31mY$e[0m.
    │                $e[1;31m╰──$e[0m $e[0m variable 'Y' is unbound
    │
 9 │      bar() -> baz(.
    │                   $e[1;31m╰──$e[0m $e[0m syntax error before: '.'"
  export STUB_COMPILE_OUT="$(out c "$t")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/a.erl:4: variable 'Y' is unbound" "first marker"
  assert_contains "$_err" "src/a.erl:9: syntax error before: '.'" "second marker"
  assert_not_contains "$_err" $'\033' "no ANSI escapes"
}

test_fallback_tail_strips_ansi() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "$(printf '\033[0;31m===> Config failed\033[0m')")"
  hook
  assert_eq 0 "$_rc" "no file:line: not blocking"
  assert_contains "$_out" "===> Config failed" "tail kept in note"
  assert_not_contains "$_out" $'\033' "no ANSI escapes"
}

test_findings_capped_at_20() {
  setup
  edit "$T/proj/src/a.erl"
  local i text=""
  for i in $(seq 1 25); do text="$text"$'\n'"src/a.erl:$i:1: error $i"; done
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "$text")"
  hook
  assert_contains "$_err" "src/a.erl:20:1" "20th shown"
  assert_not_contains "$_err" "src/a.erl:21:1" "21st hidden"
  assert_contains "$_err" "and 5 more" "overflow"
}

test_dialyzer_off_by_default() {
  setup
  edit "$T/proj/src/a.erl"
  mkdir -p "$T/proj/_build/default"
  : > "$T/proj/_build/default/rebar3_27_plt"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_not_contains "$(log)" "dialyzer" "dialyzer not run"
}

test_dialyzer_needs_plt() {
  setup
  edit "$T/proj/src/a.erl"
  export ERL_ZEN_DIALYZER=1
  hook
  assert_not_contains "$(log)" "dialyzer" "no plt, not run"
  edit "$T/proj/src/a.erl"
  mkdir -p "$T/proj/_build/default"
  : > "$T/proj/_build/default/rebar3_27_plt"
  hook
  assert_contains "$(log)" "dialyzer" "plt present, run"
}

test_dialyzer_finding_blocks() {
  setup
  edit "$T/proj/src/a.erl"
  export ERL_ZEN_DIALYZER=1
  mkdir -p "$T/proj/_build/default"
  : > "$T/proj/_build/default/rebar3_27_plt"
  export STUB_DIALYZER_EXIT=2
  export STUB_DIALYZER_OUT="$(out d "src/a.erl:9:5: The call a:f(1) will never return")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "(rebar3 dialyzer)" "step"
}

test_erlangmk_dialyzer_plt() {
  setup
  rm "$T/proj/rebar.config"
  mk_erlangmk "$T/proj"
  edit "$T/proj/src/a.erl"
  export ERL_ZEN_DIALYZER=1
  hook
  assert_not_contains "$(log)" "dialyze" "no plt"
  : > "$T/proj/.proj.plt"
  edit "$T/proj/src/a.erl"
  hook
  assert_contains "$(log)" "dialyze" "plt present"
}

test_loop_cap() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/a.erl:3:1: boom")"
  hook false
  assert_eq 2 "$_rc" "first"
  hook true
  assert_eq 2 "$_rc" "second"
  hook true
  assert_eq 2 "$_rc" "third"
  hook true
  assert_eq 0 "$_rc" "fourth"
  assert_contains "$_out" "gave up" "message"
  edit "$T/proj/src/a.erl"
  hook false
  assert_eq 2 "$_rc" "fresh turn with a new edit resets"
}

test_success_clears_edited() {
  setup
  edit "$T/proj/src/a.erl"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$(cat "$ED")" "edited empty"
  assert_eq 0 "$(cat "$ERL_ZEN_CACHE/s1/stop-count")" "count reset"
}

test_timeout_not_blocking() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_SLEEP=3 ERL_ZEN_BUILD_TIMEOUT=1
  hook
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "timed out" "note"
  assert_contains "$(cat "$ED")" "a.erl" "edited kept"
}

test_disabled() {
  setup
  edit "$T/proj/src/a.erl"
  export ERL_ZEN_DISABLE_BUILD=1
  export STUB_COMPILE_EXIT=1
  hook
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$(log)" "no tool ran"
}

test_lone_file_skipped() {
  setup
  mkdir -p "$T/lone"
  edit "$T/lone/x.erl"
  export STUB_COMPILE_EXIT=1
  hook
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$(log)" "no tool ran"
}

test_paths_with_spaces() {
  setup
  mkdir -p "$T/my app/src"
  : > "$T/my app/rebar.config"
  edit "$T/my app/src/a b.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/a b.erl:3:1: syntax error")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/a b.erl:3" "finding"
  assert_contains "$_err" "my app" "root shown"
}

test_vendored_ignored() {
  setup
  mkdir -p "$T/proj/_build/default/lib/dep/src"
  edit "$T/proj/_build/default/lib/dep/src/d.erl"
  export STUB_COMPILE_EXIT=1
  hook
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$(log)" "no tool ran"
}

test_two_roots_all_reported() {
  setup
  mkdir -p "$T/p2/src"
  : > "$T/p2/rebar.config"
  edit "$T/proj/src/a.erl" "$T/p2/src/b.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/a.erl:3:1: boom")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "in $T/proj:" "proj reported"
  assert_contains "$_err" "in $T/p2:" "p2 reported"
}

test_missing_tool_not_blocking() {
  setup
  edit "$T/proj/src/a.erl"
  export PATH="/usr/bin:/bin"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "not found" "note"
}

test_umbrella_builds_from_outermost_root() {
  setup
  mkdir -p "$T/umb/apps/web/src"
  : > "$T/umb/rebar.config"
  : > "$T/umb/apps/web/rebar.config"
  edit "$T/umb/apps/web/src/h.erl"
  export BUILD_STUB_CWD="$T/cwd"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_eq "$T/umb" "$(head -n 1 "$T/cwd")" "cwd is umbrella root"
  assert_eq "" "$(cat "$ED")" "edited cleared"
}

test_umbrella_finding_matches_relative_to_outer_root() {
  setup
  mkdir -p "$T/umb/apps/web/src"
  : > "$T/umb/rebar.config"
  : > "$T/umb/apps/web/rebar.config"
  edit "$T/umb/apps/web/src/h.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "apps/web/src/h.erl:2:1: boom")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "in $T/umb:" "outer root"
}

test_tool_crash_keeps_edits_and_does_not_block() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=127
  export STUB_COMPILE_OUT="$(out c "escript: exception error: boom")"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "rebar3 crashed in $T/proj" "note"
  assert_contains "$_out" "escript: exception error: boom" "last lines"
  assert_contains "$(cat "$ED")" "a.erl" "edited kept"
}

test_missing_tool_clears_edits() {
  setup
  edit "$T/proj/src/a.erl"
  export PATH="/usr/bin:/bin"
  hook
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "not found" "note"
  assert_eq "" "$(cat "$ED")" "edited cleared"
}

test_counter_missing_or_corrupt_counts_from_zero() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/a.erl:3:1: boom")"
  hook true
  assert_eq 2 "$_rc" "missing counter blocks"
  echo x > "$ERL_ZEN_CACHE/s1/stop-count"
  hook true
  assert_eq 2 "$_rc" "corrupt counter blocks"
  assert_eq 1 "$(cat "$ERL_ZEN_CACHE/s1/stop-count")" "counted as 1"
  hook true
  hook true
  hook true
  assert_eq 0 "$_rc" "cap still trips"
  assert_contains "$_out" "gave up" "message"
}

test_unwritable_counter_never_blocks() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/a.erl:3:1: boom")"
  mkdir "$ERL_ZEN_CACHE/s1/stop-count"
  hook true
  assert_eq 0 "$_rc" "exit"
}

test_one_root_passes_one_fails() {
  setup
  mkdir -p "$T/p2/src"
  : > "$T/p2/rebar.config"
  edit "$T/proj/src/a.erl" "$T/p2/src/b.erl"
  export STUB_FAIL_DIR="$T/p2"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/b.erl:3:1: boom")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "in $T/p2:" "failing root"
  assert_not_contains "$_err" "in $T/proj:" "passing root silent"
  assert_not_contains "$(cat "$ED")" "a.erl" "passing entries cleared"
  assert_contains "$(cat "$ED")" "b.erl" "failing entries kept"
}

test_notes_join_blocking_report() {
  setup
  mkdir -p "$T/mk/src"
  mk_erlangmk "$T/mk"
  edit "$T/proj/src/a.erl" "$T/mk/src/b.erl"
  export STUB_COMPILE_EXIT=127
  export STUB_COMPILE_OUT="$(out c "escript: boom")"
  export STUB_ALL_EXIT=1
  export STUB_ALL_OUT="$(out m "src/b.erl:3:1: boom")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/b.erl:3" "finding"
  assert_contains "$_err" "rebar3 crashed in $T/proj" "note in stderr"
}

test_give_up_then_new_turn_without_edits_passes() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "src/a.erl:3:1: boom")"
  local codes="" a
  for a in false true true true; do
    hook "$a"
    codes="$codes$_rc,"
  done
  assert_eq "2,2,2,0," "$codes" "blocks 3 times then gives up"
  assert_contains "$_out" "gave up" "give-up note"
  assert_eq "" "$(cat "$ED")" "edited cleared on give-up"
  : > "$BUILD_STUB_LOG"
  hook false
  assert_eq 0 "$_rc" "new turn, no new edit, after giving up"
  assert_eq "" "$(log)" "no build ran"
  edit "$T/proj/src/a.erl"
  hook false
  assert_eq 2 "$_rc" "a new edit is checked again"
}

test_fetch_failure_without_file_line_does_not_block() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  export STUB_COMPILE_OUT="$(out c "===> Failed to fetch dep foo")"
  hook false
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "Failed to fetch dep foo" "tail in note"
  assert_contains "$_out" "no file:line" "note says why"
  assert_eq "" "$(cat "$ED")" "edited cleared"
  hook true
  assert_eq 0 "$_rc" "stop_hook_active path"
  hook false
  assert_eq 0 "$_rc" "next turn"
}

test_no_output_failure_does_not_block() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  hook
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "exit 1" "note"
}

test_one_time_budget_for_all_roots() {
  setup
  mkdir -p "$T/p2/src"
  : > "$T/p2/rebar.config"
  edit "$T/proj/src/a.erl" "$T/p2/src/b.erl"
  # The budget clock has 1-second granularity: the first root elapses 5 or 6
  # seconds of the 8, leaving 2 or 3 (more than 0, less than the 5 it needs),
  # so a runner up to 2 seconds slow cannot change the outcome.
  export STUB_SLEEP=5 ERL_ZEN_BUILD_TIMEOUT=8
  hook
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "timed out in $T/p2" "second root gets only the rest"
  assert_not_contains "$(cat "$ED")" "a.erl" "first root passed"
  assert_contains "$(cat "$ED")" "b.erl" "timed-out root kept"
}

test_budget_used_up_skips_remaining_steps() {
  setup
  mkdir -p "$T/p2/src"
  : > "$T/p2/rebar.config"
  edit "$T/proj/src/a.erl" "$T/p2/src/b.erl"
  export STUB_SLEEP=3 ERL_ZEN_BUILD_TIMEOUT=2
  hook
  assert_eq 0 "$_rc" "exit"
  assert_eq 1 "$(log | wc -l | tr -d ' ')" "only one step ran"
  assert_contains "$_out" "skipped $T/p2" "skip note"
  assert_contains "$(cat "$ED")" "b.erl" "skipped root kept"
}

test_rich_box_header_in_source_line() {
  setup
  edit "$T/proj/src/a.erl"
  export STUB_COMPILE_EXIT=1
  local t
  t="===> Compiling src/old.erl
    ┌─ src/old.erl:
    │
  5 │  foo(X) -> ok.
    │      ╰── Warning: variable 'X' is unused

===> Compiling src/a.erl failed
    ┌─ src/a.erl:
    │
  9 │  f() -> \"┌─ \" ++ .
    │                   ╰── syntax error before: '.'"
  export STUB_COMPILE_OUT="$(out c "$t")"
  hook
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/a.erl:9: syntax error before: '.'" "error kept"
  assert_not_contains "$_err" "old.erl" "unedited warning dropped"
}
run_tests
