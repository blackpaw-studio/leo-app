# Leo IDE — Overview

Date: 2026-12-05 · Status: approved by Evan 2026-12-05 · Platform call: **Mac only for UI.** Pure logic (diff and hunk parsing, git porcelain parsing, git/rg command builders, line diff, 3-way merge, review-message formatting, fuzzy matching) goes in LeoKit so iOS can reuse it later. iOS gets nothing in this project; an iOS review surface goes on the autopilot backlog as a parked idea.

Mockups: `docs/mockups/2026-12-05-ide-editor/` (`index.html`, PNGs in `png/`). Library research: [`2026-12-05-ide-oss-eval.md`](2026-12-05-ide-oss-eval.md).

## Goal

Make Leo the place where you both edit an agent's workspace and review what the agent changed, with editing and review weighted equally. The agent stays one keystroke away in the bottom dock.

## Decisions (approved by Evan, not reopened)

1. **Engine.** Leo's own editor on `NSTextView` with TextKit 2, plus SwiftTreeSitter and Neon (BSD-3) for highlighting. No STTextView, no license purchase, no WKWebView editor. Leo builds the gutter (line numbers, git change bars, fold chevrons), folding, multi-cursor, find/replace and the diff views. The regex highlighter (`LeoSyntaxHighlighter`) stays as the fallback for languages without a grammar.
2. **Risk gates.** Folding and multi-cursor editing each pass a spike before production work starts (IME, VoiceOver, undo, a 5 MB file). See the engine spec.
3. **Git and search.** Diffs come from the `git` CLI, run locally or over the machine's existing ssh connection. No libgit2. Project search uses `rg` with a fallback to `git grep`, and runs on the agent's host.
4. **Diff scopes.** The default is **All changes**: the branch against its merge-base, plus uncommitted edits, combined. The other scopes are **Uncommitted**, **one commit** (picked from a list), and **Last turn**. Last turn is a later phase and out of scope here; it needs a per-turn snapshot (see open questions).
5. **No LSP in v1.** It gets its own spec later. Symbols come from tree-sitter, and Go to Symbol (⇧⌘O) covers the current file only.
6. **Layout.** **1a** (editor in the main area, agent in the bottom dock) is the default. **1b** (editor beside the agent) is a toolbar toggle.
7. **Changes** is a pinned tab plus a navigator mode. Light git (stage and unstage, including single hunks; commit; discard with confirmation) lives in the Uncommitted scope. In All changes, committed hunks offer only Revert (applied to the working tree) and Comment. Each file has a Viewed checkbox. Comments batch into one "Send Review to <agent>" message.
8. **Agent edits an open file.** A clean buffer reloads live (with Show Change and Undo Reload). A dirty buffer gets a conflict banner that leads to a FileMerge-style merge: two panes plus an editable result, with non-conflicting edits merged automatically. Offline, you keep editing the cached copy and it saves on reconnect. If the file changed in the meantime, that save goes through the conflict flow and never overwrites silently. Review comments are kept as drafts while offline.

## Decomposition

| # | Spec | Covers | Mockups |
|---|---|---|---|
| 1 | this file | shared decisions, the exec layer, the workspace model, order | — |
| 2 | [`2026-12-05-ide-editor-engine.md`](2026-12-05-ide-editor-engine.md) | TextKit 2 editor, tree-sitter, gutter, display projection (folding, collapsed regions, gaps), multi-cursor, find/replace, IDE layout 1a/1b, editor groups | 01a, 01b, 02 |
| 3 | [`2026-12-05-ide-changes-review.md`](2026-12-05-ide-changes-review.md) | Changes navigator and tab, scopes, diff views, hunk actions, comments, Send Review, light git | 05a, 05b, 07, 08b, 08c |
| 4 | [`2026-12-05-ide-navigation.md`](2026-12-05-ide-navigation.md) | Quick Open (⌘P), Go to Symbol (⇧⌘O), jump bar, project search and replace (⇧⌘F) | 03a, 03b, 04 |
| 5 | [`2026-12-05-ide-agent-edit-merge.md`](2026-12-05-ide-agent-edit-merge.md) | change detection on open files, live reload, conflict banner, 3-way merge, offline editing and save-on-reconnect | 06a, 06b, 06c, 08a |

## Order

1. **Foundations (LeoKit + app exec layer).** `LeoCommandRunner`, local and ssh runners, `LeoGitWorkspace`, the parsers and command builders. Nothing user-visible ships.
2. **Engine M1.** TextKit 2 migration, tree-sitter highlighting, gutter with line numbers and change bars, the new find bar, layout 1a/1b. **The folding/projection and multi-cursor spikes run in parallel with M1.**
3. **Changes review.** Needs 1, plus the projection from the spike (collapsed unchanged lines, hunk-header and comment gaps, side-by-side alignment).
4. **Agent edit + merge.** Needs the line diff and 3-way merge from 1, and the diff view from 3.
5. **Navigation.** Needs 1 (rg, file listing) and the tree-sitter layer from 2. It can start any time after 2.
6. **Engine M2.** Folding and multi-cursor, once their spikes pass. They can land any time after 2, independent of 3–5.

Each numbered step is its own plan (`docs/plans/`), and each ships behind no flag: a step merges only when it is complete.

## Cross-cutting: the remote exec layer

Changes, navigation and agent-edit detection all run `git` or `rg` on the agent's host. One layer serves all of them.

**LeoKit (`Packages/LeoKit/Sources/LeoKit/Exec/`), platform-neutral:**

```swift
public struct LeoCommand: Sendable, Equatable {
    public let argv: [String]          // argv[0] is a bare tool name: "git" or "rg"
    public let directory: String       // absolute, on the target host
    public let stdin: Data?
    public let timeout: Duration
    public let outputLimit: Int        // bytes of stdout kept before failing as .outputTooLarge
}
public struct LeoCommandResult: Sendable { public let status: Int32; public let stdout: Data; public let stderr: String }
public enum LeoCommandError: Error, Equatable, Sendable {
    case disconnected, toolMissing(String), timedOut, outputTooLarge, cancelled, launchFailed(String)
}
public protocol LeoCommandRunner: Sendable {
    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult
}
```

- Builders return `LeoCommand` values and never strings for a shell: `LeoGitCommand` (status, diff, show, apply, commit, restore, merge-base, rev-parse, ls-files, blame, log, version, symbolic-ref) and `LeoSearchCommand` (rg and git grep). Every git invocation starts `git --no-pager -c color.ui=false -c core.quotepath=off`. Read-only invocations set `GIT_OPTIONAL_LOCKS=0`, so polling never takes `index.lock` from the agent. Paths always follow `--`.
- `LeoGitWorkspace` (an actor): one per agent workspace. It owns a runner, resolves the repo root (`rev-parse --show-toplevel`) and the base branch, caches `git version` per host, and serializes its own mutating commands (stage, unstage, commit, discard) so two of Leo's never race. Changes, navigation and agent-edit all use it; none of them builds a `LeoCommand` itself.
- Parsers: `LeoGitStatusParser` (`status --porcelain=v2 -z --branch`), `LeoUnifiedDiffParser`, `LeoRipgrepJSONParser`, `LeoGitGrepParser`.

**App (`macos/Sources/Features/Leo/Workspace/`, new folder):**

- `LeoLocalCommandRunner`: `Process`, with `directory` as `currentDirectoryURL` and `PATH` extended by `/opt/homebrew/bin:/usr/local/bin`. It reads stdout and stderr concurrently, kills the process on cancel or timeout, and fails as `.outputTooLarge` past `outputLimit`.
- `LeoSSHCommandRunner`: runs through the machine's tunnel **ControlMaster** as a mux client, the way SFTP already does. It never opens its own connection: with the tunnel down it fails as `.disconnected`. New `LeoSSHCommand.execArguments(controlPath:remoteCommand:)` reuses `muxClientArguments(controlPath:clearsForwardings:true,isSession:true)`. (The existing `execArguments(remoteCommand:)` opens a fresh connection and stays for its current callers.) The remote command is the fixed script below. `cwd` and argv travel as quoted positional arguments, so no path or pattern is ever interpolated into shell text, matching the rule in `LeoSSHCommand`:
  `/bin/sh -c 'PATH="$PATH:/opt/homebrew/bin:/usr/local/bin:$HOME/.cargo/bin:$HOME/.local/bin"; export PATH; cd -- "$1" || exit 125; shift; command -v -- "$1" >/dev/null || exit 127; exec "$@"' leo-exec <cwd> <argv…>`
  Exit 127 maps to `.toolMissing(argv[0])`, and 125 to `.launchFailed("workspace folder is missing")`. ssh's 255 with the master gone maps to `.disconnected`.
- `LeoMachineRegistry+Exec.swift`: `makeCommandRunner(for: LeoHostID) throws -> any LeoCommandRunner`. It mirrors `makeFileAccess(for:)`, with the same control-path validation and the same errors.

Concurrency: at most 4 commands in flight per host, through a per-host limiter in the registry, so a search never starves status polling. Default timeouts are 15 s for reads, 120 s for commit (hooks run), and 30 s for search, each a named constant.

## Cross-cutting: the workspace model

- **Which folder.** The agent's `LeoAgent.workspace` when it is absolute, the same rule `LeoWorkspaceBrowserModel.Root` uses. The repo root is `git rev-parse --show-toplevel` run from there. When the workspace is inside a repo but not at its root, Changes still shows the whole repo, and paths display relative to the repo root.
- **Which agent.** Every surface belongs to a row (`LeoRowKey.agent`), and so to one agent on one host. "Send Review to <agent>" goes to that row's agent through `LeoAgentMessageSender.send(_:text:)` (LeoKit, the same path "Tell an agent" uses), with the target built from the row's host and agent name.
- **Files.** Reads and writes keep using `LeoFileAccess` (local or SFTP via `LeoMachineRegistry.makeFileAccess`), so the conflict-token write (`write(_:to:expecting:)`) protects every save, hunk revert and replace.
- **One buffer per file.** An open file has one `LeoEditorDocument` per row, shared by its editor tab, the editable side of its diff, and the merge result's source. Today a document belongs to a tab; spec 2 moves ownership to a per-row `LeoEditorDocumentStore`.

## Cross-cutting: shared edge cases

| Case | Behavior everywhere |
|---|---|
| Machine offline | Already-loaded content stays visible and marked "cached"; anything that needs the host is disabled with the reason. Nothing is queued silently except saves and the review send, which say so (specs 3, 5). |
| Not a git repo | Change bars, Changes and git actions are hidden. The Changes navigator shows "Not a git repository". Search uses `rg`; Quick Open lists files with `rg --files`, falling back to an SFTP walk. |
| git missing or < 2.23 | Same as not a git repo, with "git 2.23 or later is needed on <machine>". 2.23 is the minimum because `git restore` arrived then. |
| No workspace reported | Same as today's browser: "This agent hasn't reported a workspace." |
| Binary or non-UTF-8 files | Never opened in the text engine. Diffs show "Binary file changed" with the size change; non-UTF-8 text shows "Can't show a diff for this encoding". |

## Testing strategy (shared)

- LeoKit units are TDD with Swift Testing: every parser, builder, classifier, merge and formatter gets a failing test first, using fixtures captured from real git 2.23 and current git output (`Tests/LeoKitTests/Fixtures/git/`).
- `LeoGitWorkspace` gets integration tests against a real throwaway repo in a temp folder through a test-only `Process` runner (macOS test host), covering stage, unstage, commit, discard, merge-base and detached HEAD. No network.
- The ssh runner gets one opt-in E2E against Dionysus, using the isolated-daemon recipe and a scratch repo, and is not part of the default suite.
- GUI: each spec lists the screens it must capture with the real app (Peekaboo bridge, `--capture-engine cg`), compared against the matching mockup.

## Out of scope

LSP, the Last turn scope, merging branches, pull/push/fetch, branch switching, blame view, minimap, iOS UI, Windows/Linux.

## Open questions

1. **Last turn snapshot (later phase):** the daemon records a per-turn snapshot, or Leo writes a hidden git ref (`refs/leo/turns/<agent>/<n>`) at each prompt. To be settled in the Last turn spec. A hidden ref needs no daemon change, but it writes into the user's repo.
