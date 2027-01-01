#!/bin/bash
# erl-zen rule switches, behind /erl-zen:rules.
# Usage: rules.sh                     list the rules turned off
#        rules.sh off <ID>... [--user] turn rules off
#        rules.sh on  <ID>... [--user] turn rules back on
# Without --user it edits the repo's .erl-zen.config (nearest one from the
# current directory up to the git toplevel, else a new one at the toplevel).
# With --user it edits ${XDG_CONFIG_HOME:-~/.config}/erl-zen/config, which only
# affects this user. A rule is off when either file turns it off.
# Messages go to stdout and the exit code is 0, because /erl-zen:rules runs it
# inline and a failing command would hide the message.

here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../hooks/lib.sh
. "$here/../hooks/lib.sh"
refs="$here/../skills/erl-zen/references"

user_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/erl-zen/config"

# repo_cfg: the repo's .erl-zen.config; prints the path to create when none.
repo_cfg() {
  local top d
  # Physical paths: git prints one, and $PWD may go through a symlink.
  d="$(pwd -P)"
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || top="$d"
  while :; do
    [ -f "$d/.erl-zen.config" ] && { printf '%s' "$d/.erl-zen.config"; return 0; }
    { [ "$d" = "$top" ] || [ "$d" = "/" ] || [ -z "$d" ]; } && break
    d="${d%/*}"
    [ -n "$d" ] || d="/"
  done
  printf '%s' "$top/.erl-zen.config"
}

# title <ID>: the rule's title from the references or from an extra_rules file
# of either config, or nothing.
title() {
  local files=("$refs"/*.md) c x
  for c in "$(repo_cfg)" "$user_cfg"; do
    [ -f "$c" ] || continue
    while IFS= read -r x; do [ -f "$x" ] && files+=("$x"); done < <(rule_config_extra "$c")
  done
  awk -v id="$1" '$1 == "###" && $2 == id { $1 = ""; $2 = ""; sub(/^ +/, ""); print; exit }' "${files[@]}"
}

# show <label> <file>
show() {
  local ids id
  ids="$( [ -f "$2" ] && rule_config_ids "$2")"
  if [ -z "$ids" ]; then
    printf '%s (%s): none\n' "$1" "$2"
    return
  fi
  printf '%s (%s):\n' "$1" "$2"
  for id in $ids; do
    printf '  %s %s\n' "$id" "$(title "$id")"
  done
}

# rewrite <file> <off|on> <ids>: rewrites the {disable, [...]} term in place,
# one ID per line; keeps the rest of the file and each ID's % comment.
rewrite() {
  local f="$1"
  [ -f "$f" ] || printf '%% erl-zen rule config. See https://github.com/dat1368/erl-zen#turn-rules-off-or-add-team-rules\n' > "$f"
  awk -v op="$2" -v arg="$3" '
    function emit(   i, n, line, out) {
      if (op == "off") {
        n = split(arg, a, " ")
        for (i = 1; i <= n; i++) if (!(a[i] in seen)) { ids[++cnt] = a[i]; seen[a[i]] = 1 }
      }
      out = 0
      for (i = 1; i <= cnt; i++) if (!(op == "on" && (ids[i] in drop))) out++
      if (out == 0) { for (i = 1; i <= nc; i++) print loose[i]; print "{disable, []}."; return }
      print "{disable, ["
      line = 0
      for (i = 1; i <= cnt; i++) {
        if (op == "on" && (ids[i] in drop)) continue
        line++
        if (pre[i] != "") printf "%s", pre[i]
        printf "    \"%s\"%s%s\n", ids[i], (line < out ? "," : ""), (cmt[ids[i]] != "" ? "  " cmt[ids[i]] : "")
      }
      for (i = 1; i <= nc; i++) print loose[i]
      print "]}."
    }
    BEGIN { if (op == "on") { n = split(arg, a, " "); for (i = 1; i <= n; i++) drop[a[i]] = 1 } }
    {
      code = $0; c = ""
      p = index(code, "%")
      if (p) { c = substr(code, p); code = substr(code, 1, p - 1) }
    }
    !done && !inside && code ~ /\{[[:space:]]*disable[[:space:]]*,/ { inside = 1 }
    inside {
      k = 0; s = code
      while (match(s, /"[A-Z]+-[0-9]+"/)) {
        id = substr(s, RSTART + 1, RLENGTH - 2); s = substr(s, RSTART + RLENGTH)
        if (!(id in seen)) { ids[++cnt] = id; seen[id] = 1; pre[cnt] = pend; pend = "" }
        last = id; k++
      }
      if (c != "") { if (k == 1) cmt[last] = c; else if (k == 0) pend = pend "    " c "\n" }
      if (code ~ /\][[:space:]]*\}[[:space:]]*\./) {
        inside = 0; done = 1
        if (pend != "") { sub(/\n$/, "", pend); loose[++nc] = pend; pend = "" }
        emit()
      }
      next
    }
    { print }
    END { if (!done) emit() }
  ' "$f" > "$f.tmp.$$" && mv "$f.tmp.$$" "$f"
}

cmd="${1:-list}"
[ $# -gt 0 ] && shift
target=""
ids=""
for a in "$@"; do
  case "$a" in
    --user) target="$user_cfg" ;;
    -*) printf 'erl-zen: unknown option %s\n' "$a"; exit 0 ;;
    *) ids="$ids $(printf '%s' "$a" | tr '[:lower:]' '[:upper:]' | tr -d ',')" ;;
  esac
done
ids="${ids# }"
[ -n "$target" ] || target="$(repo_cfg)"

case "$cmd" in
  list)
    echo "Rules turned off (a rule is off when either file turns it off)"
    show "repo" "$(repo_cfg)"
    show "you" "$user_cfg"
    ;;
  off|on)
    [ -n "$ids" ] || { echo "erl-zen: usage: rules $cmd <ID>... [--user]"; exit 0; }
    req="$ids"
    for id in $ids; do
      case "$id" in
        [A-Z]*-[0-9]*) ;;
        *) printf 'erl-zen: %s is not a rule ID (like STY-05); nothing changed.\n' "$id"; exit 0 ;;
      esac
      if [ "$cmd" = off ] && [ -z "$(title "$id")" ]; then
        printf 'erl-zen: no rule %s in the erl-zen rules or the extra_rules files; nothing changed. See https://dat1368.github.io/erl-zen/rules.html\n' "$id"
        exit 0
      fi
    done
    if [ "$cmd" = on ]; then
      had="$( [ -f "$target" ] && rule_config_ids "$target")"
      kept=""
      for id in $ids; do
        if printf '%s\n' "$had" | grep -qxF "$id"; then kept="$kept $id"
        else printf '%s was not off in %s\n' "$id" "$target"; fi
      done
      ids="${kept# }"
    fi
    if [ -n "$ids" ]; then
      mkdir -p "$(dirname "$target")"
      rewrite "$target" "$cmd" "$ids"
      printf 'Turned %s %s in %s\n' "$cmd" "$ids" "$target"
    fi
    if [ "$cmd" = on ]; then
      other="$user_cfg"
      [ "$target" = "$user_cfg" ] && other="$(repo_cfg)"
      if [ -f "$other" ]; then
        still="$(rule_config_ids "$other" | grep -xF -f <(printf '%s\n' $req) | tr '\n' ' ')"
        [ -n "$still" ] && printf 'Still off in %s: %s\n' "$other" "${still% }"
      fi
    fi
    ;;
  *)
    echo "erl-zen: usage: rules [off|on <ID>... [--user]]"
    exit 0
    ;;
esac
