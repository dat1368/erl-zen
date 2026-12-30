#!/bin/bash
# Tests .github/rule-scan/pending.sh against a local bare "origin" and a stub gh.
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh

SCRIPT="$PWD/.github/rule-scan/pending.sh"
_tmp="$(mktemp -d)"
trap 'rm -rf "$_tmp"' EXIT
_n=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export GITHUB_REPOSITORY=dat1368/erl-zen SCAN_DATE=2030-01-02 SUMMARY="1 added, 0 removed, 0 updated"
unset GITHUB_OUTPUT

# Stub gh: `pr list` prints $d/open (open PR numbers) or $d/closed (head SHAs
# of merged and closed PRs); every other call is logged. `pr create` fails when
# $d/fail-create exists.
mkdir -p "$_tmp/bin"
cat > "$_tmp/bin/gh" <<'S'
#!/bin/bash
if [ "$1 $2" = "pr list" ]; then
  case "$*" in *"--state open"*) f=open ;; *) f=closed ;; esac
  cat "$GH_DIR/$f" 2>/dev/null
  exit 0
fi
echo "$*" >> "$GH_DIR/calls"
[ "$1 $2" = "pr create" ] && [ -e "$GH_DIR/fail-create" ] && exit 1
exit 0
S
chmod +x "$_tmp/bin/gh"
PATH="$_tmp/bin:$PATH"

setup() {
  _n=$((_n + 1)); d="$_tmp/t$_n"; export GH_DIR="$d"
  mkdir -p "$d/w/skills" "$d/w/docs" "$d/w/.claude-plugin"
  : > "$d/calls"
  git init -q --bare "$d/origin.git"
  (cd "$d/w" && git init -q && git checkout -q -b main && echo base > skills/r.md && echo r > README.md \
    && echo l > docs/l.md && echo '{}' > .claude-plugin/plugin.json && git add -A && git commit -qm base \
    && git remote add origin "$d/origin.git" && git push -q origin main && git fetch -q origin)
}
start()   { (cd "$d/w" && git fetch -q origin && git checkout -q main && bash "$SCRIPT" start); }
publish() { (cd "$d/w" && bash "$SCRIPT" publish 2>&1); }
edit()    { echo "$1" >> "$d/w/skills/r.md"; }
remote()  { git -C "$d/origin.git" show "$1:skills/r.md" 2>/dev/null; }

test_change_goes_to_pending_branch_and_pr() {
  setup; start >/dev/null; edit rule1; publish >/dev/null
  assert_eq base "$(remote main)" "main untouched"
  assert_eq $'base\nrule1' "$(remote rule-scan/pending)" "branch has the edit"
  assert_contains "$(cat "$d/calls")" "pr create" "opens a PR"
  assert_contains "$(cat "$d/calls")" "workflow run ci.yml --ref rule-scan/pending" "starts CI"
}

test_next_run_builds_on_unmerged_branch() {
  setup; start >/dev/null; edit rule1; publish >/dev/null
  echo 7 > "$d/open"; : > "$d/calls"
  start >/dev/null
  assert_eq $'base\nrule1' "$(cat "$d/w/skills/r.md")" "sees the pending edit"
  edit rule2; publish >/dev/null
  assert_eq $'base\nrule1\nrule2' "$(remote rule-scan/pending)" "both edits pending"
  assert_not_contains "$(cat "$d/calls")" "pr create" "no second PR"
  assert_contains "$(cat "$d/calls")" "workflow run ci.yml" "CI runs again"
}

test_pending_branch_takes_new_main_commits() {
  setup; start >/dev/null; edit rule1; publish >/dev/null
  (cd "$d/w" && git checkout -q main && echo new > README.md && git commit -qam readme && git push -q origin main)
  start >/dev/null
  assert_eq "new" "$(cat "$d/w/README.md")" "main merged in"
  assert_eq $'base\nrule1' "$(cat "$d/w/skills/r.md")" "pending edit kept"
}

test_merged_or_closed_branch_is_not_reused() {
  setup; start >/dev/null; edit rule1; publish >/dev/null
  git -C "$d/origin.git" rev-parse rule-scan/pending > "$d/closed"
  start >/dev/null
  assert_eq base "$(cat "$d/w/skills/r.md")" "starts from main"
  edit rule2; publish >/dev/null
  assert_eq $'base\nrule2' "$(remote rule-scan/pending)" "old branch replaced"
}

test_pr_failure_keeps_branch_and_warns() {
  setup; touch "$d/fail-create"; start >/dev/null; edit rule1
  local out rc; out="$(publish)"; rc=$?
  assert_eq 0 "$rc" "exit"
  assert_contains "$out" "::warning::" "warns"
  assert_contains "$out" "compare/main...rule-scan/pending" "link to open the PR by hand"
  assert_eq $'base\nrule1' "$(remote rule-scan/pending)" "branch pushed"
  start >/dev/null
  assert_eq $'base\nrule1' "$(cat "$d/w/skills/r.md")" "next run keeps it, PR or not"
}

test_push_does_not_overwrite_another_commit() {
  setup; start >/dev/null; edit rule1; publish >/dev/null; start >/dev/null
  git clone -q -b rule-scan/pending "$d/origin.git" "$d/other"
  (cd "$d/other" && echo human >> skills/r.md && git commit -qam human && git push -q origin rule-scan/pending)
  edit rule2
  local rc; publish >/dev/null; rc=$?
  assert_eq 1 "$rc" "publish fails"
  assert_eq $'base\nrule1\nhuman' "$(remote rule-scan/pending)" "human commit kept"
}

WF=.github/workflows/rule-scan.yml
test_workflow_never_pushes_to_main() {
  local wf; wf="$(cat "$WF")"
  assert_not_contains "$wf" "HEAD:main" "no push to main"
  assert_not_contains "$wf" "git push" "pushes only through pending.sh"
  assert_contains "$wf" "pending.sh start" "starts from the pending branch"
  assert_contains "$wf" "pending.sh publish" "publishes to the pending branch"
}
test_ci_can_be_dispatched() {
  assert_contains "$(cat .github/workflows/ci.yml)" "workflow_dispatch:" "pending.sh starts CI by dispatch"
}

run_tests
