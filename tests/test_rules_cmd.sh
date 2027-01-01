#!/bin/bash
# scripts/rules.sh, the script behind /erl-zen:rules.
cd "$(dirname "$0")/.." || exit 1
. tests/lib/assert.sh
. hooks/lib.sh

ROOT="$PWD"
RULES="$ROOT/scripts/rules.sh"
# Physical path: git and rules.sh print it, and macOS temp dirs are symlinks.
_base="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$_base"' EXIT
_n=0

setup() {
  _n=$((_n + 1))
  T="$_base/t$_n"
  mkdir -p "$T/repo/src"
  git -C "$T/repo" init -q
  export XDG_CONFIG_HOME="$T/xdg"
  CFG="$T/repo/.erl-zen.config"
  USER_CFG="$T/xdg/erl-zen/config"
}

# rules <args...>: runs the script from the repo's src dir; sets _out
rules() { _out="$(cd "$T/repo/src" && bash "$RULES" "$@")"; }

ids() { rule_config_ids "$1" | tr '\n' ' '; }

test_list_empty() {
  setup
  rules
  assert_contains "$_out" "repo ($CFG): none" "repo none"
  assert_contains "$_out" "you ($USER_CFG): none" "user none"
  assert_exit 1 "no file made" -- test -e "$CFG"
}

test_off_creates_repo_file_at_toplevel() {
  setup
  rules off sty-05 OTP-15
  assert_eq "OTP-15 STY-05 " "$(ids "$CFG")" "ids, upper-cased"
  assert_contains "$_out" "Turned off STY-05 OTP-15" "message"
  rules off STY-05
  assert_eq 1 "$(grep -c '"STY-05"' "$CFG")" "no duplicate"
}

test_symlinked_path_stays_in_repo() {
  setup
  ln -s "$T" "$T/link"
  printf '{disable, ["STY-05"]}.\n' > "$T/.erl-zen.config"
  _out="$(cd "$T/link/repo/src" && bash "$RULES")"
  assert_contains "$_out" "repo ($CFG): none" "config above the repo ignored"
}

test_off_unknown_id_changes_nothing() {
  setup
  rules off XYZ-99
  assert_contains "$_out" "no rule XYZ-99" "message"
  assert_exit 1 "no file made" -- test -e "$CFG"
  rules off rm-rf
  assert_contains "$_out" "nothing changed" "bad ID"
}

test_on_keeps_comments_and_other_terms() {
  setup
  printf '%s\n' '{extra_rules, ["docs/team.md"]}.' '% why we turn rules off' \
    '{disable, ["STY-05",  % too strict' '           "OTP-15"]}.' > "$CFG"
  rules on OTP-15
  assert_eq "STY-05 " "$(ids "$CFG")" "OTP-15 back on"
  assert_contains "$(cat "$CFG")" '"STY-05"  % too strict' "ID comment kept"
  assert_contains "$(cat "$CFG")" '% why we turn rules off' "file comment kept"
  assert_contains "$(cat "$CFG")" '{extra_rules, ["docs/team.md"]}.' "extra_rules kept"
  rules on STY-05
  assert_eq "" "$(ids "$CFG")" "all back on"
  assert_contains "$(cat "$CFG")" '{disable, []}.' "still a valid term"
}

test_on_reports_id_not_off() {
  setup
  rules off STY-05
  rules on STY-01
  assert_contains "$_out" "STY-01 was not off" "message"
  assert_eq "STY-05 " "$(ids "$CFG")" "file unchanged"
}

test_user_flag_and_list() {
  setup
  rules off STY-01 --user
  assert_eq "STY-01 " "$(ids "$USER_CFG")" "user file"
  assert_exit 1 "repo file untouched" -- test -e "$CFG"
  rules off STY-05
  rules
  assert_contains "$_out" "STY-05 Keep functions to 30 lines" "repo rule with title"
  assert_contains "$_out" "STY-01 Keep nesting to two levels" "user rule with title"
}

test_on_notes_rule_still_off_elsewhere() {
  setup
  rules off STY-01 --user
  rules off STY-01
  rules on STY-01
  assert_contains "$_out" "Still off in $USER_CFG: STY-01" "user file still turns it off"
}

# team_rules <file>: writes an extra_rules file with TEAM-01 and TEAM-02
team_rules() {
  mkdir -p "$(dirname "$1")"
  printf '%s\n' '### TEAM-01 Log with the team logger' '- **Elvis:** not lintable' '' \
    '### TEAM-02 Prefix every ETS table name' '- **Elvis:** not lintable' > "$1"
}

test_extra_rules_paths_resolved() {
  setup
  printf '%s\n' '{extra_rules, ["docs/team.md",  % ours' '               "/abs/other.md"]}.' '%% {extra_rules, ["no.md"]}.' > "$CFG"
  assert_eq "$T/repo/docs/team.md /abs/other.md " "$(rule_config_extra "$CFG" | tr '\n' ' ')" "relative and absolute paths"
}

test_off_team_rule_from_extra_rules() {
  setup
  printf '%s\n' '{extra_rules, ["docs/team.md"]}.' > "$CFG"
  team_rules "$T/repo/docs/team.md"
  rules off team-02
  assert_contains "$_out" "Turned off TEAM-02" "team rule turned off"
  assert_eq "TEAM-02 " "$(ids "$CFG")" "in the repo file"
  rules
  assert_contains "$_out" "TEAM-02 Prefix every ETS table name" "listed with its title"
  rules off TEAM-03
  assert_contains "$_out" "no rule TEAM-03" "undefined team ID refused"
  rules on TEAM-02
  assert_eq "" "$(ids "$CFG")" "back on"
}

test_off_team_rule_from_user_extra_rules() {
  setup
  mkdir -p "$T/xdg/erl-zen"
  printf '%s\n' '{extra_rules, ["mine.md"]}.' > "$USER_CFG"
  team_rules "$T/xdg/erl-zen/mine.md"
  rules off TEAM-01 --user
  assert_eq "TEAM-01 " "$(ids "$USER_CFG")" "user extra_rules file is read"
}

test_command_file() {
  local c="commands/rules.md"
  assert_exit 0 "command exists" -- test -f "$c"
  assert_exit 0 "runs the script" -- grep -qF '!`${CLAUDE_PLUGIN_ROOT}/scripts/rules.sh $ARGUMENTS`' "$c"
  assert_exit 0 "script allowed" -- grep -qF 'allowed-tools: Bash(${CLAUDE_PLUGIN_ROOT}/scripts/rules.sh:*)' "$c"
  assert_exit 0 "script executable" -- test -x scripts/rules.sh
}

run_tests
