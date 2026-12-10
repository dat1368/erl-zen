#!/bin/bash
# Runs every tests/test_*.sh from the repo root; non-zero if any fails.
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root" || exit 1
rc=0
for t in tests/test_*.sh; do
  echo "== $t"
  /bin/bash "$t" || rc=1
done
exit $rc
