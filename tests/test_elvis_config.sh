#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

ROOT="$PWD"
CFG="$ROOT/config/elvis.config"
FIX="$ROOT/tests/fixtures/elvis_rules"
ELVIS="${ERL_ZEN_ELVIS:-elvis}"

if ! command -v "$ELVIS" >/dev/null 2>&1; then
  echo "SKIP elvis not installed"
  exit 0
fi

_base="$(mktemp -d)"
trap 'rm -rf "$_base"' EXIT
_n=0
_otp="$(erl -noshell -eval 'io:format("~s",[erlang:system_info(otp_release)]),halt().' 2>/dev/null)"

# lint_in <dir> <relative file>: parsable findings on stdout.
lint_in() {
  (cd "$1" && "$ELVIS" rock --output-format parsable --config "$CFG" "$2" 2>/dev/null)
}

# lint_fixture <fixture name>: lint the fixture as src/<name> in a fresh project.
lint_fixture() {
  _n=$((_n + 1))
  mkdir -p "$_base/p$_n/src"
  cp "$FIX/$1" "$_base/p$_n/src/$1"
  lint_in "$_base/p$_n" "src/$1"
}

# rules_enabled: rule names in the default config, one per line.
rules_enabled() {
  sed -n 's/^ *{elvis_[a-z_]*, \([a-z_]*\), .*/\1/p' "$CFG"
}

# rule_skipped <rule>: true when the rule cannot run on this OTP.
rule_skipped() {
  [ "$1" = no_single_match_maybe ] && [ "${_otp:-0}" -lt 27 ] 2>/dev/null
}

test_every_rule_has_fixtures() {
  local rule missing=""
  for rule in $(rules_enabled); do
    [ -f "$FIX/${rule}_bad.erl" ] || missing="$missing ${rule}_bad"
    [ -f "$FIX/${rule}_good.erl" ] || missing="$missing ${rule}_good"
  done
  assert_eq "" "$missing" "missing fixtures"
  assert_eq 18 "$(rules_enabled | wc -l | tr -d ' ')" "enabled rule count"
}

test_bad_fixtures_flag_their_rule() {
  local rule out failed=""
  for rule in $(rules_enabled); do
    if rule_skipped "$rule"; then echo "SKIP $rule needs OTP 27+"; continue; fi
    out="$(lint_fixture "${rule}_bad.erl")"
    case "$out" in *":$rule:"*) ;; *) failed="$failed $rule" ;; esac
  done
  assert_eq "" "$failed" "bad fixtures that did not flag their rule"
}

test_good_fixtures_are_clean() {
  local rule out failed=""
  for rule in $(rules_enabled); do
    if rule_skipped "$rule"; then continue; fi
    out="$(lint_fixture "${rule}_good.erl")"
    [ -z "$out" ] || failed="$failed $rule"
  done
  assert_eq "" "$failed" "good fixtures with findings"
}

test_nesting_limit() {
  assert_not_contains "$(lint_fixture no_deep_nesting_good.erl)" ":no_deep_nesting:" "two nested cases pass"
  assert_contains "$(lint_fixture no_deep_nesting_bad.erl)" ":no_deep_nesting:" "three nested cases fail"
}

test_explicit_file_is_linted_anywhere() {
  local d out
  d="$_base/layout"
  mkdir -p "$d/apps/x/src/sub" "$d/apps/x/include" "$d/test" "$d/include" "$d/other"
  sed 's/no_tabs_bad/foo/' "$FIX/no_tabs_bad.erl" > "$d/foo.erl"
  sed 's/no_tabs_bad/y/' "$FIX/no_tabs_bad.erl" > "$d/apps/x/src/y.erl"
  sed 's/no_tabs_bad/z/' "$FIX/no_tabs_bad.erl" > "$d/apps/x/src/sub/z.erl"
  sed 's/no_tabs_bad/t_SUITE/' "$FIX/no_tabs_bad.erl" > "$d/test/t_SUITE.erl"
  printf -- '-define(OK, ok).\n-define(\tBAD, 1).\n' > "$d/include/h.hrl"
  printf -- '-define(A, 1).\n\t-define(B, 2).\n' > "$d/apps/x/include/h.hrl"
  for f in foo.erl apps/x/src/y.erl apps/x/src/sub/z.erl test/t_SUITE.erl include/h.hrl apps/x/include/h.hrl; do
    out="$(lint_in "$d" "$f")"
    assert_contains "$out" "$f:" "explicit file linted: $f"
    assert_contains "$out" ":no_tabs:" "tab flagged: $f"
  done
}

test_parsable_line_format() {
  local out
  out="$(lint_fixture no_tabs_bad.erl)"
  assert_eq "src/no_tabs_bad.erl:5:no_tabs" "$(printf '%s' "$out" | head -1 | cut -d: -f1-3)" "file:line:rule"
}

test_exit_code_follows_findings() {
  local d="$_base/exit"
  mkdir -p "$d/src"
  cp "$FIX/no_tabs_good.erl" "$d/src/"
  cp "$FIX/no_tabs_bad.erl" "$d/src/"
  (cd "$d" && "$ELVIS" rock --config "$CFG" src/no_tabs_good.erl >/dev/null 2>&1)
  assert_eq 0 "$?" "clean file exits 0"
  (cd "$d" && "$ELVIS" rock --config "$CFG" src/no_tabs_bad.erl >/dev/null 2>&1)
  assert_eq 1 "$?" "file with findings exits 1"
}

run_tests
