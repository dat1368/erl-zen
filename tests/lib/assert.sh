#!/bin/bash
# Minimal bash 3.2 compatible assertion library.
# Source from a test file, define test_* functions, then call run_tests.

_ASSERT_FAIL=""

_assert_fail() {
  if [ -z "$_ASSERT_FAIL" ]; then
    _ASSERT_FAIL="$1"
  fi
  return 1
}

assert_eq() {
  if [ "$1" != "$2" ]; then
    _assert_fail "$3: expected [$1], got [$2]"
  fi
}

assert_contains() {
  case "$1" in
    *"$2"*) ;;
    *) _assert_fail "$3: [$2] not found in output" ;;
  esac
}

assert_not_contains() {
  case "$1" in
    *"$2"*) _assert_fail "$3: [$2] unexpectedly found in output" ;;
    *) ;;
  esac
}

# assert_exit <expected_code> <msg> -- <cmd...>
assert_exit() {
  local expected="$1" msg="$2" actual
  shift 2
  if [ "$1" = "--" ]; then shift; fi
  "$@" >/dev/null 2>&1
  actual=$?
  if [ "$expected" != "$actual" ]; then
    _assert_fail "$msg: expected exit $expected, got $actual"
  fi
}

# Runs every function named test_* defined in the sourcing shell.
run_tests() {
  local fns fn failed=0
  fns=$(declare -F | awk '{print $3}' | grep '^test_')
  for fn in $fns; do
    _ASSERT_FAIL=""
    "$fn"
    if [ -n "$_ASSERT_FAIL" ]; then
      echo "FAIL $fn: $_ASSERT_FAIL"
      failed=1
    else
      echo "PASS $fn"
    fi
  done
  return $failed
}
