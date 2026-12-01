#!/usr/bin/env bash
# Seed one demo agent's Leo Chat thread for the Chat marketing shot.
#
#   seed-chat-thread.sh [agent]        (default: quill-web; the fleet must be up)
#
# Goes through the daemon's own chat routes, the ones the apps and the
# leo_chat_post / leo_chat_ask tools use, so the thread renders exactly as a
# real one would. Top to bottom it holds:
#   - the agent's own first post (demo-fleet/events/<agent>.events)
#   - a short reply from the user
#   - an agent post with an image attachment (demo-fleet/chat/quill-dark-mode.png)
#   - an agent post with a report attachment (demo-fleet/chat/dark-mode-report.md)
#   - an unanswered question card with three options
# Re-run `seed-demo-fleet.sh down && up` first: the thread is append-only.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHAT="$HERE/demo-fleet/chat"
ROOT="${DEMO_ROOT:-/tmp/leo-demo}"
AGENT="${1:-quill-web}"
SOCK="$ROOT/main/home/.leo/state/leo.sock"
PORT=18490
TOKEN_FILE="$ROOT/main/home/.leo/state/agent.token"

die() { echo "seed-chat-thread: $*" >&2; exit 1; }

case "$ROOT" in /tmp/*|/private/tmp/*) ;; *) die "DEMO_ROOT must live under /tmp" ;; esac
[ -S "$SOCK" ] || die "demo daemon is not up (no $SOCK); run seed-demo-fleet.sh up"
[ -f "$TOKEN_FILE" ] || die "no agent token at $TOKEN_FILE"
[[ "$AGENT" =~ ^[a-z0-9-]+$ ]] || die "bad agent name"

# The agent's side: POST /api/agent/<name>/chat/<route> with the agent token.
agent_api() { # <route> <json-body>
  curl -sf -m 15 -H "Authorization: Bearer $(cat "$TOKEN_FILE")" \
    -H 'Content-Type: application/json' -d "$2" "http://127.0.0.1:$PORT/api/agent/$AGENT/chat/$1" >/dev/null \
    || die "chat/$1 failed"
}

# Wait for the agent's own scripted post, so the order is stable.
for _ in $(seq 1 60); do
  n="$(curl -s -m 5 --unix-socket "$SOCK" "http://x/api/v1/chat/$AGENT/messages" | { grep -o '"direction"' || true; } | wc -l | tr -d ' ')"
  [ "${n:-0}" -ge 1 ] && break
  sleep 1
done
[ "${n:-0}" -ge 1 ] || die "$AGENT has no first post yet (is it running its events script?)"

# The user's side: the apps' route, over the unix socket.
user_post() {
  curl -sf -m 15 --unix-socket "$SOCK" -H 'Content-Type: application/json' -d "$1" \
    "http://x/api/v1/chat/$AGENT/messages" >/dev/null || die "user message failed"
}

user_post '{"text":"Nice. Can you show me how it looks on the editor page?"}'
sleep 1
agent_api post "$(printf '{"text":"Here is the editor in dark mode. The status colors stay the same, and only the chrome and text change.","files":["%s"]}' "$CHAT/quill-dark-mode.png")"
sleep 1
agent_api post "$(printf '{"text":"Full test report attached: 7 new tests, all passing, contrast checked against WCAG AA.","files":["%s"]}' "$CHAT/dark-mode-report.md")"
sleep 1
# wait_s 1: the ask card is posted and left open; this call returns pending.
agent_api ask '{"question":"Ship the dark-mode toggle in this release?","input":{"type":"radio","options":[{"value":"now","label":"Ship it in 2.4"},{"value":"flag","label":"Ship behind a flag first"},{"value":"later","label":"Hold for the next release"}]},"wait_s":1}'
echo "seeded $AGENT thread"
