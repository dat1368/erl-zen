#!/bin/bash
# Print the rule index table (ID | Title | File) built from the "### ID Title"
# headings of every reference file. README.md embeds this output between the
# rule-index markers; tests/test_scaffold.sh checks they match.
cd "$(dirname "$0")/.." || exit 1
dir=skills/erl-zen/references
echo "| ID | Title | File |"
echo "|---|---|---|"
for f in "$dir"/*.md; do
  name="${f##*/}"
  grep -E '^### [A-Z]{2,3}-[0-9]{2} ' "$f" | while IFS= read -r line; do
    rest="${line#\#\#\# }"
    id="${rest%% *}"
    title="${rest#* }"
    title="$(printf '%s' "$title" | sed 's/|/\\|/g')"
    printf '| %s | %s | [%s](%s) |\n' "$id" "$title" "$name" "$f"
  done
done
