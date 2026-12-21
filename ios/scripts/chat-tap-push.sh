#!/bin/bash
# Pushes a real (plaintext) chat notification at the booted simulator once the
# LeoChatTapPushTests UI test signals it is ready. Usage:
#   chat-tap-push.sh <udid> <marker-dir>
set -euo pipefail
udid=$1 dir=$2
cat > "$dir/payload.json" <<JSON
{"aps":{"alert":{"title":"agent-1","body":"Fixture chat ping"},"sound":"default","thread-id":"fixture-Dionysus/agent-1"},
 "kind":"chat","daemon_id":"fixture-Dionysus","agent":"agent-1","message_id":"fixture-m1"}
JSON
until [ -e "$dir/push-ready" ]; do sleep 0.5; done
sleep 1
xcrun simctl push "$udid" studio.blackpaw.leo.ios "$dir/payload.json"
