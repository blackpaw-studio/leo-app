#!/usr/bin/env bash
# Launch the demo Leo.app against the demo fleet in one appearance.
#
#   launch-demo-app.sh <path/to/Leo.app> light|dark [KEY=VALUE ...]
#
# The app must be a Debug build with its bundle id overridden (see README.md).
# Extra KEY=VALUE pairs (e.g. LEO_INBOX_FIXTURE=<file>) are added to the launch
# environment. Any running copy of that exact bundle is quit first. Run
# `seed-demo-fleet.sh up` before this.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
app="${1:?usage: launch-demo-app.sh <Leo.app> light|dark [KEY=VALUE ...]}"; mode="${2:?light or dark}"; shift 2
case "$mode" in light) style=Light ;; dark) style=Dark ;; *) echo "mode must be light or dark" >&2; exit 2 ;; esac

# Resolve to an absolute path: the process patterns below match the executable
# path, and a relative one would also match /Applications/Leo.app.
[ -d "$app" ] || { echo "no such app bundle: $app" >&2; exit 2; }
app="$(cd "$app" && pwd)"

bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")"
case "$bundle_id" in
  *.demo) ;;
  *) echo "refusing to launch $bundle_id: the demo app's bundle id must end in .demo" >&2; exit 1 ;;
esac

"$HERE/seed-demo-fleet.sh" theme "$mode" >/dev/null

# Quit a previous copy of this exact bundle (by its executable path, never by name).
app_pattern="^$app/Contents/MacOS/Leo( |\$)"
pkill -f "$app_pattern" 2>/dev/null || true
# Wait for it to exit: it writes its defaults while quitting, and the writes
# below must land after that.
for _ in $(seq 1 20); do pgrep -f "$app_pattern" >/dev/null || break; sleep 0.5; done
sleep 1

envargs=()
while IFS= read -r line; do envargs+=(--env "$line"); done < <("$HERE/seed-demo-fleet.sh" app-env)
for extra in "$@"; do envargs+=(--env "$extra"); done

# Appearance and Sparkle's first-run prompt live in the demo bundle's own
# defaults domain (never as app arguments: Ghostty would parse them as config).
defaults write "$bundle_id" AppleInterfaceStyle "$style"
defaults write "$bundle_id" SUEnableAutomaticChecks -bool false
defaults write "$bundle_id" SUHasLaunchedBefore -bool true
# Every capture starts with nothing marked seen, so finished items show in the Inbox.
defaults delete "$bundle_id" leo.inbox.seen 2>/dev/null || true

open -n "$app" --stderr "${DEMO_ROOT:-/tmp/leo-demo}/app.err" --stdout "${DEMO_ROOT:-/tmp/leo-demo}/app.out" "${envargs[@]}"
echo "launched $bundle_id ($mode)"
