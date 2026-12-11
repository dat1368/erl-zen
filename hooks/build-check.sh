#!/bin/bash
# erl-zen end-of-turn build check. Usage: build-check.sh, Stop/SubagentStop JSON on stdin.
# Compiles (plus xref, opt-in dialyzer) the projects whose Erlang files were
# edited this session. Errors in the edited code: exit 2 + stderr, so Claude
# fixes them. Never blocks on timeouts, missing tools or after 3 attempts.

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

[ "${ERL_ZEN_DISABLE_BUILD:-}" = 1 ] && exit 0

input="$(cat)"
sid="$(json_get "$input" session_id)"
[ -n "$sid" ] || sid=default
active="$(json_get_bool "$input" stop_hook_active)"
cache="$(cache_dir "$sid")"
edited="$cache/edited"
[ -s "$edited" ] || exit 0

tmp="$cache/.btmp.$$"
trap 'rm -f "$tmp".*' EXIT

# Edited files, minus anything vendored (defence; elvis-check already skips it).
: > "$tmp.files"
while IFS= read -r f || [ -n "$f" ]; do
  [ -n "$f" ] || continue
  case "$f" in */_build/*|*/_checkouts/*) continue ;; esac
  printf '%s\n' "$f" >> "$tmp.files"
done < "$edited"
if [ ! -s "$tmp.files" ]; then
  : > "$edited"
  exit 0
fi

# Loop cap.
count=0
[ "$active" = true ] && [ -f "$cache/stop-count" ] && count="$(cat "$cache/stop-count" 2>/dev/null)"
case "$count" in ''|*[!0-9]*) count=0 ;; esac
count=$((count + 1))
printf '%s\n' "$count" > "$cache/stop-count" 2>/dev/null || exit 0
if [ "$count" -gt 3 ]; then
  system_message "erl-zen: build check gave up after 3 attempts"
  exit 0
fi

secs="${ERL_ZEN_BUILD_TIMEOUT:-120}"

# build_root <file>: outermost dir (up to the git toplevel) holding a
# rebar.config or erlang.mk, so an umbrella app builds from the umbrella root;
# project_root when there is none. A .git directly under deps/ is a
# dependency's own, not the toplevel.
build_root() {
  local file="$1" d outer="" parent
  case "$file" in /*) ;; *) file="$PWD/$file" ;; esac
  d="${file%/*}"
  [ -n "$d" ] || d="/"
  while :; do
    { [ -e "$d/rebar.config" ] || [ -e "$d/erlang.mk" ]; } && outer="$d"
    if [ -e "$d/.git" ]; then
      parent="${d%/*}"
      [ "${parent##*/}" = deps ] || break
    fi
    [ "$d" = "/" ] && break
    d="${d%/*}"
    [ -n "$d" ] || d="/"
  done
  if [ -n "$outer" ]; then printf '%s' "$outer"; else project_root "$file"; fi
}

# limit_lines <file>: first 20 lines, then "and K more".
limit_lines() {
  local n
  n="$(wc -l < "$1" | tr -d ' ')"
  head -n 20 "$1"
  [ "$n" -gt 20 ] && printf 'and %s more\n' "$((n - 20))"
  return 0
}

# strip_ansi <file>: rewrites the file without ANSI escape sequences (rebar3
# colours its output even when piped).
strip_ansi() {
  awk 'BEGIN { re = sprintf("%c", 27) "\\[[0-9;]*[A-Za-z]" } { gsub(re, ""); print }' "$1" > "$1.s" \
    && cat "$1.s" > "$1"
  rm -f "$1.s"
}

# compile_filter <mode> <rels-file> <out-file>: out-file is ANSI-free. Reads
# classic `file:N: message` lines and rebar3 rich boxes (`┌─ file:`, a
# `N │` gutter line, a `╰── message` marker; several markers per box) and
# prints `file:N: message`. Mode fail keeps every finding, except warnings of
# files that were not edited; mode ok keeps only warnings of edited files.
compile_filter() {
  awk -F: -v mode="$1" '
    BEGIN { top = "┌─ "; bar = "│"; mark = "╰──"; file = ""; ln = 0 }
    FNR == NR { if ($0 != "") rel[++n] = $0; next }
    {
      cand = ""
      if (index($0, top) > 0) {
        file = substr($0, index($0, top) + length(top))
        sub(/[ \t]*$/, "", file); sub(/:$/, "", file); sub(/^\.\//, "", file)
        ln = 0
        next
      }
      if (match($0, /^ *[0-9]+ /) && index($0, bar) == RLENGTH + 1) {
        ln = substr($0, 1, RLENGTH) + 0
        next
      }
      if (index($0, mark) > 0) {
        if (file == "" || ln == 0) next
        msg = substr($0, index($0, mark) + length(mark))
        sub(/^[ \t]+/, "", msg); sub(/[ \t]+$/, "", msg)
        cand = file ":" ln ": " msg
        p = file
      } else if (index($0, bar) == 0 && $0 ~ /:[0-9]+:/) {
        cand = $0
        p = $1; sub(/^\.\//, "", p)
      } else next
      m = 0
      for (i = 1; i <= n; i++) {
        r = rel[i]
        if (p == r || (length(p) > length(r) && substr(p, length(p) - length(r)) == "/" r)) { m = 1; break }
      }
      if (index(cand, "Warning:") > 0) { if (m) print cand }
      else if (mode == "fail") print cand
    }' "$2" "$3"
}

# mention_filter <tokens-file> <out-file>: lines mentioning an edited path or
# module as a whole word.
mention_filter() {
  awk '
    FNR == NR { if ($0 != "") tok[++n] = $0; next }
    index($0, "===>") { next }
    {
      for (i = 1; i <= n; i++) {
        t = tok[i]; s = $0; off = 0
        while ((k = index(s, t)) > 0) {
          pre = (off + k > 1) ? substr($0, off + k - 1, 1) : ""
          post = substr($0, off + k + length(t), 1)
          if (pre !~ /[A-Za-z0-9_]/ && post !~ /[A-Za-z0-9_]/) { print; next }
          off += k; s = substr(s, k + 1)
        }
      }
    }' "$1" "$2"
}

# run_step <root> <cmd...>: output in $tmp.out; returns the exit code.
run_step() {
  local root="$1"
  shift
  (cd "$root" && run_with_timeout "$secs" "$@") > "$tmp.out" 2>&1
}

# check_root <root>: appends to $tmp.report on findings. Returns 0 clean,
# 1 findings, 2 timeout, 3 tool missing, 4 tool crashed (exit 127).
check_root() {
  local root="$1" tool step rc f rel base plt
  tool="$(build_tool "$root")"
  case "$tool" in
    rebar3) command -v rebar3 >/dev/null 2>&1 || return 3 ;;
    erlang.mk) command -v make >/dev/null 2>&1 || return 3 ;;
  esac
  : > "$tmp.rels"
  : > "$tmp.toks"
  while IFS= read -r f; do
    [ "$(build_root "$f")" = "$root" ] || continue
    rel="${f#"$root"/}"
    printf '%s\n' "$rel" >> "$tmp.rels"
    printf '%s\n' "$rel" >> "$tmp.toks"
    case "$rel" in
      *.erl) base="${rel##*/}"; printf '%s\n' "${base%.erl}" >> "$tmp.toks" ;;
    esac
  done < "$tmp.files"

  # step <label> <mode> <cmd...>; mode compile | mention
  step() {
    local label="$1" mode="$2"
    shift 2
    run_step "$root" "$@"
    rc=$?
    strip_ansi "$tmp.out"
    [ "$rc" = 124 ] && return 2
    if [ "$rc" = 127 ]; then
      printf '%s crashed in %s:\n' "$1" "$root" > "$tmp.crash"
      tail -n 20 "$tmp.out" >> "$tmp.crash"
      return 4
    fi
    if [ "$mode" = compile ]; then
      if [ "$rc" != 0 ]; then
        compile_filter fail "$tmp.rels" "$tmp.out" > "$tmp.find"
        # A failure with no file:line lines (broken config, missing dep).
        [ -s "$tmp.find" ] || tail -n 20 "$tmp.out" > "$tmp.find"
        [ -s "$tmp.find" ] || echo "(no output, exit $rc)" > "$tmp.find"
      else
        compile_filter ok "$tmp.rels" "$tmp.out" > "$tmp.find"
      fi
    else
      mention_filter "$tmp.toks" "$tmp.out" > "$tmp.find"
    fi
    [ -s "$tmp.find" ] || return 0
    {
      printf 'erl-zen: build check failed (%s) in %s:\n' "$label" "$root"
      limit_lines "$tmp.find"
    } >> "$tmp.report"
    return 1
  }

  case "$tool" in
    rebar3)
      step "rebar3 compile" compile rebar3 compile || return $?
      if grep -q xref_checks "$root/rebar.config" 2>/dev/null; then
        step "rebar3 xref" mention rebar3 xref || return $?
      fi
      if [ "${ERL_ZEN_DIALYZER:-}" = 1 ]; then
        plt=0
        for f in "$root"/_build/default/*_plt; do [ -e "$f" ] && plt=1; done
        if [ "$plt" = 1 ]; then
          step "rebar3 dialyzer" mention rebar3 dialyzer || return $?
        fi
      fi
      ;;
    erlang.mk)
      step "make" compile make || return $?
      run_step "$root" make -n xref
      rc=$?
      [ "$rc" = 124 ] && return 2
      if [ "$rc" = 0 ]; then
        step "make xref" mention make xref || return $?
      fi
      if [ "${ERL_ZEN_DIALYZER:-}" = 1 ] && [ -e "$root/.${root##*/}.plt" ]; then
        step "make dialyze" mention make dialyze || return $?
      fi
      ;;
  esac
  return 0
}

roots=""
while IFS= read -r f; do
  r="$(build_root "$f")"
  printf '%s\n' "$roots" | grep -Fxq -- "$r" || roots="$roots$r"$'\n'
done < "$tmp.files"

: > "$tmp.report"
: > "$tmp.done"      # roots whose edited entries can be dropped
notes=""
while IFS= read -r root; do
  [ -n "$root" ] || continue
  if [ "$(build_tool "$root")" = none ]; then
    printf '%s\n' "$root" >> "$tmp.done"
    continue
  fi
  check_root "$root"
  case $? in
    0) printf '%s\n' "$root" >> "$tmp.done" ;;
    2) notes="$notes$(printf 'erl-zen: build check timed out in %s after %ss; skipping.\n' "$root" "$secs")"$'\n' ;;
    3)
      printf '%s\n' "$root" >> "$tmp.done"
      notes="$notes$(printf 'erl-zen: build tool not found for %s; skipping.\n' "$root")"$'\n' ;;
    4) notes="$notes$(printf 'erl-zen: '; cat "$tmp.crash")"$'\n' ;;
  esac
done <<EOF2
$roots
EOF2

# Drop edited entries of roots that passed (or are not buildable).
: > "$tmp.keep"
while IFS= read -r f || [ -n "$f" ]; do
  [ -n "$f" ] || continue
  grep -Fxq -- "$(build_root "$f")" "$tmp.done" || printf '%s\n' "$f" >> "$tmp.keep"
done < "$edited"
cat "$tmp.keep" > "$edited"

if [ -s "$tmp.report" ]; then
  { cat "$tmp.report"; [ -n "$notes" ] && printf '%s' "$notes"; echo "Fix these before finishing."; } >&2
  exit 2
fi
[ -s "$edited" ] || printf '0\n' > "$cache/stop-count"
[ -n "$notes" ] && system_message "${notes%$'\n'}"
exit 0
