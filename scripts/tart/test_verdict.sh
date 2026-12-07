#!/usr/bin/env bash
# Tests for verdict.sh: bash scripts/tart/test_verdict.sh
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/verdict.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
pass=0; fail=0
expect() { # name expected-rc log-content
  printf '%s\n' "$3" > "$tmp/log"
  tart_verdict "$tmp/log" >/dev/null; local rc=$?
  if [[ $rc -eq $2 ]]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1 (rc=$rc, want $2)"; fi
}
expect "a real pass" 0 $'✔ Test foo() passed after 0.1 seconds.\n✔ Test run with 6308 tests in 722 suites passed after 520 seconds.'
expect "a display-named failure" 1 $'✘ Test "an idle voice note shows no progress" failed after 0.2 seconds with 1 issue.\n✘ Test run with 3 tests in 1 suite failed after 0.3 seconds with 1 issue.'
expect "zero tests" 1 $'✔ Test run with 0 tests in 0 suites passed after 0.0 seconds.'
expect "no summary" 1 $'✔ Test foo() passed after 0.1 seconds.'
expect "a failed run line even beside a passing line" 1 $'✔ Test run with 5 tests in 1 suite passed after 1 seconds.\n✘ Test run with 2 tests in 1 suite failed after 1 seconds.'
expect "an empty log" 1 ''
echo "test_verdict: $pass passed, $fail failed"
[[ $fail -eq 0 ]]
