#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

test_plugin_json_valid()      { assert_exit 0 "plugin.json parses"      -- erl -noshell -eval 'json:decode(element(2,file:read_file(".claude-plugin/plugin.json"))),halt(0).'; }
test_marketplace_json_valid() { assert_exit 0 "marketplace.json parses" -- erl -noshell -eval 'json:decode(element(2,file:read_file(".claude-plugin/marketplace.json"))),halt(0).'; }
test_plugin_name()            { assert_contains "$(cat .claude-plugin/plugin.json)" '"name": "erl-zen"' "plugin name"; }
test_license_apache()         { assert_contains "$(head -3 LICENSE)" "Apache License" "license"; }

SKILL=skills/erl-zen/SKILL.md
REFS=skills/erl-zen/references
test_skill_exists()      { assert_exit 0 "SKILL.md exists" -- test -f "$SKILL"; }
test_skill_name()        { assert_exit 0 "frontmatter name" -- grep -qx 'name: erl-zen' "$SKILL"; }
test_skill_under_150()   { assert_exit 0 "SKILL.md < 150 lines" -- test "$(wc -l < "$SKILL" 2>/dev/null || echo 999)" -lt 150; }
test_skill_description_len() {
  local len
  len="$(sed -n 's/^description: //p' "$SKILL" 2>/dev/null | head -1 | tr -d '\n' | wc -c | tr -d ' ')"
  assert_exit 0 "description present and <= 1024 chars" -- test "$len" -gt 0 -a "$len" -le 1024
}
test_skill_refs_exist() {
  local r missing=""
  for r in $(grep -o "references/[a-z-]*\.md" "$SKILL" 2>/dev/null | sort -u); do
    [ -f "skills/erl-zen/$r" ] || missing="$missing $r"
  done
  assert_eq "" "$missing" "every referenced file exists"
  assert_eq 9 "$(grep -o "references/[a-z-]*\.md" "$SKILL" 2>/dev/null | sort -u | wc -l | tr -d " ")" "all nine references routed"
}
test_skill_ids_exist() {
  local id missing="" n=0
  for id in $(grep -oE "\b[A-Z]{2,3}-[0-9]{2}\b" "$SKILL" 2>/dev/null | sort -u); do
    n=$((n + 1))
    grep -q "^### $id " "$REFS"/*.md || missing="$missing $id"
  done
  assert_eq "" "$missing" "every rule ID (known prefix) exists"
  [ "$n" -gt 0 ] || assert_eq "some" "none" "SKILL.md mentions rule IDs"
}

REVIEW=skills/erl-zen-review/SKILL.md
# helper: print rule IDs in $1 that have no "### ID " heading in the references
ids_missing() {
  local id
  for id in $(grep -oE "\b[A-Z]{2,3}-[0-9]{2}\b" "$1" 2>/dev/null | sort -u); do
    grep -q "^### $id " "$REFS"/*.md || printf ' %s' "$id"
  done
}
review_frontmatter() { sed -n '2,/^---$/p' "$REVIEW" 2>/dev/null; }
test_review_exists()      { assert_exit 0 "review SKILL.md exists" -- test -f "$REVIEW"; }
test_review_manual_only() { assert_contains "$(review_frontmatter)" "disable-model-invocation: true" "manual-only in frontmatter"; }
test_review_name()        { assert_contains "$(review_frontmatter)" "name: erl-zen-review" "name in frontmatter"; }
test_review_arg_hint()    { assert_contains "$(review_frontmatter)" "argument-hint:" "argument-hint in frontmatter"; }
test_review_under_150()   { assert_exit 0 "review SKILL.md < 150 lines" -- test "$(wc -l < "$REVIEW" 2>/dev/null || echo 999)" -lt 150; }
test_review_ids_exist() {
  assert_eq "" "$(ids_missing "$REVIEW")" "every review rule ID exists"
  assert_exit 0 "review mentions rule IDs" -- grep -qE "\b[A-Z]{2,3}-[0-9]{2}\b" "$REVIEW"
}
test_review_refs_exist() {
  local r missing=""
  for r in $(grep -o "references/[a-z-]*\.md" "$REVIEW" 2>/dev/null | sort -u); do
    [ -f "skills/erl-zen/$r" ] || missing="$missing $r"
  done
  assert_eq "" "$missing" "every reference file the review mentions exists"
}

test_readme_rule_index_in_sync() {
  local block
  block="$(sed -n '/<!-- rule-index:start -->/,/<!-- rule-index:end -->/p' README.md 2>/dev/null | sed '1d;$d')"
  assert_contains "$block" "| ID | Title | File |" "README has the rule index table"
  assert_eq "$(bash tests/gen_rule_index.sh 2>/dev/null)" "$block" "README rule index matches gen_rule_index.sh"
}

test_rules_page_in_sync() {
  assert_eq "$(python3 tests/gen_rules_page.py 2>&1)" "$(cat docs/rules.html 2>/dev/null)" "docs/rules.html matches gen_rules_page.py"
}

CI=.github/workflows/ci.yml
test_ci_exists()        { assert_exit 0 "ci.yml exists" -- test -f "$CI"; }
test_ci_otp_matrix()    { assert_contains "$(grep 'otp:' "$CI" 2>/dev/null)" '"27", "28"' "OTP 27 and 28"; }
test_ci_pins_elvis() {
  assert_contains "$(cat "$CI" 2>/dev/null)" "--branch 6.0.1" "elvis release pinned"
  assert_not_contains "$(cat "$CI" 2>/dev/null)" "--branch 6.0.0" "no 6.0.0 tag"
}
test_ci_validates_plugin() { assert_contains "$(cat "$CI" 2>/dev/null)" "claude plugin validate --strict ." "strict validation"; }
test_ci_runs_suites() {
  local t
  for t in run.sh integration.sh check_references.sh; do
    assert_contains "$(cat "$CI" 2>/dev/null)" "bash tests/$t" "CI runs $t"
  done
}

run_tests
