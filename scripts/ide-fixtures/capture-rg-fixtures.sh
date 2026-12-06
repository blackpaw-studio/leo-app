#!/usr/bin/env bash
# Captures raw `rg` output for the Leo IDE search-parser tests.
#
#   capture-rg-fixtures.sh <rg-binary> <out-dir>
#
# The argv must stay in step with Packages/LeoKit/Sources/LeoKit/Navigation/LeoSearchCommand.swift.
set -euo pipefail

RG_BIN=${1:?usage: capture-rg-fixtures.sh <rg-binary> <out-dir>}
OUT=${2:?usage: capture-rg-fixtures.sh <rg-binary> <out-dir>}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export LC_ALL=C
export HOME="$WORK/home"
mkdir -p "$HOME"

TREE="$WORK/tree"
mkdir -p "$TREE/sub" "$TREE/.git"
cd "$TREE"
printf 'plain match here\nno hit\nsecond match and match\n' >plain.txt
printf 'héllo wörld 😀 match tail\n' >unicode.txt
printf 'match in a sub folder\n' >sub/inner.txt
printf 'match in a spaced name\n' >"sp ace.txt"
printf 'a line with -dash inside and match\n' >-dash.txt
printf '%s match at the end\n' "$(printf 'x%.0s' $(seq 1 450))" >long.txt
printf 'match\000binary content\n' >binary.dat
printf 'match in git dir\n' >.git/config
printf 'match in a hidden file\n' >.hidden
printf 'match in a unicode name\n' >"café.txt"
# Not captured: a non-UTF-8 filename. APFS rejects those, so the {"bytes": base64}
# path shape is covered by a hand-written record in the parser tests.

RG=("$RG_BIN" --json --line-number --column --max-columns 400 --max-filesize 5M)
"${RG[@]}" -F -e match -- . >"$OUT/search.fixed.out" || true
"${RG[@]}" -e 'mat[c]h' -- . >"$OUT/search.regex.out" || true
"${RG[@]}" -F -i -w -e MATCH -- . >"$OUT/search.word-case.out" || true
"${RG[@]}" -F --glob='!sub/**' -e match -- . >"$OUT/search.excluded.out" || true
"${RG[@]}" -F -e -dash -- . >"$OUT/search.dash-pattern.out" || true
"$RG_BIN" --files --hidden -g '!.git' -0 . >"$OUT/files.out" || true
"$RG_BIN" --version | head -1 >"$OUT/version.out"
echo "captured $(ls "$OUT" | wc -l | tr -d ' ') files into $OUT"
