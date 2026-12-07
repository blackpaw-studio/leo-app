#!/usr/bin/env bash
# Run the Leo unit suite on macOS 26.2 in a throwaway Tart VM, the way CI does
# (full injected-host run). Some TextKit hangs only show up on 26.2 once a grammar
# is warm, so only the full run counts.
# Usage: scripts/tart/leo-tests-262.sh [--all | --group NAME]      (default: --all)
# Env:   GHOSTTYKIT_SRC  checkout holding macos/GhosttyKit.xcframework (default /Users/evan/.leo/agents/leoterm)
#        ZIG_SHARE_SRC   a zig-out/share directory (default: this repo's, else $GHOSTTYKIT_SRC/zig-out/share)
#        MAX_RUNNING_VMS (default 2)   WAIT_RETRIES (default 60)   WAIT_SECONDS (default 60)
# Exit:  0 tests passed; 1 tests failed or run incomplete; 2 usage or setup error.
# The VM is stopped and deleted on any exit. Only a VM this script started is ever stopped.
set -uo pipefail

readonly IMAGE="ghcr.io/cirruslabs/macos-tahoe-xcode:26.3"
readonly MAX_RUNNING_VMS="${MAX_RUNNING_VMS:-2}"
readonly WAIT_RETRIES="${WAIT_RETRIES:-60}"
readonly WAIT_SECONDS="${WAIT_SECONDS:-60}"
readonly BOOT_RETRIES=60
readonly GHOSTTYKIT_SRC="${GHOSTTYKIT_SRC:-/Users/evan/.leo/agents/leoterm}"
readonly VM_USER=admin
readonly VM_SHARE="/Volumes/My Shared Files/repo"
readonly VM_WORK="/Users/$VM_USER/work"

mode_args=()
case "${1:---all}" in
  --all) ;;
  --group) [[ -n "${2:-}" ]] || { echo "usage: $0 [--all | --group NAME]" >&2; exit 2; }
           mode_args=(--group "$2") ;;
  *) echo "usage: $0 [--all | --group NAME]" >&2; exit 2 ;;
esac

repo="$(git rev-parse --show-toplevel)" || exit 2
vm="leo-262-$(date +%s)-$$"
started=0
cloned=0
run_pid=""
tmp="$(mktemp -d)"

cleanup() {
  local rc=$?
  trap - EXIT INT TERM
  if [[ $started -eq 1 ]]; then tart stop "$vm" >/dev/null 2>&1 || true; fi
  [[ -n "$run_pid" ]] && wait "$run_pid" 2>/dev/null
  if [[ $cloned -eq 1 ]]; then tart delete "$vm" >/dev/null 2>&1 || echo "WARN: could not delete $vm" >&2; fi
  rm -rf "$tmp"
  exit $rc
}
trap cleanup EXIT
trap 'exit 130' INT TERM

running_vms() { tart list 2>/dev/null | awk '$NF == "running"' | wc -l | tr -d ' '; }

vm_exec() { tart exec "$vm" "$@"; }

if [[ -z "${ZIG_SHARE_SRC:-}" ]]; then
  for cand in "$repo/zig-out/share" "$GHOSTTYKIT_SRC/zig-out/share"; do
    [[ -d "$cand" ]] && { ZIG_SHARE_SRC="$cand"; break; }
  done
fi
[[ -d "$GHOSTTYKIT_SRC/macos/GhosttyKit.xcframework" ]] || { echo "missing $GHOSTTYKIT_SRC/macos/GhosttyKit.xcframework (set GHOSTTYKIT_SRC)" >&2; exit 2; }
[[ -d "${ZIG_SHARE_SRC:-}" ]] || { echo "no zig-out/share found (set ZIG_SHARE_SRC)" >&2; exit 2; }

# At most MAX_RUNNING_VMS VMs per host: wait for a slot, bounded.
for ((i = 0; ; i++)); do
  n="$(running_vms)"
  [[ "$n" -lt "$MAX_RUNNING_VMS" ]] && break
  if [[ $i -ge $WAIT_RETRIES ]]; then echo "still $n running VMs after $WAIT_RETRIES checks; not booting" >&2; exit 2; fi
  echo "$n running VMs (limit $MAX_RUNNING_VMS); recheck $((i + 1))/$WAIT_RETRIES in ${WAIT_SECONDS}s"
  sleep "$WAIT_SECONDS"
done

echo "== clone $IMAGE -> $vm =="
cloned=1
tart clone "$IMAGE" "$vm" || exit 2
started=1
tart run --no-graphics --dir "repo:$repo:ro" "$vm" >"$tmp/vm.log" 2>&1 &
run_pid=$!

echo "== waiting for guest agent =="
for ((i = 0; i < BOOT_RETRIES; i++)); do
  vm_exec true >/dev/null 2>&1 && break
  kill -0 "$run_pid" 2>/dev/null || { echo "VM exited early:" >&2; tail -5 "$tmp/vm.log" >&2; exit 2; }
  sleep 5
done
[[ $i -lt $BOOT_RETRIES ]] || { echo "guest agent never came up" >&2; exit 2; }
echo "guest: $(vm_exec sw_vers -productVersion)"

echo "== stage sources =="
# Copy the worktree off the (read-only) share so DerivedData and builds stay on the VM disk.
vm_exec bash -c "set -e; rm -rf '$VM_WORK'; mkdir -p '$VM_WORK'; rsync -a --exclude .git '$VM_SHARE/' '$VM_WORK/'" || { echo "stage failed" >&2; exit 2; }
# Zig outputs: gitignored, so they come from the pre-built checkout. The tarball stream avoids a second share.
mkdir -p "$tmp/zig-out" && ln -s "$ZIG_SHARE_SRC" "$tmp/zig-out/share"
tar -C "$GHOSTTYKIT_SRC" -cf - macos/GhosttyKit.xcframework \
  | tart exec -i "$vm" bash -c "set -e; tar -C '$VM_WORK' -xf -" || { echo "copy of GhosttyKit failed" >&2; exit 2; }
tar -C "$tmp" -chf - zig-out/share \
  | tart exec -i "$vm" bash -c "set -e; tar -C '$VM_WORK' -xf -" || { echo "copy of zig-out/share failed" >&2; exit 2; }
# No brew on the VM's PATH, so no `timeout`: shim it (leo-runtests.sh and the CI scripts call it).
vm_exec bash -c "set -e; mkdir -p ~/bin; cat > ~/bin/timeout <<'SH'
#!/bin/bash
secs=\"\$1\"; shift
\"\$@\" & pid=\$!
( sleep \"\$secs\"; kill -TERM \$pid 2>/dev/null ) & killer=\$!
wait \$pid; rc=\$?
if kill -0 \$killer 2>/dev/null; then kill \$killer 2>/dev/null; else rc=124; fi
exit \$rc
SH
chmod +x ~/bin/timeout" || exit 2
# Same as leo-ci.yml: the Cirrus image's Full Keyboard Access breaks the launch focus tests.
vm_exec defaults write -g AppleKeyboardUIMode -int 0 || exit 2

echo "== run ${mode_args[*]:-full injected-host run} on macOS 26.2 =="
start=$SECONDS
vm_exec bash -c "export DEVELOPER_DIR=\"\$(xcode-select -p)\"; export PATH=\"\$HOME/bin:\$PATH\"; cd '$VM_WORK/macos' && git init -q 2>/dev/null; bash scripts/leo-runtests.sh ${mode_args[*]:-}" 2>&1 | tee "$tmp/run.log"
rc=${PIPESTATUS[0]}
echo "== runtime $((SECONDS - start))s =="

if [[ $rc -ne 0 ]]; then echo "RESULT: FAIL (rc=$rc)"; exit 1; fi
if [[ ${#mode_args[@]} -eq 0 ]]; then
  grep -qE 'Test run with [0-9]+ tests' "$tmp/run.log" || { echo "RESULT: FAIL (no test summary)"; exit 1; }
  if sed -n '/-- failures --/,/== swiftlint ==/p' "$tmp/run.log" | grep -q '✘'; then echo "RESULT: FAIL (failed tests)"; exit 1; fi
fi
echo "RESULT: PASS on $(vm_exec sw_vers -productVersion)"
