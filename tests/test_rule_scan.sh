#!/bin/bash
# Tests .github/rule-scan/finalize.sh on a throwaway copy of the repo.
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh
command -v jq >/dev/null 2>&1 || { echo "SKIP test_rule_scan.sh: jq not found"; exit 0; }

_tmp="$(mktemp -d)"
trap 'rm -rf "$_tmp"' EXIT
_n=0
REF=skills/erl-zen/references/concurrency.md

# new_copy: fresh committed copy of the working tree in $repo
new_copy() {
  _n=$((_n + 1))
  repo="$_tmp/r$_n"
  mkdir -p "$repo"
  git ls-files -co --exclude-standard -z | xargs -0 tar cf - | tar xf - -C "$repo"
  (cd "$repo" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm base)
  mkdir -p "$repo/.rule-scan"
}
finalize() {
  (cd "$repo" && SCAN_DATE=2030-01-02 RULE_SCAN_TESTS="${TESTS:-true}" bash .github/rule-scan/finalize.sh)
}
approve() { printf '{"decisions":[{"id":"%s","verdict":"approve","reason":"ok"}]}' "$1" > "$repo/.rule-scan/review.json"; }
new_rule() {
  printf '\n### CON-99 Test rule\n- **Rule:** Do it.\n- **Why:** Because.\n- **Source:** [x](https://www.erlang.org/doc/)\n- **Min OTP:** 25\n- **Elvis:** not lintable\n' >> "$repo/$REF"
}

test_no_changes_still_logs() {
  new_copy
  local out; out="$(SCAN_OUTCOME=success finalize)"
  assert_eq "no rule changes" "$out" "summary"
  assert_contains "$(cat "$repo/docs/rule-scan-log.md")" $'## 2030-01-02\n- Added: none\n- Removed: none\n- Updated: none' "log entry"
  assert_eq "" "$(cd "$repo" && git status --porcelain -- README.md)" "README untouched"
}

test_approved_update_kept_and_pages_regenerated() {
  new_copy
  sed 's/^- \*\*Why:\*\* A `proc_lib` process/- **Why:** A proc_lib process/' "$repo/$REF" > "$_tmp/f" && cat "$_tmp/f" > "$repo/$REF"
  approve CON-01
  local out; out="$(SCAN_OUTCOME=success REVIEW_OUTCOME=success finalize)"
  assert_eq "0 added, 0 removed, 1 updated" "$out" "summary"
  assert_contains "$(cat "$repo/docs/rule-scan-log.md")" "- Updated: CON-01" "log"
  assert_contains "$(cat "$repo/README.md")" "Last rule change: 2030-01-02, 0 added, 0 removed, 1 updated." "README line"
  assert_eq "$(cd "$repo" && python3 tests/gen_rules_page.py)" "$(cat "$repo/docs/rules.html")" "rules.html regenerated"
}

test_added_rule_updates_counts() {
  new_copy
  local total lint
  total="$(cat "$repo"/skills/erl-zen/references/*.md | grep -cE '^### [A-Z]{2,3}-[0-9]{2} ')"
  lint="$(cat "$repo"/skills/erl-zen/references/*.md | grep -c '^- \*\*Elvis:\*\* .*`')"
  new_rule
  approve CON-99
  SCAN_OUTCOME=success REVIEW_OUTCOME=success finalize >/dev/null
  total=$((total + 1))
  assert_contains "$(cat "$repo/README.md")" "| CON-99 | Test rule |" "rule index"
  assert_contains "$(cat "$repo/README.md")" "$((total - lint)) of the $total rules" "lint count"
  assert_contains "$(cat "$repo/docs/index.html")" "Browse all $total rules" "landing count"
  assert_contains "$(cat "$repo/.claude-plugin/plugin.json")" "$total rules" "plugin count"
}

test_unapproved_edit_dropped() {
  new_copy
  new_rule
  printf '{"decisions":[{"id":"CON-99","verdict":"reject","reason":"no\\nsource"}]}' > "$repo/.rule-scan/review.json"
  SCAN_OUTCOME=success REVIEW_OUTCOME=success finalize >/dev/null
  assert_eq "" "$(cd "$repo" && git status --porcelain -- skills)" "rule file restored"
  assert_contains "$(cat "$repo/docs/rule-scan-log.md")" "- Rejected in review: CON-99 (no source)" "rejection logged"
  assert_contains "$(cat "$repo/docs/rule-scan-log.md")" "had no approval" "note"
}

test_failed_checks_drop_edits() {
  new_copy
  new_rule
  approve CON-99
  local out; out="$(SCAN_OUTCOME=success REVIEW_OUTCOME=success TESTS=false finalize 2>/dev/null)"
  assert_eq "no rule changes" "$out" "summary"
  assert_eq "" "$(cd "$repo" && git status --porcelain -- skills docs/index.html)" "edits dropped"
  assert_contains "$(cat "$repo/docs/rule-scan-log.md")" "Checks failed after review" "note"
}

test_checks_run_with_caller_locale() {
  # rebar3 prints its error boxes in UTF-8; under LC_ALL=C the build hook
  # finds no file:line and the integration test fails.
  new_copy
  new_rule
  approve CON-99
  local out
  out="$(SCAN_OUTCOME=success REVIEW_OUTCOME=success LC_ALL=C.UTF-8 TESTS='[ "$LC_ALL" = C.UTF-8 ]' finalize 2>/dev/null)"
  assert_eq "1 added, 0 removed, 0 updated" "$out" "checks saw LC_ALL=C.UTF-8"
}

test_failed_scan_drops_edits_and_logs() {
  new_copy
  new_rule
  SCAN_OUTCOME=failure finalize >/dev/null
  assert_eq "" "$(cd "$repo" && git status --porcelain -- skills)" "edits dropped"
  assert_contains "$(cat "$repo/docs/rule-scan-log.md")" "The scan step did not finish (failure)" "note"
}

test_files_outside_skills_restored() {
  new_copy
  echo "x" >> "$repo/docs/llms.txt"
  echo "x" > "$repo/docs/new.html"
  SCAN_OUTCOME=success finalize >/dev/null
  assert_eq "" "$(cd "$repo" && git status --porcelain -- docs/llms.txt docs/new.html)" "restored"
}

run_tests
