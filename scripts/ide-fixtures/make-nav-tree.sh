#!/usr/bin/env bash
# Builds a scratch git repo with <count> files for Quick Open and project search checks:
#
#   scripts/ide-fixtures/make-nav-tree.sh <dir> <count>
#
# <dir> must not exist (or be empty). Files sit in nested folders (about 100 per leaf), with
# camelCase names, and every 5,000th file has a multibyte name. One commit holds everything.
set -euo pipefail

dir="${1:?usage: make-nav-tree.sh <dir> <count>}"
count="${2:?usage: make-nav-tree.sh <dir> <count>}"
[[ "$count" =~ ^[1-9][0-9]*$ ]] || { echo "count must be a positive integer" >&2; exit 1; }
if [[ -e "$dir" && -n "$(ls -A "$dir" 2>/dev/null)" ]]; then
  echo "refusing to use $dir: it is not empty" >&2
  exit 1
fi
mkdir -p "$dir"
cd "$dir"

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME="leo-app" GIT_AUTHOR_EMAIL="leo-app@example.invalid"
export GIT_COMMITTER_NAME="leo-app" GIT_COMMITTER_EMAIL="leo-app@example.invalid"
git init -q -b main

# One awk process creates the files: a shell loop would be far slower at 100,000.
awk -v n="$count" 'BEGIN {
  split("Editor Session Sidebar Terminal Palette Workspace Renderer Cache Pane Menu", w, " ")
  split("alpha beta gamma delta epsilon zeta eta theta iota kappa", d, " ")
  split("Größe 日本語 café naïve", mb, " ")
  for (i = 0; i < n; i++) {
    leaf = int(i / 100)
    path = "src/" d[leaf % 10 + 1] "/" d[int(leaf / 10) % 10 + 1] "/" d[int(leaf / 100) % 10 + 1] leaf
    if (!(path in made)) { system("mkdir -p \"" path "\""); made[path] = 1 }
    name = tolower(substr(w[i % 10 + 1], 1, 1)) substr(w[i % 10 + 1], 2) w[int(i / 10) % 10 + 1] i
    if (i % 5000 == 4999) name = mb[int(i / 5000) % 4 + 1] i
    print "// " name > (path "/" name ".swift")
    close(path "/" name ".swift")
  }
}'
git add -A
git commit -q -m "nav tree: $count files"
echo "built $count files in $dir"
