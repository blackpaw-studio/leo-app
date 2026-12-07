#!/usr/bin/env bash
# Posts one step to a debug Leo running with LEO_AGENT_EDIT_FIXTURE:
#   agent-edit-step.sh 'edit:3:some text' | save | compare | machine:off | machine:on
# Run it on the machine the app runs on (distributed notifications are local).
set -euo pipefail
[[ $# -eq 1 ]] || { echo "usage: $0 <step>" >&2; exit 2; }
# The object is "<sequence>|<step>": the sequence keeps two identical steps
# distinct so the system never coalesces them.
seq=$(perl -MTime::HiRes=time -e 'printf "%d", time*1000000')
osascript -l JavaScript -e 'function run(argv) {
  ObjC.import("Foundation");
  $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately(
    "studio.blackpaw.leo.agent-edit-fixture.step", argv[0], $(), true);
}' "$seq|$1"
echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) posted step: $1"
