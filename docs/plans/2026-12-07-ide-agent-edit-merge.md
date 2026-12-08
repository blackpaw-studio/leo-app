# Leo IDE Step 4: Agent-Edit Merge implementation plan

Spec: `docs/specs/2026-12-05-ide-agent-edit-merge.md` (the "spec"). If this plan and the spec disagree, the spec wins. Context: `docs/specs/2026-12-05-ide-overview.md`, `docs/specs/2026-12-05-ide-editor-engine.md` (agent-change annotation, line 30), `docs/plans/2026-12-06-ide-changes-review.md` (projection, inline diff, scroll sync). Mockups: `docs/mockups/2026-12-05-ide-editor/png/` 06a, 06b, 06c, 08a.

**Platform call: Mac only.** As the spec says, LeoKit holds only `LeoThreeWayMerge`/`LeoMergeResult`, `LeoLineAnnotations` and `LeoReloadMapping`. They must build for iOS: `xcodebuild -scheme LeoKit -destination 'generic/platform=iOS' build`. No iOS UI is deferred, because iOS has no editor, so nothing goes on the backlog.

## What main already has (4023a86ff), and the gaps

- **Document** (`Editor/LeoEditorDocument.swift`):
  - `LeoEditorDiskState {inSync, changed, deleted}` (:15) and `LeoEditorDiskCheck {unchanged, reloaded, conflict, deleted, failed}` (:22).
  - `checkDisk()` (:222 → `performCheck` :305). A clean buffer already reloads silently through `performReload(keepingEdits:)`. A dirty or absent file goes through `flag()`, which shows the banner. **It never reads the agent's text.**
  - `save()` (:338) writes with `expecting: base`. `.conflict` re-stats and flags. **`.disconnected`/`.unavailable` fall into `fail()` → `.failed(msg)`.**
  - `keepMine()` (:248) rebases and leaves the buffer dirty. It does not save.
  - `replaceSaved(with:expecting:version:)` (:236) → `LeoEditorReplaceOutcome` (`saved`, `savedWithEditsPending`, `stale`, `conflict`, `failed`). It is used by `Changes/UI/LeoHunkReverter.swift:79,95`.
  - `didSave` (:75). There is no clock and no timer.
- **Buffer** (`Buffer/LeoEditorBuffer.swift`):
  - It owns the undo manager (:14), `savedText` (private, :48), `markSaved` (:226), `replaceUndoably` (:161) and the fan-out `LeoStorageFanOut` (:70).
  - **`applyExternalText` (:203) calls `removeAllActions()`**, so today a reload clears undo. It also defers while marked text is present.
- **Store** (`Editor/LeoEditorDocumentStore.swift`):
  - `acquire(_:isGated:open:)` (:75), `release(_:isGated:)` (:109), `documents` (:43), `dirtyDocuments` (:49), `didSave` (:32).
  - It is reached per row through `LeoRowPane.tabs.store` (`LeoRowPanes.swift:36`).
- **Banner** (`UI/LeoEditorBannerView.swift:28,49–56`):
  - Actions `{quitAnyway, reload, keepMine, dismissError}`. The banner order is set there.
  - ⌘S on `.needsResolution` beeps (`Integration/LeoEditorMenuActions.swift:33–40`).
  - `LeoEditorTabBar.Item` has `isDirty`, `pluginSymbol` and `badge` (:13–22), but no warning icon.
  - `LeoUnsavedEditorsGate` lists `isDirty` documents only (:100).
- **Triggers:** `checkDisk` runs only on window-key and pane-shown (`LeoEditorPaneViewController.swift:311,361`). There is **no file watching anywhere**. Save's "before save" guard is the `expecting:` token itself.
- **Version token:** `LeoFileVersion {modified, size}` (`LeoKit/Files/LeoFileAccess.swift:139`). It has nanosecond precision locally but **whole seconds over SFTP**, and has no inode.
  - `stat` is one round trip.
  - `create(at:from:)` is an exclusive create; a collision returns `.conflict`.
  - A symlink, FIFO or directory returns `.failed` or `.isADirectory`.
- **LeoKit diffs:**
  - `LeoLineDiff.changes(from:to:maxEditDistance: 2000)`: `.deleted` drops the old-side extent. `.tooLarge` comes back past the cap.
  - The old-side-aware `hunkRanges(…) -> [LeoDiffHunk]?` (:41) is module-internal, and so is `LeoLineShift` (anchor/range/touches, `Editor/LeoLineShift.swift`).
  - `LeoLineEdit {range, replacement}` exists. **`LeoTextEdit` does not.**
  - There is no merge or annotation code anywhere.
- **Reusable views:**
  - `LeoHunkBuilder.hunks(old:new:…)` builds hunks from any two strings.
  - `LeoInlineDiffDocument(hunks:oldText:newText:options:)` and `LeoInlineDiffViewController(host:headerHeight:)`.
  - `LeoDiffContent` requires a `LeoChangedFile` and a scope.
  - `LeoDiffScrollSync` handles **two sides only**.
  - Projection lives in `Editor/Projection/` (`LeoGapOverlayView`, `LeoEditorViewStack+Projection.swift` `apply`/`setOverlay`).
- **Machines and activity:**
  - `LeoMachineRegistry.connectionStates` reports `.connecting`, `.connected` or `.failed`. **There is no last-seen timestamp.**
  - `LeoRuntime.agentWorkingFeed` and `reachabilityFeed` (`Integration/LeoRuntime+Changes.swift`) exist.
  - `LeoAgentActivitySummaryView.activityLines(for:)` (:56) exists.
  - The injection pattern is in `LeoChangesDependencies.swift:60–90`: `sleep`, `now`, `agentWorking`, `connection`.
  - `LeoEditorStatus.machineText(host:isOffline:)` (LeoKit) already renders "<name> · offline".
  - `LeoChangesOffline.ageText` gives "N min ago".
  - The workspace navigator and the toolbar have no offline text.
- **Tests:**
  - `Tests/Leo/Editor/LeoEditorDocumentTests.swift` runs against real local and SFTP backends. Its wrappers are `LeoGatedWriteAccess`, `LeoGatedReadAccess` and `LeoFailingReadAccess`.
  - `macos/scripts/leo-runtests.sh` has a `changes-review` group.
  - **There is no Tart script in the repo.**

## Plan decisions (within the spec)

1. **The edit type is `LeoLineEdit`.** `LeoLineAnnotations` shifts with the existing `LeoLineEdit`, since the spec's `LeoTextEdit` is the engine spec's unbuilt name for the same thing. `LeoLineShift` becomes `public` (visibility only), so the app's merge-chunk tracking reuses it instead of copying it.
2. **diff3 uses `hunkRanges`**, not `changes`, because the old-side extents are needed.
3. **A reload is an undoable replace, not `applyExternalText`.**
   - A new `LeoEditorBuffer.reloadUndoably(to:)` makes one undo group through the minimal-range replace path. It does not clear undo.
   - `applyExternalText` stays as it is for its other callers.
   - **Burst:** a reload that lands while the previous reload's notice is still up, with no user edit between them, joins the burst. Its undo action is replaced, using `removeAllActions(withTarget:)` on the reload target, by one that restores the burst-start text.
   - So ⌘Z and Undo Reload both restore the text from before the first reload. The result is unsaved, based on the latest agent version.
4. **The clean check happens at apply time.** `checkDisk` reads off the main actor, then re-checks `isDirty` and marked text on the main actor before it applies. If either is now true, it takes the conflict path.
5. **Conflict reads the agent's text.** The dirty path reads the file and keeps `theirsText` plus `observedVersion`. If `theirsText == buffer`, it marks the buffer saved against the observed version and returns `.unchanged` (the spec's "identical" row).
6. **Save Merge writes first.** `saveMerge(text)` writes with `expecting: observed`.
   - **On success:** the result replaces the buffer as one undoable edit and becomes the base.
   - **On conflict:** the buffer is untouched, so Update recomputes from (base, yours, new agent's).
   - **On `.disconnected`/`.unavailable`:** the result is adopted into the buffer as an unsaved edit based on the agent's version, and `pendingSave` is set. On reconnect, `save()` expects the agent's version. This is the spec's "same rule".
7. **Pending save.** `save()` maps `.disconnected`/`.unavailable` to a new `LeoEditorSaveOutcome.pending`, sets `pendingSave`, and leaves the buffer dirty. Further edits keep it pending.
8. **Reconnect is app-wide.** `LeoPendingSaveCoordinator` is owned by `LeoRuntime`. Each row's store registers with it weakly. When a host goes to `.connected`, the coordinator saves that host's pending documents in order, one at a time.
9. **Show Change and Show Agent's Version** both use one text-pair inline view: `LeoTextPairDiffViewController`, a thin adapter over `LeoHunkBuilder`, `LeoInlineDiffDocument` and `LeoInlineDiffViewController`, read-only, with Close. Show Change diffs before → after. Show Agent's Version diffs the agent's text (old) → your saved text (new).
10. **Merge arrows.** The arrows still work after you edit inside a chunk. They replace the chunk's current result lines as one undoable edit in the result buffer. Chunk ranges in the result are tracked with `LeoLineShift`.
11. **The merge alignment layout lives in the app** (`Editor/Merge/LeoMergeLayout.swift`), as pure code with no TextKit. The spec puts nothing else in LeoKit.
12. **Labels.** The agent comes from the row's `LeoAgentRow.displayName`. The machine is "This Mac" or `LeoHostID.displayName`, matching `LeoEditorStatus`. A row that isn't an agent row uses the spec's "This file changed on <machine>" wording.

## Verify commands

- **LeoKit:** `swift test --package-path Packages/LeoKit --filter <Suite>` from the repo root, plus the iOS check at steps 1, 2 and 13.
- **App build:** from `macos/`, in the background: `heavy xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc -skipMacroValidation -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO`. Prefix `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer` if Xcode 27 fails.
- **App targeted:** `xcodebuild test-without-building … -derivedDataPath build/DD -parallel-testing-enabled NO -only-testing:GhosttyTests/<Suite>`.
- **Group:** `bash macos/scripts/leo-runtests.sh --group agent-edit`, a group added in step 0.
- **macOS 26.2 (Tart):** `heavy scripts/tart/leo-tests-262.sh [--group agent-edit|--all]`, run in the background (step 0). It clones `ghcr.io/cirruslabs/macos-tahoe-xcode:26.3`, runs the **full injected-host run** and deletes the VM on exit, including on failure. It allows at most 2 VMs per host.
  - A filtered run proves nothing: the 26.2 hang appears only once a grammar is warm. See memory `textkit-262-transaction-hang`.
  - **Required for steps 3, 6, 9 and 13.**
- **Lint:** `cd macos && swiftlint lint --strict --quiet`. Also `swiftlint lint --strict` in `Packages/LeoKit` for steps 1 and 2.
- **GUI:**
  - Start the debug app with `LEO_AGENT_EDIT_FIXTURE=<spec>` (step 11). Drive it with `scripts/ide-fixtures/agent-edit-writer.sh` on Dionysus, against an isolated daemon with a stub-claude scratch agent.
  - Capture with `peekaboo see --mode window --app studio.blackpaw.leo.macos.debug --bridge-socket "$HOME/Library/Application Support/Peekaboo/bridge.sock" --capture-engine cg`.
  - **Implementers never type into the GUI app.** Buffer edits, ⌘S and machine enable/disable are fixture steps that run the same code paths.
  - Inspect every image before posting it.
- **Commits:** one commit per step. New files under `macos/Sources` and `macos/Tests` need no pbxproj edits.
- **Tests:** no real sleeps anywhere. Watcher, fade, burst and annotation-age timing use the injected `sleep: @Sendable (Duration) async throws -> Void` and `now`, as `LeoChangesDependencies` does.

## Steps

**0. Tart 26.2 runner and test group.** `implement`, effort low. Lane T, from main. This is a glue script, so it is a TDD exception.
- Files: `scripts/tart/leo-tests-262.sh`, and `macos/scripts/leo-runtests.sh`, which gets an `agent-edit` group: `^(LeoEditorDocument|LeoEditorBuffer|LeoOpenFileWatcher|LeoReload|LeoMerge|LeoPendingSave|LeoEditorBanner|LeoEditorTabBar|LeoUnsavedEditorsGate|LeoTextPairDiff|LeoAgentEdit|LeoOffline)`.
- Script behaviour:
  - runs commands through `tart exec`;
  - copies `zig-out/share` and a `timeout` shim;
  - runs `leo-runtests.sh`;
  - `trap` deletes the VM;
  - refuses to start a third VM on the host.
- Verify: one run on main at 4023a86ff is green on 26.2. Record its runtime in the commit message.

**1. `LeoThreeWayMerge` / `LeoMergeResult`.** `implement.hard`, effort high (data integrity). Lane K, from main.
- File: `Packages/LeoKit/Sources/LeoKit/Merge/LeoThreeWayMerge.swift`.
- `merge(base:mine:theirs:) -> LeoMergeResult` returns ordered chunks `.unchanged`, `.mine`, `.theirs`, `.both`, and `.conflict(mine:theirs:base:)`. Each chunk carries its line ranges in base, mine and theirs, which step 8 needs for alignment.
- `text(choosing: [ConflictID: .mine | .theirs | .mineThenTheirs])`. Line endings follow `theirs`. A final newline is kept if either side has one.
- `LeoMergeResult.tooLarge` applies when either `hunkRanges` run passes the cap (see open question 2).
- First failing tests, in `LeoThreeWayMergeTests`:
  - `nonOverlappingEditsBothApplied`, `identicalEditsAreBoth`, `adjacentLineEditsConflict`, `insertAtSameSpotConflicts`, `deleteVsModifyConflicts`, `emptyBase`, `trailingNewlineKeptIfEitherHas`, `crlfFollowsTheirs`, `overCapIsTooLarge`;
  - `LeoMergeResultTextTests/choosingMineTheirsAndBoth`, `unresolvedConflictIsAbsentFromChoices`.
- Verify: LeoKit filter `LeoThreeWayMerge|LeoMergeResult`, lint, and the iOS check.

**2. `LeoReloadMapping` and `LeoLineAnnotations`.** `implement`, effort medium. Lane K, parallel with step 1.
- Files: `LeoKit/Editor/{LeoReloadMapping.swift, LeoLineAnnotations.swift}`. Also make `LeoLineShift` public (decision 1).
- `LeoReloadMapping.mapPosition(_ line:, through:)` takes a `[LeoDiffHunk]`-backed diff wrapper and maps a line:
  - an unchanged line maps exactly;
  - a line inside a changed block maps to the block's start;
  - when the diff is `.tooLarge`, the line is clamped to the new line count.
- `LeoLineAnnotations`: ranges carrying (agent, timestamp). `applying(_: LeoLineEdit, in: LeoLineIndex)` shifts them and drops any range the edit touches.
- First failing tests:
  - `LeoReloadMappingTests/caretBeforeChangedBlockExact`, `caretInsideMapsToBlockStart`, `caretAfterShiftsByDelta`, `tooLargeClamps`;
  - `LeoLineAnnotationsTests/shiftsOnEditAbove`, `dropsOnEditInside`, `keepsOnEditBelow`, `deleteSpanningRangeDrops`.
- Verify: LeoKit filter, lint, and the iOS check.

**3. Document: reload report, conflict with theirs, Take/Keep, identical, deleted.** `implement.hard`, effort high (data integrity). Lane D, from main. **Tart 26.2 required**, because the change edits text storage under undo.
- Files: `Editor/LeoEditorDocument.swift`, `Buffer/LeoEditorBuffer.swift` (`reloadUndoably`, burst undo), and a new `Editor/LeoReloadReport.swift`.
- APIs:
  - `baseText` (public read of the buffer's saved text) and `baseVersion`;
  - `LeoEditorDiskCheck.reloaded(LeoReloadReport)`, where the report holds old text, new text, line diff, changed-line count, burst-start text and `isHuge`;
  - `.conflict` keeps `theirsText` and `observedVersion`;
  - `takeTheirs()`;
  - `keepMine() async -> LeoEditorSaveOutcome`, which writes `expecting: observed` and keeps `theirsText` until close;
  - `restore() async` for the deleted file, using exclusive `create`. A dir, symlink or FIFO is treated as deleted, and Restore returns the access layer's error.
- Behaviour:
  - decisions 3–5;
  - reloads stop while `.deleted`;
  - a huge (read-only) file reloads with `isHuge = true`;
  - preview tabs refetch;
  - a binary file only refreshes its preview.
- First failing tests, in `LeoEditorDocumentAgentEditTests`, against the existing backends and wrappers:
  - `cleanReloadReturnsReportWithDiff`;
  - `reloadIsOneUndoGroupRestoringOldTextAsUnsaved` (acceptance 1);
  - `burstUndoRestoresPreBurstText`;
  - `keystrokeDuringReadTurnsReloadIntoConflict` (`LeoGatedReadAccess`);
  - `dirtyChangeKeepsBufferAndTheirsText` (acceptance 2);
  - `saveWhileConflictedNeverWrites` (acceptance 2);
  - `takeTheirsIsUndoableBackToMineUnsaved`;
  - `keepMineWritesExpectingObservedAndKeepsTheirs` (acceptance 4);
  - `identicalToYoursBecomesClean`;
  - `deletedCleanRestoresWithExclusiveCreate`;
  - `deletedDirtySaveRecreates`;
  - `replacedByDirectoryTreatedAsDeletedRestoreRefused`;
  - `hugeFileReloadsWithoutHighlightData`;
  - `crlfChangeIsWholeFileReload`.
- Existing `LeoEditorDocumentTests`, `LeoEditorSharedBufferTests` and `LeoHunkRevert*` must stay green.
- Verify: the `agent-edit` group, the targeted suites above, and the Tart run.

**4. `LeoOpenFileWatcher` and wiring.** `implement`, effort high. Lane W, from main, in parallel with step 3. It uses only `checkDisk()`, plus `baseVersion`, which this step adds as a stub if step 3 hasn't merged yet. Step 3's version wins on rebase.
- Files: `Editor/Watch/{LeoOpenFileWatcher.swift, LeoFileEventSource.swift, LeoOpenFileWatcherDependencies.swift}`, and `LeoRowPanes.swift` plus `Integration/LeoRuntime+…` for the factory.
- **Local:**
  - `LeoFileEventSource` (a protocol) has a production `DispatchSource` implementation: `O_EVTONLY`, events `.write`, `.delete`, `.rename` and `.extend`.
  - After a delete or rename, it re-arms on the path, which covers atomic saves.
- **Remote:**
  - It stats through the row's `LeoFileAccess`: every 2 s for documents visible in a key or main window, and every 10 s for the rest.
  - It polls at once when the activity line changes (`activityLines(for:)`) or the agent leaves Working (`agentWorkingFeed`).
  - It runs only while `reachabilityFeed` is true, with at most 1 in-flight stat per document.
  - It calls `checkDisk()` when the version differs from `baseVersion`.
- **Throttle:** at most one `checkDisk` per 500 ms per document, leading plus trailing, so a local event reloads in ≤ 1 s.
- **Visibility:** an injected `isVisibleInKeyOrMain: (LeoEditorFileID) -> Bool`. The production version reads the row's shown tabs plus the window's key, main and occlusion state.
- The watcher follows `store.documents` as tabs open and close.
- First failing tests, in `LeoOpenFileWatcherTests` with a fake event source, fake stat, injected sleep and now:
  - `localWriteChecksOnce`, `renameReArms`, `burstThrottledTo500ms`;
  - `remoteVisiblePolls2sHidden10s` (acceptance 1 timing), `pollsAtOnceOnActivityLineChange`, `pollsAtOnceWhenAgentLeavesWorking`;
  - `noPollWhileDisconnected`, `oneInFlightStatPerDocument`;
  - `unchangedVersionSkipsCheckDisk`, `followsStoreOpenAndClose`.
- Verify: targeted suite, and lint.

**5. Document: `saveMerge`, `pendingSave`, reconnect.** `implement.hard`, effort high. Lane D, after step 3.
- Files:
  - `LeoEditorDocument.swift`: `saveMerge(_:) -> LeoEditorSaveOutcome`, which can return `.conflict(theirsChanged)`; `pendingSave`; `.pending` (decisions 6–7). `LeoEditorDiskState` gains `pendingSave` per the spec.
  - New `Editor/LeoPendingSaveCoordinator.swift` (decision 8), wired in `LeoRuntime` and `LeoRowPanes`.
- **Before writing tests, confirm whether a document's SFTP access survives a tunnel reconnect.** If it does not, the coordinator re-makes it through the row's `makeAccess` before `save()`, and `reconnectWithFreshAccessWrites` covers that.
- First failing tests:
  - `LeoEditorDocumentMergeTests/saveMergeWritesExactResultAndBecomesBase` (acceptance 3), `saveMergeAgainstNewerVersionConflictsBufferUntouched`, `saveMergeOfflineAdoptsResultAsPending`;
  - `LeoPendingSaveTests/commandSOfflineMarksPendingNoWrite` (acceptance 5), `reconnectUnchangedWrites`, `reconnectChangedShowsConflict`, `reconnectDeletedShowsDeleted`, `editsWhilePendingSaveLatestText`, `oneAtATimePerHost`, `reconnectWithFreshAccessWrites`.
- Verify: the `agent-edit` group.

**6. Reload presentation.** `implement.hard`, effort high. After steps 2 and 3. **Tart 26.2 required.**
- Files: `Editor/Reload/{LeoReloadPresenter.swift, LeoReloadHighlightOverlay.swift, LeoAgentAnnotationOverlay.swift, LeoReloadNotice.swift, LeoTextPairDiffViewController.swift}`, plus hooks in `LeoEditorPaneViewController(+Presentation)`.
- **Highlight:** layer bands over the changed line rects. The opacity fades over 1.5 s on the injected clock. It never touches storage or invalidates layout.
- **Caret and scroll:** both map through `LeoReloadMapping`, per view stack.
- **Annotation:** a per-document `LeoLineAnnotations` is fed by the buffer's `textEdits`. `✦ <agent> · 2m ago` draws as an overlay at the end of the caret line's fragment. The age text refreshes each minute on the injected clock.
- **Notice:**
  - "Reloaded · <agent> changed N lines", in the status-bar area. N accumulates across the burst.
  - Undo Reload goes through decision 3.
  - Show Change opens the text-pair view (decision 9) in the tab.
  - A huge file shows the notice only.
- First failing tests:
  - `LeoReloadPresenterTests/highlightBandsOnChangedLinesThenGoneAfter1_5s`, `caretKeepsLogicalLine`, `scrollTopLineKeepsLogicalLine`, `noticeCountAccumulatesInBurst`, `undoReloadRestoresAsUnsaved`, `hugeFileNoticeOnly`;
  - `LeoAgentAnnotationTests/shownOnCaretLineOnly`, `goneAfterEditingLine`, `ageAdvancesWithClock`;
  - `LeoTextPairDiffViewTests/readOnlyAndCloses`.
- Capture: 06a mid-fade and after (step 11 fixture).

**7. Banners, tab icon, ⌘S.** `implement`, effort high. After step 6, because it reuses the text-pair view.
- Files: `UI/LeoEditorBannerView.swift`, `LeoEditorPaneViewController+Presentation.swift`, `UI/LeoEditorTabBar.swift` (Item gains `hasWarning`), `Integration/LeoEditorMenuActions.swift`.
- Changes:
  - 06b banner text and actions: Compare… (step 9 hook, hidden until then), Keep Mine, Take Agent's.
  - Deleted banner: clean shows Close and Restore; dirty shows Save to Recreate and Close.
  - The non-agent wording.
  - ⌘S while conflicted flashes the banner and does not beep.
  - After Keep Mine, a notice offers "Show Agent's Version".
- First failing tests:
  - `LeoEditorBannerTests/conflictCopyAndActions`, `nonAgentRowWording`, `deletedCleanOffersRestore`, `deletedDirtyOffersSaveToRecreate`;
  - `LeoEditorTabBarTests/warningIconOnConflict`;
  - `LeoEditorMenuActionsTests/commandSWhileConflictedFlashesNoWrite`;
  - `LeoKeepMineNoticeTests/showAgentsVersionOpensDiff`.
- Capture: 06b, plus the deleted banner.

**8. Merge session and layout (app, pure).** `implement`, effort high. After steps 1 and 2. Parallel with steps 3–7.
- Files: `Editor/Merge/{LeoMergeSession.swift, LeoMergeLayout.swift}`.
- **Session:**
  - It is built from `LeoMergeResult`, and owns the per-conflict choice (`.mine`, `.theirs`, `.edited`) and the result text.
  - It tracks chunk ranges in the result with `LeoLineShift`.
  - An edit intersecting a conflict chunk marks it `.edited`.
  - Arrows replace the chunk (decision 10).
  - It keeps the counts for "N changes merged automatically · M conflicts left", the chunk labels per spec, conflict navigation, and `canSave` (all conflicts resolved).
  - `update(theirs:)` recomputes and discards result edits.
- **Layout:** chunks become three `LeoTextProjection`s (agent, yours, result) with gap spacers, so aligned chunks start at the same y. A trailing pad evens EOF.
- First failing tests:
  - `LeoMergeSessionTests/autoMergedChunksInResultWithoutInput` (acceptance 3), `arrowPicksSideAndFillsArrow`, `editInsideConflictMarksEdited`, `editOutsideLeavesUnresolved`, `saveDisabledUntilAllResolved`, `labelsPerChunk`, `prevNextConflict`, `updateRecomputesAndDiscardsEdits`, `tooLargeIsOneWholeFileConflict`;
  - `LeoMergeLayoutTests/alignedChunkStartsShareDisplayRow`, `trailingPadEvensEOF`.

**9. `LeoMergeViewController`.** `implement.hard`, effort xhigh. After steps 5, 7 and 8. **Tart 26.2 required.**
- Files: `Editor/Merge/{LeoMergeViewController.swift, LeoMergeArrowGutter.swift, LeoMergeScrollSync.swift}`. Generalise `LeoDiffScrollSync` to N sides, or wrap it, so it is not duplicated.
- Layout and controls:
  - Three stacks: agent and yours are read-only `LeoEditorBuffer(text:)`; the result is an editable scratch buffer.
  - Projections apply per stack.
  - Gap overlays carry the chunk labels, and the gutter overlay carries the arrows.
  - The header reads "Resolve <file> · …" with Cancel, and the pane headings follow the spec.
  - The footer has Keep Mine, Take Agent's, and Save Merge.
  - Compare… swaps the tab content.
  - Cancel returns to the banner with nothing lost.
- Save:
  - Save Merge calls `saveMerge`.
  - On `.conflict` it shows "<agent> changed the file again · Update", with the button "Update · discards your edits in Result".
  - Offline it becomes pending (decision 6).
- First failing tests, in `LeoMergeViewControllerTests`:
  - `chunkStartsShareYAcrossThreePanesAfterScroll` (invariant);
  - `scrollSyncedAcrossThree`, `sidesReadOnlyResultEditable`;
  - `saveMergeWritesResultTextExactly` (acceptance 3);
  - `cancelReturnsToBannerBufferUnchanged`;
  - `updateShownOnTheirsChangedAgain`;
  - `disconnectDuringMergeSaveBecomesPending`;
  - `arrowClickReplacesResultChunkUndoably`.
- Capture: 06c.

**10. Offline UI (08a) and the gate.** `implement`, effort medium. After step 5.
- Changes:
  - `LeoMachineRegistry` stamps `lastConnectedAt` when a host leaves `.connected`.
  - A toolbar item reads "Disconnected · <machine> unreachable · last seen N min ago", shown only while the row's host is down.
  - The workspace navigator reads "Cached N min ago". Both reuse `LeoChangesOffline.ageText`.
  - `LeoEditorStatus` gains a pending variant: "<machine> · offline · Unsaved · saves on reconnect".
  - `LeoUnsavedEditorsGate` lists pending documents with "waiting for <machine>" (open question 3).
- First failing tests: `LeoMachineRegistryTests/lastSeenStampedOnDisconnect`, `LeoOfflineToolbarItemTests/textAndHiddenWhenConnected`, `LeoWorkspaceBrowserOfflineTests/cachedAge`, `LeoEditorStatusTests/pendingOfflineText` (LeoKit), `LeoUnsavedEditorsGateTests/listsPendingWithWaitingFor`.
- Capture: 08a.

**11. Capture fixture and writer script.** `implement`, effort medium. After steps 3 and 4. Parallel with steps 6–10, since its files are separate.
- `Editor/LeoAgentEditFixture.swift` (DEBUG only), driven by `LEO_AGENT_EDIT_FIXTURE=<host>:<abs path>?row=<agent>`.
  - It opens the file in the scratch row.
  - It takes steps through a DEBUG distributed notification: `edit:<line>:<text>`, `save`, `compare`, `machine:off|on`. `machine:off|on` uses the real enable/disable path.
- `scripts/ide-fixtures/agent-edit-writer.sh <path> <scenario>` writes known edits at known offsets: `reload`, `burst`, `conflict`, `delete` and `offline-change`.
- First failing tests: `LeoAgentEditFixtureSpecTests/parsesSpecAndSteps`, `rejectsRelativePath`.

**12. Docs.** `implement`, effort low, in parallel with step 13's review rounds. Update the spec's "Existing types changed" only where the names differ: `LeoLineEdit`, `.pending`, `LeoPendingSaveCoordinator`, `LeoTextPairDiffViewController`, `LeoMergeSession`/`LeoMergeLayout`.

## Parallelism

- **From main, at once:**
  - lane T: step 0;
  - lane K: steps 1 and 2, in separate worktrees;
  - lane D: step 3;
  - lane W: step 4.
- All of them merge into `feat/ide-agent-edit-merge` after review.
- **Then:**
  - step 5 (after 3);
  - step 8 (after 1 and 2);
  - step 11 (after 3 and 4);
  - step 6 (after 2 and 3).
  - These run in parallel worktrees.
- **Then:** step 7 (after 6) and step 10 (after 5) in parallel. Step 9 runs last, after 5, 7 and 8.
- **Tart:** at most 2 VMs per host at once. Steps 3, 6 and 9 queue their runs through `heavy`.

## Integration gate (step 13)

The orchestrator runs the gate. Fix rounds go to `implement`, effort medium.

1. Check the load average. Then run the full `swift test --package-path Packages/LeoKit`, the iOS check, `heavy bash macos/scripts/leo-runtests.sh`, both swiftlints, and **`heavy scripts/tart/leo-tests-262.sh --all`**.
2. Reviews:
   - `review.concurrency` over steps 3, 4, 5 and 9: the save, write and undo paths, the watcher, and the reconnect coordinator;
   - `review` over the rest.
   - Bar: fix P0/P1 issues and anything a real user can hit: lost edits, a silent overwrite, a reload into a dirty buffer, the wrong text saved, a pending save that is never written or written twice. Record the rest as accepted risks.
3. GUI on Dionysus with the fixture and writer: 06a (mid-fade and after), 06b, the deleted banner, 06c and 08a, each compared with its mockup.
4. **Offline round trip:** `machine:off` → `edit` → `save` (expect pending) → writer runs `offline-change` → `machine:on` → expect the 06b banner and the file on disk unchanged.
5. **Timing check:** with the writer's `reload` scenario, record the time from write to notice on a remote host (≤ 3 s) and a local one (≤ 1 s).
6. Map acceptance criteria 1–6 to their tests and captures in the integration merge commit message and the spec's "Decisions made during build" (leoterm never uses PRs):
   - 1: steps 3, 4 and 6, plus timing;
   - 2: step 3;
   - 3: steps 5, 8 and 9;
   - 4: steps 3 and 7;
   - 5: steps 5 and 10, plus the round trip;
   - 6: steps 3, 4 and 7.
7. Manual checks handed to Evan: real typing during a burst reload, Kotoeri marked text during a reload, VoiceOver on the merge arrows and the result pane, and one remote file over SFTP.

## Risks

- **R1. SFTP version granularity.** Over SFTP, `LeoFileVersion` has whole-second precision with no inode. An agent rewrite in the same second with the same size is invisible, so a reload is missed and a later save could overwrite it. This is an existing M1 limitation; see open question 1.
- **R2. Reload semantics change undo.** Moving reloads off `applyExternalText` (which clears undo) must not change Changes' revert path. The `LeoHunkRevert*` suites guard it.
- **R3. TextKit 2 on 26.2.** Reload replaces, overlays and the three-pane projection are the kind of change that hid the previous 26.2-only hang. Only the full Tart run counts. Every direct `processEditing` stays inside `performEditingTransaction`.
- **R4. Access after reconnect.** The SFTP access a document holds may be dead after a tunnel drop. Step 5 checks this first.
- **R5. Poll load.** Each visible remote document gets a 2 s stat on the shared mux. That is bounded at 1 in-flight per document and runs only while connected. SFTP stats don't go through the 4-slot command limiter.
- **R6. Presumed writer.** The label names the row's agent even when another process wrote the file, as the spec states.
- **R7. GUI-only behaviour.** Typing races, IME and VoiceOver can't be exercised by agents; they go to Evan at the gate.

## Open questions

1. **Same-second, same-size remote rewrites (R1).** *Recommend:* accept it for this step and record it as an accepted risk in the integration merge commit. Fixing it means hashing contents on every poll or save, which the spec doesn't ask for.
2. **Diff over the 2,000 edit-distance cap.** *Recommend:*
   - **Merge:** one whole-file conflict chunk (yours vs agent's) that you resolve with the arrows or by editing, reading "0 changes merged automatically · 1 conflict left".
   - **Reload:** apply it with the notice only (no highlight or annotation). The caret clamps to its line number.
3. **Save in the unsaved-changes gate for a pending document.** *Recommend:* treat it like today's failed save. The window stays open and the row reads "waiting for <machine>"; nothing is persisted across quit, which is a spec non-goal.
4. **How long the reload notice stays.** *Recommend:* until the next user edit in that buffer, or until another file becomes current. ⌘Z still undoes the reload after that, as long as no other edit came first.

## Orchestrator decisions (2026-12-07)

The plan is approved against the spec: every scope item, edge case, test and acceptance criterion is covered, and nothing has been added. The four open questions take the recommended answers.

1. Same-second, same-size SFTP rewrites (R1) are an accepted risk. There is no content hashing in this step.
2. Past the 2,000 edit-distance cap:
   - Merge shows one whole-file conflict chunk ("0 changes merged automatically · 1 conflict left").
   - Reload shows only the notice, and the caret clamps to its line number.
3. A pending-save document in the unsaved-changes gate behaves like today's failed save: the row reads "waiting for <machine>", and nothing persists across quit.
4. The reload notice stays until the next user edit in that buffer, or until another file becomes current. ⌘Z still undoes the reload while it is the latest edit.

Process rules for every step:
- Never push, PR or create issues.
- Commit per step on the step's branch and report hashes.
- The orchestrator merges into `feat/ide-agent-edit-merge`.
