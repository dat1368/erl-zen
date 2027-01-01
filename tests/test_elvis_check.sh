#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

ROOT="$PWD"
HOOK="$ROOT/hooks/elvis-check.sh"
_base="$(mktemp -d)"
trap 'rm -rf "$_base"' EXIT
_n=0

setup() {
  _n=$((_n + 1))
  T="$_base/t$_n"
  mkdir -p "$T/proj/src"
  : > "$T/proj/rebar.config"
  export ERL_ZEN_CACHE="$T/cache"
  export PATH="$ROOT/tests/stubs:$_ORIG_PATH"
  export CLAUDE_PLUGIN_ROOT="$ROOT"
  export XDG_CONFIG_HOME="$T/xdg"
  unset ERL_ZEN_ELVIS ERL_ZEN_DISABLE_ELVIS ERL_ZEN_ELVIS_TIMEOUT
  unset ELVIS_STUB_MODE ELVIS_STUB_SLEEP ELVIS_STUB_LOG
  F="$T/proj/src/m.erl"
  cp tests/fixtures/elvis/clean.erl "$F"
}
_ORIG_PATH="$PATH"

# hook <pre|post> <session> <file>: sets _rc, _out, _err
hook() {
  local json
  json="$(printf '{"session_id":"%s","cwd":"%s","tool_name":"Edit","tool_input":{"file_path":"%s"}}' "$2" "$T" "$3")"
  printf '%s' "$json" | bash "$HOOK" "$1" >"$T/out" 2>"$T/err"
  _rc=$?
  _out="$(cat "$T/out")"
  _err="$(cat "$T/err")"
}

# add_after <file> <exact line> <text>: insert text after the first matching line
add_after() {
  awk -v pat="$2" -v txt="$3" '{ print } !done && $0 == pat { print txt; done = 1 }' "$1" > "$1.new" && mv "$1.new" "$1"
}

test_non_erl_skipped() {
  setup
  echo hi > "$T/proj/README.md"
  hook post s1 "$T/proj/README.md"
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$_err" "stderr empty"
  hook pre s1 "$T/proj/README.md"
  assert_eq 0 "$_rc" "pre exit"
  assert_eq "" "$(ls "$ERL_ZEN_CACHE" 2>/dev/null)" "no cache dir made"
}

test_new_violation_reported() {
  setup
  hook pre s1 "$F"
  assert_eq 0 "$_rc" "pre exit"
  assert_eq "" "$_out$_err" "pre silent"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "post exit"
  assert_contains "$_err" "no_deep_nesting" "rule"
  assert_contains "$_err" "src/m.erl:5" "line"
  assert_contains "$_err" "erl-zen: elvis found 1 new issue(s) in src/m.erl" "header"
}

test_preexisting_ignored() {
  setup
  add_after "$F" "old() ->" "    %% VIOLATION no_deep_nesting"
  hook pre s1 "$F"
  add_after "$F" "-module(clean)." "%% unrelated"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$_err" "stderr empty"
}

test_preexisting_count_shown() {
  setup
  add_after "$F" "old() ->" "    %% VIOLATION no_deep_nesting"
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "1 pre-existing issue(s) ignored" "count"
}

test_line_shift_not_new() {
  setup
  add_after "$F" "old() ->" "    %% VIOLATION no_deep_nesting"
  hook pre s1 "$F"
  awk 'NR == 1 { print; for (i = 0; i < 5; i++) print ""; next } { print }' "$F" > "$F.new" && mv "$F.new" "$F"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
}

test_function_level_existing() {
  setup
  add_after "$F" "old() ->" "    %% VIOLATION max_function_length"
  hook pre s1 "$F"
  add_after "$F" "old() ->" "    X = 1,"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "same count"
  hook pre s1 "$F"
  add_after "$F" "old() ->" "    %% VIOLATION max_function_length"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "second marker"
  assert_contains "$_err" "found 1 new issue(s)" "exactly one"
}

test_new_file_empty_baseline() {
  setup
  N="$T/proj/src/fresh.erl"
  hook pre s1 "$N"
  assert_eq 0 "$_rc" "pre exit"
  cp "$F" "$N"
  add_after "$N" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$N"
  assert_eq 2 "$_rc" "post exit"
}

test_dedupe_twice() {
  setup
  cp "$F" "$T/orig.erl"
  local i
  for i in 1 2 3; do
    cp "$T/orig.erl" "$F"
    hook pre s1 "$F"
    add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
    hook post s1 "$F"
    if [ "$i" -lt 3 ]; then
      assert_eq 2 "$_rc" "cycle $i"
    else
      assert_eq 0 "$_rc" "cycle 3"
    fi
  done
}

test_missing_elvis_once() {
  setup
  local bin="$T/bin" t p
  mkdir -p "$bin"
  for t in bash git awk sed grep mkdir mktemp rm cat sleep dirname date cp mv tr sort wc head kill printf; do
    p="$(command -v "$t" 2>/dev/null)"
    case "$p" in /*) ln -sf "$p" "$bin/$t" ;; esac
  done
  PATH="$bin" hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "systemMessage" "message"
  assert_contains "$_out" "rebar3 escriptize" "install steps"
  PATH="$bin" hook post s1 "$F"
  assert_eq 0 "$_rc" "exit 2nd"
  assert_eq "" "$_out" "silent 2nd"
}

test_elvis_crash_not_blocking() {
  setup
  export ELVIS_STUB_MODE=crash
  hook pre s1 "$F"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "systemMessage" "message"
  assert_contains "$_out" "elvis failed" "text"
  assert_contains "$_out" "upgrade to 6.0.1 or newer" "6.0.0 hint"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit 2nd"
  assert_eq "" "$_out" "silent 2nd"
}

test_timeout_not_blocking() {
  setup
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  export ELVIS_STUB_SLEEP=3 ERL_ZEN_ELVIS_TIMEOUT=1
  local t0 t1
  t0="$(date +%s)"
  hook post s1 "$F"
  t1="$(date +%s)"
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "systemMessage" "note"
  [ $((t1 - t0)) -le 2 ] || _assert_fail "took $((t1 - t0)) s"
}

test_repo_config_preferred() {
  setup
  export ELVIS_STUB_LOG="$T/log"
  : > "$T/proj/elvis.config"
  hook pre s1 "$F"
  assert_contains "$(cat "$T/log")" "$T/proj/elvis.config" "repo config"
  rm "$T/proj/elvis.config"
  : > "$T/log"
  hook pre s1 "$F"
  assert_contains "$(cat "$T/log")" "$ROOT/config/elvis.config" "plugin config"
}

test_disabled() {
  setup
  export ERL_ZEN_DISABLE_ELVIS=1 ELVIS_STUB_LOG="$T/log"
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$_err" "silent"
  [ ! -e "$T/log" ] || _assert_fail "stub was called"
}

test_paths_with_spaces() {
  setup
  mkdir -p "$T/my app/src"
  : > "$T/my app/rebar.config"
  S="$T/my app/src/a b.erl"
  cp "$F" "$S"
  hook pre s1 "$S"
  add_after "$S" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$S"
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "src/a b.erl:5" "path"
}

test_vendored_skipped() {
  setup
  V="$T/proj/_build/default/lib/x/src/v.erl"
  mkdir -p "$(dirname "$V")"
  cp "$F" "$V"
  hook pre s1 "$V"
  add_after "$V" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$V"
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$_err" "silent"
  local ed="$(cat "$ERL_ZEN_CACHE/s1/edited" 2>/dev/null)"
  assert_not_contains "$ed" "v.erl" "not recorded"
}

test_sessions_isolated() {
  setup
  hook pre A "$F"
  hook pre B "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post B "$F"
  assert_eq 2 "$_rc" "B"
  hook post A "$F"
  assert_eq 2 "$_rc" "A reports own baseline"
  hook pre B "$F"
  hook post B "$F"
  assert_eq 0 "$_rc" "B re-baselined"
}

test_lone_file() {
  setup
  mkdir -p "$T/lone"
  L="$T/lone/l.erl"
  cp "$F" "$L"
  export ELVIS_STUB_LOG="$T/log"
  hook pre s1 "$L"
  add_after "$L" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$L"
  assert_eq 2 "$_rc" "exit"
  assert_contains "$(cat "$T/log")" "$ROOT/config/elvis.config" "plugin config"
}

test_records_edited() {
  setup
  : > "$T/proj/x.app.src"
  hook post s1 "$T/proj/rebar.config"
  assert_eq 0 "$_rc" "rebar.config"
  hook post s1 "$T/proj/x.app.src"
  assert_eq 0 "$_rc" "app.src"
  hook post s1 "$T/proj/x.app.src"
  local ed="$(cat "$ERL_ZEN_CACHE/s1/edited")"
  assert_contains "$ed" "$T/proj/rebar.config" "rebar.config"
  assert_contains "$ed" "$T/proj/x.app.src" "app.src"
  assert_eq 2 "$(printf '%s\n' "$ed" | wc -l | tr -d ' ')" "unique"
}

test_no_baseline_silent() {
  setup
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$_err" "silent"
}

test_stale_baseline_dropped() {
  setup
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  ELVIS_STUB_SLEEP=3 ERL_ZEN_ELVIS_TIMEOUT=1 hook pre s1 "$F"
  add_after "$F" "-module(clean)." "%% harmless"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
}

test_insert_function_before_spec_finding() {
  setup
  printf '%s\n' '-module(m).' '' 'old() ->' '    ok.' '' '-spec foo() -> ok. %% VIOLATION some_rule' 'foo() ->' '    ok.' > "$F"
  hook pre s1 "$F"
  printf '%s\n' '-module(m).' '' 'old() ->' '    ok.' '' 'mid() ->' '    ok.' '' '-spec foo() -> ok. %% VIOLATION some_rule' 'foo() ->' '    ok.' > "$F"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
}

test_renamed_function_not_new() {
  setup
  add_after "$F" "old() ->" "    %% VIOLATION max_function_length"
  hook pre s1 "$F"
  awk '{ sub(/^old\(\)/, "renamed()"); print }' "$F" > "$F.new" && mv "$F.new" "$F"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
}

test_umbrella_root_config() {
  setup
  mkdir -p "$T/umb/.git" "$T/umb/apps/x/src"
  : > "$T/umb/elvis.config"
  : > "$T/umb/apps/x/rebar.config"
  U="$T/umb/apps/x/src/u.erl"
  cp "$F" "$U"
  export ELVIS_STUB_LOG="$T/log"
  hook pre s1 "$U"
  assert_contains "$(cat "$T/log")" "$T/umb/elvis.config" "root config"
}

test_dir_named_deps_linted() {
  setup
  mkdir -p "$T/deps/proj/src"
  : > "$T/deps/proj/rebar.config"
  D="$T/deps/proj/src/d.erl"
  cp "$F" "$D"
  hook pre s1 "$D"
  add_after "$D" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$D"
  assert_eq 2 "$_rc" "exit"
}

_vendored_case() {
  # _vendored_case <dir relative to proj> : dep with own markers is skipped
  V="$T/proj/$1/src/v.erl"
  mkdir -p "$(dirname "$V")"
  cp "$F" "$V"
  hook pre s1 "$V"
  add_after "$V" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$V"
  assert_eq 0 "$_rc" "exit $1"
  assert_eq "" "$_err" "silent $1"
  local ed="$(cat "$ERL_ZEN_CACHE/s1/edited" 2>/dev/null)"
  assert_not_contains "$ed" "v.erl" "not recorded $1"
}

test_build_dep_with_rebar_config_skipped() {
  setup
  mkdir -p "$T/proj/_build/default/lib/x"
  : > "$T/proj/_build/default/lib/x/rebar.config"
  _vendored_case _build/default/lib/x
}

test_build_dep_with_git_skipped() {
  setup
  mkdir -p "$T/proj/_build/default/lib/y/.git"
  _vendored_case _build/default/lib/y
}

test_erlang_mk_dep_skipped() {
  setup
  mkdir -p "$T/proj/deps/x"
  : > "$T/proj/deps/x/erlang.mk"
  : > "$T/proj/deps/x/Makefile"
  _vendored_case deps/x
}

test_rebar_deps_with_git_skipped() {
  setup
  mkdir -p "$T/proj/.git" "$T/proj/deps/z/.git"
  : > "$T/proj/deps/z/rebar.config"
  _vendored_case deps/z
}

test_crash_with_colons_not_findings() {
  setup
  cat > "$T/bin_elvis" <<'EOS'
#!/bin/bash
echo "ERROR: rebar_core:bad_thing: crash"
exit 1
EOS
  chmod +x "$T/bin_elvis"
  export ERL_ZEN_ELVIS="$T/bin_elvis"
  hook pre s1 "$F"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "elvis failed" "failed message"
}

test_rename_plus_new_reports_one() {
  setup
  add_after "$F" "old() ->" "    %% VIOLATION max_function_length"
  hook pre s1 "$F"
  awk '{ sub(/^old\(\)/, "renamed()"); print }' "$F" > "$F.new" && mv "$F.new" "$F"
  add_after "$F" "start() ->" "    %% VIOLATION max_function_length"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "found 1 new issue(s)" "exactly one"
}

# rule_cfg <text>: writes the project's .erl-zen.config
rule_cfg() { printf '%s\n' "$1" > "$T/proj/.erl-zen.config"; }

test_rule_config_drops_disabled_rule() {
  setup
  rule_cfg '{disable, ["STY-01"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$_err" "STY-01 finding dropped"
}

test_rule_config_keeps_other_rules() {
  setup
  rule_cfg '{disable, ["STY-01"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_debug_call"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "exit"
  assert_contains "$_err" "no_debug_call" "STY-28 still reported"
}

test_rule_config_shared_elvis_rule() {
  setup
  # no_common_caveats_call backs both OTP-09 and EFF-19.
  rule_cfg '{disable, ["OTP-09"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_common_caveats_call"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "one of two IDs off: still reported"
  setup
  rule_cfg '{disable, ["OTP-09", "EFF-19"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_common_caveats_call"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "both IDs off: dropped"
}

test_rule_config_comments_ignored() {
  setup
  rule_cfg '%% {disable, ["STY-01"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "commented-out disable has no effect"
}

test_rule_config_multiline_and_unknown_id() {
  setup
  rule_cfg '{disable, [
    "STY-01",  % too strict for this repo
    "XYZ-99"
]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_contains "$_out" "XYZ-99" "unknown ID noted"
  hook pre s1 "$F"
  hook post s1 "$F"
  assert_not_contains "$_out" "XYZ-99" "noted once"
}

test_rule_config_team_rule_not_unknown() {
  setup
  mkdir -p "$T/proj/docs"
  printf '%s\n' '### TEAM-01 Log with the team logger' '- **Elvis:** not lintable' > "$T/proj/docs/team.md"
  rule_cfg '{extra_rules, ["docs/team.md"]}.
{disable, ["TEAM-01"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "other findings still reported"
  assert_not_contains "$_out" "TEAM-01" "team rule ID is not reported as unknown"
}

test_rule_config_team_rule_elvis_check() {
  setup
  mkdir -p "$T/proj/docs"
  # TEAM-01 also maps to no_deep_nesting, like STY-01.
  printf '%s\n' '### TEAM-01 No nested case' '- **Elvis:** `no_deep_nesting`' > "$T/proj/docs/team.md"
  rule_cfg '{extra_rules, ["docs/team.md"]}.
{disable, ["STY-01"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 2 "$_rc" "team rule still on: reported"
  setup
  mkdir -p "$T/proj/docs"
  printf '%s\n' '### TEAM-01 No nested case' '- **Elvis:** `no_deep_nesting`' > "$T/proj/docs/team.md"
  rule_cfg '{extra_rules, ["docs/team.md"]}.
{disable, ["STY-01", "TEAM-01"]}.'
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "both off: dropped"
}

test_rule_config_user_file() {
  setup
  mkdir -p "$XDG_CONFIG_HOME/erl-zen"
  printf '%s\n' '{disable, ["STY-01"]}.' > "$XDG_CONFIG_HOME/erl-zen/config"
  hook pre s1 "$F"
  add_after "$F" "start() ->" "    %% VIOLATION no_deep_nesting"
  hook post s1 "$F"
  assert_eq 0 "$_rc" "exit"
  assert_eq "" "$_err" "turned off in the user file"
}

run_tests
