#!/bin/bash
# End-to-end test with the real elvis and rebar3 on PATH (not part of tests/run.sh).
# Prints SKIP and exits 0 when either tool is missing or rebar3 does not run.
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

ROOT="$PWD"
if ! command -v elvis >/dev/null 2>&1 || ! command -v rebar3 >/dev/null 2>&1 \
  || ! rebar3 version >/dev/null 2>&1; then
  echo "SKIP integration: elvis and a working rebar3 are required"
  exit 0
fi

_base="$(mktemp -d)"
trap 'rm -rf "$_base"' EXIT
APP="$_base/my app"
cp -R tests/fixtures/rebar3_app "$APP"
export ERL_ZEN_CACHE="$_base/cache"
export CLAUDE_PLUGIN_ROOT="$ROOT"
FILE="$APP/src/demo.erl"

# run_hook <script> [args]: stdin JSON as Claude Code sends it; sets _rc, _err
run_hook() {
  local script="$1"; shift
  printf '{"session_id":"it1","cwd":"%s","tool_name":"Edit","tool_input":{"file_path":"%s"},"stop_hook_active":false}' \
    "$APP" "$FILE" | "$ROOT/hooks/$script" "$@" >"$_base/out" 2>"$_base/err"
  _rc=$?
  _err="$(cat "$_base/err")"; [ -n "$DBG" ] && echo "[$script rc=$_rc] $_err" >&2
}

test_hooks_json_parses() {
  assert_exit 0 "hooks.json parses and has the three events" -- \
    erl -noshell -eval '
      {ok, B} = file:read_file("hooks/hooks.json"),
      #{<<"hooks">> := H} = json:decode(B),
      [<<"PostToolUse">>, <<"PreToolUse">>, <<"Stop">>] = lists:sort(maps:keys(H)),
      halt(0).' -eval 'halt(1)'
}

test_scripts_executable() {
  assert_exit 0 "elvis-check.sh executable" -- test -x hooks/elvis-check.sh
  assert_exit 0 "build-check.sh executable" -- test -x hooks/build-check.sh
}

test_end_to_end() {
  run_hook elvis-check.sh pre
  assert_eq 0 "$_rc" "pre exits 0"

  cat >> "$FILE" <<'EOF'

nest(A, B, C) ->
    case A of
        1 ->
            case B of
                1 ->
                    case C of
                        1 -> ok;
                        _ -> no
                    end;
                _ -> no
            end;
        _ -> no
    end.
EOF
  run_hook elvis-check.sh post
  assert_eq 2 "$_rc" "post exits 2 on nesting"
  assert_contains "$_err" "no_deep_nesting" "post names no_deep_nesting"

  printf '\nbroken( -> ok.\n' >> "$FILE"
  run_hook build-check.sh
  assert_eq 2 "$_rc" "build-check exits 2 on syntax error"
  assert_contains "$_err" "demo.erl:" "build-check names demo.erl:<line>"

  # fix both: restore the original file
  cp tests/fixtures/rebar3_app/src/demo.erl "$FILE"
  run_hook elvis-check.sh post
  assert_eq 0 "$_rc" "post exits 0 after fix"
  run_hook build-check.sh
  assert_eq 0 "$_rc" "build-check exits 0 after fix"
}

# Non-UTF-8 locale (Docker, cron, SSH with no LANG): on OTP 27+ rebar3 prints
# its error box as \x{2502} escapes; the build check must still block.
test_build_check_c_locale() {
  local app="$_base/c locale" rc err
  cp -R tests/fixtures/rebar3_app "$app"
  printf '\nbroken( -> ok.\n' >> "$app/src/demo.erl"
  mkdir -p "$ERL_ZEN_CACHE/itc"
  printf '%s\n' "$app/src/demo.erl" > "$ERL_ZEN_CACHE/itc/edited"
  err="$(printf '{"session_id":"itc","cwd":"%s","stop_hook_active":false}' "$app" \
    | env -u LANG -u LC_CTYPE -u LC_MESSAGES LC_ALL=C "$ROOT/hooks/build-check.sh" 2>&1 >/dev/null)"
  rc=$?
  assert_eq 2 "$rc" "build-check exits 2 under LC_ALL=C"
  assert_contains "$err" "src/demo.erl:" "names demo.erl:<line>"
}

test_elvis_parsable_output_works() {
  local d="$_base/parsable" out rc
  mkdir -p "$d"
  cp tests/fixtures/rebar3_app/src/demo.erl "$d/demo.erl"
  cat >> "$d/demo.erl" <<'EOF2'

nest(A, B, C) ->
    case A of
        1 ->
            case B of
                1 ->
                    case C of
                        1 -> ok;
                        _ -> no
                    end;
                _ -> no
            end;
        _ -> no
    end.
EOF2
  out="$(cd "$d" && elvis rock --output-format parsable --config "$ROOT/config/elvis.config" demo.erl 2>&1)"
  rc=$?
  if printf '%s' "$out" | grep -q badarg; then
    _assert_fail "elvis release 6.0.0 has the --output-format parsable bug, use master >= 4aa2540"
    return 1
  fi
  assert_eq 1 "$rc" "elvis exits 1 on a violation"
  assert_exit 0 "parsable line file:LINE:rule:" -- grep -Eq '^(\./)?demo\.erl:[0-9]+:[a-z_]+:' <<<"$out"
}

test_fixture_stays_clean() {
  assert_exit 1 "no _build in the fixture" -- test -e tests/fixtures/rebar3_app/_build
}

run_tests
