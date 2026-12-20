#!/bin/bash
# Usage: notes.sh <version> [changelog]
# Prints the body of the `## [<version>]` section of CHANGELOG.md, for the
# GitHub release. Exits 1 when the section is missing or empty, so a version
# bump without release notes fails in CI instead of at release time.
v="${1:?usage: notes.sh <version> [changelog]}"
f="${2:-CHANGELOG.md}"
awk -v v="$v" '
  BEGIN { head = "## [" v "]" }
  index($0, "## [") == 1 { if (on) exit; on = (index($0, head) == 1); next }
  /^\[[^]]+\]: / { next }
  on { body = body $0 "\n" }
  END {
    sub(/^\n+/, "", body); sub(/\n+$/, "", body)
    if (body == "") exit 1
    print body
  }' "$f"
