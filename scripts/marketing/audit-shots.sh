#!/usr/bin/env bash
# Audit marketing screenshots before they leave the machine.
#
#   audit-shots.sh <dir> [--mac-size 2880x1800]
#
# For every PNG in <dir>:
#   1. pixel size: mac-* shots (except mac-plugins, whose pair must match) must be exactly --mac-size (a 1440x900 pt window
#      at 2x); all ios-* shots must share one size
#   2. OCR (Vision) the whole image and fail on any deny-list term
# OCR text is written to <dir>/ocr/<name>.txt for the manual pass. Exit 0 only
# when every image passes. The manual checklist (debug chrome, overlap,
# clipping, light/dark parity, status bar, cursor) is NOT automated: see
# scripts/marketing/README.md.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
dir="${1:?usage: audit-shots.sh <dir> [--mac-size WxH]}"; shift || true
mac_size="2880x1800"
while [ $# -gt 0 ]; do
  case "$1" in
    --mac-size) mac_size="$2"; shift 2 ;;
    *) echo "unknown arg $1" >&2; exit 2 ;;
  esac
done

shopt -s nullglob
shots=("$dir"/*.png)
[ ${#shots[@]} -gt 0 ] || { echo "no PNGs in $dir" >&2; exit 2; }
mkdir -p "$dir/ocr"

# Deny-list: the file plus every production agent workspace name (4+ chars, so
# short words like "leo" don't flood the audit).
terms="$(grep -vE '^\s*(#|$)' "$HERE/audit-denylist.txt")"
extra_file="${AUDIT_DENYLIST_EXTRA:-$HOME/.config/leo-marketing-denylist.txt}"
if [ -f "$extra_file" ]; then
  terms="$terms"$'\n'"$(grep -vE '^\s*(#|$)' "$extra_file")"
else
  echo "note: no personal deny-list at $extra_file (set AUDIT_DENYLIST_EXTRA); real names and hosts are not checked" >&2
fi
if [ -d "$HOME/.leo/agents" ]; then
  extra="$(ls "$HOME/.leo/agents" 2>/dev/null | grep -E '^[A-Za-z0-9._-]{4,}$' | grep -vE '\.(md|bak.*)$' || true)"
  terms="$terms"$'\n'"$extra"
fi

fail=0
ios_size=""
plugins_size=""
for shot in "${shots[@]}"; do
  name="$(basename "$shot" .png)"
  size="$(sips -g pixelWidth -g pixelHeight "$shot" | awk '/pixelWidth/{w=$2}/pixelHeight/{h=$2}END{print w "x" h}')"
  case "$name" in
    mac-plugins-*)
      # The Settings window has its own size; light and dark must still match.
      [ -n "$plugins_size" ] || plugins_size="$size"
      [ "$size" = "$plugins_size" ] || { echo "FAIL $name: size $size differs from the other plugins shot ($plugins_size)"; fail=1; } ;;
    mac-*)
      [ "$size" = "$mac_size" ] || { echo "FAIL $name: size $size, want $mac_size"; fail=1; } ;;
    ios-*)
      [ -n "$ios_size" ] || ios_size="$size"
      [ "$size" = "$ios_size" ] || { echo "FAIL $name: size $size differs from other iOS shots ($ios_size)"; fail=1; } ;;
  esac
done

swift "$HERE/ocr.swift" "${shots[@]}" > "$dir/ocr/_all.tsv"
for shot in "${shots[@]}"; do
  name="$(basename "$shot" .png)"
  awk -F'\t' -v p="$shot" '$1==p{print $2}' "$dir/ocr/_all.tsv" > "$dir/ocr/$name.txt"
  while IFS= read -r term; do
    [ -n "$term" ] || continue
    # Plain words match as whole words ("ian" must not trip on "brilliant");
    # anything with punctuation (paths, bundle ids, emails) matches as a fragment.
    flags=-iF; [[ "$term" =~ ^[A-Za-z0-9-]+$ ]] && flags=-iwF
    if grep -q $flags -- "$term" "$dir/ocr/$name.txt"; then
      reason="$(awk -F'\t' -v t="$term" 'tolower($1)==tolower(t){print $2; exit}' "$HERE/audit-allowlist.txt" 2>/dev/null || true)"
      if [ -n "$reason" ]; then echo "ALLOW $name: '$term' ($reason)"; continue; fi
      echo "FAIL $name: OCR contains '$term':"
      grep $flags -- "$term" "$dir/ocr/$name.txt" | head -3 | sed 's/^/    /'
      fail=1
    fi
  done <<<"$terms"
done

if [ "$fail" -eq 0 ]; then echo "audit passed: ${#shots[@]} images"; else echo "audit FAILED"; fi
exit "$fail"
