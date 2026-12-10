#!/bin/bash
# erl-zen elvis edit hook. Usage: elvis-check.sh pre|post, hook JSON on stdin.
# pre  records the elvis findings of the file before the edit (baseline).
# post reports only findings the edit introduced (exit 2 + stderr), never blocks
# on missing elvis, elvis crashes or timeouts.

mode="${1:-}"
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"
plugin_root="${CLAUDE_PLUGIN_ROOT:-$(dirname "$here")}"
TAB=$'\t'

[ "$mode" = pre ] || [ "$mode" = post ] || exit 0

input="$(cat)"
sid="$(json_get "$input" session_id)"
file="$(json_get "$input" file_path)"
[ -n "$file" ] || exit 0
[ -n "$sid" ] || sid=default
case "$file" in
  /*) ;;
  *) cwd="$(json_get "$input" cwd)"; file="${cwd:-$PWD}/$file" ;;
esac

is_vendored "$file" && exit 0

lintable=0
case "$file" in *.erl|*.hrl) lintable=1 ;; esac
if [ "$mode" = pre ]; then
  [ "$lintable" = 1 ] || exit 0
  [ "${ERL_ZEN_DISABLE_ELVIS:-}" = 1 ] && exit 0
fi

cache="$(cache_dir "$sid")"
key="$(path_key "$file")"
root="$(project_root "$file")"
rel="${file#"$root"/}"
bin="${ERL_ZEN_ELVIS:-elvis}"

# lint_file <file> <outfile>: writes RULE<TAB>FUNCTION<TAB>LINE<TAB>MESSAGE lines.
# Returns 0 ok, 124 timeout, 3 elvis failed, 4 elvis missing.
lint_file() {
  local f="$1" out="$2" cfg raw rc n rule msg fn
  command -v "$bin" >/dev/null 2>&1 || return 4
  cfg="$root/elvis.config"
  [ -f "$cfg" ] || cfg="$plugin_root/config/elvis.config"
  raw="$(mktemp "${TMPDIR:-/tmp}/erlzen-elvis.XXXXXX")" || return 3
  (cd "$root" && run_with_timeout "${ERL_ZEN_ELVIS_TIMEOUT:-5}" \
    "$bin" rock --output-format parsable --config "$cfg" "$f") >"$raw" 2>/dev/null
  rc=$?
  : > "$out"
  if [ "$rc" = 124 ]; then
    rm -f "$raw"
    return 124
  fi
  if ! grep -Eq '^[^:]+:[0-9]+:[a-z_]+:' "$raw"; then
    rm -f "$raw"
    [ "$rc" = 0 ] && return 0
    return 3
  fi
  grep -E '^[^:]+:[0-9]+:[a-z_]+:' "$raw" | while IFS=: read -r _ n rule msg; do
    fn="$(fn_at_line "$f" "$n")"
    printf '%s\t%s\t%s\t%s\n' "$rule" "$fn" "$n" "$msg"
  done | sort -t "$TAB" -k3,3n > "$out.sorted"
  mv "$out.sorted" "$out"
  rm -f "$raw"
  return 0
}

# notify_once <flag> <text>
notify_once() {
  [ -e "$cache/$1" ] && return 0
  : > "$cache/$1"
  system_message "$2"
}

if [ "$mode" = pre ]; then
  mkdir -p "$cache/baseline"
  if [ ! -f "$file" ]; then
    : > "$cache/baseline/$key"
    exit 0
  fi
  tmp="$(mktemp "${TMPDIR:-/tmp}/erlzen-base.XXXXXX")" || exit 0
  if lint_file "$file" "$tmp"; then
    mv "$tmp" "$cache/baseline/$key"
  else
    rm -f "$tmp" "$tmp.sorted"
  fi
  exit 0
fi

# ---- post ----
case "$file" in
  *.erl|*.hrl|*.app.src|*/rebar.config)
    touch "$cache/edited"
    grep -Fxq -- "$file" "$cache/edited" || printf '%s\n' "$file" >> "$cache/edited"
    ;;
esac
[ "$lintable" = 1 ] || exit 0
[ "${ERL_ZEN_DISABLE_ELVIS:-}" = 1 ] && exit 0
[ -f "$file" ] || exit 0

after="$(mktemp "${TMPDIR:-/tmp}/erlzen-after.XXXXXX")" || exit 0
trap 'rm -f "$after" "$after.sorted" "$after.rep"' EXIT
lint_file "$file" "$after"
rc=$?
case "$rc" in
  4)
    notify_once notified-missing "erl-zen: elvis not found, so style checks are skipped. Install it: git clone https://github.com/inaka/elvis && cd elvis && rebar3 escriptize, then put _build/default/bin on your PATH."
    exit 0 ;;
  124)
    system_message "erl-zen: elvis timed out on $rel; skipping."
    exit 0 ;;
  3)
    notify_once notified-error "erl-zen: elvis failed on $rel (check elvis.config); skipping."
    exit 0 ;;
esac

# No baseline recorded: we cannot know what is new.
[ -f "$cache/baseline/$key" ] || exit 0

touch "$cache/reported"
result="$(awk -F'\t' -v pk="$key" -v out="$after.rep" '
  FILENAME == ARGV[1] { rk = $1 FS $2 FS $3; rc[rk] = $4; ro[++rn] = rk; next }
  FILENAME == ARGV[2] { b[$1 FS $2]++; next }
  { k = $1 FS $2; n[k]++; L[k, n[k]] = $0; if (n[k] == 1) ord[++on] = k; tot++ }
  END {
    shown = 0
    for (i = 1; i <= on; i++) {
      k = ord[i]; d = n[k] - b[k]
      if (d <= 0) continue
      rk = pk FS k
      if (!(rk in rc)) { ro[++rn] = rk; rc[rk] = 0 }
      if (rc[rk] >= 2) continue
      rc[rk]++
      for (j = n[k] - d + 1; j <= n[k]; j++) { print "F\t" L[k, j]; shown++ }
    }
    print "T\t" tot "\t" shown
    printf "" > out
    for (i = 1; i <= rn; i++) print ro[i] FS rc[ro[i]] > out
  }' "$cache/reported" "$cache/baseline/$key" "$after")"
[ -f "$after.rep" ] && cp "$after.rep" "$cache/reported"

shown="$(printf '%s\n' "$result" | awk -F'\t' '$1 == "T" { print $3 }')"
total="$(printf '%s\n' "$result" | awk -F'\t' '$1 == "T" { print $2 }')"
[ -n "$shown" ] && [ "$shown" -gt 0 ] || exit 0

{
  echo "erl-zen: elvis found $shown new issue(s) in $rel:"
  printf '%s\n' "$result" | awk -F'\t' -v rel="$rel" '$1 == "F" { print rel ":" $4 " " $2 ": " $5 }'
  echo "($((total - shown)) pre-existing issue(s) ignored)"
  echo "Fix these in the code you just wrote. Do not add -elvis suppressions or edit elvis.config."
} >&2
exit 2
