#!/bin/bash
# Usage: pending.sh start | publish
#
# Keeps the daily rule scan (.github/workflows/rule-scan.yml) off main: rule
# changes collect on one branch with one pull request until a person merges it.
#
# start    Checks out that branch. While its changes are not merged or closed,
#          that is the existing branch with main merged in, so a scan does not
#          propose the same rule twice; otherwise a fresh branch from main.
# publish  Commits the rule changes, pushes the branch, opens the pull request
#          if there is none, and starts CI on it.
#
# Run from the repo root of a checkout with every branch fetched. Needs gh
# (GH_TOKEN) and a git identity. publish reads SCAN_DATE, SUMMARY and
# GITHUB_REPOSITORY.
set -eu
B=rule-scan/pending
BASE_REF=refs/rule-scan/base # the remote tip that start saw; unset if none

# Fork pull requests can use the same branch name, so they never count.
prs() { gh pr list --head "$B" --base main --state "$1" --json number,headRefOid,isCrossRepository \
          --jq ".[] | select(.isCrossRepository | not) | .$2"; }

case "${1:-}" in
  start)
    git update-ref -d "$BASE_REF"
    if tip="$(git rev-parse -q --verify "refs/remotes/origin/$B")"; then
      git update-ref "$BASE_REF" "$tip"
      done_tips="$(prs closed headRefOid)"
      if ! grep -qxF "$tip" <<<"$done_tips"; then
        git checkout -q -B "$B" "$tip"
        if ! git merge -q --no-edit origin/main; then
          echo "::error::$B conflicts with main. Merge or close its pull request, or resolve the conflict on the branch."
          exit 1
        fi
        echo "Continuing on $B."
        exit 0
      fi
    fi
    git checkout -q -B "$B" origin/main
    echo "Starting $B from main."
    ;;
  publish)
    git add -A -- skills README.md docs .claude-plugin
    git commit -q -m "[skill] daily rule scan $SCAN_DATE: $SUMMARY"
    # The lease fails the push if someone else pushed to the branch meanwhile.
    tip="$(git rev-parse -q --verify "$BASE_REF" || true)"
    git push -q --force-with-lease="refs/heads/$B:$tip" origin "HEAD:refs/heads/$B"
    if [ -z "$(prs open number)" ]; then
      gh pr create --base main --head "$B" --title "[skill] Rule changes from the daily scan" --body \
"Rule changes proposed by the daily scan and approved by its second review. Later scans add to this branch until it is merged or closed. The reasons and sources are in the diff of \`skills/\`; \`docs/rule-scan-log.md\` lists the rule IDs.

Read the diff of every rule before merging: rules are instructions that Claude follows on users' machines. Merging does not release; see Releases in CONTRIBUTING.md." \
        || echo "::warning::$B is pushed but its pull request could not be opened. Allow it under Settings > Actions > General > Workflow permissions, or open it by hand: https://github.com/$GITHUB_REPOSITORY/compare/main...$B"
    fi
    # Events made with GITHUB_TOKEN start no workflow, except a dispatch.
    gh workflow run ci.yml --ref "$B" || echo "::warning::CI could not be started on $B; run it from the Actions tab."
    ;;
  *)
    echo "usage: pending.sh start | publish" >&2
    exit 2
    ;;
esac
