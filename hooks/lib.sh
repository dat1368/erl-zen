#!/bin/bash
# Shared helpers for the erl-zen hooks. Source it; it defines functions only
# and changes no shell options. Works on bash 3.2 and 5, without jq or python.

# _json_after_key <json> <key>: prints the text after the first `"key" :`
# (leading whitespace trimmed); prints nothing if the key is absent.
_json_after_key() {
  local rest="$1" key="$2" tail
  while :; do
    case "$rest" in
      *"\"$key\""*) rest="${rest#*\"$key\"}" ;;
      *) return 0 ;;
    esac
    tail="$rest"
    while :; do
      case "$tail" in
        [[:space:]]*) tail="${tail#?}" ;;
        *) break ;;
      esac
    done
    case "$tail" in
      :*)
        tail="${tail#:}"
        while :; do
          case "$tail" in
            [[:space:]]*) tail="${tail#?}" ;;
            *) break ;;
          esac
        done
        printf '%s' "$tail"
        return 0
        ;;
    esac
  done
}

# json_get <json> <key>: string value of the first "key": "value" pair, anywhere.
json_get() {
  local v out="" c next
  v="$(_json_after_key "$1" "$2")"
  case "$v" in
    \"*) v="${v#\"}" ;;
    *) return 0 ;;
  esac
  while [ -n "$v" ]; do
    c="${v:0:1}"
    if [ "$c" = '"' ]; then
      break
    elif [ "$c" = '\' ]; then
      next="${v:1:1}"
      v="${v:2}"
      case "$next" in
        n) out="$out"$'\n' ;;
        t) out="$out"$'\t' ;;
        r) out="$out"$'\r' ;;
        b|f) ;;
        *) out="$out$next" ;;
      esac
    else
      out="$out$c"
      v="${v:1}"
    fi
  done
  printf '%s' "$out"
}

# json_get_bool <json> <key>: true or false (false when absent or not true).
json_get_bool() {
  local v
  v="$(_json_after_key "$1" "$2")"
  case "$v" in
    true*) printf 'true' ;;
    *) printf 'false' ;;
  esac
}

# project_root <file_path>: nearest ancestor with rebar.config, erlang.mk or
# .git; the file's own directory when there is none.
project_root() {
  local f="$1" d own
  case "$f" in
    /*) ;;
    *) f="$PWD/$f" ;;
  esac
  own="${f%/*}"
  [ -n "$own" ] || own="/"
  d="$own"
  while :; do
    if [ -e "$d/rebar.config" ] || [ -e "$d/erlang.mk" ] || [ -e "$d/.git" ]; then
      printf '%s' "$d"
      return 0
    fi
    [ "$d" = "/" ] && break
    d="${d%/*}"
    [ -n "$d" ] || d="/"
  done
  printf '%s' "$own"
}

# build_tool <root>: rebar3 | erlang.mk | none
build_tool() {
  if [ -e "$1/rebar.config" ]; then
    printf 'rebar3'
  elif [ -e "$1/erlang.mk" ]; then
    printf 'erlang.mk'
  else
    printf 'none'
  fi
}

# is_vendored <file_path>: exit 0 if a path segment is _build, deps or _checkouts.
is_vendored() {
  case "/$1" in
    */_build/*|*/deps/*|*/_checkouts/*) return 0 ;;
    *) return 1 ;;
  esac
}

# cache_dir <session_id>: creates and prints the per-session cache directory.
cache_dir() {
  local d="${ERL_ZEN_CACHE:-$HOME/.cache/erl-zen}/$1"
  mkdir -p "$d"
  printf '%s' "$d"
}

# path_key <file_path>: stable, filename-safe key for an absolute path.
path_key() {
  local f="$1"
  case "$f" in
    /*) ;;
    *) f="$PWD/$f" ;;
  esac
  printf '%s' "$f" | git hash-object --stdin
}

# run_with_timeout <seconds> <cmd...>: the command's exit code, or 124 on
# timeout. The command runs in its own process group (job control inside a
# subshell, so the caller's shell options are untouched); on timeout the whole
# group gets TERM, then KILL after a 1 s grace period.
run_with_timeout() {
  local secs="$1" flag
  shift
  flag="$(mktemp "${TMPDIR:-/tmp}/erlzen.XXXXXX")" || return 1
  (
    set -m
    "$@" &
    cpid=$!
    (
      sleep "$secs" &
      spid=$!
      trap 'kill "$spid" 2>/dev/null; exit 0' TERM
      wait "$spid"
      echo timeout > "$flag"
      kill -TERM -- "-$cpid" 2>/dev/null || kill -TERM "$cpid" 2>/dev/null
      sleep 1 &
      spid=$!
      wait "$spid"
      kill -KILL -- "-$cpid" 2>/dev/null || kill -KILL "$cpid" 2>/dev/null
    ) >/dev/null 2>&1 &
    wpid=$!
    wait "$cpid" 2>/dev/null
    rc=$?
    kill "$wpid" 2>/dev/null
    wait "$wpid" 2>/dev/null
    if [ -s "$flag" ]; then
      kill -KILL -- "-$cpid" 2>/dev/null
      rc=124
    fi
    rm -f "$flag"
    exit "$rc"
  )
}

# fn_at_line <file> <line>: bare name of the function enclosing <line>, or -.
fn_at_line() {
  awk -v target="$2" '
    NR > target { exit }
    /^[a-z][A-Za-z0-9_@]*\(/ { s = $0; sub(/\(.*/, "", s); name = s; next }
    /^\047[^\047]+\047\(/ { s = $0; sub(/^\047/, "", s); sub(/\047\(.*/, "", s); name = s; next }
    END { print (name == "" ? "-" : name) }
  ' "$1"
}

# system_message <text>: {"systemMessage": "<escaped text>"}
system_message() {
  # Char loop: no ${var//pat/repl}, whose replacement quoting differs between
  # bash 3.2 and 5.2 (patsub_replacement).
  local t="$1" out="" c
  while [ -n "$t" ]; do
    c="${t:0:1}"
    t="${t:1}"
    case "$c" in
      '\') out="$out"'\\' ;;
      '"') out="$out"'\"' ;;
      $'\n') out="$out"'\n' ;;
      $'\t') out="$out"'\t' ;;
      $'\r') out="$out"'\r' ;;
      *) out="$out$c" ;;
    esac
  done
  printf '{"systemMessage": "%s"}\n' "$out"
}

# rule_config_ids <config>: rule IDs listed under {disable, [...]} in an
# .erl-zen.config file, one per line. % comments are ignored.
rule_config_ids() {
  sed 's/%.*//' "$1" 2>/dev/null | tr '\n' ' ' \
    | grep -oE '\{[[:space:]]*disable[[:space:]]*,[[:space:]]*\[[^]]*\]' \
    | grep -oE '[A-Z]+-[0-9]+' | sort -u
}

# rule_config_extra <config>: the files listed under {extra_rules, [...]} in an
# .erl-zen.config file, one per line, relative paths resolved against the
# config file's directory. % comments are ignored; missing files are kept.
rule_config_extra() {
  local dir f
  dir="$(cd "$(dirname "$1")" 2>/dev/null && pwd -P)" || return 0
  sed 's/%.*//' "$1" 2>/dev/null | tr '\n' ' ' \
    | grep -oE '\{[[:space:]]*extra_rules[[:space:]]*,[[:space:]]*\[[^]]*\]' \
    | grep -oE '"[^"]+"' | tr -d '"' \
    | while IFS= read -r f; do
        case "$f" in /*) printf '%s\n' "$f" ;; *) printf '%s\n' "$dir/$f" ;; esac
      done
}

# disabled_elvis_rules <refs dir> <ids file> [extra rule files...]: prints
# "R<TAB>rule" for each elvis rule whose every rule ID is in <ids file>, and
# "U<TAB>id" for each ID in <ids file> that neither the references nor an
# extra rule file defines. Missing extra files are skipped.
disabled_elvis_rules() {
  local refs="$1" ids="$2" f
  [ -d "$refs" ] || return 0
  shift 2
  local files=("$refs"/*.md)
  for f in "$@"; do [ -f "$f" ] && files+=("$f"); done
  awk '
    FILENAME == ARGV[1] { if ($0 != "") dis[$0] = 1; next }
    /^### [A-Z]+-[0-9]+ / { id = $2; known[id] = 1; next }
    /^- \*\*Elvis:\*\*/ {
      s = $0
      while (match(s, /`[a-z_]+`/)) {
        r = substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH)
        tot[r]++; if (id in dis) off[r]++
      }
    }
    END {
      for (r in tot) if (off[r] == tot[r]) print "R\t" r
      for (i in dis) if (!(i in known)) print "U\t" i
    }' "$ids" "${files[@]}"
}
