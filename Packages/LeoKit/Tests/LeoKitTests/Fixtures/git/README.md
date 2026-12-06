# git fixtures

Raw stdout of the commands Leo runs, one directory per git version, written by
`scripts/ide-fixtures/capture-git-fixtures.sh <git-binary> <out-dir>`. Files are
`<scenario>.<command>.out`. Tests are parameterized over every directory here and
hold hand-written expectations; never regenerate expectations from a parser.

| Directory | Captured with |
|---|---|
| `2.47.0` | Homebrew git 2.47.0 |
| `apple-2.54.0` | `/usr/bin/git`, Apple Git-157 |

**Not captured yet:** git 2.23 (the supported minimum) or 2.25.1. Building 2.23.0 from the
kernel.org tarball was blocked by the sandbox, and the `ubuntu:20.04` fallback needs a
running Docker daemon (colima was stopped). To add it, run
`docker run --rm -v "$PWD/scripts/ide-fixtures:/s:ro" -v "$PWD/<out>:/out" ubuntu:20.04 sh -c 'apt-get update && apt-get install -y git && bash /s/capture-git-fixtures.sh /usr/bin/git /out'`
into `2.25.1/`; the parser tests pick the new directory up automatically.

Facts the fixtures pin: with `core.quotepath=off`, git quotes only control characters,
`"` and `\` in diff paths (C-style, octal for raw bytes); `---`/`+++` lines get a
trailing TAB when the path contains a space; `status --porcelain=v2` lists entries in
path-byte order, not creation order.

`git grep -o --column` (`grep-only`, `grep-regex-only`) reports the second and later matches
of a line at a drifting column (previous column plus the earlier matches' end offsets; 44
instead of 30 for `text.txt` line 1, on both captured versions). The parser trusts only the
first column of the plain run and the first `-o` text of each line, and only when that text
equals the line's bytes at that column.
