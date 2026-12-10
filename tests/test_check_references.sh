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


# mk_entry <file> <id> <source-line> <elvis-line> <bad-fence-open> <bad-body> [extra]
# Writes a complete STY entry; the BAD/GOOD blocks use the given fence/body.
mk_entry() {
  {
    printf '### %s T\n- **Rule:** r\n- **Why:** w\n%s\n- **Min OTP:** 25\n%s\n\n' "$2" "$3" "$4"
    printf 'BAD:\n%s\n%s\n```\n\nGOOD:\n```erlang\ng(X) -> X.\n```\n' "$5" "$6"
  } >"$1"
}
OKSRC='- **Source:** [E](https://www.erlang.org/doc/) (x)'

test_missing_file_fails() {
  run_check "$_tmp/does_not_exist.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "does_not_exist.md: file not found" "message"
}

test_nocompile_bad_cannot_hide_elvis_rule() {
  mk_entry "$_tmp/n.md" STY-01 "$OKSRC" '- **Elvis:** `no_catch_expressions`' '```erlang' '%% nocompile
f(X) -> catch X.'
  run_check "$_tmp/n.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "no checkable BAD block" "bad"
  assert_contains "$_out" "nocompile is not allowed" "nocompile"
}

test_text_fenced_bad_cannot_hide_elvis_rule() {
  mk_entry "$_tmp/x.md" STY-01 "$OKSRC" '- **Elvis:** `no_catch_expressions`' '```text' 'f(X) -> catch X.'
  run_check "$_tmp/x.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "no checkable BAD block" "bad"
}

test_elvis_field_after_blocks_is_still_checked() {
  command -v elvis >/dev/null 2>&1 || return 0
  {
    printf '### STY-01 T\n- **Rule:** r\n- **Why:** w\n%s\n- **Min OTP:** 25\n\n' "$OKSRC"
    printf 'BAD:\n```erlang\nf(X) -> X.\n```\n\nGOOD:\n```erlang\ng(X) -> X.\n```\n\n- **Elvis:** `no_catch_expressions`\n'
  } >"$_tmp/late.md"
  run_check "$_tmp/late.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "no_catch_expressions not reported on BAD" "late Elvis field applied"
}

test_second_bad_fence_is_checked_as_bad() {
  command -v elvis >/dev/null 2>&1 || return 0
  {
    printf '### STY-01 T\n- **Rule:** r\n- **Why:** w\n%s\n- **Min OTP:** 25\n- **Elvis:** `no_catch_expressions`\n\n' "$OKSRC"
    printf 'BAD:\n```erlang\nf(X) -> catch X.\n```\n```erlang\nh(X) -> catch X.\n```\n\nGOOD:\n```erlang\ng(X) -> X.\n```\n'
  } >"$_tmp/two.md"
  run_check "$_tmp/two.md"
  assert_eq 0 "$_rc" "both BAD fences fine"
  mk_entry "$_tmp/two2.md" STY-01 "$OKSRC" '- **Elvis:** `no_catch_expressions`' '```erlang' 'f(X) -> catch X.
```
```erlang
h(X) -> X.'
  run_check "$_tmp/two2.md"
  assert_eq 0 "$_rc" "union over BAD fences satisfies the rule"
}

test_wrong_heading_level() {
  mkdir -p "$_tmp/l"
  printf '## STY-05 Title\n' >"$_tmp/l/style.md"
  run_check "$_tmp/l/style.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "bad heading level" "message"
}

test_prose_heading_with_other_prefix_is_fine() {
  mkdir -p "$_tmp/v"
  printf '# Versions\n\n## OTP-27 changes\nProse.\n\n### VER-01 Entry\n- **Rule:** r\n- **Why:** w\n- **Source:** [x](https://www.erlang.org/doc/)\n' >"$_tmp/v/otp-versions.md"
  run_check "$_tmp/v/otp-versions.md"
  assert_eq 0 "$_rc" "exit"
}

test_mapped_file_without_entries() {
  mkdir -p "$_tmp/m"
  printf '# Style\n\nNothing here.\n' >"$_tmp/m/style.md"
  run_check "$_tmp/m/style.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "no entries" "message"
}

test_empty_core_fields() {
  printf '### TST-01 E\n- **Rule:**\n- **Why:**   \n- **Source:**\n' >"$_tmp/e.md"
  run_check "$_tmp/e.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "TST-01: empty Rule" "rule"
  assert_contains "$_out" "TST-01: empty Why" "why"
  assert_contains "$_out" "TST-01: empty Source" "source"
}

test_source_must_be_one_line() {
  printf '### TST-01 E\n- **Rule:** r\n- **Why:** w\n- **Source:** [x](https://www.erlang.org/doc/)\n  and see https://example.com/more\n' >"$_tmp/ml.md"
  run_check "$_tmp/ml.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "TST-01: Source must be one line" "message"
}

test_url_host_parsing() {
  mkdir -p "$_tmp/u"
  _src() { printf '### TST-01 E\n- **Rule:** r\n- **Why:** w\n- **Source:** [x](%s)\n' "$1" >"$_tmp/u/a.md"; run_check "$_tmp/u/a.md"; }
  _src 'https://www.erlang.org?x=1'
  assert_eq 0 "$_rc" "query right after host"
  _src 'https://WWW.Erlang.org/doc/'
  assert_eq 0 "$_rc" "host is case-insensitive"
  _src 'https://www.erlang.org.evil.com/doc/'
  assert_eq 1 "$_rc" "lookalike host rejected"
  _src 'https://github.com/erlang/../evil/x'
  assert_eq 1 "$_rc" ".. rejected"
  assert_contains "$_out" "path contains .." "message"
  _src 'http://www.erlang.org/doc/'
  assert_eq 1 "$_rc" "http rejected"
}

test_fence_tag_must_be_exactly_erlang() {
  mk_entry "$_tmp/tag.md" TST-01 "$OKSRC" '- **Elvis:** not lintable' '```Erlang' 'f(X) -> X.'
  run_check "$_tmp/tag.md"
  assert_eq 1 "$_rc" "exit"
  assert_contains "$_out" "fence tag must be erlang" "message"
}

test_maybe_in_comment_does_not_need_feature() {
  [ "$(erl -noshell -eval 'io:format("~s",[erlang:system_info(otp_release)]),halt().' 2>/dev/null)" -ge 27 ] && return 0
  mk_entry "$_tmp/mb.md" TST-01 "$OKSRC" '- **Elvis:** not lintable' '```erlang' '%% maybe later
f(X) -> X.'
  run_check "$_tmp/mb.md"
  assert_eq 0 "$_rc" "comment mention of maybe compiles on OTP < 27 without the feature"
}

run_tests
