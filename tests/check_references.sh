#!/bin/bash
# Validates the rule reference files (skills/erl-zen/references/*.md).
#
# Usage: tests/check_references.sh [file...]
#   No arguments: checks every skills/erl-zen/references/*.md (none yet is fine).
#   Prints "<file>: <ID or line N>: <problem>" per problem; exit 1 if any.
#
# Checks: heading/ID format and uniqueness, required fields, source host
# allowlist, that every ```erlang block compiles, that the Elvis rule named in
# an entry fires on BAD and not on GOOD (skipped with a note if elvis is not
# installed), and that SKILL.md stays under 150 lines.
#
# Conventions for ```erlang blocks:
#   - Only fences tagged exactly "erlang" are compiled. Use console, text,
#     bash, ... for shell sessions, rebar.config, sys.config and commands.
#   - A block is a function/attribute body; it is wrapped in a module header.
#   - If the first line of a block is "%% nocompile" it is skipped entirely
#     (for intentionally broken BAD examples).
#   - With several rules in "Elvis:", every rule must fire on some BAD block of
#     the entry and no named rule may fire on a GOOD block.
#
# Env: ERL_ZEN_SKILL_DIR overrides skills/erl-zen (used by the tests).

root="$(cd "$(dirname "$0")/.." && pwd)"
skill_dir="${ERL_ZEN_SKILL_DIR:-$root/skills/erl-zen}"
elvis_config="$root/config/elvis.config"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/erl-zen-refs.XXXXXX")" || exit 1
trap 'rm -rf "$tmp"' EXIT
errf="$tmp/errors"
manf="$tmp/manifest"
: >"$errf"
: >"$manf"
mkdir -p "$tmp/blocks" "$tmp/beam" "$tmp/proj/src"

if [ $# -gt 0 ]; then
  files=()
  for f in "$@"; do
    if [ -f "$f" ]; then files+=("$f"); else echo "$f: file not found" >>"$errf"; fi
  done
else
  files=()
  for f in "$skill_dir"/references/*.md; do
    [ -f "$f" ] && files+=("$f")
  done
fi

otp=""
if [ ${#files[@]} -gt 0 ]; then
  otp="$(erl -noshell -eval 'io:format("~s",[erlang:system_info(otp_release)]),halt().' 2>/dev/null)"
fi

if [ ${#files[@]} -gt 0 ]; then
awk -v errf="$errf" -v manf="$manf" -v blkdir="$tmp/blocks" -v otp="${otp:-0}" '
function err(f, where, msg) { print f ": " where ": " msg >> errf }
function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
function allowed(host, path,   i, n, ah, ap, parts, q) {
  q = index(path, "?"); if (q) path = substr(path, 1, q - 1)
  q = index(path, "#"); if (q) path = substr(path, 1, q - 1)
  for (i = 1; i <= nal; i++) {
    n = index(al[i], "/")
    if (n) { ah = substr(al[i], 1, n - 1); ap = substr(al[i], n); sub(/\/$/, "", ap) }
    else { ah = al[i]; ap = "" }
    if (tolower(ah) != host) continue
    if (ap == "") return 1
    if (path == ap || index(path, ap "/") == 1) return 1
  }
  return 0
}
function check_source(val, f, where,   rest, url, s, host, path, n, found, i, c) {
  rest = val; found = 0
  while (match(rest, /https?:\/\/[^) >]*/)) {
    url = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
    found = 1
    if (url !~ /^https:/) { err(f, where, "host not allowed (https required): " url); continue }
    s = substr(url, 9); n = length(s) + 1
    for (i = 1; i <= length(s); i++) { c = substr(s, i, 1); if (c == "/" || c == "?" || c == "#") { n = i; break } }
    host = tolower(substr(s, 1, n - 1)); path = (substr(s, n, 1) == "/") ? substr(s, n) : ""
    if (path ~ /\.\./) { err(f, where, "host not allowed (path contains ..): " url); continue }
    if (!allowed(host, path)) err(f, where, "host not allowed: " url)
  }
  if (!found) err(f, where, "Source has no https URL")
}
function flush(   strict, i, fld) {
  if (eid == "") return
  nentries++
  strict = (ep in strictp)
  split("Rule Why Source", fld, " ")
  for (i = 1; i <= 3; i++) {
    if (!(fld[i] in have)) err(efile, eid, "missing " fld[i])
    else if (have[fld[i]] == "") err(efile, eid, "empty " fld[i])
  }
  if (erules != "") {
    if (!ncbad) err(efile, eid, "no checkable BAD block (Elvis names a rule: needs a compiled erlang BAD block)")
    if (!ncgood) err(efile, eid, "no checkable GOOD block (Elvis names a rule: needs a compiled erlang GOOD block)")
    if (nnoc) err(efile, eid, "%% nocompile is not allowed when Elvis names a rule")
  }
  for (i = 1; i <= nm; i++) print mbuf[i] SEP erules >> manf
  nm = 0
  if (strict) {
    if (!(("Min OTP") in have)) err(efile, eid, "missing Min OTP")
    if (!(("Elvis") in have)) err(efile, eid, "missing Elvis")
    if (!nbad) err(efile, eid, "missing BAD block")
    if (!ngood) err(efile, eid, "missing GOOD block")
  }
  eid = ""
}
function reset_entry() { delete have; nbad = 0; ngood = 0; erules = ""; ncbad = 0; ncgood = 0; nnoc = 0; nm = 0; insrc = 0 }
function end_file() {
  flush()
  if (infence) err(pfile, "line " fstart, "unclosed code fence")
  if (pfile != "" && expect != "" && nentries == 0) err(pfile, "line 1", "no entries")
}
function new_file() {
  if (pfile != "") end_file()
  nentries = 0
  infence = 0; label = ""; reset_entry()
  pfile = FILENAME
  n = split(FILENAME, segs, "/"); base = segs[n]; sub(/\.md$/, "", base)
  expect = (base in pmap) ? pmap[base] : ""
}
BEGIN {
  nal = split("www.erlang.org erlang.org github.com/erlang/ github.com/inaka/erlang_guidelines github.com/inaka/elvis_core hexdocs.pm/elvis_core ferd.github.io www.erlang-in-anger.com rebar3.org erlang.mk github.com/WhatsApp/erlfmt proper-testing.github.io", al, " ")
  pmap["style"]="STY"; pmap["efficiency"]="EFF"; pmap["otp-design"]="OTP"
  pmap["concurrency"]="CON"; pmap["distribution"]="DST"; pmap["testing"]="TST"
  pmap["tooling"]="TL"; pmap["debugging"]="DBG"; pmap["otp-versions"]="VER"
  split("STY EFF OTP CON DST", sp, " "); for (i in sp) strictp[sp[i]] = 1
  SEP = sprintf("%c", 31)
  nblk = 0; eid = ""
}
FNR == 1 { new_file() }
{
  line = $0
  if (infence) {
    if (line ~ /^```[[:space:]]*$/) {
      infence = 0
      if (ftag == "erlang") {
        if (trim(body[1]) == "%% nocompile") { if (eid != "") nnoc++ }
        else {
          if (eid != "") { if (fkind == "BAD") ncbad++; else if (fkind == "GOOD") ncgood++ }
          nblk++
          path = blkdir "/snip_" nblk ".erl"
          print "-module(snip_" nblk ")." > path
          print "-compile([export_all, nowarn_export_all, nowarn_unused_function, nowarn_unused_vars])." >> path
          hasmaybe = 0
          for (k = 1; k <= nbody; k++) { cl = body[k]; sub(/%.*/, "", cl); if (cl ~ /(^|[^a-z_])maybe([^a-z_]|$)/) hasmaybe = 1 }
          if (hasmaybe && otp + 0 < 27) print "-feature(maybe_expr, enable)." >> path
          for (k = 1; k <= nbody; k++) print body[k] >> path
          close(path)
          if (eid != "") mbuf[++nm] = path SEP pfile SEP eid SEP fkind
          else print path SEP pfile SEP "line " fstart SEP "" SEP "" >> manf
        }
      }
    } else { nbody++; body[nbody] = line }
    next
  }
  if (insrc) {
    insrc = 0
    if (line !~ /^[[:space:]]*$/ && line !~ /^- \*\*/ && line !~ /^#/ && line !~ /^```/ && line !~ /^(BAD|GOOD):/)
      err(pfile, eid, "Source must be one line")
  }
  if (line ~ /^```/) {
    infence = 1; fstart = FNR; ftag = trim(substr(line, 4)); nbody = 0; delete body
    fkind = label
    if (eid != "") { if (fkind == "BAD") nbad++; else if (fkind == "GOOD") ngood++ }
    else fkind = ""
    if (tolower(substr(ftag, 1, 3)) == "erl" && ftag != "erlang") err(pfile, (eid != "" ? eid : "line " fstart), "fence tag must be erlang")
    next
  }
  if (line ~ /^BAD:[[:space:]]*$/) { label = "BAD"; next }
  if (line ~ /^GOOD:[[:space:]]*$/) { label = "GOOD"; next }
  hp = line; sub(/^#+ /, "", hp); sub(/-.*/, "", hp)
  if (line ~ /^#+ [A-Z]+-[0-9]+/ && line !~ /^### / && expect != "" && hp == expect) {
    err(pfile, "line " FNR, "bad heading level, expected ###")
    next
  }
  if (line ~ /^### /) {
    flush(); reset_entry(); label = ""
    if (line !~ /^### [A-Z]+-[0-9][0-9] [^ ]/) {
      err(pfile, "line " FNR, "bad heading, expected ### <PREFIX>-<NN> <title>")
    } else {
      s = substr(line, 5); eid = substr(s, 1, index(s, " ") - 1); efile = pfile
      ep = eid; sub(/-.*/, "", ep)
      if (expect != "" && ep != expect) err(pfile, eid, "id prefix " ep " does not match file (expected " expect ")")
      if (eid in seen) err(pfile, eid, "duplicate id (also in " seen[eid] ")"); else seen[eid] = pfile
    }
    next
  }
  if (eid != "" && line ~ /^- \*\*[A-Za-z ]+:\*\*/) {
    s = substr(line, 5); n = index(s, ":**")
    name = substr(s, 1, n - 1); val = trim(substr(s, n + 3))
    have[name] = val
    if (name == "Source") { insrc = 1; if (val != "") check_source(val, pfile, eid) }
    else if (name == "Min OTP") {
      if (val !~ /^[0-9]+$/ || val + 0 < 25) err(pfile, eid, "Min OTP must be a number >= 25")
    } else if (name == "Elvis") {
      if (val == "not lintable") erules = ""
      else if (val ~ /^`[a-z_0-9]+`(, ?`[a-z_0-9]+`)*$/) { erules = val; gsub(/[`,]/, " ", erules); erules = trim(erules) }
      else err(pfile, eid, "bad Elvis value (use `rule_name` or not lintable)")
    }
  }
}
END { end_file() }
' "${files[@]}" || echo "check_references: internal error while parsing" >>"$errf"
fi

# --- compile and elvis -------------------------------------------------------
elvis_note=0
have_elvis=0
command -v elvis >/dev/null 2>&1 && have_elvis=1
cur_key=""; bad_found=""; bad_seen=0; cur_rules=""; cur_file=""; cur_where=""

flush_elvis() {
  local r
  if [ -n "$cur_key" ] && [ "$bad_seen" = 1 ]; then
    for r in $cur_rules; do
      case " $bad_found " in
        *" $r "*) ;;
        *) echo "$cur_file: $cur_where: Elvis rule $r not reported on BAD" >>"$errf" ;;
      esac
    done
  fi
  cur_key=""; bad_found=""; bad_seen=0
}

SEP=$'\037'
while IFS="$SEP" read -r path file where kind rules; do
  [ -n "$path" ] || continue
  if ! command -v erlc >/dev/null 2>&1; then
    echo "$file: $where: does not compile: erlc not found" >>"$errf"
    continue
  fi
  base="$(basename "$path" .erl)"
  out="$(erlc -o "$tmp/beam" "$path" 2>&1 </dev/null)"
  if [ $? -ne 0 ]; then
    msg="$(printf '%s\n' "$out" | grep -v 'Warning:' | grep -m1 ': ' | sed "s|^.*/$base\\.erl:|$base.erl:|")"
    echo "$file: $where: does not compile: $msg" >>"$errf"
    continue
  fi
  [ -n "$rules" ] || continue
  case "$kind" in BAD|GOOD) ;; *) continue ;; esac
  if [ "$have_elvis" = 0 ]; then
    if [ "$elvis_note" = 0 ]; then
      echo "note: elvis not installed, skipping elvis checks" >&2
      elvis_note=1
    fi
    continue
  fi
  key="$file|$where"
  if [ "$key" != "$cur_key" ]; then
    flush_elvis
    cur_key="$key"; cur_rules="$rules"; cur_file="$file"; cur_where="$where"
  fi
  cp "$path" "$tmp/proj/src/$base.erl"
  eout="$(cd "$tmp/proj" && elvis rock --output-format parsable --config "$elvis_config" "src/$base.erl" 2>&1 </dev/null)"
  erc=$?
  if [ $erc -gt 1 ]; then
    echo "$file: $where: elvis failed (exit $erc) on $kind block" >>"$errf"
    continue
  fi
  found="$(printf '%s\n' "$eout" | awk -F: -v b="src/$base.erl" '$1 == b && $2 ~ /^[0-9]+$/ { print $3 }' | sort -u | tr '\n' ' ')"
  if [ "$kind" = BAD ]; then
    bad_seen=1; bad_found="$bad_found $found"
  else
    for r in $rules; do
      case " $found " in
        *" $r "*) echo "$file: $where: Elvis rule $r reported on GOOD" >>"$errf" ;;
      esac
    done
  fi
done <"$manf"
flush_elvis

# --- SKILL.md size -----------------------------------------------------------
if [ -f "$skill_dir/SKILL.md" ]; then
  n=$(wc -l <"$skill_dir/SKILL.md" | tr -d ' ')
  if [ "$n" -ge 150 ]; then
    echo "$skill_dir/SKILL.md: line $n: SKILL.md must be under 150 lines" >>"$errf"
  fi
fi

if [ -s "$errf" ]; then
  cat "$errf"
  exit 1
fi
exit 0
