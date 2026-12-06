# Leo IDE Step 1: Exec Layer (Foundations)

Date: 2026-12-05 · Plan for build step 1 of [`docs/specs/2026-12-05-ide-overview.md`](../specs/2026-12-05-ide-overview.md) ("Order" item 1, "Cross-cutting: the remote exec layer", "Cross-cutting: the workspace model"). The specs win if this plan disagrees with them.

**Platform call:** pure logic goes in LeoKit and has to build for both macOS and iOS: no `Process` in `Sources/`, and any test that uses `Process` sits behind `#if os(macOS)`. The runners and the registry wiring are Mac-only app code. iOS gets no consumer in this project. **No UI.** Nothing in this step is visible to users.

## Layout

| Where | Files |
|---|---|
| `Packages/LeoKit/Sources/LeoKit/Exec/` | `LeoCommand.swift` (command, result, error, runner protocol), `LeoCommandLimits.swift` (timeouts and output limits), `LeoCommandLimiter.swift`, `LeoLimitedCommandRunner.swift` |
| `Packages/LeoKit/Sources/LeoKit/Git/` | `LeoGitCommand.swift`, `LeoGitVersion.swift`, `LeoGitQuotedPath.swift`, `LeoGitStatusParser.swift`, `LeoUnifiedDiffParser.swift`, `LeoGitNumstatParser.swift`, `LeoGitLogParser.swift`, `LeoGitBlameParser.swift`, `LeoGitWorkspace.swift` (+ `LeoGitWorkspace+Mutations.swift`), `LeoGitError.swift` |
| `Packages/LeoKit/Sources/LeoKit/Navigation/` | `LeoSearchQuery.swift`, `LeoSearchCommand.swift`, `LeoRipgrepJSONParser.swift`, `LeoGitGrepParser.swift` (this is where spec 4 puts them) |
| `Packages/LeoKit/Tests/LeoKitTests/` | `Exec/`, `Git/` and `Navigation/` suites; `Support/LeoFakeCommandRunner.swift`; `Support/LeoTestProcessRunner.swift` (`#if os(macOS)`); fixtures in `Fixtures/git/<version>/` and `Fixtures/rg/<version>/` |
| `macos/Sources/Features/Leo/Workspace/` (new) | `LeoExecProcess.swift`, `LeoLocalCommandRunner.swift`, `LeoSSHCommandRunner.swift`, `LeoExecutableLookup.swift` |
| `macos/Sources/Features/Leo/Hosts/` | `LeoSSHCommand.swift` (adds `execArguments`), `LeoMachineRegistry+Exec.swift` (new) |
| `macos/Tests/Leo/Workspace/` (new) | runner, quoting, registry and E2E suites |
| `scripts/ide-fixtures/` | `capture-git-fixtures.sh`, `capture-rg-fixtures.sh` |

## Verify commands

- **LeoKit unit tests:** `swift test --package-path Packages/LeoKit --filter <Suite>`. This is fast and is the main loop.
- **LeoKit iOS compile check:** `xcodebuild -scheme LeoKit -destination 'generic/platform=iOS' build` (run from `Packages/LeoKit`). Run it at steps 1, 11 and 18.
- **Mac app suites:**
  - Build, from `macos/` with `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer`, wrapped in `heavy` and started as a background job: `xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc -skipMacroValidation -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO`
  - Run: `xcodebuild test-without-building … -only-testing:GhosttyTests/<Suite> -parallel-testing-enabled NO`
  - If the console is locked, use the in-host runner instead (`LEO.md`).
- **Lint:** `cd macos && swiftlint lint --strict --quiet` before every commit that touches app code.

## Decisions this plan makes (within the specs)

1. **Read-only git commands pass `--no-optional-locks`** instead of setting `GIT_OPTIONAL_LOCKS=0`. Git documents the flag as equivalent, and it exists since 2.15. This keeps `LeoCommand` free of environment variables, which the fixed ssh script could not carry anyway.
2. **Every git argv starts with one fixed prefix:**
   `git --no-pager -c color.ui=false -c core.quotepath=off -c diff.noprefix=false -c diff.mnemonicPrefix=false -c diff.relative=false -c log.showSignature=false`
   User config could otherwise change what the parsers see. `diff` and `show` also pass `--no-ext-diff --no-textconv`.
3. **`--literal-pathspecs` goes on every git command that takes a path.** Without it, a file named `:(top)x` or `*` would be read as pathspec magic. `git grep` is the exception: its include and exclude globs become explicit `:(glob)…` and `:(exclude,glob)…` pathspecs.
4. **Revisions are validated, not escaped.** `--end-of-options` needs git 2.24 and the minimum is 2.23. Every rev, sha or branch argument must be non-empty, contain no NUL or whitespace, and not start with `-`, or the builder returns `nil` (a precondition failure in tests).
5. **`commit(message:)` uses `git commit --cleanup=whitespace -F -`.** The default cleanup mode would delete a summary line such as `#123 fix`.
6. **Error classification uses only tokens that don't depend on locale:** exit codes, `index.lock`, and `safe.directory`. That covers not-a-repo (exit 128), git busy and unsafe repository. English message text is never matched.
7. **Local tool lookup happens in Swift.** `LeoExecutableLookup` searches the inherited `PATH` plus `/opt/homebrew/bin:/usr/local/bin`. If the tool isn't found, the runner throws `.toolMissing` before launching anything. On ssh, the same condition shows up as exit 127.
8. **`LeoSSHCommand.execArguments(controlPath:directory:argv:)`** is the spec's `execArguments(controlPath:remoteCommand:)` with structured arguments. No caller can pass shell text; the fixed script is a `static let` next to `sftpServerBootstrapCommand`, byte-identical to the overview's script.
9. **`LeoGitWorkspace` provides raw operations and parsed results only.** `changes(in:)`, `LeoDiffScope`, the hunk classifier, the patch builder, untracked-as-added synthesis and the SFTP walk all belong to spec 3 and spec 4 plans.
10. **Runners refuse invalid commands:** a NUL in any argument, a non-absolute `directory`, or an `argv[0]` that isn't one of `git` or `rg` all fail as `.launchFailed`. Builders never throw, because a real filename cannot contain NUL.
11. **A command without stdin gets `/dev/null` as stdin,** so ssh never reads the app's stdin.

## Steps

Each step starts from its failing test (TDD), ends with its verify command, and is committed on its own.

**1. Exec core types** (`Exec/LeoCommand.swift`, `Exec/LeoCommandLimits.swift`)
- Types: `LeoCommand`, `LeoCommandResult`, `LeoCommandError` and `LeoCommandRunner`, exactly as in the overview.
- `LeoCommand.invalidReason: String?` reports the decision 10 checks.
- Named constants:
  - `LeoCommandTimeout.read = .seconds(15)`, `.commit = .seconds(120)`, `.search = .seconds(30)`
  - `LeoCommandOutputLimit.status = 16 MiB`, `.diff = 32 MiB`, `.blob = 8 MiB`, `.fileList = 64 MiB`, `.search = 16 MiB`, `.small = 1 MiB`
- Failing test `LeoCommandTests.rejectsNULRelativeDirectoryAndUnknownTool`: `#expect(cmd.invalidReason != nil)` for each case, and `nil` for a valid `git status`.
- Verify: `swift test --filter LeoCommandTests`, plus the iOS build.

**2. Per-host limiter** (`LeoCommandLimiter` actor with `permits = 4`; `LeoLimitedCommandRunner: LeoCommandRunner`, which wraps a runner and a limiter)
- `LeoCommandLimiter` is a FIFO queue whose waiters can be cancelled.
- Failing tests in `LeoCommandLimiterTests`, all using a gated fake runner (no sleeps):
  - `fifthCommandWaitsForAFreeSlot`: the 5th command is not started while 4 are in flight, and starts after one finishes.
  - `cancelledWaiterThrowsCancelledAndLeaksNoPermit`: it throws `.cancelled`; afterwards 4 new commands all start.
  - `slotsAreGrantedInArrivalOrder`.
  - `failedCommandReleasesItsSlot`.
- Verify: `swift test --filter LeoCommandLimiterTests`.

**3. Fixture capture** (see *Fixtures* below). Commit the scripts and their outputs. There's no test of its own; steps 4–10 consume the fixtures.

**4. `LeoGitVersion`**
- `parse(_:)` handles `git version 2.23.0`, `2.39.5 (Apple Git-154)`, `2.47.0.windows.1`, and garbage (returns `nil`). `isSupported` means `>= 2.23`.
- Failing test `LeoGitVersionTests.parsesAppleAndVendorSuffixes`: `#expect(LeoGitVersion.parse("git version 2.39.5 (Apple Git-154)") == .init(2,39,5))`, plus `2.22.9` is not supported.

**5. `LeoGitStatusParser`** (input `Data`, the output of `status --porcelain=v2 -z --branch`)
- Output `LeoGitStatus`:
  - `branch` (oid, or `.initial` for unborn; head, or `.detached`; upstream; ahead/behind)
  - `entries`: ordinary `1`, rename `2` (with origPath and score), unmerged `u`, untracked `?`, ignored `!`. Each has XY, submodule state, the three modes and the HEAD and index OIDs.
- Failing tests using fixtures: `parsesRenameWithOriginalPath`, `parsesUnbornAndDetachedHeaders`, `pathsWithSpacesQuotesAndNewlinesSurviveVerbatim` (`#expect(entries.map(\.path) == hostileNames)`), `parsesUnmergedEntry`, `truncatedRecordThrows`.

**6. `LeoUnifiedDiffParser` + `LeoGitQuotedPath`**
- `LeoGitQuotedPath.unquote` handles git's C-style quoting (`\"`, `\\`, `\t`, `\n`, octal bytes).
- The parser works on `Data` and returns `[LeoFileDiff]` (shape per spec 3 "Architecture"), plus `isValidUTF8` per file.
- Paths come from `---`/`+++` and `rename from/to`. Only when neither exists (binary, mode-only, empty new file) does it fall back to splitting the `diff --git` line the way git does: if the two paths are equal, split in the middle.
- Failing tests, each against a fixture:
  - every case in spec 3's "Testing" parser list;
  - hunk header without counts (`@@ -5 +5 @@`);
  - new and deleted empty files;
  - quoted hostile paths (`#expect(diff.path == "a\"b")`);
  - a non-UTF-8 body sets the flag;
  - a malformed hunk (fewer lines than its count) throws.

**7. Small parsers**
- `LeoGitNumstatParser` (`--numstat -z`: renames as `\0old\0new`, binary as `-`).
- `LeoGitLogParser`, for the builder's fixed format `%H%x00%h%x00%an%x00%at%x00%s%x00` with records separated by `-z`.
- `LeoGitBlameParser`: `--porcelain`, returning `[(sha, committerTime, lines)]` and `newestCommit`.
- Failing test per parser on its fixture, e.g. `LeoGitNumstatTests.renameAndBinary`: `#expect(rows[1].added == nil)`.

**8. `LeoGitCommand` builders**
- One static func per spec'd command: status, diff (rev?, paths, ignoreWhitespace), numstat, show (commit, using `-m --first-parent`), show blob (`rev:path` and `:path`), apply (cached, reverse), add, restore (staged; source=HEAD staged worktree), `rm --cached` (unborn unstage), commit, merge-base, rev-parse (show-toplevel, verify), ls-files, blame, log, version, symbolic-ref.
- Three additions beyond the spec's list, each needed by spec 3 or 4:
  - `for-each-ref refs/heads`, for "Compare with…";
  - `hash-object -t tree --stdin`, for the unborn empty tree in the repo's hash algorithm;
  - `rm --cached`.
- Each builder sets the timeout and output limit from step 1, and `stdin` where it applies.
- Failing tests in `LeoGitCommandTests`:
  - `everyCommandStartsWithTheFixedPrefix` (parameterized over all builders);
  - `readOnlyCommandsCarryNoOptionalLocks`, and mutations don't;
  - `pathsFollowDoubleDashVerbatim`, parameterized over hostile names `["-rf", "--force", "$(touch pwned)", "a\"b", "a'b", "new\nline", ":(top)x", "*", "sp ace", "back\\slash", "tab\there", "ünï"]`: `#expect(argv.suffix(1) == [name])` and `#expect(argv[argv.firstIndex(of: "--")!+1] == name)`;
  - `revisionStartingWithDashIsRefused`;
  - `commitReadsMessageFromStdinWithWhitespaceCleanup`.

**9. `LeoSearchQuery` + `LeoSearchCommand`**
- `ripgrep` and `gitGrep` flags exactly as in spec 4 "Architecture", plus `files()` = `rg --files --hidden -g '!.git'`.
- Globs are passed as `--glob=<g>` / `--glob=!<g>`, so a glob that starts with `-` can't become a flag. The pattern is always the argument right after `-e`.
- Failing tests:
  - `patternStartingWithDashStaysAfterE`: `#expect(argv[argv.firstIndex(of: "-e")!+1] == "-x")`;
  - flag matrix (regex, case, word) × globs;
  - git grep turns include globs into `:(glob)` pathspecs and exclude globs into `:(exclude,glob)`.

**10. Search parsers** (incremental: `mutating consume(_ chunk: Data) -> [LeoSearchFileResult]` plus `finish()`, so streaming can be added later)
- rg: handles `{"text":…}` and `{"bytes":base64}` paths and lines, and converts byte submatch offsets into UTF-16 ranges.
- git grep: reads `-z` records. Its `--column` reports only the first match, so the remaining ranges are recomputed on the line text: literal search for `-F`, `NSRegularExpression` for regex. If recomputing fails, the result falls back to a single range at the reported column (see Risks).
- Failing tests:
  - `multibyteColumnsBecomeUTF16Ranges` (fixture with `é`/emoji before the match);
  - `chunkSplitMidRecordYieldsSameResults` (fixture fed in 7-byte chunks equals whole);
  - `nonUTF8PathDecodedFromBytes`;
  - git grep: `firstColumnAndRecomputedRanges`.

**11. `LeoGitWorkspace` actor, unit tests with `LeoFakeCommandRunner`** (scripted by argv, records every command)
- Init: `init(runner: any LeoCommandRunner, directory: String, versionCache: LeoGitVersionCache, sleep: @Sendable (Duration) async -> Void)`.
  - `LeoGitVersionCache` is a small actor, one per host, that the registry injects.
- Reads:
  - `repository() -> LeoGitRepoState`: `.repository(root)`, `.notARepository`, `.unsafe`, `.gitMissing`, `.gitTooOld(version)`. Cached.
  - `status()`
  - `baseRef()` / `setBaseRef(_:)` / `localBranches()`
  - `mergeBase(with:) -> String?` (exit 1 means none)
  - `emptyTree()`
  - `diff(from:paths:ignoreWhitespace:)`, `numstat(from:)`
  - `commits(from:)` (`<mb>..HEAD`, capped at 500), `show(commit:)`
  - `blob(rev:path:)` / `indexBlob(path:)`
  - `newestCommit(path:lines:)`
  - `listFiles()`: ls-files in a repo, `rg --files` otherwise, capped at 200,000 with a `truncated` flag.
  - `search(_:)`: rg, falling back to git grep in a repo when the result is `.toolMissing("rg")`.
- Mutations: `stage(patch:)`, `unstage(patch:)`, `stageFile`, `unstageFile` (uses `rm --cached` when HEAD is unborn), `commit(message:)`, `discard(path:)` (tracked files only).
  - All mutations run one at a time through an internal async FIFO.
  - If stderr contains `index.lock`, the mutation retries once after `LeoGitWorkspace.lockRetryDelay = .milliseconds(500)` (injected sleep), then throws `.indexLocked`.
  - Commands always run with `directory` set to the repo root.
- Failing tests:
  - `twoStagesNeverOverlap`: the gated fake shows the second `apply` starting only after the first returns;
  - `lockedIndexRetriesOnceThenThrowsIndexLocked`;
  - `baseRefPrefersOriginHeadThenMainThenMaster`;
  - `noMergeBaseReturnsNil`;
  - `versionIsFetchedOncePerHost` (two workspaces, one cache → one `git version`);
  - `gitTooOldBlocksRepository`;
  - `missingRgFallsBackToGitGrepInRepo`;
  - `exit128IsNotARepository`;
  - `safeDirectoryStderrIsUnsafe`.

**12. Workspace integration tests** (`LeoGitWorkspaceIntegrationTests`, macOS only, `.enabled(if: git exists)`, using `LeoTestProcessRunner` in a temp repo)
- The temp repo is created with `HOME` set to the temp dir and `GIT_CONFIG_NOSYSTEM=1`.
- Cases, all from overview "Testing strategy":
  - stage one of three hunks, then `git diff --cached` has exactly that hunk;
  - unstage it;
  - commit (message containing `#123`), then `git log -1 --format=%B` matches;
  - discard a tracked file;
  - merge-base on a branch;
  - detached HEAD;
  - unborn repo: stage, unstage, first commit.
- `hostileFilenamesAreStagedCommittedAndDiscardedExactly`: one file per hostile name from step 8. Each is staged, committed, edited and discarded through the workspace. Afterwards no file named `pwned` exists anywhere under the temp dir, and `ls-files -z` equals the set of names.
- Verify: `swift test --filter LeoGitWorkspaceIntegrationTests`, which must stay under 5 s.

**13. App: `LeoExecProcess` + `LeoLocalCommandRunner`**
- `LeoExecProcess` (app) is the single process driver both runners use:
  - stdin written then closed, or `/dev/null`;
  - stdout and stderr read concurrently;
  - kills the process at the `outputLimit` and throws `.outputTooLarge`;
  - on timeout, SIGTERM, then SIGKILL after 1 s, then forced completion, reusing `LeoProcessScheduler` so tests step it by hand;
  - task cancellation terminates the process and throws `.cancelled`.
- It is new code. `LeoProcessRunner` stays as is: it has no stdin, working directory, output limit or cancellation, and changing it is out of scope.
- `LeoLocalCommandRunner` uses `LeoExecutableLookup` with an injected file-exists check and PATH.
- Failing tests in `LeoLocalCommandRunnerTests`:
  - `outputPastLimitThrowsOutputTooLarge` (`rg --files` on a generated temp tree with a tiny limit);
  - `stdinReachesTool` (`git hash-object --stdin`, compare the sha);
  - `timeoutThrowsTimedOutAndKills`, using a stepped scheduler and a never-ending `git cat-file --batch` with an open stdin, so there are no real sleeps;
  - `cancelThrowsCancelled`;
  - `missingToolThrowsToolMissingWithoutLaunching`;
  - `runsInDirectory` (`git rev-parse --show-toplevel` in a temp repo).
- Verify: Mac `-only-testing:GhosttyTests/LeoLocalCommandRunnerTests`.

**14. App: `LeoSSHCommand.execArguments(controlPath:directory:argv:)` + `static let leoExecScript`**
- Builds `muxClientArguments(controlPath:clearsForwardings:true,isSession:true)`, then `target`, then one remote string: `leoShellQuote(leoExecScript-as-sh-c-invocation)` followed by `leo-exec`, `leoShellQuote(directory)` and `argv.map(leoShellQuote)`, joined by spaces.
- Failing tests in `LeoSSHExecCommandTests`:
  - `scriptIsByteIdenticalToSpec`;
  - `reusesMuxClientFlags` (`-T`, `ProxyCommand=/usr/bin/false`, `ClearAllForwardings=yes`, `RemoteCommand=none`);
  - `hostileArgumentsRoundTripThroughLoginShells`, parameterized over `/bin/sh`, `/bin/bash`, `/bin/zsh`:
    - take the remote string the builder produced and run `<shell> -c <remoteString>`, which is what sshd does;
    - `directory` is a temp dir named `d $(x) 'q"`;
    - argv is `["git", "-c", "alias.leoecho=!printf '%s\\0' \"$@\"", "leoecho"] + hostileNames`. If that turns out too clever, a `PATH`-shimmed `git` stub that prints its argv NUL-separated works too.
    - Assert the received argv equals the hostile names and that no `pwned` file exists.
  - `nulArgumentIsRefused`.
- Verify: Mac `-only-testing:GhosttyTests/LeoSSHExecCommandTests`.

**15. App: `LeoSSHCommandRunner`** (init takes the `/usr/bin/ssh` URL, the `LeoSSHCommand`, the control path, a socket inspector closure and a scheduler)
- Runs ssh through `LeoExecProcess` and maps the results:
  - 127 → `.toolMissing(argv[0])`;
  - 125 → `.launchFailed("workspace folder is missing")`;
  - 255 with the control socket absent or stale → `.disconnected`;
  - 255 with the socket live → `.launchFailed("ssh: " + sanitized first stderr line)`, reusing `LeoSFTPServerText.sanitized`;
  - before launching, an absent socket → `.disconnected`, so the runner never dials.
- Failing tests in `LeoSSHCommandRunnerTests`, using a fake `ssh` executable script fixture as `LeoTunnelTestSupport` does:
  - `exit127IsToolMissing`, `exit125IsMissingFolder`;
  - `exit255WithMasterGoneIsDisconnected`;
  - `exit255WithLiveMasterIsLaunchFailedWithSanitizedDetail`;
  - `absentSocketFailsBeforeLaunch`;
  - `argvMatchesExecArguments`.

**16. App: `LeoMachineRegistry+Exec.swift`**
- `makeCommandRunner(for: LeoHostID) throws -> any LeoCommandRunner`. It mirrors `makeFileAccess(for:)` line for line: same config, enabled, control-path validity, directory, socket checks and errors.
- This Mac gets a local runner. Both kinds are wrapped in `LeoLimitedCommandRunner` with that host's limiter.
- `gitVersionCache(for:)`. Limiters and caches live in `[LeoHostID: …]` dictionaries on the registry and are dropped when a machine is removed.
- Failing tests in `LeoMachineRegistryExecTests`, modeled on `LeoMachineRegistryFileAccessTests`:
  - `thisMacUsesLocalRunner`;
  - `remoteUsesItsOwnControlPath` (inspect the wrapped runner's argv);
  - `disabledMachineThrowsDisconnected`;
  - `foreignOrOccupiedSocketThrowsUnavailable`;
  - `sameHostSharesOneLimiter`, `differentHostsDoNot`.

**17. Opt-in ssh E2E** (see below).

**18. Integration gate**
- Full `swift test --package-path Packages/LeoKit`.
- iOS compile check.
- Mac suites matching `LeoLocalCommandRunner|LeoSSH*|LeoMachineRegistry*` (the full Mac suite runs only if the host load is ≤30), plus swiftlint.
- Fresh-context review: dispatch `review.security`, since this code shells out with user-controlled paths. The severity bar for that review: fix P0/P1 issues and anything a real user can hit, including any way to inject through a path or pattern; record the rest as accepted risks.

## Fixtures

- **Script:** `scripts/ide-fixtures/capture-git-fixtures.sh <git-binary> <out-dir>`. It is deterministic:
  - `HOME=$(mktemp -d)`, `GIT_CONFIG_NOSYSTEM=1`;
  - fixed `GIT_AUTHOR_*` and `GIT_COMMITTER_*` names and dates;
  - `-c init.defaultBranch=main`.
- **Scenarios it builds:**
  - modify, add, delete, rename+edit, binary change, mode change, submodule pointer change;
  - no newline at EOF, CRLF file, a funcname symbol in the hunk header (C file), an empty symbol;
  - unicode path and every hostile name from step 8;
  - a file with both staged and unstaged edits (MM), untracked, ignored, an unmerged conflict;
  - detached HEAD, unborn repo, upstream ahead/behind;
  - a merge commit and a root commit for `show -m --first-parent`;
  - log, blame on a two-commit file, `ls-files -z`, numstat with a rename and a binary;
  - `git grep -z -n --column` with a multibyte line.
- **Output:** each command's raw stdout goes to `Fixtures/git/<version>/<scenario>.out`. Expected values in tests are hand-written, never copied from the parser's own output.
- **Versions to capture:**
  - Homebrew `git` 2.47.0 and Apple `/usr/bin/git` on Dionysus;
  - **git 2.23.0** built from the kernel.org tarball into the scratchpad (`make prefix=<scratch> NO_GETTEXT=1 NO_TCLTK=1 NO_PERL=1 install`). If that build fails on macOS 27, capture 2.25.1 from an `ubuntu:20.04` container instead, write the version used into `Fixtures/git/README.md`, and note it in the PR.
  - Parser tests run against every version directory. The tests are parameterized over the directories that exist.
- **rg:** `capture-rg-fixtures.sh` covers `--json` over a tree with a multibyte line, a non-UTF-8 filename, a line over 400 columns (to record whether `--max-columns` changes the JSON), a binary file and `--files`. It uses the installed rg 15.2. Spec 4 says rg 14; the JSON schema has been stable since 0.10, so the plan records the version and adds rg 13 from `ubuntu:22.04` only if a container is handy.

## Opt-in ssh E2E (Dionysus)

- **Suite:** `LeoSSHCommandRunnerEndToEndTests`, behind the existing `LeoSSHEndToEnd.trait` and `LEO_SSH_E2E_HOST=localhost` (Dionysus to itself: real sshd, real ControlMaster built from `tunnelArguments`, and a remote temp dir).
- **Additions to `LeoSSHEndToEndConnection`:** a `makeCommandRunner()` that returns `LeoSSHCommandRunner` over its control path, and a `stopMaster()` used by the disconnect case.
- **Cases:**
  - `git init` and `LeoGitWorkspace` stage/commit/discard on the step-12 hostile-name set in the remote temp dir; after each case, no `pwned` file exists and `ls-files -z` matches;
  - `rg` search finds a pattern that starts with `-`;
  - a missing tool (argv `rg` with `PATH` hiding it is not possible through the fixed script, so use a host without `rg`, or skip and record) gives `.toolMissing`;
  - a missing directory gives the 125 mapping;
  - killing the master, then the next run gives `.disconnected` and never dials a new connection.
- **Run:**
  ```
  TEST_RUNNER_LEO_SSH_E2E_HOST=localhost xcodebuild test-without-building … -only-testing:GhosttyTests/LeoSSHCommandRunnerEndToEndTests
  ```
  It is not part of the default suite. If the trait throws during setup, the host process dies with rc=6; the real error is in the xcresult.

## Risks

- **Non-POSIX login shells.** sshd runs the remote string through the user's login shell. `leoShellQuote` is correct for sh, bash and zsh. Under fish, a backslash inside single quotes is an escape. Under csh/tcsh, a newline inside quotes is an error. Filenames containing `\` or a newline would break on hosts with those login shells. The existing `LeoSSHCommand` callers have the same exposure. The plan tests sh, bash and zsh only. Making this robust (hex-encoding argv and decoding it in the fixed script) would change the approved script.
- **Remote orphans.** A timeout or cancel kills only the local mux client. Without a pty, the remote `git` or `rg` gets no SIGHUP and dies on its next write (EPIPE). A commit hook could keep running. Accepted for v1.
- **sshd `MaxSessions` (default 10).** The 4 exec sessions plus SFTP sessions plus forwards share one master per host. With several rows on one host, the limit can be reached; the result is 255 with a live socket, which maps to `.launchFailed` with ssh's own message. The limiter caps exec only.
- **`/usr/bin/git` shim on a Mac without Command Line Tools.** Launching it can pop the system install dialog in the middle of a status poll. Proposed fix: have `LeoExecutableLookup` check the Homebrew paths first, and accept `/usr/bin/git` only if `xcode-select -p` succeeds. This changes the spec's "PATH extended by" order, so it needs a decision.
- **git grep match ranges** after the first match are recomputed with ICU on the line text, which can disagree with git's regex dialect. Highlighting may be off in the fallback path. Replace is unaffected, because the planner decides what gets replaced.
- **Repo-controlled config** (`core.fsmonitor`, hooks) runs during Leo's git calls. It runs with the same user and the same trust as the agent's own git calls, so there is no privilege gain.
- **`show -m --first-parent` on merge commits** needs to behave the same on 2.23 and current git. The fixtures pin this; if it diverges, fall back to `diff <sha>^1 <sha>`.

## Open questions

1. **Line diff and 3-way merge.** Overview "Order" item 4 says agent-edit needs "the line diff and 3-way merge from 1", but the step-1 brief leaves them out. Recommendation: they ship in step 3's plan (spec 3's `LeoLineDiff` token diff) and step 4's plan (`LeoThreeWayMerge`), not here.
2. **Streaming.** `LeoCommandRunner` has no streaming method, but spec 4 wants search results published per file. The parsers are incremental, so a later `stream(_:)` is purely additive. Recommendation: defer it to the navigation plan.
3. **The `/usr/bin/git` lookup order** above needs a decision: keep the spec's PATH order, or check Homebrew first and require CLT for the shim.

## Orchestrator decisions on the open questions (2026-12-05)

1. **Line diff / 3-way merge:** not in step 1. `LeoLineDiff` ships with engine M1 (the engine spec owns it), and `LeoThreeWayMerge` ships with the step 4 plan.
2. **Streaming:** deferred to the navigation plan; the incremental parsers stay as designed.
3. **`/usr/bin/git` lookup:** check Homebrew paths (`/opt/homebrew/bin`, `/usr/local/bin`) before the inherited `PATH`, and accept `/usr/bin/git` only when `xcode-select -p` succeeds (checked once per launch). This avoids the Command Line Tools install dialog appearing mid-poll. It is an implementation detail inside the spec's "PATH extended by" rule.
4. **Non-POSIX login shells (fish, csh):** accepted risk for v1. Same exposure as the existing `LeoSSHCommand` callers; note it in the PR.
