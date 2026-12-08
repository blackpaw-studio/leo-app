#!/usr/bin/env bash
# Verdict of a full Swift Testing run log. Sourced by leo-tests-262.sh (and its test).
# tart_verdict LOG prints "PASS (N tests)" and returns 0 only when the log has a
# `Test run with N tests ... passed` line with N > 0 and no `✘ Test run` line.
# Anything else (no summary, 0 tests, a failed run, a crash or timeout) prints why and returns 1.
tart_verdict() {
  local log="$1" summary count
  if grep -qE '^✘ Test run' "$log"; then echo "FAIL (the run reported failures)"; return 1; fi
  summary="$(grep -E '^✔ Test run with [0-9]+ tests? .*passed' "$log" | tail -1)"
  [[ -n "$summary" ]] || { echo "FAIL (no passing Test run summary: crash, timeout or incomplete run)"; return 1; }
  count="$(sed -E 's/^✔ Test run with ([0-9]+) tests?.*/\1/' <<<"$summary")"
  [[ "$count" -gt 0 ]] || { echo "FAIL (0 tests ran)"; return 1; }
  echo "PASS ($count tests)"
}
