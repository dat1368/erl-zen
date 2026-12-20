#!/bin/bash
# Tests .github/release/notes.sh and that the version is the same everywhere
# the release workflow and the website read it.
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

NOTES=.github/release/notes.sh
_tmp="$(mktemp -d)"
trap 'rm -rf "$_tmp"' EXIT

version() { sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' .claude-plugin/plugin.json | head -n 1; }

cl() {
  cat > "$_tmp/CHANGELOG.md" <<'MD'
# Changelog

## [1.2.0] - 2030-01-02

### Added

- New thing.

## [1.1.0] - 2030-01-01

Old thing.

## [1.0.0] - 2029-12-31

[1.2.0]: https://example.com/compare/v1.1.0...v1.2.0
[1.1.0]: https://example.com/compare/v1.0.0...v1.1.0
MD
}

test_notes_print_only_that_section() {
  cl
  local out; out="$(bash "$NOTES" 1.2.0 "$_tmp/CHANGELOG.md")"
  assert_eq $'### Added\n\n- New thing.' "$out" "1.2.0 body"
  assert_eq "Old thing." "$(bash "$NOTES" 1.1.0 "$_tmp/CHANGELOG.md")" "1.1.0 body"
}

test_notes_fail_for_missing_or_empty_section() {
  cl
  assert_exit 1 "missing" -- bash "$NOTES" 9.9.9 "$_tmp/CHANGELOG.md"
  assert_exit 1 "empty, only link lines after it" -- bash "$NOTES" 1.0.0 "$_tmp/CHANGELOG.md"
}

test_notes_version_is_not_a_prefix_match() {
  cl
  assert_exit 1 "1.2 must not match 1.2.0" -- bash "$NOTES" 1.2 "$_tmp/CHANGELOG.md"
}

test_changelog_has_current_version() {
  local v; v="$(version)"
  assert_contains "$v" "." "plugin.json version"
  assert_exit 0 "CHANGELOG.md section for $v" -- bash "$NOTES" "$v"
}

test_website_shows_current_version() {
  local v; v="$(version)"
  assert_contains "$(cat docs/index.html)" "\"version\": \"$v\"" "JSON-LD version"
  assert_contains "$(cat docs/index.html)" "Claude Code plugin &middot; v$v<" "version pill"
}

run_tests
