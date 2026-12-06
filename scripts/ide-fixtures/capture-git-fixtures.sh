#!/usr/bin/env bash
# Captures raw `git` output for the Leo IDE parser tests.
#
#   capture-git-fixtures.sh <git-binary> <out-dir>
#
# Deterministic: throwaway HOME, no system config, fixed identities and dates.
# Each scenario builds a scratch repo and writes `<scenario>.<command>.out` files
# holding the command's exact stdout. Expected values in tests are hand-written,
# never copied from a parser's output. The argv below must stay in step with
# Packages/LeoKit/Sources/LeoKit/Git/LeoGitCommand.swift.
set -euo pipefail

GIT_BIN=${1:?usage: capture-git-fixtures.sh <git-binary> <out-dir>}
OUT=${2:?usage: capture-git-fixtures.sh <git-binary> <out-dir>}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export HOME="$WORK/home"
mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Fixture Author" GIT_AUTHOR_EMAIL="author@example.com"
export GIT_COMMITTER_NAME="Fixture Committer" GIT_COMMITTER_EMAIL="committer@example.com"
export LC_ALL=C

# The fixed prefix every Leo git command starts with (decision 2 of the exec-layer plan).
G=("$GIT_BIN" --no-pager -c color.ui=false -c core.quotepath=off -c diff.noprefix=false
   -c diff.mnemonicPrefix=false -c diff.relative=false -c log.showSignature=false
   -c commit.gpgsign=false -c protocol.file.allow=always)

TICK=0
SCEN=""
REPO=""

new_repo() {
  SCEN=$1
  TICK=0  # every scenario starts at the same fixed date, so dates don't depend on scenario order
  REPO="$WORK/$1"
  mkdir -p "$REPO"
  cd "$REPO"
  "${G[@]}" init -q
  "${G[@]}" symbolic-ref HEAD refs/heads/main
}

commit() { # commit <message>: stages nothing, uses a fresh fixed date per call
  TICK=$((TICK + 1))
  local stamp="$((1577836800 + TICK * 86400)) +0000"
  GIT_AUTHOR_DATE=$stamp GIT_COMMITTER_DATE=$stamp "${G[@]}" commit -q --allow-empty -m "$1"
}

capture() { # capture <name> <git args…>: stdout of the command to <scenario>.<name>.out
  local name=$1
  shift
  "${G[@]}" "$@" >"$OUT/$SCEN.$name.out" || true
}

lines() { # lines <prefix> <count>
  local i
  for ((i = 1; i <= $2; i++)); do printf '%s %d\n' "$1" "$i"; done
}

HOSTILE=('-rf' '--force' '$(touch pwned)' 'a"b' "a'b" $'new\nline' ':(top)x' '*' 'sp ace' 'back\slash' $'tab\there' 'ünï')

# --- status shapes ----------------------------------------------------------
new_repo status-basic
lines base 12 >modify.txt
echo gone >delete.txt
lines rename 10 >rename-old.txt
echo plain >mixed.txt
echo run >mode.sh
printf 'ignored/\n' >.gitignore
"${G[@]}" add .
commit "base"
echo extra >>modify.txt
rm delete.txt
"${G[@]}" mv rename-old.txt rename-new.txt
echo edit >>rename-new.txt
"${G[@]}" add -u
echo staged >>mixed.txt
"${G[@]}" add mixed.txt
echo unstaged >>mixed.txt
chmod +x mode.sh
echo new >added.txt
"${G[@]}" add added.txt
echo untracked >untracked.txt
mkdir -p ignored && echo skip >ignored/skipped.txt
capture status status --porcelain=v2 -z --branch --untracked-files=all
capture status-ignored status --porcelain=v2 -z --branch --untracked-files=all --ignored
capture diff-head diff -M --no-ext-diff --no-textconv -U3 HEAD --
capture numstat diff -M --no-ext-diff --no-textconv --numstat -z HEAD --
capture ls-files ls-files -co --exclude-standard -z

new_repo status-unborn
capture status-empty status --porcelain=v2 -z --branch --untracked-files=all
echo one >first.txt
"${G[@]}" add first.txt
echo loose >loose.txt
capture status status --porcelain=v2 -z --branch --untracked-files=all

new_repo status-detached
echo one >a.txt
"${G[@]}" add a.txt
commit one
echo two >>a.txt
"${G[@]}" add a.txt
commit two
"${G[@]}" checkout -q --detach HEAD~1
capture status status --porcelain=v2 -z --branch --untracked-files=all

new_repo status-upstream
ORIGIN="$WORK/status-upstream-origin"
"${G[@]}" init -q --bare "$ORIGIN"
"${G[@]}" -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
echo one >a.txt
"${G[@]}" add a.txt
commit one
"${G[@]}" remote add origin "$ORIGIN"
"${G[@]}" push -q origin main
"${G[@]}" branch -q --set-upstream-to=origin/main main
OTHER="$WORK/status-upstream-other"
"${G[@]}" clone -q "$ORIGIN" "$OTHER"
(cd "$OTHER" && echo remote >r.txt && "${G[@]}" add r.txt && commit remote && "${G[@]}" push -q origin HEAD:main)
echo local >l.txt
"${G[@]}" add l.txt
commit local
"${G[@]}" fetch -q origin
capture status status --porcelain=v2 -z --branch --untracked-files=all

new_repo status-conflict
echo base >c.txt
"${G[@]}" add c.txt
commit base
"${G[@]}" checkout -q -b topic
echo topic >c.txt
"${G[@]}" add c.txt
commit topic
"${G[@]}" checkout -q main
echo main >c.txt
"${G[@]}" add c.txt
commit main
"${G[@]}" merge topic >/dev/null 2>&1 || true
capture status status --porcelain=v2 -z --branch --untracked-files=all
capture diff-head diff -M --no-ext-diff --no-textconv -U3 HEAD --

# --- hostile file names ------------------------------------------------------
new_repo hostile
for name in "${HOSTILE[@]}"; do printf 'one\n' >"./$name"; done
"${G[@]}" --literal-pathspecs add -- "${HOSTILE[@]}"
commit hostile
for name in "${HOSTILE[@]}"; do printf 'two\n' >>"./$name"; done
capture status status --porcelain=v2 -z --branch --untracked-files=all
capture diff-head diff -M --no-ext-diff --no-textconv -U3 HEAD --
capture numstat diff -M --no-ext-diff --no-textconv --numstat -z HEAD --
capture ls-files ls-files -co --exclude-standard -z
"${G[@]}" --literal-pathspecs add -- "${HOSTILE[@]}"
capture diff-cached diff -M --no-ext-diff --no-textconv -U3 --cached --

# --- unified diff shapes -----------------------------------------------------
SUBSRC="$WORK/subsrc"
mkdir -p "$SUBSRC"
(cd "$SUBSRC" && "${G[@]}" init -q && "${G[@]}" symbolic-ref HEAD refs/heads/main && echo sub >s.txt && "${G[@]}" add s.txt && commit sub)

new_repo diffcases
lines base 12 >modify.txt
echo gone >delete.txt
lines rename 10 >rename-edit-old.txt
lines same 10 >rename-same-old.txt
printf '\000\001\002binary\377' >binary.bin
echo run >mode.sh
printf 'a\nb\nc' >noeol.txt
printf 'one\r\ntwo\r\nthree\r\n' >crlf.txt
cat >func.c <<'C'
#include <stdio.h>

static int add(int a, int b)
{
    int total = a + b;
    return total;
}

// pad 1
// pad 2
// pad 3
// pad 4
// pad 5
// pad 6
// pad 7
// pad 8

static int twice(int a)
{
    int doubled = add(a, a);
    return doubled;
}
C
: >empty-keep.txt
echo one >oneline.txt
printf 'caf\351\n' >latin1.txt
echo unicode >ünï.txt
"${G[@]}" add . >/dev/null
"${G[@]}" submodule add -q "$SUBSRC" sub
"${G[@]}" add .
commit base
echo extra >>modify.txt
sed -i.bak 's/base 3/base three/' modify.txt && rm modify.txt.bak
rm delete.txt
"${G[@]}" mv rename-edit-old.txt rename-edit-new.txt
echo edit >>rename-edit-new.txt
"${G[@]}" mv rename-same-old.txt rename-same-new.txt
printf '\000\001\003changed\377' >binary.bin
chmod +x mode.sh
printf 'a\nb\nchanged' >noeol.txt
printf 'one\r\nCHANGED\r\nthree\r\n' >crlf.txt
sed -i.bak -e 's/int total = a + b;/int total = a + b + 1;/' -e 's/stdio.h/stdlib.h/' -e 's/return doubled;/return doubled + 1;/' func.c && rm func.c.bak
: >empty-new.txt
echo two >oneline.txt
printf 'caf\351 au lait\n' >latin1.txt
echo changed >>ünï.txt
(cd sub && echo more >>s.txt && "${G[@]}" add s.txt && commit more)
"${G[@]}" add -A
capture diff-head diff -M --no-ext-diff --no-textconv -U3 HEAD --
capture diff-head-w diff -M --no-ext-diff --no-textconv -U3 -w HEAD --
capture numstat diff -M --no-ext-diff --no-textconv --numstat -z HEAD --
capture status status --porcelain=v2 -z --branch --untracked-files=all

new_repo empty-deleted
: >empty.txt
echo keep >keep.txt
"${G[@]}" add .
commit base
rm empty.txt
capture diff-head diff -M --no-ext-diff --no-textconv -U3 HEAD --
capture numstat diff -M --no-ext-diff --no-textconv --numstat -z HEAD --

# --- commits: show, log, blame -------------------------------------------------
new_repo history
echo root >root.txt
"${G[@]}" add root.txt
commit root
ROOT=$("${G[@]}" rev-parse HEAD)
"${G[@]}" checkout -q -b feature
echo feature >feature.txt
"${G[@]}" add feature.txt
commit feature
"${G[@]}" checkout -q main
echo main >main.txt
"${G[@]}" add main.txt
commit main-side
NORMAL=$("${G[@]}" rev-parse HEAD)
TICK=$((TICK + 1))
stamp="$((1577836800 + TICK * 86400)) +0000"
GIT_AUTHOR_DATE=$stamp GIT_COMMITTER_DATE=$stamp "${G[@]}" merge -q --no-ff -m "Merge feature" feature
MERGE=$("${G[@]}" rev-parse HEAD)
capture show-root show -M -m --first-parent --no-ext-diff --no-textconv --format= -U3 "$ROOT" --
capture show-normal show -M -m --first-parent --no-ext-diff --no-textconv --format= -U3 "$NORMAL" --
capture show-merge show -M -m --first-parent --no-ext-diff --no-textconv --format= -U3 "$MERGE" --
capture log log -z --format='%H%x00%h%x00%an%x00%at%x00%s%x00' "$ROOT..HEAD"
capture merge-base merge-base "$ROOT" HEAD
printf '%s\n' "root=$ROOT" "normal=$NORMAL" "merge=$MERGE" >"$OUT/history.shas.out"

new_repo blame
printf 'alpha\nbeta\ngamma\n' >b.txt
"${G[@]}" add b.txt
commit first
printf 'alpha\nBETA\ngamma\n' >b.txt
"${G[@]}" add b.txt
commit second
capture blame blame --porcelain -L 1,3 HEAD -- b.txt
capture blame-line2 blame --porcelain -L 2,2 HEAD -- b.txt

# --- git grep ----------------------------------------------------------------------
new_repo grep
printf 'héllo wörld 😀 match and match\nplain match\nno hit here\n' >text.txt
printf 'match at start\n' >"sp ace.txt"
"${G[@]}" add .
commit grep
capture grep grep -z -n --column -I -F -e match -- .
capture grep-regex grep -z -n --column -I -E -e 'mat[c]h' -- .
# -o: one record per match, each with its own column. Leo asks git for every match position
# rather than re-running the user's regex in Swift.
capture grep-only grep -z -n --column -I -F -o -e match -- .
capture grep-regex-only grep -z -n --column -I -E -o -e 'mat[c]h' -- .

# --- content lines that start with a backslash (not the "\ No newline" marker) -----------
new_repo backslash
printf 'keep\n\\ literal backslash line\nend\n' >bs.txt
"${G[@]}" add bs.txt
commit base
printf 'keep\n\\ literal backslash line\nCHANGED\n\\ No newline at end of file\nend\n' >bs.txt
capture diff-head diff -M --no-ext-diff -U3 HEAD --

# --- hunk lines that start with a UTF-8 BOM (first line of a BOM file) ---------------------
new_repo bom
BOM=$'\357\273\277'
printf '%sctx 1\nctx 2\nctx 3\nctx 4\nctx 5\n' "$BOM" >ctx.txt
printf '%sgone\nrest\n' "$BOM" >rem.txt
printf 'rest\n' >add.txt
printf 'ok\n\377bad\n' >bad.txt
"${G[@]}" add .
commit base
printf '%sctx 1\nctx 2\nCHANGED\nctx 4\nctx 5\n' "$BOM" >ctx.txt
printf 'rest\n' >rem.txt
printf '%snew\nrest\n' "$BOM" >add.txt
printf 'ok\n\377BAD\n' >bad.txt
capture diff-head diff -M --no-ext-diff -U3 HEAD --

# --- names git both quotes and pads with a TAB on ---/+++ (space plus quote/non-ASCII) ----
new_repo quotedtab
mkdir -p "s d"
lines base 5 >"s d/é.txt"
lines base 5 >'sp "q".txt'
lines base 5 >'only space.txt'
lines same 10 >'old "q" name.txt'
lines other 10 >'old "r" name.txt'
"${G[@]}" add .
commit base
echo more >>"s d/é.txt"
echo more >>'sp "q".txt'
echo more >>'only space.txt'
"${G[@]}" mv 'old "q" name.txt' 'new "q" name.txt'
echo edit >>'new "q" name.txt'
"${G[@]}" mv 'old "r" name.txt' 'new "r" name.txt'
capture diff-head diff -M --no-ext-diff -U3 HEAD --
# quotepath on additionally quotes the non-ASCII name
capture diff-head-quotepath -c core.quotepath=on diff -M --no-ext-diff -U3 HEAD --

# --- version -------------------------------------------------------------------------
"$GIT_BIN" version >"$OUT/version.out"
printf '%s\n' "git: $("$GIT_BIN" version)" >"$OUT/README.md.tmp"
mv "$OUT/README.md.tmp" "$OUT/captured-with.txt"
echo "captured $(ls "$OUT" | wc -l | tr -d ' ') files into $OUT"
