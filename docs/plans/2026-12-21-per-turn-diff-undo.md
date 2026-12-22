# Plan: per-turn diff + Undo Turn (Mac)

Spec: `docs/specs/2026-12-21-per-turn-diff-undo.md` (source of truth). Daemon contract: leo repo `docs/specs/2026-12-21-turn-snapshots.md` (approved 2026-12-21, fe588cb4). Mac only; wire types and scope logic go in LeoKit, UI in `macos/`.

## Design
- **Scope:** `LeoDiffScope.turn(LeoTurnRange)` where `LeoTurnRange` = `seq`, `baseline`, `end`.
- **Git path:** `LeoGitCommand.diff`, `numstat` and `nameStatus` take one revision string; `baseline..end` must pass `isSafeRevision`, like `log(range:)`'s ranges. No new git commands.
- **Fixed sides**, like `.commit`: typing disabled, per-hunk Revert allowed.
- **Root:** turn git and file paths resolve against the list's `root`, else the agent's workspace, **never** the Files browser root. Another worktree shares the same commits, so the wrong root would diff fine and revert the wrong file.
- **Immutable diffs:** refreshes update the turn list and Files badges, not a loaded diff.
- **Running turn** (no `end_commit`): listed, disabled, labeled "Running".

## Contract (all wire code in `Turns/LeoTurnSnapshotsClient.swift`)
- `GET /agents/{name}/turns` → `{supported, reason?, root?, turns}`; Turn = `{seq, prompt_preview, started_at, ended_at?, outcome, baseline, files_changed, additions, deletions, undoable, undone, redoable, shared, baseline_commit, end_commit?}`
- `POST …/turns/{seq}/undo` and `…/redo` → `{turn}`
- Errors: 409 `drifted {paths}`, `not_undoable`, `not_redoable`, `running`; 422 `unsupported {reason}`; 500 `partial {paths}`
- Event `agent_turns_changed {agent}`, sent after the refs are written; capability `turn_snapshots`
- Bare paths on the socket, `/api/v1` on web, in `LeoDaemonEnvelope`

## Verify commands
- **Kit** (in `Packages/LeoKit`): `swift test --filter <Suite> && swiftlint lint --strict`
- **Mac** (repo root, in the background, under `heavy` when it builds): `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer DERIVED_DATA="$PWD/macos/build/DD" LOG=/tmp/leo-tests-turns.log LEO_TEST_FILTER=<Suites> .github/scripts/leo/run-unit-tests.sh`
- **Mac lint** (in `macos`): `swiftlint lint --strict`
- **Prereq:** symlink `macos/GhosttyKit.xcframework` and `zig-out` as in `.autopilot/verify.md`.
- Serialize Mac test-host runs with other lanes. Name new Mac suites `LeoChangesTurn*` so `--group changes-review` includes them.

## Steps

### 1. LeoKit: client, wire types, event, capability
Files: new `Turns/LeoTurnSnapshot.swift` (`LeoTurnSnapshot`, `LeoTurnList`), new `Turns/LeoTurnSnapshotsClient.swift`, `Observe/LeoDaemonFeatures.swift`, `Observe/LeoActivityClient.swift`.
- Follow `LeoSectionLayoutClient.swift`: protocol, HTTP client over `LeoChatTransport`, conformances on the socket and web daemon clients.
- `LeoTurnError`: `.drifted(paths)`, `.partial(paths)`, `.notUndoable`, `.notRedoable`, `.running`, `.unsupported(reason)`. Anything else stays `LeoDaemonError`.
- `LeoObserveEvent.agentTurnsChanged(agent:)`. Arms in every exhaustive switch: `LeoPollScheduler`, `LeoSidebarFeed`, and iOS `Fleet` (ignored there, compile-only).

Failing tests first (`LeoTurnSnapshotsClientTests`, fake transport):
- running turn without `end_commit`; missing `root`; an unknown outcome or reason still decodes
- each error code maps to its case, with paths; prefixes and agent-name encoding
- the event decodes; a malformed one becomes `.other`

Verify: Kit `LeoTurnSnapshots`.

### 2. LeoKit + app: `.turn` scope over git
- `Review/LeoDiffScope.swift`: `LeoTurnRange` and the new case; drop the "reserved" comment.
- `Git/LeoGitWorkspace+Changes.swift`:
  - list and diffs use `baseline..end`, with no untracked files; `loadedFile` skips its untracked fallback
  - versions: old = baseline, head and index = end; binary sizes come from both commits
  - the list ignores Hide Whitespace, so the undo confirmation can't miss whitespace-only files; hunks still honor it
- `Review/LeoHunkActions.swift`: `Kind.turn` offers `[.revert, .comment]`; `editReadOnlyReason` = "A turn's version can't be edited".
- `Review/LeoReviewMessage.swift`: phrase "turn N".
- Switches that must compile in this commit: `LeoReviewContext`, `LeoDiffOrigins` (no chip), `LeoDiffViewController+Editing`, `LeoDiffContent.reloadGitTexts`, `LeoScopeCardModel`, `LeoGitChangesSource.binarySizes`.

Failing tests first:
- `LeoTurnRangeIntegrationTests` (real repo): add, edit, delete, rename, binary; later worktree edits and untracked files don't appear; a whitespace-only file is listed with Hide Whitespace on; an unsafe or missing commit throws
- `LeoHunkActionsTests`, `LeoReviewMessageTests`, `LeoReviewDraftStoreTests` (a turn context round-trips)

Verify: Kit `LeoTurnRange|LeoHunkActions|LeoReviewMessage|LeoGitChanges`; Mac `LeoReviewDraftStoreTests`.

### 3. Mac: turn list and loading in the model
Files: `LeoChangesDependencies.swift`, `LeoChangesModel.swift`, new `LeoChangesModel+Turns.swift`.
- Dependencies, all defaulting to nothing: `turns()` (client or nil), `turnSource(root:)` (git at the turn root), `turnChanges` (publisher).
- `@Published turnList`: loaded on open and reconnect, refreshed on `turnChanges` and on working→idle. The newest request wins. A failed call keeps the last list and doesn't mark the review stale.
- For `.turn`, load through `turnSource`, then run the normal source's status probe best-effort for badges. A Files root that isn't a repository never blocks a turn.
- Expose `turnRoot` from `turnSource.repositoryRoot()`.
- If a load fails and the turn has left the list, show "This turn is no longer available". A diff already on screen stays.

Failing tests first (`LeoChangesTurnModelTests`, existing rig plus `LeoFakeTurnSnapshotsClient`):
- turn content comes only from `turnSource`, and badges still update
- each trigger refreshes the list; polls don't reload the diff
- leaving mid-load doesn't publish the turn; returning to All changes reloads it
- unsupported, nil client, pruned turn, failed list call

Verify: Mac `LeoChangesTurnModelTests,LeoChangesModelTests,LeoChangesModelRetryTests`.

### 4. Mac: diff texts and per-hunk Revert
Files: `UI/LeoDiffContent.swift`, `UI/LeoDiffViewController.swift`, `UI/LeoDiffViewController+Editing.swift`, `UI/LeoHunkReverter.swift`.
- `texts` returns `turnSource` in turn scope; `newSide` treats `.turn` like `.commit`.
- `LeoDiffContent.revertDocument`: the working file under `turnRoot`, held and released exactly like `document`. Nil if deleted or unopenable, which disables Revert.
- `LeoHunkReverter.Request` gains `expecting`, defaulting to `shown`. Turns pass the document's current text, and Undo restores it. `LeoPatchBuilder` and the disk-version check still guard the write.
- A reverted hunk stays visible; a second Revert says "This hunk no longer applies."

Failing tests first (`LeoChangesTurnRevertTests`):
- the file equals end(N); two hunks in a row; an unrelated later edit
- an overlapping edit is refused with nothing written
- Undo restores the exact prior text; a dirty document gets an unsaved, undoable edit
- with Files on another worktree, the write still goes to the turn root
- the document is released on file change, scope change and close

Verify: Mac `LeoChangesTurnRevertTests,LeoHunkRevertTests,LeoHunkRevertRoundTripTests,LeoDiffLoaderGateTests`.

### 5. Mac: scope menu
Files: `UI/LeoScopeMenuModel.swift`, `UI/LeoScopeMenuBuilder.swift`, `UI/LeoChangesNavigatorViewController.swift`, `LeoChangesFixture.swift`.
- Replace the disabled "Last turn / LATER PHASE" entry with a "Turns" section under All / Uncommitted.
- Up to 10 entries: a single-line preview (or "Turn N"), relative time, and "Undone" or "Running".
- Hide the section when the list is nil, unsupported or empty.

Failing tests first:
- in `LeoScopeMenuModelTests`, replace `lastTurnDisabledLaterPhase` with order, cap, selection, Undone, Running, hidden and multi-line cases
- new `LeoChangesTurnMenuTests`: the built `NSMenu` structure, and choosing an entry sets the scope

Capture the open menu with the Changes fixture, light and dark; a structure test plus capture replaces a menu snapshot.

Verify: Mac `LeoScopeMenuModelTests,LeoScopeMenuKnownBaseTests,LeoChangesTurnMenuTests`.

### 6. Mac: Undo and Redo logic
File: new `LeoTurnUndoController.swift`, owned by the model as `git` is.
- **Gates:** Undo needs `undoable`, a loaded change set, online, not busy, and the agent not Working. Redo needs `redoable` plus the last three. The local Working check covers the gap before the list refreshes.
- **Confirmation:** `undo(seq, confirm:)` asks with the count and every path (both names for a rename), then calls the route.
- **Unsaved edits:** refuse before asking if any turn path under `turnRoot` has unsaved edits (`dependencies.isDirty`): "Save or undo your edits first". Redo gets the same check.
- **`.drifted`:** show the paths; nothing changed.
- **`.partial`:** show the paths that weren't restored, and offer Redo if the refreshed list says `redoable`.
- Every result, including a timeout, refreshes the list and badges.

Failing tests first (`LeoChangesTurnUndoTests`):
- each gate makes no call; cancel makes no call
- success; N-1 becomes undoable after N
- drift; partial then Redo; dirty tab refused
- a double click sends one request; a timeout refreshes; `running` and `not_redoable` show a message

Verify: Mac `LeoChangesTurnUndoTests`.

### 7. Mac: turn bar
Files: new `UI/LeoTurnBarView.swift`, new `UI/LeoTurnUndoSheets.swift`, `UI/LeoChangesDiffHostViewController.swift`.
- A bar above the diff, only in turn scope: the preview, **Undo Turn** or "Undone", **Redo** whenever `redoable`, and the spec's shared-workspace banner when `shared`. It takes no height in other scopes.
- Confirmation, drift and partial sheets list their paths in a scrollable accessory. Both buttons have accessibility labels.

Failing tests first (`LeoChangesTurnBarTests`): visibility per scope, button state per flag, banner text. Add env-gated PNG renders like `LeoDiffHeaderSnapshots`, and inspect them.

Verify: Mac `LeoChangesTurnBarTests,LeoChangesDiffHostTests`.

### 8. Mac: runtime wiring
Files: `Integration/LeoRuntime+Changes.swift`, `Sidebar/LeoSidebarFeed.swift`, `Sidebar/LeoSidebarFeed+Turns.swift`, `Sidebar/LeoSidebarModel.swift`.
- `turns` = the host's bound client cast to `LeoTurnSnapshotsClient`, only when `.turnSnapshots` is present.
- `turnSource` = a second `LeoChangesSourceProvider` scoped to `root` or the agent's workspace, torn down with the first.
- `agent_turns_changed` and `agent_turn_completed` both emit (host, agent); the latter before `receiveTurn`'s `bridge_turns` guard.

Failing tests first:
- `LeoRuntimeChangesWiringTests`: flag on/off; a remote host uses its own client; browsing elsewhere leaves the turn root alone
- `LeoSidebarFeedTurnTests`: both events emit

Verify: Mac `LeoRuntimeChangesWiringTests,LeoSidebarFeedTurnTests`.

### 9. What's New and backlog
- Add a `LeoWhatsNewRegistry` card; set `introducedIn` to the shipping version at release.
- Add the iOS half to the autopilot backlog, linked to B-513.

Verify: Mac `LeoWhatsNewControllerTests`.

### 10. Integration gate
- **Tests:** full LeoKit suite; `macos/scripts/leo-runtests.sh --group changes-review`; the full Mac suite once; an iOS build for the new event case.
- **Review:** fresh-context review, focused on steps 4 and 6 because they write user files.
- **Live E2E** on an isolated daemon: two turns, view each, undo, redo, the drift refusal, and an open editor tab reloading after undo. Repeat view and undo on a remote host.

## Blocked on the daemon
- Step 8: the capability location. The app reads `hello.features`; the leo agent was asked to advertise `turn_snapshots` there.
- Step 10's E2E and the release need a daemon that ships `turn_snapshots`.
- Steps 1–7 and 9 can proceed now with fakes and real local repos.

## Risks
- **Pruning mid-view:** files not yet opened in a pruned turn fail to load; files already loaded stay.
- **Draft downgrade:** an older app sets aside a review draft saved in turn scope.
