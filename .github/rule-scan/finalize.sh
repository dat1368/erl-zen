#!/bin/bash
# Finish a daily rule scan (.github/workflows/rule-scan.yml).
#
# Run from anywhere, after the scan and review steps have edited the working
# tree. It keeps reviewed rule changes or drops them, regenerates the rule
# indexes and counts, runs the checks, prepends an entry to
# docs/rule-scan-log.md and, for a rule change, rewrites the "Last rule change:"
# line in README.md.
# It never commits. The one-line summary goes to stdout and, in Actions, to
# $GITHUB_OUTPUT as "summary".
#
# Env:
#   SCAN_DATE       date for the log entry (default: today, UTC)
#   SCAN_OUTCOME    outcome of the scan step   (success|failure|cancelled|skipped)
#   REVIEW_OUTCOME  outcome of the review step (success|failure|cancelled|skipped)
#   RULE_SCAN_DIR   scratch dir with review.json (default: .rule-scan)
#   RULE_SCAN_TESTS command that must pass to keep rule changes
#                   (default: unit, integration and reference checks)

cd "$(dirname "$0")/../.." || exit 1
# Byte order for sort/comm/join; the checks get the caller's locale back
# (rebar3 needs UTF-8 to print file:line findings the build hook can read).
caller_lc_all="${LC_ALL-}" caller_lc_set="${LC_ALL+x}"
export LC_ALL=C
REFS=skills/erl-zen/references
LOG=docs/rule-scan-log.md
date="${SCAN_DATE:-$(date -u +%F)}"
scratch="${RULE_SCAN_DIR:-.rule-scan}"
tests="${RULE_SCAN_TESTS:-bash tests/run.sh && bash tests/integration.sh && bash tests/check_references.sh}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/rule-scan.XXXXXX")" || exit 1
trap 'rm -rf "$tmp"' EXIT
notes=""
note() { notes="${notes:+$notes }$1"; }

# Put back every tracked file outside skills/ and drop new files in the paths
# the workflow commits, so only rule edits reach the pull request.
git diff --name-only HEAD | grep -v '^skills/' | while IFS= read -r f; do git checkout -q HEAD -- "$f"; done
git ls-files --others --exclude-standard -- docs .claude-plugin | while IFS= read -r f; do rm -f "$f"; done

drop_rule_changes() {
  git checkout -q HEAD -- skills README.md docs .claude-plugin
  git clean -qfd -- skills
}

# "ID<TAB>section text with newlines as \n" for every rule in the given files.
sections() {
  awk '
    function out() { if (id != "") { sub(/(\\n)+$/, "", body); print id "\t" body } }
    FNR == 1 { out(); id = "" }
    /^### [A-Z][A-Z][A-Z]?-[0-9][0-9] / { out(); id = $2; body = ""; next }
    id != "" { body = body $0 "\\n" }
    END { out() }
  ' "$@" | sort
}
before_sections() {
  local f
  mkdir -p "$tmp/before"
  for f in $(git ls-tree --name-only HEAD "$REFS/"); do git show "HEAD:$f" > "$tmp/before/${f##*/}"; done
  cat "$tmp/before"/*.md > "$tmp/before.md" 2>/dev/null
  sections "$tmp/before"/*.md
}
after_sections() {
  if ls "$REFS"/*.md >/dev/null 2>&1; then sections "$REFS"/*.md; fi
}
diff_ids() {
  before_sections > "$tmp/b"
  after_sections > "$tmp/a"
  cut -f1 "$tmp/b" > "$tmp/bi"
  cut -f1 "$tmp/a" > "$tmp/ai"
  added="$(comm -13 "$tmp/bi" "$tmp/ai" | paste -sd' ' -)"
  removed="$(comm -23 "$tmp/bi" "$tmp/ai" | paste -sd' ' -)"
  updated="$(join -t "$(printf '\t')" "$tmp/b" "$tmp/a" | awk -F'\t' '$2 != $3 { print $1 }' | paste -sd' ' -)"
  changed="$(printf '%s %s %s' "$added" "$removed" "$updated" | tr -s ' ' '\n' | grep . | sort -u)"
}

diff_ids
if [ -n "$changed" ]; then
  if [ "$SCAN_OUTCOME" != "success" ]; then
    note "The scan step did not finish ($SCAN_OUTCOME), so its edits were dropped."
  elif [ "$REVIEW_OUTCOME" != "success" ]; then
    note "The review step did not finish ($REVIEW_OUTCOME), so the proposed edits were dropped."
  elif ! jq -e '.decisions | type == "array"' "$scratch/review.json" >/dev/null 2>&1; then
    note "The review left no valid review.json, so the proposed edits were dropped."
  else
    unapproved=""
    for id in $changed; do
      jq -e --arg id "$id" 'any(.decisions[]; .id == $id and .verdict == "approve")' "$scratch/review.json" >/dev/null \
        || unapproved="$unapproved $id"
    done
    [ -n "$unapproved" ] && note "Edits to${unapproved} had no approval in review, so all edits were dropped."
  fi
  if [ -n "$notes" ]; then
    drop_rule_changes
  else
    # Regenerate the two indexes and the rule counts, then run the checks.
    old_total="$(cut -f1 "$tmp/b" | wc -l | tr -d ' ')"
    new_total="$(cut -f1 "$tmp/a" | wc -l | tr -d ' ')"
    lint="$(cat "$REFS"/*.md | grep -c '^- \*\*Elvis:\*\* .*`')"
    old_lint="$(cat "$tmp/before.md" | grep -c '^- \*\*Elvis:\*\* .*`')"
    bash tests/gen_rule_index.sh > "$tmp/index"
    awk -v idx="$tmp/index" '
      /<!-- rule-index:start -->/ { print; while ((getline l < idx) > 0) print l; skip = 1; next }
      /<!-- rule-index:end -->/ { skip = 0 }
      !skip
    ' README.md > "$tmp/readme" && mv "$tmp/readme" README.md
    python3 tests/gen_rules_page.py > "$tmp/rules.html" && mv "$tmp/rules.html" docs/rules.html
    if [ "$old_total" != "$new_total" ] || [ "$old_lint" != "$lint" ]; then
      for f in README.md docs/index.html docs/llms.txt .claude-plugin/plugin.json; do
        perl -pi -e "s/\\b$((old_total - old_lint)) of the $old_total\\b/$((new_total - lint)) of the $new_total/g; s/\\b$old_total\\b/$new_total/g if /rules|sources|<b>/" "$f"
      done
    fi
    if ! (if [ -n "$caller_lc_set" ]; then export LC_ALL="$caller_lc_all"; else unset LC_ALL; fi
           sh -c "$tests") > "$tmp/tests.log" 2>&1; then
      tail -40 "$tmp/tests.log" >&2
      note "Checks failed after review, so the edits to $(echo $changed) were dropped."
      drop_rule_changes
    fi
  fi
  [ -n "$notes" ] && { added=""; removed=""; updated=""; }
elif [ "$SCAN_OUTCOME" != "success" ]; then
  note "The scan step did not finish ($SCAN_OUTCOME)."
fi

rejected=""
if [ -f "$scratch/review.json" ]; then
  rejected="$(jq -r '[.decisions[]? | select(.verdict == "reject")
    | "\(.id) (\(.reason // "" | gsub("[\r\n]+"; " ") | .[0:200]))"] | join("; ")' "$scratch/review.json" 2>/dev/null)"
fi

n() { echo $1 | wc -w | tr -d ' '; }
if [ -z "$added$removed$updated" ]; then
  summary="no rule changes"
else
  summary="$(n "$added") added, $(n "$removed") removed, $(n "$updated") updated"
fi

# Log: newest entry first, under the header.
{
  echo "## $date"
  echo "- Added: ${added:-none}"
  echo "- Removed: ${removed:-none}"
  echo "- Updated: ${updated:-none}"
  [ -n "$rejected" ] && echo "- Rejected in review: $rejected"
  [ -n "$notes" ] && echo "- Note: $notes"
  echo
} > "$tmp/entry"
[ -f "$LOG" ] || printf '# Rule scan log\n\n' > "$LOG"
awk -v entry="$tmp/entry" '
  !done && /^## / { while ((getline l < entry) > 0) print l; done = 1 }
  { print }
  END { if (!done) { while ((getline l < entry) > 0) print l } }
' "$LOG" > "$tmp/log" && mv "$tmp/log" "$LOG"

if [ "$summary" != "no rule changes" ]; then
  line="Last rule change: $date, $summary. See the [scan log](docs/rule-scan-log.md)."
  awk -v line="$line" '/^Last rule change:/ { print line; next } { print }' README.md > "$tmp/readme" && mv "$tmp/readme" README.md
fi

echo "$summary"
[ -n "$GITHUB_OUTPUT" ] && echo "summary=$summary" >> "$GITHUB_OUTPUT"
exit 0
