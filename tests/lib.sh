#!/usr/bin/env bash
# Shared helpers for tests/cli.sh and tests/docs.sh (sourced, not run).
# Conventions: every test is a function test_acN_<what>; it runs in a subshell and fails by exiting non-zero.
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() { echo "    ASSERT: $*" >&2; exit 1; }

# run <cmd...>: capture merged output in OUT and exit code in RC
run() { OUT="$("$@" 2>&1)"; RC=$?; }
assert_rc()    { [[ "$RC" == "$1" ]] || fail "exit code $RC, wanted $1; output: $OUT"; }
assert_rc_ne() { [[ "$RC" != "$1" ]] || fail "exit code was $RC, wanted anything else; output: $OUT"; }
assert_has()   { [[ "$OUT" == *"$1"* ]] || fail "output lacks '$1'; output: $OUT"; }
assert_lacks() { [[ "$OUT" != *"$1"* ]] || fail "output has '$1'; output: $OUT"; }
file_has()     { grep -qF -- "$2" "$1" || fail "$1 lacks '$2'"; }
file_lacks()   { ! grep -qF -- "$2" "$1" || fail "$1 has '$2'"; }

# run_tests [filter]: runs every test_* function whose name contains the optional filter
run_tests() {
  local filter="${1:-}" t pass=0 failed=0
  for t in $(declare -F | awk '{print $3}' | grep '^test_' | sort); do
    [[ -z "$filter" || "$t" == *"$filter"* ]] || continue
    if ( "$t" ) >"$TMP/out.$t" 2>&1; then echo "PASS $t"; pass=$((pass + 1))
    else echo "FAIL $t"; sed 's/^/    /' "$TMP/out.$t" | head -20; failed=$((failed + 1)); fi
  done
  echo "---- $pass passed, $failed failed"
  (( failed == 0 && pass > 0 ))
}
