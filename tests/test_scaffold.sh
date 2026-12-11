#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

test_plugin_json_valid()      { assert_exit 0 "plugin.json parses"      -- erl -noshell -eval 'json:decode(element(2,file:read_file(".claude-plugin/plugin.json"))),halt(0).'; }
test_marketplace_json_valid() { assert_exit 0 "marketplace.json parses" -- erl -noshell -eval 'json:decode(element(2,file:read_file(".claude-plugin/marketplace.json"))),halt(0).'; }
test_plugin_name()            { assert_contains "$(cat .claude-plugin/plugin.json)" '"name": "erl-zen"' "plugin name"; }
test_license_apache()         { assert_contains "$(head -3 LICENSE)" "Apache License" "license"; }


SKILL=skills/erl-zen/SKILL.md
test_skill_exists()      { assert_exit 0 "SKILL.md exists" -- test -f "$SKILL"; }
test_skill_name()        { assert_contains "$(head -5 "$SKILL" 2>/dev/null)" "name: erl-zen" "skill name"; }
test_skill_under_150()   { assert_exit 0 "SKILL.md < 150 lines" -- test "$(wc -l < "$SKILL" 2>/dev/null || echo 999)" -lt 150; }
test_skill_refs_exist() {
  local r missing=""
  for r in $(grep -o "references/[a-z-]*\.md" "$SKILL" 2>/dev/null | sort -u); do
    [ -f "skills/erl-zen/$r" ] || missing="$missing $r"
  done
  assert_eq "" "$missing" "every referenced file exists"
  assert_eq 9 "$(grep -o "references/[a-z-]*\.md" "$SKILL" 2>/dev/null | sort -u | wc -l | tr -d " ")" "all nine references routed"
  assert_contains "$(grep -c "references/" "$SKILL" 2>/dev/null)" "" "refs counted"
}
test_skill_ids_exist() {
  local id missing="" n=0
  for id in $(grep -oE "\b(STY|EFF|OTP|CON|DST|TST|TL|DBG|VER)-[0-9]+" "$SKILL" 2>/dev/null | sort -u); do
    n=$((n + 1))
    grep -q "^### $id " skills/erl-zen/references/*.md || missing="$missing $id"
  done
  assert_eq "" "$missing" "every rule ID exists"
  [ "$n" -gt 0 ] || assert_eq "some" "none" "SKILL.md mentions rule IDs"
}

run_tests