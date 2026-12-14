#!/bin/sh
# Renders every artboard at 2x, light and dark, into png/. Needs playwright-cli
# and python3 (file:// is blocked, so the folder is served on localhost).
# Usage: ./render.sh <playwright config json with deviceScaleFactor 2>
set -eu
here=$(cd "$(dirname "$0")" && pwd)
cfg=$1
port=8765
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$here" >/dev/null 2>&1 &
server=$!
trap 'kill "$server"; playwright-cli -s=nwn close >/dev/null 2>&1 || true; rm -rf "$here/.playwright-cli"' EXIT
sleep 1
playwright-cli -s=nwn open --config="$cfg" >/dev/null
shot() { # page query out
  playwright-cli -s=nwn goto "http://127.0.0.1:$port/$1?$2" >/dev/null
  playwright-cli -s=nwn screenshot .stage --hires --filename="$here/png/$3.png" | grep -q '### Error' && { echo "failed: $3"; exit 1; } || true
}
for theme in light dark; do
  for state in off denied held; do shot settings.html "state=$state&theme=$theme" "settings-$state-$theme"; done
  shot whatsnew-a.html "theme=$theme" "whatsnew-a-$theme"
  shot whatsnew-b.html "theme=$theme" "whatsnew-b-$theme"
done
