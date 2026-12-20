#!/bin/bash
# Usage: release.sh <commit-sha>
# Run from the repo root of a checkout with tags. Reads the version from
# .claude-plugin/plugin.json and, when v<version> has no tag yet, creates the
# tag on <commit-sha> and a GitHub release whose notes are that version's
# CHANGELOG.md section. Does nothing when the tag exists, so re-runs are safe.
# Needs gh (GH_TOKEN) and jq.
set -eu
sha="${1:?usage: release.sh <commit-sha>}"
here="$(cd "$(dirname "$0")" && pwd)"

v="$(jq -r '.version // empty' .claude-plugin/plugin.json)"
if ! printf '%s' "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
  echo "::error::plugin.json version '$v' is not MAJOR.MINOR.PATCH."
  exit 1
fi
tag="v$v"
if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
  echo "$tag already exists; nothing to release."
  exit 0
fi
latest="$(git tag -l 'v[0-9]*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)"
if [ -n "$latest" ] && [ "$(printf '%s\n%s\n' "$latest" "$tag" | sort -V | tail -n 1)" != "$tag" ]; then
  echo "::error::Version $v in plugin.json is lower than the latest tag $latest."
  exit 1
fi
notes="$(mktemp)"
trap 'rm -f "$notes"' EXIT
if ! bash "$here/notes.sh" "$v" > "$notes"; then
  echo "::error::CHANGELOG.md has no section for $v."
  exit 1
fi
if [ -n "$latest" ]; then
  printf '\n\n**Full changes:** https://github.com/%s/compare/%s...%s\n' \
    "${GITHUB_REPOSITORY:-dat1368/erl-zen}" "$latest" "$tag" >> "$notes"
fi
gh release create "$tag" --target "$sha" --title "$tag" --notes-file "$notes"
