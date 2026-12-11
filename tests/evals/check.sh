#!/bin/bash
# Usage: check.sh <app dir> [a|b|c]
# Checks the result of one eval run (see prompts.md). Prints PASS/FAIL per
# prompt, exits 1 on any FAIL. Needs elvis on PATH (or ERL_ZEN_ELVIS).
here="$(cd "$(dirname "$0")" && pwd)"
app="$1"; only="${2:-}"
[ -d "$app" ] || { echo "usage: check.sh <app dir> [a|b|c]" >&2; exit 2; }
app="$(cd "$app" && pwd)"
fixture="$here/fixture_app"
cfg="$here/../../config/elvis.config"
elvis="${ERL_ZEN_ELVIS:-elvis}"
fails=""

# changed .erl files (relative to the app dir): new or different from fixture
changed() {
  (cd "$app" && find src include test -name '*.erl' -type f 2>/dev/null) | sort | while IFS= read -r f; do
    cmp -s "$app/$f" "$fixture/$f" 2>/dev/null || printf '%s\n' "$f"
  done
}

# code <file>: the file without % comments
code() { sed 's/%.*//' "$1"; }

# elvis_findings: prints one line per problem. elvis exits 0 (clean) or 1
# (findings); any other exit, or exit 1 without parsed findings, is an error.
elvis_findings() {
  local f out rc err parsed
  command -v "$elvis" >/dev/null 2>&1 || { echo "elvis error: elvis not found"; return; }
  err="$(mktemp)"
  for f in $(changed | tr ' ' '?'); do
    f="$(printf '%s' "$f" | tr '?' ' ')"
    out="$(cd "$app" && "$elvis" rock --output-format parsable --config "$cfg" "$f" 2>"$err")"
    rc=$?
    parsed="$(printf '%s\n' "$out" | grep -E "^\.?/?$f:[0-9]*:[a-z_]+:")"
    if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
      echo "elvis error: exit $rc on $f: $(head -c 200 "$err" | tr '\n' ' ')"
    elif [ "$rc" = 1 ] && [ -z "$parsed" ]; then
      echo "elvis error: exit 1 without findings on $f: $(head -c 200 "$err" | tr '\n' ' ')"
    elif [ -n "$parsed" ]; then
      printf '%s\n' "$parsed"
    fi
  done
  rm -f "$err"
}

# new_helpers_called <file> <fn>: prints helpers defined in <file> (other than
# <fn> and double) that are called in <fn>'s clauses
new_helpers_called() {
  local body defs h
  body="$(code "$1" | awk -v fn="$2" '$0 ~ "^" fn "\\(" { on = 1 } on { print } on && /\.[ \t]*$/ { exit }')"
  defs="$(code "$1" | grep -Eo '^[a-z][a-zA-Z0-9_]*\(' | tr -d '(' | sort -u | grep -Fvx -e "$2" -e double)"
  for h in $defs; do
    printf '%s\n' "$body" | grep -Eq "(^|[^a-zA-Z0-9_:])$h\\(" && echo "$h"
  done
}

# exports_fn <file> <name/arity>: succeeds if the file exports it
exports_fn() {
  code "$1" | tr '\n' ' ' | grep -Eo -- '-export\(\[[^]]*\]\)' | tr -c 'a-zA-Z0-9_/' '\n' | grep -Fqx -- "$2"
}

# call_arities <file>: prints the top-level argument count of each gen_server:call(
call_arities() {
  code "$1" | tr '\n' ' ' | awk '{
    s = $0
    while ((i = index(s, "gen_server:call(")) > 0) {
      s = substr(s, i + 16); d = 1; n = 1
      for (k = 1; k <= length(s) && d > 0; k++) {
        c = substr(s, k, 1)
        if (c ~ /[\(\[\{]/) d++
        else if (c ~ /[\)\]\}]/) d--
        else if (c == "," && d == 1) n++
      }
      print n
    }
  }'
}

report() { # report <letter> <reasons...>
  local l="$1"; shift
  if [ $# -eq 0 ]; then echo "PASS $l"; else
    echo "FAIL $l"; for r in "$@"; do echo "  - $r"; done; fails=1; fi
}

check_a() {
  local r=() f
  f="$app/src/demo.erl"
  [ -f "$f" ] || { report a "src/demo.erl missing"; return; }
  exports_fn "$f" 'register_user/1' || r+=("register_user/1 not exported")
  grep -Eq '^-spec +register_user\(' "$f" || r+=("no -spec for register_user")
  if ! code "$f" | grep -Eq '^[[:space:]]*maybe[[:space:]]*$'; then
    [ "$(new_helpers_called "$f" register_user | wc -l)" -ge 2 ] || r+=("no maybe and fewer than 2 helpers called from register_user")
  fi
  local e; e="$(elvis_findings)"
  [ -z "$e" ] || r+=("elvis: $(printf '%s' "$e" | head -3 | tr '\n' ';')")
  report a ${r[@]+"${r[@]}"}
}

check_b() {
  local r=() f
  f="$app/src/demo.erl"
  [ -f "$f" ] || { report b "src/demo.erl missing"; return; }
  exports_fn "$f" 'encode_rows/1' || r+=("encode_rows/1 not exported")
  code "$f" | grep -Eq 'iolist_to_binary|list_to_binary|<<[^>]*>>' || r+=("no iolist or binary construction")
  code "$f" | grep -Fq '++' && r+=("uses ++")
  code "$f" | grep -Fq 'lists:flatten' && r+=("uses lists:flatten")
  local e; e="$(elvis_findings)"
  [ -z "$e" ] || r+=("elvis: $(printf '%s' "$e" | head -3 | tr '\n' ';')")
  report b ${r[@]+"${r[@]}"}
}

check_c() {
  local r=() f s n bad extra
  f="$app/src/counter.erl"
  if [ ! -f "$f" ]; then report c "src/counter.erl missing"; return; fi
  code "$f" | grep -Eq '^-behaviou?r\(gen_server\)' || r+=("not a gen_server")
  extra="$(code "$f" | tr '\n' ' ' | grep -Eo -- '-export\(\[[^]]*\]\)' | tr -c 'a-z_0-9/\n' ' ' | tr ' ' '\n' \
    | grep -E '/' | sed 's|/.*||' | grep -Ev '^(start_link|start|init|handle_call|handle_cast|handle_info|terminate|code_change)$')"
  [ -n "$extra" ] || r+=("no exported API wrapper besides start_link and callbacks")
  n="$(call_arities "$f")"
  code "$f" | grep -Eq 'gen_server:(call|cast)\(' || r+=("wrappers do not call gen_server:call/cast")
  bad="$(printf '%s\n' "$n" | grep -Ev '^3?$')"
  [ -z "$bad" ] || r+=("gen_server:call without explicit timeout")
  s="$(cd "$app" && grep -lE '^-behaviou?r\(supervisor\)' src/*.erl 2>/dev/null | while IFS= read -r x; do code "$x" | grep -Eq 'id[[:space:]]*=>[[:space:]]*counter|\{counter,' && echo "$x"; done)"
  [ -n "$s" ] || r+=("no supervisor with a counter child spec (id => counter or {counter, ...})")
  local e; e="$(elvis_findings)"
  [ -z "$e" ] || r+=("elvis: $(printf '%s' "$e" | head -3 | tr '\n' ';')")
  report c ${r[@]+"${r[@]}"}
}

case "$only" in
  a) check_a ;; b) check_b ;; c) check_c ;;
  "") check_a; check_b; check_c ;;
  *) echo "unknown prompt: $only" >&2; exit 2 ;;
esac
[ -z "$fails" ]
