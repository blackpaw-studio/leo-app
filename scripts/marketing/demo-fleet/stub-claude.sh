#!/bin/bash
# Stand-in for the `claude` CLI on the demo daemons' PATH. It never talks to a
# model: it paints a canned, Claude-Code-looking session for the agent it was
# started as ($LEO_PROCESS_NAME), anchors the input box to the bottom of the
# pane (redrawing on resize), then idles. If the agent has a brief file the
# daemon's hook endpoint accepts, it posts it once so briefs arrive the way a
# real agent's would.
#
# It can also replay a short script of daemon events for its agent
# (events/<agent>.events: tab-separated "delay kind json" lines): `hook` posts
# a Claude hook payload (attention), `chat` an agent chat post, `ask` a chat
# question card, `user` a message from the user's side. These go through the
# same routes a real agent and the apps use.
#
# Env (set by seed-demo-fleet.sh): DEMO_SCREENS (dir of <agent>.ans files),
# DEMO_BRIEFS (dir of <agent>.json brief bodies), DEMO_EVENTS (dir of
# <agent>.events), DEMO_WEB_PORT.
set -u

case "${1:-}" in
  --version) echo "2.1.0 (Claude Code)"; exit 0 ;;
esac

name="${LEO_PROCESS_NAME:-agent}"
screen="${DEMO_SCREENS:-/nonexistent}/${name}.ans"
brief="${DEMO_BRIEFS:-/nonexistent}/${name}.json"

# Post the brief once: the web API's bearer (LEO_API_TOKEN) plus this launch's
# own attention token, which is how the daemon knows which agent is writing. Failures are silent: briefs are optional.
post_brief() {
  [ -f "$brief" ] && [ -n "${LEO_ATTENTION_TOKEN:-}" ] && [ -n "${DEMO_WEB_PORT:-}" ] || return 0
  local body
  body=$(printf '{"token":"%s","brief":%s}' "$LEO_ATTENTION_TOKEN" "$(cat "$brief")")
  curl -s -m 5 -o /dev/null -H "Authorization: Bearer ${LEO_API_TOKEN:-}" \
    -H 'Content-Type: application/json' -d "$body" \
    "http://127.0.0.1:${DEMO_WEB_PORT}/api/agent/brief" || true
}

# --- event script ------------------------------------------------------------

session_id() {
  local prev="" arg
  for arg in "$@"; do
    if [ "$prev" = "--session-id" ]; then echo "$arg"; return; fi
    prev="$arg"
  done
}
SESSION_ID="$(session_id "$@")"
api() { # <path> <json-body>: the web API, as this agent's launch
  curl -s -m 15 -o /dev/null -H "Authorization: Bearer ${LEO_API_TOKEN:-}" \
    -H 'Content-Type: application/json' -d "$2" "http://127.0.0.1:${DEMO_WEB_PORT}$1" || true
}

run_events() {
  local file="${DEMO_EVENTS:-/nonexistent}/${name}.events" delay kind json payload
  [ -f "$file" ] && [ -n "${LEO_ATTENTION_TOKEN:-}" ] && [ -n "${DEMO_WEB_PORT:-}" ] || return 0
  while IFS=$'\t' read -r delay kind json; do
    case "$delay" in ''|'#'*) continue ;; esac
    sleep "$delay"
    case "$kind" in
      hook)
        # Splice this launch's session id in front of the payload's own fields.
        payload="{\"session_id\":\"$SESSION_ID\",${json#\{}"
        api /api/agent/hook "$(printf '{"token":"%s","payload":%s}' "$LEO_ATTENTION_TOKEN" "$payload")" ;;
      chat) api "/api/agent/$name/chat/post" "$json" ;;
      ask) api "/api/agent/$name/chat/ask" "$json" ;;
      user)
        curl -s -m 15 -o /dev/null --unix-socket "${LEO_SOCKET:-/nonexistent}" \
          -H 'Content-Type: application/json' -d "$json" "http://x/api/v1/chat/$name/messages" || true ;;
    esac
  done < "$file"
}

DIM=$'\033[2m'; RST=$'\033[0m'; ORANGE=$'\033[38;5;173m'; GREY=$'\033[38;5;245m'

# Replay of a screen recorded from a real Claude Code session (tmux
# `capture-pane -e`) at this pane's width: screens/real/<agent>.<theme>.<cols>.snap,
# with the cursor cell in <...>.cur. The theme comes from the file the fleet's
# `theme` command writes. Bottom-anchored, so a taller or shorter pane still
# shows the live end of the session. Returns 1 when no snapshot fits.
draw_real() {
  local rows cols theme f cx cy line n=0 pad drop i
  local -a lines=()
  # Ask the controlling terminal: tput reads stderr/stdout, which Leo may redirect.
  read -r rows cols < <(stty size </dev/tty 2>/dev/null) || true
  if [ -z "$cols" ]; then rows=40; cols=120; fi
  theme=dark
  [ "$(cat "${DEMO_THEME_FILE:-/nonexistent}" 2>/dev/null)" = light ] && theme=light
  f="${DEMO_SCREENS:-/nonexistent}/real/${name}.${theme}.${cols}.snap"
  [ -f "$f" ] || return 1
  while IFS= read -r line; do lines[n]="$line"; n=$((n + 1)); done < "$f"
  read -r cx cy < "${f%.snap}.cur" 2>/dev/null || { cx=0; cy=$((n - 1)); }
  pad=$((rows - n)); drop=0
  if [ "$pad" -lt 0 ]; then drop=$((-pad)); pad=0; fi
  printf '\033[2J\033[H'
  for ((i = 0; i < pad; i++)); do printf '\n'; done
  for ((i = drop; i < n; i++)); do
    printf '%s' "${lines[i]}"
    if [ "$i" -lt $((n - 1)) ]; then printf '\n'; fi
  done
  printf '\033[0m\033[%d;%dH' "$((cy - drop + pad + 1))" "$((cx + 1))"
}

draw() {
  local rows cols body_lines pad i rule
  if draw_real; then return; fi
  rows=$(tput lines 2>/dev/null || echo 40)
  cols=$(tput cols 2>/dev/null || echo 120)
  printf '\033[2J\033[H'
  printf '%s\n' "${ORANGE}✻${RST} Welcome to ${ORANGE}Claude Code${RST}"
  printf '%s\n' "${GREY}  /help for help · cwd: ${PWD/#$HOME/~}${RST}"
  printf '\n'
  body_lines=3
  if [ -f "$screen" ]; then
    cat "$screen"
    body_lines=$((body_lines + $(wc -l < "$screen")))
  fi
  pad=$((rows - body_lines - 5))
  for ((i = 0; i < pad; i++)); do printf '\n'; done
  if [ -f "${screen%.ans}.noinput" ]; then return; fi
  rule=$(printf '%*s' "$((cols - 2))" '' | tr ' ' '─')
  printf '%s\n' "${GREY}╭${rule}╮${RST}"
  printf '%s\n' "${GREY}│${RST} > ${DIM}Try \"fix the failing test\"${RST}"
  printf '%s\n' "${GREY}╰${rule}╯${RST}"
  printf '%s' "${GREY}  ? for shortcuts${RST}"
}

stty -echo 2>/dev/null
trap draw WINCH
draw
post_brief &
run_events &
# Keep stdin drained so typed input never echoes over the canned screen.
while true; do
  sleep 3600 &
  wait $!
done
