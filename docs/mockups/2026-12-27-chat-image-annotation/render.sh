#!/bin/sh
# Renders the four boards to PNG at 2x. Needs playwright-cli and python3
# (file:// is blocked, so the folder is served on localhost).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
port=${PORT:-8791}
echo '{"browser":{"contextOptions":{"deviceScaleFactor":2,"viewport":{"width":1700,"height":1200}}}}' > "$tmp/config.json"
python3 -m http.server "$port" --bind 127.0.0.1 --directory "$here" >/dev/null 2>&1 &
server=$!
cd "$tmp"
trap 'playwright-cli -s=annot close >/dev/null 2>&1 || true; kill "$server"; cd /; rm -rf "$tmp"' EXIT
sleep 1
playwright-cli -s=annot open --config="$tmp/config.json" >"$tmp/log" || { cat "$tmp/log"; exit 1; }
for page in a b c states; do
  playwright-cli -s=annot goto "http://127.0.0.1:$port/$page.html" >"$tmp/log" || { cat "$tmp/log"; exit 1; }
  playwright-cli -s=annot screenshot .board --hires --filename="$tmp/$page.png" > "$tmp/log"
  if grep -q '### Error' "$tmp/log"; then cat "$tmp/log"; exit 1; fi
  cp "$tmp/$page.png" "$here/$page.png"
done
