#!/usr/bin/env bash
# Stage an isolated, fully fictional Leo fleet for marketing screenshots.
#
#   seed-demo-fleet.sh up           start the demo daemons and spawn the agents
#   seed-demo-fleet.sh up-empty     start only `main`: fresh config, no agents (first-run onboarding)
#   seed-demo-fleet.sh down         stop them and their tmux servers
#   seed-demo-fleet.sh status       what is running
#   seed-demo-fleet.sh theme light|dark   write the terminal palette the app reads
#   seed-demo-fleet.sh app-env      the env (KEY=VALUE per line) a demo app launch needs
#
# Two daemons run side by side: `main` (This Mac) and `build-box` (a pretend
# second machine). Both are real `leo service` processes with scratch config,
# scratch HOME, a private tmux server, and a stub `claude` that paints a canned
# session (stub-claude.sh). Nothing here reads or writes ~/.leo, the production
# daemon, or any real agent. See scripts/marketing/README.md.
#
# Env: DEMO_ROOT (default /tmp/leo-demo; keep it short, unix sockets cap at 104
# bytes), LEO_BIN (default: `leo` on PATH).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KIT="$HERE/demo-fleet"
ROOT="${DEMO_ROOT:-/tmp/leo-demo}"
LEO_BIN="${LEO_BIN:-$(command -v leo || true)}"
UID_NUM="$(id -u)"

MAIN_PORT=18490
BOX_PORT=18491
MAIN_AGENTS=(harbor-api lighthouse-docs orchard-ios tidepool-ml quill-web dune-infra)
BOX_AGENTS=(ci-runner bench-suite)

die() { echo "seed-demo-fleet: $*" >&2; exit 1; }

# --- guards ------------------------------------------------------------------

guard_root() {
  case "$ROOT" in
    /tmp/*|/private/tmp/*) ;;
    *) die "DEMO_ROOT must live under /tmp (got $ROOT)" ;;
  esac
  case "$ROOT" in
    "$HOME"/.leo*|*/.leo/*) die "DEMO_ROOT must not be inside ~/.leo" ;;
  esac
  [ -n "$LEO_BIN" ] && [ -x "$LEO_BIN" ] || die "no leo binary (set LEO_BIN)"
}

# --- per-side layout ---------------------------------------------------------

side_home()   { echo "$ROOT/$1/home"; }
side_config() { echo "$ROOT/$1/home/.leo/leo.yaml"; }
side_socket() { echo "$ROOT/$1/home/.leo/state/leo.sock"; }
side_tmux()   { echo "$ROOT/$1/tmux"; }
side_tmux_socket() { echo "$ROOT/$1/tmux/tmux-$UID_NUM/leo"; }
side_pidfile() { echo "$ROOT/$1/daemon.pid"; }
side_port()   { [ "$1" = main ] && echo "$MAIN_PORT" || echo "$BOX_PORT"; }
side_agents() { if [ "$1" = main ]; then echo "${MAIN_AGENTS[@]}"; else echo "${BOX_AGENTS[@]}"; fi; }

# The scrubbed environment for one side, as `env -i` arguments. `env -i` drops
# every LEO_*, CLAUDE_*, TMUX* variable the caller exported; PATH puts the stub
# `claude` first.
side_env() {
  local side="$1"
  printf '%s\n' \
    "PATH=$ROOT/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
    "HOME=$(side_home "$side")" "CFFIXED_USER_HOME=$(side_home "$side")" \
    "TMUX_TMPDIR=$(side_tmux "$side")" "USER=${USER:-demo}" "LANG=${LANG:-en_US.UTF-8}" \
    "DEMO_SCREENS=$ROOT/screens" "DEMO_THEME_FILE=$ROOT/theme" "DEMO_BRIEFS=$KIT/briefs" "DEMO_EVENTS=$KIT/events" \
    "DEMO_WEB_PORT=$(side_port "$side")"
}

# Run a command inside one side's scrubbed environment. The cwd is scratch, so
# config auto-detect cannot walk up to a production leo.yaml.
in_side() {
  local side="$1"; shift
  local -a envargs
  while IFS= read -r line; do envargs+=("$line"); done < <(side_env "$side")
  ( cd "$ROOT/$side" && exec env -i "${envargs[@]}" "$@" )
}

leo_cli() { local side="$1"; shift; in_side "$side" "$LEO_BIN" -c "$(side_config "$side")" "$@"; }

# --- setup -------------------------------------------------------------------

write_config() {
  local side="$1" cfg port ws
  cfg="$(side_config "$side")"; port="$(side_port "$side")"
  mkdir -p "$(dirname "$cfg")/state" "$(side_tmux "$side")"
  {
    cat <<EOF
defaults:
    model: sonnet
    max_turns: 0
    session: fresh
web:
    enabled: true
    port: $port
    bind: 127.0.0.1
brief:
    enabled: true
templates:
EOF
    for name in $(side_agents "$side"); do
      ws="$(side_home "$side")/projects/$name"
      mkdir -p "$ws"
      printf '    %s:\n        workspace: %s\n' "$name" "$ws"
    done
  } > "$cfg"
}

install_stub() {
  mkdir -p "$ROOT/bin" "$ROOT/screens"
  cp "$KIT/stub-claude.sh" "$ROOT/bin/claude"
  chmod +x "$ROOT/bin/claude"
  # The app looks for `leo` at ~/.local/bin/leo, and its HOME is the demo HOME.
  # Terminal panes start under login(1), which resets HOME to the real one, so
  # that `leo` is a wrapper that pins the demo HOME, tmux dir and config. A
  # pane can then never reach the production daemon.
  local wrapper; wrapper="$(side_home main)/.local/bin/leo"
  mkdir -p "$(dirname "$wrapper")"
  rm -f "$wrapper"
  cat > "$wrapper" <<EOF
#!/bin/sh
export HOME="$(side_home main)" CFFIXED_USER_HOME="$(side_home main)" TMUX_TMPDIR="$(side_tmux main)"
unset TMUX TMUX_PANE LEO_CONFIG
exec "$LEO_BIN" -c "$(side_config main)" "\$@"
EOF
  chmod +x "$wrapper"
  # {token} -> ANSI escapes.
  local src name
  for src in "$KIT"/screens/*.txt; do
    name="$(basename "$src" .txt)"
    sed -e $'s/{r}/\033[0m/g' -e $'s/{b}/\033[1m/g' -e $'s/{d}/\033[2m/g' \
        -e $'s/{o}/\033[38;5;173m/g' -e $'s/{g}/\033[38;5;245m/g' \
        -e $'s/{G}/\033[38;5;71m/g' -e $'s/{R}/\033[38;5;167m/g' "$src" > "$ROOT/screens/$name.ans"
  done
  # Screens recorded from a real Claude Code session (see README, "Real Claude
  # Code screens"): <agent>.<theme>.<cols>.snap plus the cursor cell in .cur.
  rm -rf "$ROOT/screens/real"
  if [ -d "$KIT/screens/real" ]; then cp -R "$KIT/screens/real" "$ROOT/screens/real"; fi
  # No screen gets the stub's own input box: its right edge cannot track the
  # pane width while the chat/browser panes resize, and a clipped box shows.
  for src in "$KIT"/screens/*.txt; do : > "$ROOT/screens/$(basename "$src" .txt).noinput"; done
}

# Print the pid in a pidfile only when that process is alive AND its command
# line mentions $ROOT. A stale pidfile whose pid was recycled by an unrelated
# process (this is a long-lived workstation) must never be signalled.
owned_pid() {
  local pf="$1" pid cmd
  [ -f "$pf" ] || return 1
  pid="$(cat "$pf" 2>/dev/null)" || return 1
  case "$pid" in ''|*[!0-9]*) return 1 ;; esac
  cmd="$(ps -p "$pid" -o command= 2>/dev/null)" || return 1
  case "$cmd" in *"$ROOT"*) echo "$pid" ;; *) return 1 ;; esac
}

daemon_alive() { owned_pid "$(side_pidfile "$1")" >/dev/null; }

wait_for_socket() {
  local sock="$1" i
  for i in $(seq 1 60); do
    if curl -s -m 2 --unix-socket "$sock" -o /dev/null http://x/health 2>/dev/null; then return 0; fi
    sleep 0.5
  done
  return 1
}

start_daemon() {
  local side="$1"
  if daemon_alive "$side"; then echo "$side: daemon already running"; return; fi
  rm -f "$(side_socket "$side")"
  local -a envargs
  while IFS= read -r line; do envargs+=("$line"); done < <(side_env "$side")
  ( cd "$ROOT/$side" && exec env -i "${envargs[@]}" "$LEO_BIN" -c "$(side_config "$side")" service ) \
    </dev/null >>"$ROOT/$side/daemon.log" 2>&1 &
  echo $! > "$(side_pidfile "$side")"
  disown 2>/dev/null || true
  wait_for_socket "$(side_socket "$side")" || die "$side daemon did not come up; see $ROOT/$side/daemon.log"
}

agent_listed() {
  # Capture first: `grep -q` closing the pipe early would trip pipefail.
  local listing
  listing="$(leo_cli "$1" agent list 2>/dev/null || true)"
  grep -qE "^$2[[:space:]]" <<<"$listing"
}

spawn_agents() {
  local side="$1" name
  for name in $(side_agents "$side"); do
    if agent_listed "$side" "$name"; then continue; fi
    leo_cli "$side" agent spawn "$name" >/dev/null || die "could not spawn $name on $side"
  done
}

cmd_up() {
  guard_root
  mkdir -p "$ROOT/main" "$ROOT/build-box"
  install_stub
  write_config main
  write_config build-box
  cmd_theme "${DEMO_THEME:-dark}" >/dev/null
  start_daemon main
  start_daemon build-box
  spawn_agents main
  spawn_agents build-box
  hide_tmux_status main
  hide_tmux_status build-box
  start_site
  cmd_status
}

# First-run state: only the `main` daemon, a fresh-install config (only the
# seeded `assistant` template) and no agents. Used to exercise onboarding.
write_config_empty() {
  local cfg; cfg="$(side_config main)"
  mkdir -p "$(dirname "$cfg")/state" "$(side_tmux main)" "$(side_home main)/workspace"
  cat > "$cfg" <<EOF
defaults:
    model: sonnet
    max_turns: 0
    session: fresh
web:
    enabled: true
    port: $MAIN_PORT
    bind: 127.0.0.1
brief:
    enabled: true
templates:
    assistant:
        workspace: $(side_home main)/workspace
        harness_options:
            remote_control: true
EOF
}

cmd_up_empty() {
  guard_root
  mkdir -p "$ROOT/main"
  # A previous fleet's agent records would be restored by the daemon; start clean.
  # Also stops a stale `main` daemon and its tmux server from an earlier `up`.
  stop_side main
  install_stub
  write_config_empty
  # The app spawns the agent after this script exits, so hide the tmux status line (real hostname and clock)
  # through the demo home's own tmux.conf instead of `hide_tmux_status`.
  printf 'set -g status off\n' > "$(side_home main)/.tmux.conf"
  cmd_theme "${DEMO_THEME:-dark}" >/dev/null
  start_daemon main
  cmd_status_side main
}

cmd_status_side() {
  if daemon_alive "$1"; then
    echo "== $1 (pid $(cat "$(side_pidfile "$1")"), socket $(side_socket "$1"))"
    leo_cli "$1" agent list 2>&1 | head -20
  else
    echo "== $1: down"
  fi
}

# A tiny static "fake app" (the Quill page) the browser-pane shots load. Served
# from a copy under $ROOT so nothing outside /tmp is exposed.
SITE_PORT=18492
start_site() {
  local pf="$ROOT/site.pid"
  mkdir -p "$ROOT/site"
  cp "$KIT/site/index.html" "$ROOT/site/index.html"
  if owned_pid "$pf" >/dev/null; then return; fi
  ( cd "$ROOT/site" && exec python3 -I -m http.server "$SITE_PORT" --bind 127.0.0.1 --directory "$ROOT/site" ) \
    </dev/null >"$ROOT/site.log" 2>&1 &
  echo $! > "$pf"
  disown 2>/dev/null || true
}

stop_site() {
  local pf="$ROOT/site.pid"
  local pid
  if pid="$(owned_pid "$pf")"; then kill "$pid" 2>/dev/null || true; fi
  rm -f "$pf"
}

# The tmux status line carries the real hostname and clock; no shot wants it.
hide_tmux_status() {
  local tsock; tsock="$(side_tmux_socket "$1")"
  [ -S "$tsock" ] || return 0
  tmux -S "$tsock" set-option -g status off 2>/dev/null || true
}

# --- teardown ----------------------------------------------------------------

stop_side() {
  local side="$1" pf pid tsock i
  pf="$(side_pidfile "$side")"
  if pid="$(owned_pid "$pf")"; then
    kill "$pid" 2>/dev/null || true
    for i in $(seq 1 20); do kill -0 "$pid" 2>/dev/null || break; sleep 0.5; done
    # Re-verify before the hard kill: the pid could have been recycled meanwhile.
    if pid="$(owned_pid "$pf")"; then kill -9 "$pid" 2>/dev/null || true; fi
  fi
  rm -f "$pf"
  # Only ever this side's own tmux socket, by explicit path: a bare
  # `tmux kill-server` can hit whichever server $TMUX points at.
  tsock="$(side_tmux_socket "$side")"
  if [ -S "$tsock" ]; then tmux -S "$tsock" kill-server 2>/dev/null || true; fi
  # The fleet is recreated from scratch on every `up`: leftover agent records
  # would be restored by the next daemon start (racing `up`'s spawns into
  # duplicates), and leftover chat rows would stack old asks. guard_root has
  # already pinned $ROOT under /tmp.
  rm -rf "$ROOT/$side/home/.leo/state"
}

cmd_down() {
  guard_root
  stop_side main
  stop_side build-box
  stop_site
  # Anything still running out of the demo root is ours to report.
  local left
  left="$(pgrep -fl -- "$ROOT/" 2>/dev/null | grep -v "seed-demo-fleet" || true)"
  if [ -n "$left" ]; then echo "still running:"; echo "$left"; else echo "demo fleet down"; fi
}

cmd_status() {
  guard_root
  local side
  for side in main build-box; do
    if daemon_alive "$side"; then
      echo "== $side (pid $(cat "$(side_pidfile "$side")"), socket $(side_socket "$side"))"
      leo_cli "$side" agent list 2>&1 | head -20
    else
      echo "== $side: down"
    fi
  done
}

# --- terminal palette --------------------------------------------------------

cmd_theme() {
  guard_root
  local mode="${1:-}" dir cfg
  case "$mode" in light|dark) ;; *) die "theme needs light or dark" ;; esac
  dir="$(side_home main)/Library/Application Support/com.mitchellh.ghostty"
  cfg="$dir/config.ghostty"
  mkdir -p "$dir"
  {
    cat <<'EOF'
font-size = 14
window-padding-x = 10
window-padding-y = 6
cursor-style-blink = false
mouse-hide-while-typing = true
confirm-close-surface = false
window-save-state = never
EOF
    if [ "$mode" = dark ]; then
      cat <<'EOF'
background = #16181d
foreground = #d6dae1
selection-background = #2c3340
cursor-color = #d6dae1
EOF
    else
      cat <<'EOF'
background = #fbfbf9
foreground = #2a2d34
selection-background = #dfe4ec
cursor-color = #2a2d34
EOF
    fi
  } > "$cfg"
  mkdir -p "$ROOT"; echo "$mode" > "$ROOT/theme"
  echo "$mode"
}

# --- app launch env ----------------------------------------------------------

cmd_app_env() {
  guard_root
  cat <<EOF
HOME=$(side_home main)
CFFIXED_USER_HOME=$(side_home main)
TMUX_TMPDIR=$(side_tmux main)
LEO_SOCKET_PATH=$(side_socket main)
LEO_ATTENTION_FIXTURE=$KIT/fixtures/attention.json
LEO_PROGRESS_FIXTURE=$KIT/fixtures/progress.json
EOF
}

case "${1:-}" in
  up) cmd_up ;;
  up-empty) cmd_up_empty ;;
  down) cmd_down ;;
  status) cmd_status ;;
  theme) shift; cmd_theme "${1:-}" ;;
  app-env) cmd_app_env ;;
  *) sed -n '2,12p' "${BASH_SOURCE[0]}"; exit 2 ;;
esac
