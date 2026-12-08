#!/usr/bin/env bash
# Writes known edits to a file the way an agent would, for the agent-edit
# merge capture fixture (LEO_AGENT_EDIT_FIXTURE). Prints every write with a UTC
# timestamp so a gate can measure write -> notice.
#
#   agent-edit-writer.sh <abs path> <scenario> [--ssh <host>]
#
# Scenarios:
#   reload          one write (the open buffer is clean)
#   burst           five writes, 200 ms apart
#   conflict        one write; run it after the fixture has made the buffer dirty
#   delete          removes the file
#   offline-change  one write; run it while the machine is disabled
#
# Each write replaces line 2 with "agent edit <n> <unix-ms>" (a file with fewer
# than 2 lines gets it appended), so the offset is always line 2.
set -euo pipefail

usage() { sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
[[ $# -ge 2 ]] || usage
path=$1 scenario=$2
shift 2
ssh_host=""
if [[ ${1:-} == --ssh ]]; then ssh_host=${2:?--ssh needs a host}; shift 2; fi
[[ $# -eq 0 ]] || usage
[[ $path == /* ]] || { echo "path must be absolute: $path" >&2; exit 2; }

# Runs a script on the file's machine.
on_target() {
  if [[ -n $ssh_host ]]; then
    local quoted
    quoted=$(printf '%q ' "$@")
    ssh "$ssh_host" "bash -s -- $quoted"
  else bash -s -- "$@"; fi
}

# UTC, millisecond resolution, taken on this machine.
stamp() { perl -MTime::HiRes=time -MPOSIX=strftime -e '$t=time; printf "%s.%03dZ\n", strftime("%Y-%m-%dT%H:%M:%S", gmtime($t)), ($t*1000)%1000'; }
now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time*1000'; }

write_line2() { # <n>
  local n=$1 text="agent edit $1 $(now_ms)"
  # Replace line 2 in place via a temp file + rename, as agents' editors do.
  on_target "$path" "$text" <<'REMOTE'
set -euo pipefail
file=$1 text=$2
tmp=$(mktemp "$file.XXXXXX")
# mktemp makes it 0600: give the replacement the original's mode.
chmod --reference="$file" "$tmp" 2>/dev/null || chmod "$(stat -f %Lp "$file" 2>/dev/null || stat -c %a "$file")" "$tmp"
awk -v t="$text" 'NR==2{print t; done=1; next} {print} END{if(!done){ if(NR<1) print ""; print t }}' "$file" > "$tmp"
mv "$tmp" "$file"
REMOTE
  echo "$(stamp) wrote line 2 = \"$text\" (write $n, $path${ssh_host:+ on $ssh_host})"
}

case $scenario in
  reload|conflict|offline-change) write_line2 1 ;;
  burst)
    # Writes start 200 ms apart (the wait is net of the time a write took).
    start=$(now_ms)
    for n in 1 2 3 4 5; do
      write_line2 "$n"
      [[ $n -eq 5 ]] || perl -MTime::HiRes=sleep,time -e '$d = $ARGV[0] / 1000 - time; sleep $d if $d > 0' $((start + 200 * n))
    done ;;
  delete)
    on_target "$path" <<'REMOTE'
rm -- "$1"
REMOTE
    echo "$(stamp) deleted $path${ssh_host:+ on $ssh_host}" ;;
  *) echo "unknown scenario: $scenario" >&2; usage ;;
esac
