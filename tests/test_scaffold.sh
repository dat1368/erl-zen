#!/bin/bash
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

test_plugin_json_valid()      { assert_exit 0 "plugin.json parses"      -- erl -noshell -eval 'json:decode(element(2,file:read_file(".claude-plugin/plugin.json"))),halt(0).'; }
test_marketplace_json_valid() { assert_exit 0 "marketplace.json parses" -- erl -noshell -eval 'json:decode(element(2,file:read_file(".claude-plugin/marketplace.json"))),halt(0).'; }
test_plugin_name()            { assert_contains "$(cat .claude-plugin/plugin.json)" '"name": "erl-zen"' "plugin name"; }
test_license_apache()         { assert_contains "$(head -3 LICENSE)" "Apache License" "license"; }

run_tests
