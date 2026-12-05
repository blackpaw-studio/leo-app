#!/bin/zsh
# Renders each artboard at 2x into png/ with playwright-cli (browser already open).
# Open a private session at 2x first: playwright-cli -s=ide-mockups open --config=<json with browser.contextOptions.deviceScaleFactor = 2>
# Serve this folder first: python3 -m http.server 8765 --bind 127.0.0.1
# Usage: kit/shoot.sh [file.html ...]   (default: every numbered screen)
set -euo pipefail
dir="${0:A:h:h}"
cd "$dir"
files=("$@")
(( ${#files} )) || files=(0*.html)
work=$(mktemp -d)   # playwright-cli drops snapshot files in its cwd; keep them out of the repo
cd "$work"
for f in $files; do
  out="$dir/png/${f:r}.png"
  playwright-cli -s="${PW_SESSION:-ide-mockups}" goto "http://127.0.0.1:8765/$f" >/dev/null
  size=$(playwright-cli -s="${PW_SESSION:-ide-mockups}" eval "(() => { const s = document.querySelector('.stage'); return Math.ceil(s.offsetWidth) + ' ' + Math.ceil(s.offsetHeight); })()" | grep -Eo '[0-9]+ [0-9]+' | head -1)
  playwright-cli -s="${PW_SESSION:-ide-mockups}" resize ${=size} >/dev/null
  playwright-cli -s="${PW_SESSION:-ide-mockups}" screenshot --hires --filename="$out" >/dev/null
  echo "${out:t} ($size)"
done
rm -rf "$work"
