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
test_review_exists()      { assert_exit 0 "review SKILL.md exists" -- test -f "$REVIEW"; }
test_review_manual_only() { assert_exit 0 "review is manual-only" -- grep -qx 'disable-model-invocation: true' "$REVIEW"; }
test_review_under_150()   { assert_exit 0 "review SKILL.md < 150 lines" -- test "$(wc -l < "$REVIEW" 2>/dev/null || echo 999)" -lt 150; }
test_review_ids_exist() {
  local id missing="" n=0
  for id in $(grep -oE "\b[A-Z]{2,3}-[0-9]{2}\b" "$REVIEW" 2>/dev/null | sort -u); do
    n=$((n + 1))
    grep -q "^### $id " "$REFS"/*.md || missing="$missing $id"
  done
  assert_eq "" "$missing" "every review rule ID exists"
  [ "$n" -gt 0 ] || assert_eq "some" "none" "review mentions rule IDs"
}

run_tests
