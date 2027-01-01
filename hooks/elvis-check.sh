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
# Only files this hook lints or records; skip everything else before any
# filesystem walk, cache or git call.
case "$file" in
  *.erl|*.hrl|*.app.src|*/rebar.config) ;;
  *) exit 0 ;;
esac

root="$(project_root "$file")"
rel="${file#"$root"/}"

# outer_root: topmost dir with rebar.config/erlang.mk, walking up to the git
# toplevel (a .git directly under a deps/ dir is a dependency's own, not it).
outer_root() {
  local d="${file%/*}" outer="" parent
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
  printf '%s' "${outer:-$root}"
}
case "$file" in */_build/*|*/_checkouts/*) exit 0 ;; esac
outer="$(outer_root)"
is_vendored "${file#"$outer"/}" && exit 0

lintable=0
case "$file" in *.erl|*.hrl) lintable=1 ;; esac
if [ "$mode" = pre ]; then
  [ "$lintable" = 1 ] || exit 0
  [ "${ERL_ZEN_DISABLE_ELVIS:-}" = 1 ] && exit 0
fi

cache="$(cache_dir "$sid")"
key="$(path_key "$file")"
bin="${ERL_ZEN_ELVIS:-elvis}"
tmp="$cache/.tmp.$$"
trap 'rm -f "$tmp".*' EXIT

# find_up <name>: first <name> from the project root up to the git toplevel
# (or the filesystem root); returns 1 if none.
find_up() {
  local d="$root"
  while :; do
    if [ -f "$d/$1" ]; then
      printf '%s' "$d/$1"
      return 0
    fi
    { [ -e "$d/.git" ] || [ "$d" = "/" ] || [ -z "$d" ]; } && break
    d="${d%/*}"
    [ -n "$d" ] || d="/"
  done
  return 1
}

# find_config: the repo's elvis.config, else the plugin default.
find_config() {
  find_up elvis.config || printf '%s' "$plugin_root/config/elvis.config"
}

# Rules turned off in the repo's .erl-zen.config or the user's
# ~/.config/erl-zen/config: elvis findings whose every erl-zen rule is
# disabled are dropped; unknown IDs are noted once.
off_rules=""
unknown_ids=""
user_rule_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/erl-zen/config"
{
  rule_cfg="$(find_up .erl-zen.config)" && rule_config_ids "$rule_cfg"
  [ -f "$user_rule_cfg" ] && rule_config_ids "$user_rule_cfg"
} | sort -u > "$tmp.ids"
if [ -s "$tmp.ids" ]; then
  # Team rules from extra_rules files can be turned off too.
  extra=()
  for c in "$(find_up .erl-zen.config)" "$user_rule_cfg"; do
    [ -f "$c" ] || continue
    while IFS= read -r x; do extra+=("$x"); done < <(rule_config_extra "$c")
  done
  disabled_elvis_rules "$plugin_root/skills/erl-zen/references" "$tmp.ids" "${extra[@]}" > "$tmp.off"
  grep -q '^R' "$tmp.off" && off_rules=1
  unknown_ids="$(awk -F'\t' '$1 == "U" { print $2 }' "$tmp.off" | sort | tr '\n' ' ')"
fi

# lint_file <outfile>: writes RULE<TAB>FUNCTION<TAB>LINE<TAB>MESSAGE lines.
# Returns 0 ok, 124 timeout, 3 elvis failed, 4 elvis missing.
lint_file() {
  local out="$1" cfg rc n rule msg
  command -v "$bin" >/dev/null 2>&1 || return 4
  cfg="$(find_config)"
  (cd "$root" && run_with_timeout "${ERL_ZEN_ELVIS_TIMEOUT:-5}" \
    "$bin" rock --output-format parsable --config "$cfg" "$rel") >"$tmp.raw" 2>/dev/null
  rc=$?
  [ "$rc" = 124 ] && return 124
  awk -F: -v r="$rel" '{ f = $1; sub(/^\.\//, "", f) } f == r && $2 ~ /^-?[0-9]*$/ && $3 ~ /^[a-z_]+$/' "$tmp.raw" > "$tmp.match"
  if [ ! -s "$tmp.match" ]; then
    : > "$tmp.lint"
    mv "$tmp.lint" "$out"
    [ "$rc" = 0 ] && return 0
    return 3
  fi
  while IFS=: read -r _ n rule msg; do
    printf '%s\t%s\t%s\n' "$n" "$rule" "$msg"
  done < "$tmp.match" > "$tmp.parsed"
  # Annotate every finding with its enclosing function in one pass. Findings
  # on attribute lines (starting with "-") and bad line numbers are module-level.
  awk -F'\t' '
    FILENAME == ARGV[1] {
      if ($0 ~ /^[a-z][A-Za-z0-9_@]*\(/) { s = $0; sub(/\(.*/, "", s); name = s }
      else if ($0 ~ /^\047[^\047]+\047\(/) { s = $0; sub(/^\047/, "", s); sub(/\047\(.*/, "", s); name = s }
      fn[FNR] = name; attr[FNR] = (substr($0, 1, 1) == "-"); last = FNR
      next
    }
    {
      n = $1; rule = $2; msg = substr($0, length($1) + length($2) + 3); f = "-"
      if (n !~ /^[0-9]+$/) n = 0
      else if (n > 0) {
        m = (n > last) ? last : n
        if (m > 0 && !attr[m] && fn[m] != "") f = fn[m]
      }
      print rule "\t" f "\t" n "\t" msg
    }' "$file" "$tmp.parsed" | sort -t "$TAB" -k3,3n > "$tmp.lint"
  if [ -n "$off_rules" ]; then
    awk -F'\t' 'FILENAME == ARGV[1] { if ($1 == "R") off[$2] = 1; next } !($1 in off)' "$tmp.off" "$tmp.lint" > "$tmp.kept"
    mv "$tmp.kept" "$tmp.lint"
  fi
  mv "$tmp.lint" "$out"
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
  # Never leave a baseline from an earlier cycle behind.
  rm -f "$cache/baseline/$key"
  if [ ! -f "$file" ]; then
    : > "$tmp.base"
    mv "$tmp.base" "$cache/baseline/$key"
    exit 0
  fi
  if lint_file "$tmp.base"; then
    mv "$tmp.base" "$cache/baseline/$key"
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

[ -n "$unknown_ids" ] && notify_once notified-unknown-ids "erl-zen: the rule config (.erl-zen.config or ~/.config/erl-zen/config) turns off rule IDs that do not exist: ${unknown_ids% }. Check the IDs in the rule index."
lint_file "$tmp.after"
rc=$?
case "$rc" in
  4)
    notify_once notified-missing "erl-zen: elvis not found, so style checks are skipped. Install it: git clone --branch 6.0.1 https://github.com/inaka/elvis && cd elvis && rebar3 escriptize, then put _build/default/bin on your PATH."
    exit 0 ;;
  124)
    system_message "erl-zen: elvis timed out on $rel; skipping."
    exit 0 ;;
  3)
    notify_once notified-error "erl-zen: elvis failed on $rel (check elvis.config; if this is elvis 6.0.0, upgrade to 6.0.1 or newer, see README); skipping."
    exit 0 ;;
esac

# No baseline recorded: we cannot know what is new.
[ -f "$cache/baseline/$key" ] || exit 0

touch "$cache/reported"
result="$(awk -F'\t' -v pk="$key" -v out="$tmp.rep" '
  FILENAME == ARGV[1] { rk = $1 FS $2 FS $3; rc[rk] = $4; ro[++rn] = rk; next }
  FILENAME == ARGV[2] { b[$1 FS $2]++; bt[$1]++; next }
  { k = $1 FS $2; n[k]++; L[k, n[k]] = $0; if (n[k] == 1) ord[++on] = k; at[$1]++; tot++ }
  END {
    shown = 0; skipped = 0
    for (r in at) rem[r] = at[r] - bt[r]
    for (i = on; i >= 1; i--) {
      k = ord[i]; d = n[k] - b[k]
      if (d <= 0) continue
      split(k, kp, FS)
      if (rem[kp[1]] <= 0) continue
      if (d > rem[kp[1]]) d = rem[kp[1]]
      rem[kp[1]] -= d
      rk = pk FS k
      if (!(rk in rc)) { ro[++rn] = rk; rc[rk] = 0 }
      if (rc[rk] >= 2) { skipped += d; continue }
      rc[rk]++; eff[k] = d
    }
    for (i = 1; i <= on; i++) {
      k = ord[i]
      if (!(k in eff)) continue
      d = eff[k]
      for (j = n[k] - d + 1; j <= n[k]; j++) { print "F\t" L[k, j]; shown++ }
    }
    print "T\t" tot "\t" shown "\t" skipped
    printf "" > out
    for (i = 1; i <= rn; i++) print ro[i] FS rc[ro[i]] > out
  }' "$cache/reported" "$cache/baseline/$key" "$tmp.after")"
[ -f "$tmp.rep" ] && mv "$tmp.rep" "$cache/reported"
rm -f "$cache/baseline/$key"

shown="$(printf '%s\n' "$result" | awk -F'\t' '$1 == "T" { print $3 }')"
total="$(printf '%s\n' "$result" | awk -F'\t' '$1 == "T" { print $2 }')"
skipped="$(printf '%s\n' "$result" | awk -F'\t' '$1 == "T" { print $4 }')"
[ -n "$shown" ] && [ "$shown" -gt 0 ] || exit 0

{
  echo "erl-zen: elvis found $shown new issue(s) in $rel:"
  printf '%s\n' "$result" | awk -F'\t' -v rel="$rel" '$1 == "F" { print rel ":" $4 " " $2 ": " $5 }'
  echo "($((total - shown - skipped)) pre-existing issue(s) ignored)"
  echo "Fix these in the code you just wrote. Do not add -elvis suppressions or edit elvis.config."
} >&2
exit 2
