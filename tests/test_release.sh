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

# --- release.sh: temp repo with tags, gh stubbed to log its arguments ---
RELEASE="$PWD/.github/release/release.sh"

# repo <version> [tags...]: committed temp repo; sets $repo and $ghlog
repo() {
  local v="$1" t; shift
  repo="$(mktemp -d "$_tmp/r.XXXXXX")"
  ghlog="$repo.gh"
  mkdir -p "$repo/.claude-plugin" "$repo/bin"
  printf '{\n  "name": "x",\n  "version": "%s"\n}\n' "$v" > "$repo/.claude-plugin/plugin.json"
  cl; cp "$_tmp/CHANGELOG.md" "$repo/CHANGELOG.md"
  # stub gh: logs its arguments, one per line, then the notes file (last arg)
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "%s"\nfor a; do f="$a"; done\ncat "$f" >> "%s"\n' "$ghlog" "$ghlog" > "$repo/bin/gh"
  chmod +x "$repo/bin/gh"
  (cd "$repo" && git init -q && git add -A && git -c user.name=t -c user.email=t@t commit -qm base)
  for t in "$@"; do git -C "$repo" tag "$t"; done
}
release() {
  (cd "$repo" && PATH="$repo/bin:$PATH" GITHUB_REPOSITORY=o/r bash "$RELEASE" abc123) >"$repo.out" 2>&1
}

test_release_new_version_creates_release() {
  command -v jq >/dev/null 2>&1 || return 0
  repo 1.2.0 v1.0.0 v1.1.0
  release; assert_eq 0 "$?" "exit"
  local log; log="$(cat "$ghlog")"
  assert_contains "$log" $'release\ncreate\nv1.2.0\n--target\nabc123' "gh args"
  assert_contains "$log" "- New thing." "notes from CHANGELOG"
  assert_contains "$log" "https://github.com/o/r/compare/v1.1.0...v1.2.0" "compare link"
}

test_release_existing_tag_does_nothing() {
  command -v jq >/dev/null 2>&1 || return 0
  repo 1.1.0 v1.0.0 v1.1.0
  release; assert_eq 0 "$?" "exit"
  assert_exit 1 "gh not called" -- test -e "$ghlog"
}

test_release_lower_version_fails() {
  command -v jq >/dev/null 2>&1 || return 0
  repo 1.1.0 v1.0.0 v1.10.0
  release; assert_eq 1 "$?" "exit"
  assert_contains "$(cat "$repo.out")" "lower than the latest tag v1.10.0" "message"
  assert_exit 1 "gh not called" -- test -e "$ghlog"
}

test_release_missing_changelog_section_fails() {
  command -v jq >/dev/null 2>&1 || return 0
  repo 9.9.9 v1.0.0
  release; assert_eq 1 "$?" "exit"
  assert_contains "$(cat "$repo.out")" "no section for 9.9.9" "message"
  assert_exit 1 "gh not called" -- test -e "$ghlog"
}

test_release_bad_version_fails() {
  command -v jq >/dev/null 2>&1 || return 0
  repo '1.2.0; echo hi'
  release; assert_eq 1 "$?" "exit"
  assert_contains "$(cat "$repo.out")" "is not MAJOR.MINOR.PATCH" "message"
  assert_exit 1 "gh not called" -- test -e "$ghlog"
}

test_release_first_release_has_no_compare_link() {
  command -v jq >/dev/null 2>&1 || return 0
  repo 1.2.0
  release; assert_eq 0 "$?" "exit"
  assert_not_contains "$(cat "$ghlog")" "compare/" "no compare link"
}

run_tests
