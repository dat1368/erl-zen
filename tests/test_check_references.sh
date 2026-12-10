#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

CHECK="tests/check_references.sh"
FX="tests/fixtures/refs"

_tmp="$(mktemp -d "${TMPDIR:-/tmp}/erl-zen-test.XXXXXX")"
trap 'rm -rf "$_tmp"' EXIT

# run_check <args...>: prints combined output, sets _rc
run_check() { _out="$(bash "$CHECK" "$@" 2>&1)"; _rc=$?; }

test_valid_passes() {
  run_check "$FX/valid.md"
  assert_eq 0 "$_rc" "valid.md exit"
  assert_not_contains "$_out" "valid.md:" "no problems reported"
}

test_missing_source() {
  run_check "$FX/missing_source.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "missing_source.md: STY-01: missing Source" "message"
}

test_bad_host() {
  run_check "$FX/bad_host.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "STY-01: host not allowed: https://example.com/post" "foreign host"
  assert_contains "$_out" "STY-02: host not allowed: https://github.com/someoneelse/otp" "wrong github owner"
}

test_duplicate_id() {
  run_check "$FX/dup_id.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "STY-01: duplicate id" "message"
}

test_duplicate_id_across_files() {
  run_check "$FX/valid.md" "$FX/valid.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "duplicate id" "message"
}

test_bad_snippet() {
  run_check "$FX/bad_snippet.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "STY-01: does not compile" "message"
  assert_contains "$_out" "syntax error" "erlc line included"
}

test_prefix_must_match_file() {
  mkdir -p "$_tmp/p"
  cp "$FX/valid.md" "$_tmp/p/concurrency.md"
  run_check "$_tmp/p/concurrency.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "STY-01: id prefix STY does not match file (expected CON)" "message"
}

test_bad_heading_and_missing_fields() {
  printf '### Not an id\n\n### STY-01 Entry\n- **Rule:** r\n- **Source:** [x](https://www.erlang.org/doc/)\n' >"$_tmp/h.md"
  run_check "$_tmp/h.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "line 1: bad heading" "heading"
  assert_contains "$_out" "STY-01: missing Why" "why"
  assert_contains "$_out" "STY-01: missing Min OTP" "min otp"
  assert_contains "$_out" "STY-01: missing Elvis" "elvis"
  assert_contains "$_out" "STY-01: missing BAD" "bad"
  assert_contains "$_out" "STY-01: missing GOOD" "good"
}

test_non_strict_prefix_needs_only_core_fields() {
  printf '### TST-01 Entry\n- **Rule:** r\n- **Why:** w\n- **Source:** [x](https://proper-testing.github.io/)\n' >"$_tmp/t.md"
  run_check "$_tmp/t.md"
  assert_eq 0 "$_rc" "exit"
}

test_elvis_mismatch_when_elvis_present() {
  command -v elvis >/dev/null 2>&1 || return 0
  run_check "$FX/elvis_mismatch.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "no_catch_expressions reported on GOOD" "good flagged"
  assert_contains "$_out" "no_catch_expressions not reported on BAD" "bad not flagged"
}

test_no_references_dir_is_ok() {
  mkdir -p "$_tmp/empty"
  _out="$(ERL_ZEN_SKILL_DIR="$_tmp/empty" bash "$CHECK" 2>&1)"; _rc=$?
  assert_eq 0 "$_rc" "exit"
}

test_skill_md_line_limit() {
  mkdir -p "$_tmp/s149" "$_tmp/s150"
  awk 'BEGIN{for(i=0;i<149;i++)print "x"}' >"$_tmp/s149/SKILL.md"
  awk 'BEGIN{for(i=0;i<150;i++)print "x"}' >"$_tmp/s150/SKILL.md"
  _out="$(ERL_ZEN_SKILL_DIR="$_tmp/s149" bash "$CHECK" 2>&1)"; _rc=$?
  assert_eq 0 "$_rc" "149 lines ok"
  _out="$(ERL_ZEN_SKILL_DIR="$_tmp/s150" bash "$CHECK" 2>&1)"; _rc=$?
  assert_eq 1 "$_rc" "150 lines fail"
  assert_contains "$_out" "under 150 lines" "message"
}

run_tests
