# Leo IDE Step 3: Changes Review implementation plan

Spec: `docs/specs/2026-12-05-ide-changes-review.md` (the "spec"; it wins any conflict). Context: `docs/specs/2026-12-05-ide-overview.md`, `docs/specs/2026-12-05-ide-editor-engine.md` (§Display projection), `docs/plans/2026-12-05-ide-spike-projection.md` (hook A), `docs/plans/2026-12-05-ide-spike-shared-buffer.md` (design b), `docs/plans/2026-12-05-ide-engine-m1.md` (decisions 11–13), `docs/plans/2026-12-05-ide-exec-layer.md`. Mockups: `docs/mockups/2026-12-05-ide-editor/png/` 05a, 05b, 07, 08b, 08c.

**Platform call: Mac-only UI.** LeoKit holds the pure logic so a later iOS review surface can reuse it: scope and change set, hunk builder, classifier, patch builder, side-by-side layout, inline synthesis, review comments, anchoring and message formatting. That code must build for iOS (`xcodebuild -scheme LeoKit -destination 'generic/platform=iOS' build`). iOS UI is the parked backlog idea from the overview; check it exists in `.autopilot/BACKLOG.md` and add it if missing.

## What main already has (bcca81088), and the gaps

- **`LeoGitWorkspace` (LeoKit actor) already exists.** It has `baseRef`/`setBaseRef`/`localBranches`, `mergeBase(with:)`, `emptyTree()`, `diff(from:paths:ignoreWhitespace:)`, `numstat(from:)`, `commits(from:)`, `show(commit:)`, `blob(rev:path:)`, `indexBlob(path:)`, `newestCommit(path:lines:)` and `status()`.
- Its serialized mutations already exist: `stage(patch:)`, `unstage(patch:)`, `stageFile`, `unstageFile`, `commit(message:)` and `discard(path:)` (tracked files only). Mutations retry once on `index.lock`, then throw `.indexLocked`. Reads use `--no-optional-locks` (exec decision 1, equivalent to `GIT_OPTIONAL_LOCKS=0`).
- Missing from it: `LeoDiffScope`, `changes(in:)`, `versions(of:)`, untracked-file synthesis, and discarding an untracked file. `LeoFileAccess` (`Packages/LeoKit/Sources/LeoKit/Files/LeoFileAccess.swift`) has no `remove`; only the backend does (`LeoFileAccessor.swift:32`).
- `LeoUnifiedDiffParser` and `LeoFileDiff`/`LeoHunk`/`LeoHunkLine` already exist, with path, old path, status, modes, binary, submodule, `isValidUTF8`, blobs and symbol. So do `LeoLineDiff.changes(from:to:maxEditDistance:)` and `tokenChanges(from:to:)`, plus `LeoLineIndex`.
- **`LeoTextProjection` does not exist.** Neither do the per-view hide/gap delegate, the placeholder fragment and the scroll re-anchor; they live only on the spike branches. M1 left the seam: each `LeoEditorViewStack` has its own `decorations` content-storage delegate (`LeoEditorViewStack.swift:27,41`). **This plan builds the production projection (hidden + gap only).** M2 folding reuses it later and adds fold ranges and chevrons.
- `LeoEditorDocumentStore` and `LeoEditorDocument` have no save notification. `LeoEditorTabs` has no pinned or non-file tab. The navigator has no mode switcher and no git badges. `LeoToolbarToggleItems` has four specs.
- `LeoAgentMessageSender.send(_:text:) -> LeoAgentSendResult` exists with `.sent`, `.unreachable`, `.unauthorized` and `.agentMissing`. `LeoMachineRegistry.connectionStates` publishes host state. Attention arrives as `LeoObserveEvent` through `LeoSidebarFeed`/`LeoAttentionController`.
- There is no JSON store in Application Support yet; the draft store is the first.

## Recommended route

- **Lanes and branch.** Two parallel lanes from the start, on branch `feat/ide-changes-review`:
  - **Lane L (LeoKit, TDD, fast `swift test`)** builds the model, git scope loading, classifier, patch builder and review comments.
  - **Lane P (projection)** ports hook A into production behind the per-view delegate.
  - The app's model and UI steps start when both lanes merge into the feature branch.
- **Diff sides.** Each side is a `LeoEditorViewStack`:
  - The new side comes from the row's shared `LeoEditorBuffer` (`makeViewStack`). Its projection lives only in its own stack's delegate.
  - The old side is a read-only `LeoEditorBuffer(text:)` over the base blob.
  - The inline view is a read-only buffer over a synthesized document.
- **Alignment is computed, not measured.** A pure `LeoSideBySideLayout` (LeoKit) turns hunks, collapse state, header height and comment heights into one `LeoTextProjection` per side. Diff views turn off wrapping and pin line height (min = max), so equal display rows give equal y.
- **Patches are git-aware.** Stage and Unstage patches are built from git's own per-file diffs (I→W from `git diff -- p`; H→I from blob texts), restricted to the shown hunk's range, so filters and CRLF are respected. Revert works on texts in memory.

## Plan decisions (within the spec)

1. **The Changes tab is pinned in the primary group** of an agent row whose workspace is a git repo in IDE placement. It is created on first open (the toolbar button, the navigator, or ⌘R), then stays: it can't be closed and is always at index 0. Close All and Close Others skip it. It never appears in the secondary group.
2. **The navigator mode switcher ships with Files and Changes.** It takes a mode list, so spec 4 adds Search and Outline without layout changes (M1 decision 9).
3. **Collapsed rows.** A collapsed "Show N unchanged lines" row expands when clicked or when the selection enters it, since the placeholder row must be atomic (spike, §What production should copy).
4. **Review-message scope phrases.** "All changes vs <base>", "Uncommitted changes", and "commit <short sha>". An outdated comment's location reads `L36 (new, outdated)`. The code fence language comes from the file extension. The spec's fixture stays exact for All changes.
5. **Paths with U+FFFD (lossy) are read-only.** Viewed and Comment work. No edit, Revert, Stage, Discard or Open; the disabled controls give the reason "This file name can't be used with git from Leo".
6. **Draft file location.** Drafts are stored at `Application Support/<bundle id>/Review/<host-id>/<percent-encoded agent>.json`, written atomically. The filename comes only from the encoded key and is never a raw agent name.
7. **Progressive load (08c).**
   - The file list comes first: numstat plus status, or the `show` header for a commit.
   - Then per-file diffs load in batches of `LeoChangesLoad.batchFiles = 50` files (rename pairs keep both paths), through the host limiter.
   - Files over 5,000 changed lines by numstat, or over 2 MB, are left out of the batch and show "Large diff · Load anyway".
   - A whole-repo `outputTooLarge` also falls back to batching.

## Verify commands

- **LeoKit:** `swift test --package-path Packages/LeoKit --filter <Suite>` from the repo root. Plus the iOS compile check above at steps 1, 4, 5 and 16.
- **App build:** run in the background, from `macos/`: `heavy xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc -skipMacroValidation -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO`. Prefix `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer` if Xcode 27 fails.
- **App targeted:** `xcodebuild test-without-building … -derivedDataPath build/DD -parallel-testing-enabled NO -only-testing:GhosttyTests/<Suite>`.
- **Lint:** `cd macos && swiftlint lint --strict --quiet` before each app commit.
- **GUI capture:**
  - Launch the debug app with `LEO_CHANGES_FIXTURE=<spec>` (step 8): it opens the Changes tab of a given row and repo in a given scope and state.
  - Capture: `peekaboo see --mode window --app studio.blackpaw.leo.macos.debug --bridge-socket "$HOME/Library/Application Support/Peekaboo/bridge.sock" --capture-engine cg`.
  - **No GUI typing by agents.** Every state comes from the fixture or a deterministic test. Clicks and keys go only to an `autopilot-scratch` row, after a screenshot confirms focus.
  - Inspect every image before posting.
- **Scratch repo:** `scripts/ide-fixtures/make-changes-repo.sh <dir>` (step 8) builds a deterministic repo:
  - a branch off `main` with commits;
  - uncommitted, staged and partly staged edits;
  - an untracked file, a rename, a binary file and a deletion;
  - a 6,000-line file.
- **Commits:** one commit per step. New files under `macos/Sources` and `macos/Tests` need no pbxproj edits (synchronized groups).

## Steps

**1. Review model, hunk builder, parser audit.** `implement`, effort medium. Lane L.
- Files: `Packages/LeoKit/Sources/LeoKit/Review/{LeoDiffScope.swift, LeoChangeSet.swift, LeoFileVersions.swift, LeoHunkBuilder.swift}`.
- Types:
  - `LeoDiffScope`: `.allChanges`, `.uncommitted`, `.commit(String)`. `.lastTurn` is not built; the menu shows it as a disabled item only.
  - `LeoChangeSet`: scope, base, merge-base, head state (branch, detached sha, or unborn), fallback reason, files, totals, and `capturedAt`.
  - `LeoChangedFile`: a `LeoFileDiff` plus per-file load state (`.listed`, `.loaded`, `.large`, `.failed`).
- `LeoHunkBuilder.hunks(old:new:context: 3) -> LeoHunkBuildResult` (`.hunks([LeoHunk])` or `.tooLarge`), built on `LeoLineDiff`. The diff view uses it to recompute from the buffer.
- Failing tests first:
  - `LeoHunkBuilderTests/matchesGitU3RangesOnFixtures`, against the parsed hunks in existing `Fixtures/git/<version>/`;
  - `allAddedFromEmptyOld`, `noNewlineAtEOFKept`, `crlfLinesKeepCR`, `changesWithin6LinesMergeIntoOneHunk`, `editCapReturnsTooLarge`.
- Parser audit: confirm `LeoUnifiedDiffParserTests` covers every case on the spec's Testing list: rename, binary, mode, submodule, no newline at EOF, CRLF, a `\` content line, an empty symbol, and a unicode path with quotepath off. Add only the missing ones, each with a fixture from `capture-git-fixtures.sh`.
- Verify: LeoKit filters `LeoHunkBuilder|LeoUnifiedDiffParser`, plus the iOS check.

**2. `LeoHunkClassifier`.** `implement`, effort high. Lane L, after step 1. Can run in parallel with steps 3–5.
- File: `Review/LeoHunkClassifier.swift`. One core uses three texts (base, middle, tip) and a hunk's tip range. It maps ranges through `LeoLineDiff` and returns:
  - `tipEqual` when middle equals tip over the range;
  - `baseEqual` when middle equals base over the mapped range;
  - `mixed` otherwise.
- Two adapters:
  - `origin(hunk:mergeBase:head:worktree:) -> .committed / .uncommitted / .mixed`. Mixed is displayed as Uncommitted.
  - `stageState(hunk:head:index:worktree:) -> .staged / .unstaged / .partly`.
- `headRange(of:)` maps a committed hunk's W lines to H lines, for `newestCommit(path:lines:)`.
- Failing tests first:
  - `LeoHunkClassifierTests/originTruthTable` (parameterized: committed, uncommitted, mixed, added file, deleted file);
  - `stageStateTruthTable` (staged, unstaged, partly);
  - `headRangeShiftsPastUncommittedEditsAbove`.
- Verify: LeoKit filter.

**3. `LeoPatchBuilder`.** `implement`, effort high (data integrity). Lane L, after step 1.
- File: `Review/LeoPatchBuilder.swift`.
  - `stagePatch(indexToWorktree: LeoFileDiff, within: Range<Int>) -> Data?`: the hunks of git's I→W diff that overlap the shown hunk's W range.
  - `unstagePatch(headToIndex:…)`: a patch built from the H and I blob texts, applied with `-R`.
  - `revert(hunk:from base: String, in current: String) -> LeoRevertResult`, which is `.applied(String)` or `.noLongerApplies`. The hunk's new lines must still match `current` at the same position or within the hunk's shifted position.
  - Headers handle rename paths, new files on an unborn index, and `\ No newline`.
- Failing tests first. Round-trip tests run real `git apply --check [--cached] [-R]` in a temp repo, `#if os(macOS)`, using `LeoTestProcessRunner`:
  - `LeoPatchBuilderTests/stageOneOfThreeHunksChecksCached`
  - `unstagePatchReverseChecks`
  - `renamedFileUsesNewPath`
  - `noNewlineAtEOFRoundTrips`
  - `crlfRoundTrips`
  - `newFileOnUnbornIndex`
  - `revertRestoresBaseLines`
  - `revertReportsNoLongerApplies`
- Verify: LeoKit filter, which must stay under 5 s.

**4. Scope loading on `LeoGitWorkspace`, plus `LeoFileAccess.remove`.** `implement`, effort high. Lane L, after step 1.
- Files: `Git/LeoGitWorkspace+Changes.swift`, `Files/LeoFileAccess.swift` (adds `remove(_:)`, regular files only), and both backends (local, and SFTP in the app).
- APIs (the file access is injected for untracked reads and removal):
  - `changeList(in:hideWhitespace:files:) -> LeoChangeSet` (no hunks yet);
  - `fileDiffs(_:in:hideWhitespace:) -> [LeoFileDiff]`;
  - `changes(in:…)`, which is list then diffs;
  - `versions(of path:) -> LeoFileVersions` (merge-base, HEAD and index blobs, each fetched lazily once);
  - `discard(path:)` for an untracked path through `files.remove`.
- Per-scope commands follow the spec exactly, with `-w` when hiding whitespace. Scope fallbacks:
  - **No merge-base:** Uncommitted plus `fallbackReason = .noCommonAncestor(base)`.
  - **Unborn:** `emptyTree()` as the old side.
  - **Detached:** `headState = .detached(shortSha)`.
- Untracked files become all-added `LeoFileDiff`s. A NUL in the first 8 KB marks the file binary. Files over 2 MB are marked `.large`.
- Failing tests first:
  - `LeoGitChangesTests` (fake runner): `allChangesRunsMergeBaseDiffAndNumstat`, `hideWhitespaceAddsW`, `noMergeBaseFallsBackToUncommitted`, `unbornDiffsAgainstEmptyTree`, `detachedReportsShortSha`, `untrackedBecomesAllAdded`, `untrackedBinaryIsBinary`, `commitScopeUsesShow`, `largeFilesDeferredByNumstat`, `renamePairsStayInOneBatch`, `versionsFetchedOnceEach`, `discardUntrackedRemovesThroughFileAccess`.
  - `LeoChangesIntegrationTests` (real git): `allChangesMatchesGitDiffMergeBase` (acceptance 1), `originChipsMatchGitBlame` (acceptance 1, with step 2), `stageOneOfThreeLeavesOnlyItInCached` (acceptance 2, via step 3), `commitLeavesOnlyRemainder` (acceptance 3), `discardTrackedAndUntracked`.
- Verify: LeoKit filters, the iOS check, and the app's `LeoFileAccess` SFTP suite for `remove`.

**5. Review comments, anchoring and message.** `implement`, effort medium. Lane L, after step 1.
- Files: `Review/{LeoReviewComment.swift, LeoReviewAnchor.swift, LeoReviewMessage.swift}`, as in the spec.
- `LeoReviewMessage.format(…) -> LeoReviewMessageResult`, which is `.ok(String)` or `.tooLong`, with `LeoReviewMessage.limitBytes = 32 * 1024`.
- Failing tests first:
  - `LeoReviewAnchorTests/lineMovedBy20Resolves`, `lineMovedBeyond20ResolvesByContext`, `deletedLineIsOutdated` (acceptance 5), `duplicateTextPicksNearest`;
  - `LeoReviewMessageTests/matchesSpecFixture` (byte-exact), `groupsByFileInPathOrder`, `quotesAtMostSixLines`, `over32KBDropsQuotesFromLastBackwards`, `commentsAloneOver32KBIsTooLong`, `outdatedCommentStillSent`, `deletedFileCommentKeepsQuote`.
- Verify: LeoKit filter, plus the iOS check.

**6. Production projection (hook A).** `implement.hard`, effort xhigh. Lane P, from main, in parallel with steps 1–5.
- LeoKit:
  - `Editor/LeoTextProjection.swift`, per the engine spec (`hidden`, `gap`, `displayRow`, `line(forDisplayRow:)`, `applying(_:)`).
  - Several gaps before one line sum their heights.
  - Edits that add or remove lines keep elements anchored (the spike never tested this).
- App, in `Editor/Projection/`:
  - `LeoProjectionLayoutDelegate`: per view, composed into that stack's `decorations`, never the buffer's. It provides `shouldEnumerate` for hidden lines, a `paragraphSpacingBefore` substitution for gaps, and the layout-manager delegate that returns `LeoPlaceholderFragment` (label row) and `LeoLineBandFragment` (a full-width background per line style).
  - `LeoEditorViewStack.apply(_:changedLines:anchorLine:)`: `processEditing(.editedAttributes)` over the narrowest range, then `invalidateLayout` on that stack only, then re-anchor with `scrollRangeToVisible`.
  - `LeoGapOverlayView`, placed in `layout()` and on clip-bounds changes, only for gaps in the viewport.
  - A projection-aware `LeoGutterRowSource`: hidden lines get no number, and numbers sit at the text line's y, not the gap's.
  - AX overrides on `LeoEditorTextView`: `accessibilityRange(forLine:)` and `accessibilityString(for:)` for the placeholder, plus `accessibilityChildren` and `accessibilityHitTest` for the overlays.
  - Element-to-line mapping uses the buffer's `LeoLineIndex`. It never walks a view's paragraphs.
- Failing tests first:
  - `LeoTextProjectionTests`: row mapping; anchoring across inserts and deletes before, inside and after hidden ranges and gaps; summed gaps.
  - `LeoProjectionLayoutTests`, a port of the spike list: `hiddenLinesAreNeverLaidOut`, `placeholderKeepsOffsets`, `caretDownSkipsHiddenLines`, `applyNeverEntersUndoAndStorageIsIdentical`, `textBelowGapOffsetByGapHeight`, `gapBeforeLineZero`, `projectionInViewACausesNoProcessEditingInViewB`, `applyReanchorsTopLine`, `overlayFieldTakesFocusAndStorageUntouched` (focus driven programmatically), `gutterSkipsHiddenAndFollowsGaps`, `overlayIsAnAXChildAndHitTests`, `keystrokeRegeneratesBoundedParagraphsAt1MBWithProjection` (counts, not times).
- Existing `LeoEditorSharedBufferTests`, `LeoEditorGutterTests` and `LeoEditorTextKit2Tests` stay green.
- Verify: targeted app suites and the LeoKit filter.

**7. `LeoChangesModel`, draft store, Viewed, send queue (app, no views).** `implement`, effort high. Starts after steps 1–5 merge.
- Files: `macos/Sources/Features/Leo/Changes/{LeoChangesModel.swift, LeoReviewDraftStore.swift, LeoViewedSet.swift, LeoReviewSender.swift, LeoChangesDependencies.swift}`.
- `LeoRowPanes` owns one model per row.
- Injected: the workspace, file access, clock, agent-working stream (from `LeoObserveEvent`), document-store save events, host connection states, and the sender.
- Add a `didSave` publisher to `LeoEditorDocumentStore`; this is the first save observer.
- Refresh triggers are all from the spec. The 3 s poll runs only while visible and Working, and refetches only changed files. A HEAD oid change refetches everything. A refresh keeps the selected file, the scroll anchor and the expanded regions.
- Viewed key: (agent, path, new blob sha, or a W content hash), with path plus size for binaries. Session only.
- Drafts (decision 6) hold comments, the overall note, and a `queued` flag.
- `LeoReviewSender` maps send results:
  - `.sent`: clear the drafts and post the "Sent to <agent>" notice;
  - `.unreachable` or `.unauthorized`: queue, and send automatically on the next `.connected` for that host, with Cancel;
  - `.agentMissing`: keep the drafts and report "<agent> isn't available".
- Failing tests first:
  - `LeoChangesModelTests`: `openLoadsAllChanges`, `agentLeavingWorkingRefreshes`, `saveInThisRowRefreshes`, `pollEvery3sOnlyWhileVisibleAndWorking`, `pollRefetchesOnlyChangedFiles`, `refreshKeepsSelectionScrollAndExpanded`, `offlineRefreshFailsQuietlyKeepsCache`, `viewedClearsWhenContentChanges`, `binaryViewedKeyIsPathAndSize`;
  - `LeoReviewDraftStoreTests`: `roundTripsPerHostAndAgent`, `survivesReload`, `hostileAgentNameStaysInDirectory`;
  - `LeoReviewSenderTests`: `sentClearsDrafts`, `unreachableQueuesThenSendsOnReconnect` (acceptance 6), `cancelStopsAutoSend`, `agentMissingKeepsDrafts`, `tooLongDisablesSend`.

**8. Navigator, pinned tab, toolbar, badges, scope menu, capture fixture.** `implement`, effort high. After step 7. Can run in parallel with step 9 (different files).
- Navigator:
  - `LeoWorkspaceBrowserViewController` gets the mode switcher (decision 2), and the Changes icon carries the file-count badge.
  - New `Changes/UI/LeoChangesNavigatorViewController`: scope card, summary, rows (Viewed circle, name, folder, comment count, orange dot, `+/−`, A/M/D/R) and the footer ("N files have uncommitted edits · Commit…", which switches to Uncommitted).
- Scope menu (05b): All changes, Uncommitted, the Commit submenu (`commits(from:)`, newest first), Last turn (disabled, "LATER PHASE"), Compare with…, and the toggles Hide Whitespace and Collapse Unchanged Lines (on by default).
- Scope card states: detached shows the short sha; no merge-base shows the fallback label.
- `LeoEditorTabs` gets a pinned `.changes` tab kind (decision 1).
- `LeoToolbarToggleItems` gets a fifth spec, `.leoChanges` ("Changes +142 −37", fed by numstat).
- `LeoWorkspaceBrowserModel` shows M/A/D/?/R badges and folder dots from the model's status.
- Debug-only `LEO_CHANGES_FIXTURE` and `scripts/ide-fixtures/make-changes-repo.sh`.
- No new split view: the navigator lives in the existing outline item.
- Failing tests first:
  - `LeoEditorTabsPinnedChangesTests/changesIsFirstAndUnclosable`, `newTabsOpenAfterChanges`, `closeAllKeepsChanges`;
  - `LeoNavigatorModeTests/switchesFilesAndChanges`;
  - `LeoChangesRowModelTests/statusLetterCountsDotAndComments`;
  - `LeoScopeMenuModelTests/lastTurnDisabledLaterPhase`, `commitsNewestFirst`, `compareWithListsLocalBranches`, `noMergeBaseOffersCompareWith`, `detachedShowsShortSha`;
  - `LeoWorkspaceBrowserGitBadgeTests/badgesAndFolderDots`;
  - `LeoChangesToolbarItemTests/showsTotalsAndOpensTab`.
- Captures: the 05a navigator and the 05b menus (Compare and Commit ▸), light and dark.

**9. Side-by-side diff view.** `implement.hard`, effort xhigh. After steps 6 and 7.
- LeoKit `Review/LeoSideBySideLayout.swift`: hunks, collapse state, expanded regions, header height and comment heights become `(old: LeoTextProjection, new: LeoTextProjection, lineStyles)`, plus a trailing pad for whichever side is shorter at EOF.
- App `Changes/UI/LeoDiffViewController`:
  - two stacks in an equal-width container (no split view; if one is ever used, the split rules apply);
  - no wrapping, pinned line height, synced vertical and horizontal scroll;
  - gutters with number and marker lanes;
  - intra-line tokens from `tokenChanges`, as a per-view decoration.
- Hunk header overlay:
  - `@@` ranges, the symbol (git's, else `enclosingSymbols` for recomputed hunks), and the origin chip (Committed · sha via lazy `newestCommit` when the header scrolls into view, or Uncommitted);
  - an action slot filled by step 13's action model; Comment only until then.
- File header: path, `+/−`, the "Edited by you · unsaved" chip, Side by Side | Inline, previous and next hunk, Viewed, and Open in Editor.
- "Show N unchanged lines" placeholders (decision 3).
- Failing tests first:
  - `LeoSideBySideLayoutTests/equalDisplayHeightAtEveryAlignedLine`, `unchangedRunsCollapseBeyond3Context`, `expandRevealsBothSides`, `collapseOffShowsAll`, `commentGapMirroredOnOtherSide`, `headerGapOnBothSides`, `trailingPadEvensEOF`;
  - `LeoDiffViewControllerTests/pairedLinesShareYAfterScroll` (invariant), `scrollSynced`, `oldSideReadOnly`, `newSideIsTheRowDocumentBuffer`, `prevNextHunk`, `blameFetchedOnlyWhenHeaderVisible`.
- Capture: 05a's diff pane, light and dark.

**10. Editing in the diff and Revert.** `implement.hard`, effort high. After step 9.
- New side:
  - editable only in All changes and Uncommitted, and never on lossy paths;
  - recomputes with `LeoHunkBuilder` 150 ms after the last keystroke (injected clock), re-applying the projection over changed lines only;
  - ⌘S goes through `LeoEditorDocument.save()`.
- Revert follows the spec:
  - committed hunks revert B→W; uncommitted ones revert H→W;
  - disabled on staged and partly staged hunks with "Unstage first";
  - a clean buffer saves at once through `write(_:to:expecting:)` and shows the "Reverted · Undo" notice, with Undo valid until the file changes;
  - a dirty buffer gets an undoable edit with no save;
  - a stale hunk shows "This hunk no longer applies. Open in Editor".
- Failing tests first:
  - `LeoDiffEditingTests/typingDirtiesAndShowsChip`, `recomputes150msAfterLastKeystroke`, `commandSSavesThroughConflictCheckAndTabShowsSameText` (acceptance 7), `readOnlyInCommitScopeAndInline`, `lossyPathReadOnly`;
  - `LeoHunkRevertTests/cleanRevertSavesAndOffersUndo`, `undoSavesWithConflictCheck`, `undoGoneAfterFileChanges`, `dirtyRevertIsUndoableNoSave`, `noLongerAppliesOffersOpenInEditor`, `stagedRevertDisabledUnstageFirst`;
  - integration (temp repo): `revertCommittedHunkIntoCleanFile`, `revertIntoDirtyBuffer`.

**11. Inline view.** `implement`, effort medium. After step 9. Can run in parallel with steps 10, 12 and 13.
- LeoKit `Review/LeoInlineDiffDocument.swift` synthesizes the text, line kinds, and old and new numbers.
- App `LeoInlineDiffViewController`: one read-only stack, a two-column number gutter, line bands and tokens, and the same headers and placeholders.
- Failing tests first: `LeoInlineDiffDocumentTests/contextRemovedAddedOrder`, `numbersPerColumn`; `LeoInlineDiffViewTests/readOnly`, `twoColumnGutter`, `toggleKeepsCurrentHunk`.
- Capture: 05b's diff pane.

**12. Comments UI and the review bar.** `implement`, effort high. After step 10.
- Comment box in a gap overlay ("Comment on line N · to <agent>", Cancel, Add to Review ⌘↩).
- Pending cards with Edit · Delete; outdated comments at the top of their file.
- Floating bar: "N comments + M draft", overall note, Discard ("Discard N comments?"), and Send Review ⌘↩, with the queued, offline, agent-missing and too-long states from step 7.
- Text entry is driven programmatically in tests.
- Failing tests first: `LeoCommentBoxTests/addToReviewAddsPending`, `cancelDropsDraft`, `editAndDeletePending`, `outdatedListedAtTop`, `deletedFileKeepsOpenBox`; `LeoReviewBarTests/countsCommentsAndDraft`, `discardAsksFirst` (acceptance 4), `sendShowsSentNotice`, `queuedShowsCancel`, `offlineReadsSendsAfterReconnect`, `tooLongDisablesSend`.
- Capture: 05a's comment box, pending card and bar.

**13. Light git UI (Uncommitted scope) and hunk actions.** `implement.hard`, effort high (data integrity). After step 9. Can run in parallel with steps 10–12; it touches the navigator, the commit form and the action model.
- LeoKit `Review/LeoHunkActions.swift` is a pure truth table: scope × origin or stage state × offline × lossy → the actions shown and enabled, with reasons.
- App:
  - tri-state rows with "k of n hunks staged", Stage All, and Open and Discard on the selected row;
  - the Discard sheet, worded as in the spec;
  - Staged / Unstaged / Partly staged chips;
  - Stage and Unstage through steps 3 and 4;
  - the commit form (summary, description, "Commits N files and M hunks to <branch>", Commit), disabled on a detached HEAD;
  - the inline note while the agent is Working;
  - a hook-failure sheet showing the last 200 lines. If `LeoGitError.failed` lacks stdout, extend it to carry the combined output tail.
  - "Git is busy (index.lock). Try again".
- Failing tests first:
  - `LeoHunkActionsTests/truthTable`;
  - `LeoUncommittedRowsTests/triStateFromHunkStates`, `partlyStagedSubtitle`, `stageAllStagesEveryFile`;
  - `LeoCommitFormTests/summaryRequired`, `countsFilesAndHunks`, `detachedDisables`, `workingAgentShowsNote`, `hookFailureShowsTailKeepsMessage`, `indexLockedShowsGitBusy`;
  - `LeoDiscardTests/alwaysConfirmsFirst` (acceptance 4);
  - integration: `stageOneOfThreeShows1Of3` (acceptance 2), `commitRefreshesToRemainder` (acceptance 3).
- Capture: 07 in light mode, plus the discard sheet.

**14. Edge states.** `implement`, effort medium. After steps 12 and 13.
- 08b offline: "as of N min ago · cached", actions and editing disabled with "<machine> is offline", the drafts bar.
- 08c loading: rows fill in as diffs arrive; skeleton hunks with progress.
- Large diff · Load anyway; more than 1,000 files ("and N more · narrow with Search").
- Binary row ("Binary file changed (12 KB → 14 KB)" and Open); submodule and mode-only rows; "Can't show a diff for this encoding".
- Not a repo, git missing or too old, no workspace: the overview's empty states.
- Rename header "old → new".
- Failing tests first: `LeoChangesEdgeStateTests` (one per row of the spec's table that isn't covered above).
- Captures: 08b and 08c, through the fixture's simulated offline mode and its delayed runner.

**15. Docs.** `implement`, effort low, in parallel with step 14. Update the spec's "Existing types changed" only where the plan's names differ, and add the iOS parked-idea entry if it is missing.

**16. Integration gate.** The orchestrator runs it; `implement`, effort medium, does the fix rounds.
- Check load. Then run the full `swift test --package-path Packages/LeoKit`, the iOS check, `heavy bash macos/scripts/leo-runtests.sh` (add a `changes-review` group), and swiftlint.
- Reviews:
  - `review.concurrency` over steps 3, 4, 10 and 13 (git mutations, revert saves, discard, remove);
  - `review` over the rest.
  - Bar: fix P0/P1 issues and anything a real user can hit (lost edits, a wrong hunk staged, silent overwrite, a review sent twice or lost). Record the rest as accepted risks.
- GUI captures on Dionysus against `make-changes-repo.sh`: 05a, 05b (both menus), 07 (light, with the discard sheet), 08b and 08c, each compared with its mockup.
- **Send Review E2E:**
  - the isolated-daemon recipe with a stub-claude scratch agent;
  - send one review and diff the received text against `LeoReviewMessage.format`;
  - stop the isolated daemon, queue a review, restart it, and confirm it is delivered with no input (acceptance 6).
- Map acceptance criteria 1–7 to their tests and captures in the PR.
- Hand to Evan as manual checks:
  - real-keyboard typing, Tab and ⌘↩ in the comment box;
  - VoiceOver on a collapsed row and in a comment box;
  - Kotoeri in the editable new side;
  - one file on a Dionysus row over SFTP.

## Parallelism

- **Worktree L:** step 1, then steps 2, 3, 4 and 5 in parallel worktrees (separate files).
- **Worktree P:** step 6, from main.
- **Then:** step 7, followed by steps 8 and 9 in parallel.
- **After step 9:** lane D1 is step 10 then step 12; lanes D2 (step 11) and D3 (step 13) run in parallel. Merge D1 first, because steps 11 and 13 rebase onto `LeoDiffViewController`'s header slot.
- **Last:** steps 14 and 15, then step 16.

## Risks

- **R1. Production projection beyond the spike.** Gaps and hidden ranges under line-count edits were never tested in the spike, and the new side is editable. Step 6's anchoring tests cover it. Spike Gotcha 1's cost applies when the same file is also open in a tab: keep refresh ranges narrow and keep the 1 MB probe.
- **R2. Alignment needs uniform rows.** Fallback fonts (emoji, CJK) can change line height; it is pinned with min = max line height. EOF padding needs a trailing pad, because `paragraphSpacingBefore` cannot pad after the last line.
- **R3. Filters and autocrlf.** The classifier compares cleaned blobs with raw W text, so repos with clean/smudge filters or `core.autocrlf` may misclassify origin or stage state. Patches come from git's own I→W diff, so staging stays correct. Accepted; note it in the PR.
- **R4. ssh load.** The 3 s status poll, lazy blame and batched diffs all share the 4-slot limiter. A poll must never queue behind 4 blame calls: blame runs at most 2 at a time inside the model.
- **R5. Send queue.** `.unreachable` after a send that actually landed would send it twice. Accepted, since the daemon reports failure before delivery.
- **R6. Drafts keyed by (host, agent)** are orphaned if the agent is renamed or moved. Accepted.
- **R7. GUI-only checks** (real typing, VoiceOver, Kotoeri) can't be run by agents; they go to Evan at step 16.

## Open questions

1. **Untracked files in All changes.** The spec lists only `git diff <mb>` plus numstat for All changes, so an agent's new uncommitted file would show only under Uncommitted. *Recommend* including untracked files in All changes as added diffs, using the same synthesis. Acceptance 1 is about tracked files and still holds.
2. **Hide Whitespace with editing and hunk actions.** With `-w`, the shown hunks no longer match the bytes. *Recommend* making the diff read-only while Hide Whitespace is on: no edit, Revert or Stage, with the reason "Turn off Hide Whitespace to edit". Comment and Viewed still work.
3. **Stage or Unstage on a file whose buffer is dirty.** Git stages the disk version, not the text shown. *Recommend* disabling Stage and Unstage for that file with "Save to stage". Commit stays enabled and commits what is on disk.

## Coverage check

| Spec section | Steps |
|---|---|
| Scope, Goal, 05a navigator, pinned tab, toolbar | 8, 9 |
| Scopes, 05b menu, Last turn disabled, toggles, Compare with… | 1, 4, 8 |
| Side by Side, Inline, editing, per-hunk actions, Viewed | 6, 9, 10, 11, 13, 7 |
| Comments, overall note, drafts, Send Review, queue | 5, 7, 12 |
| 07 light git (stage/unstage, commit, discard) | 3, 4, 13 |
| 08b offline, 08c loading | 7, 14 |
| LeoKit architecture (scope, classifier, patch builder, anchor, message) | 1–5 |
| App architecture, data flow, refresh triggers, existing types changed | 7–13 |
| Error and edge-case table | 4, 13, 14 |
| Testing, acceptance criteria 1–7 | step tests plus 16 (1: 4; 2–3: 4, 13; 4: 12, 13; 5: 5; 6: 7, 16; 7: 10) |

## Orchestrator decisions (2026-12-06)

The plan's three open questions are settled here, within the spec's intent. Evan can veto any of them.

1. **Untracked files appear in All changes** as added diffs, using the same synthesis as Uncommitted. "Uncommitted edits" in the overview's scope definition includes new files an agent creates.
2. **Hide Whitespace makes the diff read-only.** No edit, Revert or Stage, with the reason "Turn off Hide Whitespace to edit". Comment and Viewed still work.
3. **Stage and Unstage are disabled for a file whose buffer is dirty**, with "Save to stage". Commit stays enabled and commits what is on disk.
4. **Execution:** lanes L (steps 1–5) and P (step 6) run in parallel worktrees off main. Every step gets a fresh-context review before it merges into `feat/ide-changes-review`; step 16 is the integration gate.
