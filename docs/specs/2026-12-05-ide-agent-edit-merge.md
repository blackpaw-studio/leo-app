# Leo IDE — Agent Edits an Open File: Reload, Conflict, Merge, Offline

Date: 2026-12-05 · Status: approved by Evan 2026-12-05 · Platform call: **Mac only for UI.** The 3-way merge (`LeoThreeWayMerge`), line diff and line-annotation anchoring are in LeoKit. Part of [`2026-12-05-ide-overview.md`](2026-12-05-ide-overview.md); uses the engine's diff rendering ([`2026-12-05-ide-editor-engine.md`](2026-12-05-ide-editor-engine.md)).

## Goal

Work in a file while an agent edits the same file, and never lose either side's work. A clean buffer follows the agent live. A dirty buffer stops and shows both versions with a FileMerge-style merge. Going offline doesn't stop editing and never causes a silent overwrite.

## Scope

- Change detection for open files, local and remote.
- Live reload of clean buffers, with highlight, Show Change, Undo Reload, and agent-change annotations.
- Conflict banner for dirty buffers: Compare…, Keep Mine, Take Agent's.
- In-tab 3-way merge with an editable result and automatic merging of non-conflicting changes.
- Deleted-under-you handling.
- Offline editing with save-on-reconnect through the conflict check.

## Non-goals

Persisting unsaved offline edits across an app quit (the existing unsaved-changes gate asks, as today), merging binary files, git merge conflicts (`<<<<<<<` markers are just text), knowing *which* process changed a file, and real-time co-editing.

## UX

- **06a-agent-edit-reload.** A clean `LeoEditorTabs.swift` reloads as the agent writes it. Changed lines get a brief tinted highlight that fades over 1.5 s, and the caret and scroll stay on the same logical line.
  - A notice sits top-trailing over the editor and reads "Reloaded · <agent> changed N lines", with **Show Change** and **Undo Reload**.
  - Lines that changed carry the `✦ <agent> · 2m ago` annotation on the caret line (engine spec) until edited.
- **06b-agent-edit-conflict.** The buffer has unsaved edits, and the agent changed the file. The tab shows a warning icon. The banner reads "<agent> changed this file on <machine> while you have unsaved edits. Saving is paused.", with **Keep Mine** and **Take Agent's**, plus **Compare…** for an agent row. Reload from Disk stays in the menu only. ⌘S does nothing except flash the banner.
- **06c-agent-edit-merge.** Compare… turns the tab into a resolve view.
  - Header: "Resolve <file> · N changes merged automatically · M conflicts left", with Cancel.
  - Top half: **Agent's version** ("on <machine> · saved 40 s ago") on the left, and **Your version** ("unsaved edits") on the right. Between them, a gutter of arrows: → takes your side and ← takes the agent's side for that chunk. The chosen side's arrow is filled.
  - Bottom half: **Result · editable · what Merge saves**, with "Conflict 1 of 1" and previous/next. Each chunk is annotated ("yours · merged automatically", "agent's comment · merged automatically", "conflict 1 · agent's side chosen").
  - Footer: "For each conflict, pick a side with the arrows or edit the result.", with Keep Mine, Take Agent's and **Save Merge**. In a narrow tab the footer drops Keep Mine and Take Agent's (Cancel's banner still has both) and keeps Save Merge. Save Merge is disabled until every conflict is resolved (a side picked, or the result edited inside the chunk).
- **08a-remote-editor-offline.** The toolbar shows "Disconnected · <machine> unreachable · last seen 4 min ago", and the navigator shows "Cached 4 min ago". Editing continues. The status bar reads "<machine> · offline · Unsaved · saves on reconnect", and ⌘S marks the buffer save-pending instead of failing.

## Architecture

### LeoKit

- `LeoThreeWayMerge.merge(base:mine:theirs:) -> LeoMergeResult`: line-based diff3 (two `LeoLineDiff` runs against `base`). It returns ordered chunks: `.unchanged`, `.mine`, `.theirs`, `.both` (identical change on both sides), and `.conflict(mine:theirs:base:)`. `LeoMergeResult.text(choosing:)` renders the result for a map of conflict choices (`.mine`, `.theirs`, `.mineThenTheirs`). Line endings follow `theirs` (the agent's side). The result's final newline follows the side that supplied the result's last line.
- `LeoLineAnnotations`: line-range annotations (agent name, timestamp) that shift with `LeoTextEdit`s and drop a range when an edit touches it. Pure; the engine renders them.
- `LeoReloadMapping.mapPosition(_:through:)`: maps a caret or scroll line through a `LeoLineDiff` from old text to new text (an unchanged line maps exactly; a line inside a changed block maps to the block's start).

### App

- `LeoOpenFileWatcher` (new, one per row, in `Editor/`): watches every document in the row's `LeoEditorDocumentStore` and calls `document.checkDisk()` when a file may have changed.
  - **Local:** a `DispatchSource` file-system object source per file (`.write`, `.delete`, `.rename`, `.extend`), re-armed after atomic-save renames.
  - **Remote:** polls `stat` through the row's `LeoFileAccess`: every 2 s for documents the user can see (unoccluded, unminiaturized window; key or main not required), and every 10 s for the rest. It also polls at once when the agent's activity line changes, and when the agent leaves Working (attention feed). Polling runs only while the machine is connected, with at most 1 in-flight stat per document.
  - The existing triggers (window becomes key, before save) stay.
- `LeoEditorDocument` changes:
  - Exposes `baseText` (today's private `savedText`: the text of the disk version the buffer is based on).
  - `checkDisk()` on a clean buffer returns `.reloaded(LeoReloadReport)`, carrying the old text, new text and line diff. The editor uses the report for highlight, caret mapping, annotations and the notice. A dirty buffer still returns `.conflict`, and keeps the agent's text as `theirsText` alongside the observed version.
  - New `takeTheirs()`: replaces the buffer with `theirsText` as one undoable edit (so ⌘Z brings yours back as unsaved), and sets the base to the observed version.
  - `keepMine()` now also **saves immediately**, writing with `expecting:` the observed version. `theirsText` stays in memory until the tab closes, and **File ▸ Show Agent's Version** opens the agent-vs-saved diff. It is enabled while the agent's text is kept, the file is in sync, and the two texts differ. So Keep Mine never makes the agent's text unrecoverable in-session.
  - New `saveMerge(_:mergedWith:)`: writes the merge result with `expecting:` the observed `theirs` version, then makes it the buffer and the base. If the disk changed again, it returns `.conflict` and the resolve view shows "<agent> changed the file again · Update". It also refuses, with no write, when either the agent's text or your buffer has changed since the merge was built.
  - New `isPendingSave` flag on the document, set when ⌘S returns the `.pending` save outcome (`.disconnected`/`.unavailable`). It is a flag, not a disk state. While it is pending, the document shows the offline status, and nothing writes until reconnect.
- **Undo Reload:** the reload is applied as one undo group whose undo restores the old text. Undo Reload (or ⌘Z before any other edit) puts your previous text back as an *unsaved* edit based on the agent's version. Saving it then writes over the agent's version, an explicit choice.
- **Show Change:** opens a read-only diff of before → after inside the tab, with Close, through `LeoTextPairDiffViewController`.
- `LeoMergeSession`, `LeoMergeLayout` and `LeoMergeSession.ArrowChange` (new, `Editor/Merge/`) drive the resolve view: three engine text views (agent and yours read-only, result editable), aligned with `LeoTextProjection` spacers. Arrow buttons sit in a gutter overlay, chunk labels are gap overlays, and scrolling is synced across all three by `LeoDiffScrollSync`, now N-sided. Editing inside a conflict chunk in the result marks it resolved as "edited". **Update**, shown when the disk changed again, recomputes from (base, yours, new agent's) and discards manual result edits; its button says so ("Update · discards your edits in Result"). Typing in another pane on the same file marks the resolve view stale: "You edited this file in another tab · Update". Update re-merges against your current text and discards Result edits, and Save Merge is disabled while the view is stale. Cancel returns to the conflict banner with nothing lost.
- **Reconnect:** `LeoMachineRegistry` status becoming `.connected` makes each `isPendingSave` document of that host run `save()`. That save goes through the conflict token like any other:
  - unchanged on disk → written;
  - changed → 06b banner;
  - deleted → deleted banner.

  `LeoPendingSaveCoordinator`, owned by `LeoRuntime`, runs these saves one at a time per host.
- **Labels:** "<agent>" is the row's agent display name. For a row that isn't an agent, the text reads "This file changed on <machine>". Leo can't know who wrote a file; the row's agent is the presumed writer.

### Existing types changed

`LeoEditorDocument` (as above), `LeoEditorDiskCheck` (`.reloaded` gains a report), `LeoEditorSaveOutcome` (adds `.pending`), `LeoLineEdit` (LeoKit, the edit type that annotations and mapping shift through), `LeoEditorPaneViewController+Presentation` / `LeoEditorBannerView` (new banner actions, top-trailing reload notice), `LeoEditorTabBar` (warning icon), `LeoDiffScrollSync` (now N-sided), `LeoDiffPalette` (in `Changes/UI/LeoDiffSide.swift`, per-view diff colours), `LeoMergeViewController` (new, `Editor/Merge/`, the three-pane resolve view, with a `+Layout` extension) and `LeoUnsavedEditorsGate`. The gate stays per document: a pending document reads "Not saved yet: waiting for <machine>", and there is no combined list sheet.

## Data flow

Agent writes → watcher (vnode event or stat poll) → `checkDisk()`.
- Clean buffer: reload → report → highlight, annotation, notice.
- Dirty buffer: `.changed` + `theirsText` → banner → Compare… → `LeoThreeWayMerge(baseText, buffer, theirsText)` → resolve view → Save Merge → `write(expecting: theirs version)`.

Offline: ⌘S → `isPendingSave` → reconnect → `save()` → written or banner.

## Error and edge cases

| Case | Behavior |
|---|---|
| Remote disconnect during merge | The resolve view stays usable, and Save Merge becomes save-pending, using the same rule. |
| Agent writes repeatedly (e.g. every 200 ms) | Reloads coalesce: at most one reload per 500 ms per document. The notice's count accumulates ("changed 14 lines"), and Undo Reload restores the text from before the first reload in the burst. |
| You type during a reload | The reload runs only when the buffer is clean at apply time. A keystroke that lands first turns it into the conflict path. |
| Huge file (over 5 MB) | Read-only today, so it always reloads. It gets no highlight or annotation, only the notice. |
| Binary / preview tabs | Reload the preview; no merge. |
| File deleted under you | Clean buffer: banner "<agent> deleted this file", with Close and Restore (writes the buffer back with exclusive create). Dirty buffer: same banner, with Save to Recreate and Close. Reloads stop until resolved. |
| File replaced by a directory or symlink | Treated as deleted, with the same banner; Restore is refused with the access layer's error. |
| Non-git folder, detached HEAD, no merge-base | Irrelevant: this flow uses disk versions, not git. |
| Line endings or encoding changed by the agent | The merge works on decoded text; a change of line ending is a whole-file change, so it reloads (clean) or conflicts (dirty) like any other. |
| Agent's version identical to yours | No conflict; the buffer becomes clean against the new base. |

## Testing

- **TDD (LeoKit):**
  - `LeoThreeWayMerge` cases: non-overlapping edits on both sides, identical edits, adjacent-line edits (conflict, as in diff3), insert at the same spot, delete vs modify, empty base, trailing newline differences, CRLF;
  - `LeoMergeResult.text(choosing:)`;
  - `LeoReloadMapping` (caret before, inside and after a changed block);
  - `LeoLineAnnotations` shifting and dropping.
- **TDD (app, with a fake `LeoFileAccess`):** the document state machine for clean reload; dirty → conflict; `takeTheirs` undo; `keepMine` writing with the observed version; `saveMerge` against a newer version → conflict; `isPendingSave` → reconnect → written or conflict; deleted → restore. Watcher tests use an injected clock and a fake stat source (no real sleeps).
- **GUI captures:** 06a (mid-fade and after), 06b, 06c, and 08a, against a scratch agent on Dionysus scripted to write the file. That means a script writing known edits at known times, not ambient agent activity. Also an offline round-trip: disable the machine, edit, ⌘S, have the script change the file, re-enable, and expect the 06b banner.

## Acceptance criteria

1. A clean open file reloads within 3 s of an agent write on a remote machine (≤ 1 s locally), keeps the caret's logical line, and shows the notice. Undo Reload restores the prior text as unsaved.
2. With unsaved edits, an agent write never changes the buffer, and ⌘S never writes until the user picks Keep Mine, Take Agent's or Save Merge.
3. In the resolve view, non-conflicting changes from both sides appear in Result without input, and Save Merge writes exactly the Result text.
4. Keep Mine writes your version, and the agent's version stays viewable for the session.
5. Offline: editing and ⌘S work; after reconnect the file is written if unchanged, else the conflict banner appears, and nothing is overwritten silently.
6. Deleting an open file shows the deleted banner within the same detection window as criterion 1.

## Decisions made during build

- Same-second, same-size SFTP rewrites are an accepted risk. There is no content hashing.
- Past the 2,000 edit-distance cap, Merge shows one whole-file conflict chunk ("0 changes merged automatically · 1 conflict left"). Reload shows only the notice, and the caret clamps to its line number.
- A pending-save document in the unsaved-changes gate behaves like a failed save: it reads "Not saved yet: waiting for <machine>", and nothing persists across quit.
- The reload notice stays until the next user edit in that buffer, or until another file becomes current. ⌘Z still undoes the reload while it is the latest edit.
- Keep Mine while offline returns a failed save ("Couldn't save: …"), not a pending one. This is an accepted gap.
- Save Merge has no Return shortcut.
- Accepted risk: typing in another pane while Save Merge's own write is in flight is replaced by the merge. One "Merge" undo step restores it.
- Acceptance 1's 3 s remote target applies to a window the user can see, whether or not Leo is frontmost. A covered or minimized window polls every 10 s and checks at once when it is revealed.
- Compare… appears only on an agent row. ⌘S while the resolve view is open writes nothing and flashes the resolve header.
- The status bar shows "Changed on disk · not saved" while conflicted and "Deleted on disk · not saved" while deleted with unsaved edits (mockup 06b).
- Accepted: the reload notice can cover the tail of a long changed line near the top of the file, a truncated banner has no tooltip, and Undo Revert is silent when the agent wrote exactly the reverted text.

### Acceptance mapping

Tests are `Suite/test`. Captures were taken at the gate with the capture fixture (`LEO_AGENT_EDIT_FIXTURE`) against an isolated daemon. The remote cases used a scratch loopback SFTP machine, so they went through real sftp and the app's ssh tunnel but crossed no network.

1. **Reload:**
   - Tests:
     - `LeoEditorDocumentAgentEditTests/cleanReloadReturnsReportWithDiff`;
     - `LeoReloadPresenterTests/caretKeepsLogicalLine`, `undoReloadRestoresAsUnsaved`;
     - `LeoOpenFileWatcherTests/localWriteChecksOnce`, `remoteVisiblePolls2sHidden10s`, `aFileThatBecomesVisibleSpeedsUpAndPollsAtOnce`, `aRemoteFileInAVisibleWindowThatIsNeitherKeyNorMainPollsEvery2s`.
   - Captures: 06a mid-fade and after.
   - Timing, from write to notice:
     - local 0.18–1.26 s; each capture takes about 1 s, so this is likely under 1 s;
     - remote with Leo frontmost, 1.0–1.5 s;
     - remote with Leo visible but behind another app, 0.06–1.90 s across 6 runs;
     - remote with Leo's window covered: no reload at 4 s, reloaded by 8 s, and once revealed, reloaded within 0.64 s.
2. **Unsaved edits are never changed or written:**
   - `LeoEditorDocumentAgentEditTests/dirtyChangeKeepsBufferAndTheirsText`, `saveWhileConflictedNeverWrites`;
   - `LeoEditorDocumentStaleTheirsTests/saveMergeAfterRefusedRevertNeverDropsTheNewerAgentWrite`;
   - `LeoMergeGateFixesTests`, for ⌘S during a merge.
   - Capture: 06b.
3. **Resolve view:**
   - `LeoMergeSessionTests/autoMergedChunksInResultWithoutInput`;
   - `LeoMergeViewControllerTests/saveMergeWritesResultTextExactly`;
   - `LeoEditorDocumentMergeTests/saveMergeWritesExactResultAndBecomesBase`.
   - Captures: 06c before and after picking a side.
4. **Keep Mine:**
   - `LeoEditorDocumentAgentEditTests/keepMineWritesExpectingObservedAndKeepsTheirs`;
   - `LeoKeepMineNoticeTests/showAgentsVersionOpensDiff`, `agentsVersionStaysViewableAfterTheNoticeGoes`.
5. **Offline:**
   - `LeoPendingSaveTests/commandSOfflineMarksPendingNoWrite`, `reconnectUnchangedWrites`, `reconnectChangedShowsConflict`;
   - `LeoMergeViewControllerTests/disconnectDuringMergeSaveBecomesPending`.
   - Capture: 08a.
   - Round trip: machine off → edit → save (pending) → the agent changes the file → machine on. Result: the 06b banner, and the file on disk untouched.
6. **Deleted file:**
   - `LeoEditorDocumentTests/aDeletedFileShowsItsBannerCleanOrDirty`;
   - `LeoEditorBannerTests/deletedCleanOffersRestore`, `deletedDirtyOffersSaveToRecreate`;
   - `LeoOpenFileWatcherTests/renameReArms`.
   - Captures: the deleted banner, clean and dirty.

## Open questions

None for Evan.
