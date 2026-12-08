#!/bin/bash
# Build + run the Leo Swift test suite headlessly (works with a locked console).
# Usage: macos/scripts/leo-runtests.sh [label]   (from any checkout or lane root)
#        macos/scripts/leo-runtests.sh --group changes-review|agent-edit|navigation|engine-m2   (only that group's suites, host tier on)
# Logs: /tmp/leo-build-<label>.log, /tmp/leo-tests-<label>.log.
# Sourcing this file only defines its functions (see test_leo-runtests.sh).
set -uo pipefail

readonly FAILURE_LIST_LIMIT=30

# The plan's `changes-review` group (docs/plans/2026-12-06-ide-changes-review.md): every suite of the
# Changes review. Run it with `macos/scripts/leo-runtests.sh --group changes-review` (host tier on).
readonly CHANGES_REVIEW_GROUP_PATTERN='^(LeoChanges|LeoDiff|LeoInlineDiff|LeoComment|LeoReviewBar|LeoReview|LeoHunk|LeoGit|LeoEdge|LeoUncommitted)'

# The `agent-edit` group (docs/plans/2026-12-07-ide-agent-edit-merge.md): the agent-edit merge's suites.
readonly AGENT_EDIT_GROUP_PATTERN='^(LeoEditorDocument|LeoEditorBuffer|LeoOpenFileWatcher|LeoReload|LeoMerge|LeoPendingSave|LeoEditorBanner|LeoEditorTabBar|LeoEditorMenuActions|LeoKeepMineNotice|LeoUnsavedEditorsGate|LeoTextPairDiff|LeoAgentEdit|LeoAgentAnnotation|LeoOffline)'

# The `navigation` group (docs/plans/2026-12-07-ide-navigation.md): Quick Open, symbols, project search.
readonly NAVIGATION_GROUP_PATTERN='^(LeoQuickOpen|LeoSymbolNavigator|LeoSymbolOutline|LeoJumpBar|LeoProjectSearch|LeoSearchNavigator|LeoReplace(All|Integration)|LeoEditorPreview|LeoWorkspaceBrowserReveal|LeoNavigationMenu|LeoNavigationFixture)'

# The `engine-m2` group (docs/plans/2026-12-08-ide-editor-engine-m2.md): folding, multi-cursor, the editor engine.
readonly ENGINE_M2_GROUP_PATTERN='^(LeoFold[A-Z]|LeoMultiCursor|LeoCaretOverlay|LeoEditorKeys|LeoProjection|LeoParagraphRefresh|LeoEditorGutter|LeoEditorTextKit2|LeoEditorSharedBuffer|LeoEngineM2)'

# Every Tests/Leo suite whose name matches `pattern`, comma-separated.
suites_matching() {
  grep -rhE '^(@MainActor )?(final )?(struct|class) [A-Za-z0-9]+Tests?\b' Tests/Leo \
    | sed -E 's/^(@MainActor )?(final )?(struct|class) ([A-Za-z0-9]+).*/\4/' \
    | grep -E "$1" | sort -u | paste -sd, -
}

# The test suites of `group`, comma-separated for LEO_TEST_FILTER; empty for an unknown group.
group_filter() {
  case "$1" in
    changes-review) suites_matching "$CHANGES_REVIEW_GROUP_PATTERN" ;;
    agent-edit) suites_matching "$AGENT_EDIT_GROUP_PATTERN" ;;
    navigation) suites_matching "$NAVIGATION_GROUP_PATTERN" ;;
    engine-m2) suites_matching "$ENGINE_M2_GROUP_PATTERN" ;;
  esac
}

# Print the failed tests named in a Swift Testing log, one line each:
# plain `foo() failed after ...` and parameterized
# `foo(_:) with N test cases failed after ...` (B-114). Per-issue
# "recorded an issue" lines, suites, and the run summary are left out.
list_failures() {
  grep -E '^✘ Test [^ ]+\([^ ]*\)( with [0-9]+ test cases?)? failed after' "$1" \
    | head -"$FAILURE_LIST_LIMIT"
}

build_for_testing() {
  local build_log="$1"
  echo "== build-for-testing =="
  xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty \
    -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc \
    -skipMacroValidation -derivedDataPath build/DD \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO \
    > "$build_log" 2>&1
  local rc=$?
  if [ $rc -ne 0 ]; then
    echo "BUILD FAILED (rc=$rc). Errors:"
    grep -E "error:|warning: .*(deprecat)" "$build_log" | head -40
    return 1
  fi
  echo "build ok"
}

# Only a group's suites, through the filtered runner (the injected host below can't filter).
run_group() {
  local filter
  filter="$(group_filter "$1")"
  [ -n "$filter" ] || { echo "unknown or empty test group: $1" >&2; exit 2; }
  DERIVED_DATA="$PWD/build/DD" LOG="/tmp/leo-tests-$1.log" LEO_HOST_TESTS=1 LEO_TEST_FILTER="$filter" \
    bash ../.github/scripts/leo/run-unit-tests.sh
}

main() {
  export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode-26.3.0.app/Contents/Developer}"
  cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
  if [ "${1:-}" = "--group" ]; then run_group "${2:?usage: --group NAME}"; exit $?; fi
  local label="${1:-run}"
  local log="/tmp/leo-tests-$label.log"

  build_for_testing "/tmp/leo-build-$label.log" || exit 1

  local D="$DEVELOPER_DIR" APP="$PWD/build/DD/Build/Products/Debug/Leo.app"
  local test_timeout="${LEO_TEST_TIMEOUT:-900}"  # a normal run takes ~95 s; loaded hosts (load 300+) need far longer (B-073)
  timeout "$test_timeout" env DEVELOPER_DIR="$D" \
    DYLD_FRAMEWORK_PATH="$D/Platforms/MacOSX.platform/Developer/Library/Frameworks:$D/Library/Frameworks" \
    DYLD_LIBRARY_PATH="$D/Platforms/MacOSX.platform/Developer/usr/lib" \
    DYLD_INSERT_LIBRARIES="$D/Platforms/MacOSX.platform/Developer/usr/lib/libXCTestBundleInject.dylib" \
    XCInjectBundleInto="$APP/Contents/MacOS/Leo" \
    "$APP/Contents/MacOS/Leo" -XCTest All "$APP/Contents/PlugIns/GhosttyTests.xctest" > "$log" 2>&1
  local host_rc=$?
  echo "== results =="
  grep -E 'Test run with' "$log" | tail -3
  # No Swift Testing summary means the host never finished the run: killed by
  # the timeout (rc 124), crashed, or exited. Say so instead of looking green.
  if ! grep -qE 'Test run with [0-9]+ tests' "$log"; then
    local why
    if [ $host_rc -eq 124 ]; then why="killed by the ${test_timeout}s timeout (LEO_TEST_TIMEOUT)"; else why="test host exited rc=$host_rc"; fi
    echo "!! RUN INCOMPLETE: no test summary in $log -- $why"
    echo "!! $(grep -cE 'Test .* (passed|failed) after' "$log") tests reported; last log lines:"
    tail -3 "$log" | cut -c1-200
    exit 2
  fi
  echo "-- failures --"
  list_failures "$log"
  echo "== swiftlint =="
  swiftlint lint --strict --quiet 2>&1 | head -30 || true
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
