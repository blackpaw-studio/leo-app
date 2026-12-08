# Leo IDE Step 6: Editor Engine M2 (folding and multi-cursor) implementation plan

Spec: `docs/specs/2026-12-05-ide-editor-engine.md` (the "spec"; it wins any conflict), M2 scope. Builds on the M1 plan (`2026-12-05-ide-engine-m1.md`, including its orchestrator decisions 11–13) and the spikes: [projection](2026-12-05-ide-spike-projection.md) (hook A), [multi-cursor](2026-12-05-ide-spike-multicursor.md), [shared buffer](2026-12-05-ide-spike-shared-buffer.md). Mockup: `docs/mockups/2026-12-05-ide-editor/png/02-editor-detail.png`.

**Platform call: Mac only**, per the spec header. The new LeoKit code (`LeoMultiSelection`, `LeoFoldModel`, the projection change) is pure and must still build for iOS. iOS has no editor, so nothing goes on the backlog.

## Goal

Folding and multi-cursor in the production `LeoEditorTextView`, passing every spike-table check on production code (acceptance 7).

## Scope check (spec → step)

| Spec M2 requirement | Step |
|---|---|
| `foldRanges()` from `folds.scm`, else bracket nodes | 3 |
| Folds through `LeoTextProjection` + `LeoProjectionLayoutDelegate`, storage untouched | 1, 2, 4 |
| Folded block shows a `··· N lines` pill; clicking it unfolds (02) | 4 |
| Gutter fold chevrons; hidden lines have no number | 5 |
| `LeoMultiSelection`: ordered, non-overlapping, one primary; insert, delete back/forward, move by char/word/line, next occurrence → one batch applied last to first | 6 |
| `LeoMultiCursorController`: intercepts `insertText`, `deleteBackward:`/`deleteForward:`, `insertNewline:` and the move selectors; one undo group; `selectedRanges` in sync; marked text only with one cursor | 7 |
| Gestures: ⌥-click, ⌥-drag column, ⌘D, ⌃⇧↑/↓, Esc | 8 (bindings: open question 1) |
| Status bar "N cursors" above 1 (02) | 7 |
| `textLayoutManager != nil` after fold | 4 |
| Spike table on production code: IME, VoiceOver, undo, 5 MB, ⌘D/⌥-drag/Esc/⇧-arrow (the gap-field row is Changes review's comment box, already on main) | 4, 7, 8, 9, gate |
| TDD list: `LeoMultiSelection` merge, last-to-first, line-end moves, column over short lines; projection anchoring | 1, 6 |
| GUI: 02 state light/dark, VoiceOver on a folded line, 5 MB scrolled, Japanese IME | gate |

Not in M2: fold persistence across reopen, folding in diff/merge views, minimap, paste distribution, per-caret word/line deletes. The spec doesn't ask for any of them.

## What main already has (e930b2d93)

- **Projection.** It exists and is per view.
  - LeoKit `Editor/LeoTextProjection.swift`: `.hidden(lines, placeholder)` / `.gap` (:15–19). Overlapping hidden ranges are dropped, so the outermost wins (:60–86). `applying(_:in:)` (:197) and `changedLines(from:)` (:211). 29 tests.
  - `LeoEditorViewStack.projectionDelegate` (`Buffer/LeoEditorViewStack.swift:38`) uses hook A.
  - `LeoPlaceholderFragment` is a full-width band (`Projection/LeoProjectionFragments.swift:68`).
  - `apply`/`show`/`reanchor` live in `Projection/LeoEditorViewStack+Projection.swift` (:31, :48, :174). `apply` holds the projection while marked text exists.
  - `LeoParagraphDecorations.refresh` (:83–96) already runs inside `performEditingTransaction`, with the `attributePassesOutsideTransaction` probe.
  - The only caller of `stack.apply` is `Changes/UI/LeoDiffSide.swift:132`. Editor tabs never apply a projection.
- **Reveal.** `LeoEditorTextView+Projection.swift`:
  - `revealHiddenText` (:14) expands before an edit.
  - `selectionDidSettle` (:35) reveals when a single selection lands inside hidden text, then snaps the selection out. It skips undo/redo replays.
  - AX overrides are at :97–130.
  - Owners can intercept reveals through `onRevealHidden`.
- **Gutter.** `LeoGutterRowSource`/`LeoGutterLane` (`LeoGutter.swift:25/:33`; :21–23 reserve fold chevrons). `LeoTextKit2GutterRowSource` (`LeoEditorGutterView.swift:106–177`) skips hidden lines and placeholder fragments. There is no fold lane.
- **Syntax.** `LeoTreeSitterDocument.foldRanges()` is deferred (`LeoTreeSitterDocument.swift:11`). Swift and Zig ship `folds.scm` upstream. The vendored Python/JS/YAML don't, and neither do Go, C, TS, JSON, Bash, TOML or Markdown.
- **Editing.**
  - Nothing multi-cursor exists.
  - `LeoEditorTextView` overrides `insertText` (:230), `shouldChangeText` (:255/:264, which records `selectionBeforeEdit` and reveals), `setSelectedRanges` (:275) and `undoManager` (:430, the buffer's).
  - `LeoEditorBuffer+ReplaceAll.swift` has the one-undo-step batch pattern: `beginOwnUndoGroup`, `performEditing`.
  - `LeoEditorStatus.cursorCount` exists (LeoKit :11, renders at :73), but `LeoEditorPaneViewController+Status.swift:107` hardcodes 1.
- **Keys.**
  - ⌘D is Ghostty `new_split:right` (`Config.zig:7180`), synced to Split Right (`AppDelegate.swift:1542`, `MainMenu.xib:188`). It splits the focused surface even when the editor has focus.
  - ⌥⌘E is Leo's "Focus Editor" (xib :661).
  - ⌘⌥ arrows are Ghostty `goto_split`.
  - ⌃⇧↑/↓, ⌥⌘[ / ⌥⌘] and ⌥⇧⌘E are unbound in both Ghostty and Leo.
  - The editor-first precedent is `LeoFindableTextView.performKeyEquivalent` (:~52), which acts only when the editor owns first responder.
- **Tests and fixtures.**
  - `leo-runtests.sh` groups: `changes-review`, `agent-edit`, `navigation`.
  - `scripts/tart/leo-tests-262.sh [--all|--group]`.
  - Fixture pattern: `LEO_NAV_FIXTURE` with the notification `…nav-fixture.step` (`Navigation/Fixture/`).
  - There is no 5 MB generator.

## Plan decisions (within the spec)

1. **Inline fold, as mockup 02 draws it.** `init(…) { ··· 1 line }` is one row: lines 12 → 15.
   - A fold hides lines `start+1 … end` when the closing line is only delimiters (`}`, `)`, `]`, plus an optional `,` or `;`). Otherwise it hides `start+1 … end−1`.
   - None of the hidden lines is enumerated: there is no placeholder row.
   - The header line's fragment, `LeoFoldPillFragment`, draws ` ··· N lines` plus the closing text after its own text. N counts body lines only ("1 line" in the singular).
   - TextKit's own navigation then skips the fold, and no caret can ever sit on a row whose text is hidden. That avoids the atomic-row problem from spike §"What production should copy".
   - Needs `LeoTextProjection.HiddenRange.presentation: .row | .inline` (step 1). Diff views keep `.row`.
   - Fallback (R1): the proven `.row` pill with a `··· N lines` label. Raise it with the orchestrator before switching.
2. **Nesting lives in the fold model, not the projection.** `LeoFoldModel` keeps every folded range. The projection gets the outermost folded ones, so unfolding an outer fold shows inner folds still folded.
3. **Reveal policy for folds.**
   - These unfold: a pill click, a chevron, Unfold, a find match, ⌘D, a go-to line or symbol, and an edit that touches the fold (existing `revealHiddenText`).
   - A plain caret move that settles inside folded text (→ at the header's end) snaps past the fold in its direction, and the fold stays.
   - `onRevealHidden` gains a `reason` (`.edit`, `.pointer`, `.selection(isUserMove:)`). Diff views ignore it and behave as today.
4. **Fold All** folds every fold range (VS Code semantics). On screen that equals depth 1, which is the spike's perf case. **Unfold All** clears the model.
5. **Fold ranges** come from the parse tree off the main actor, cached per tree revision. Chevrons query only the viewport's lines. Fold All uses the whole-document set, computed after each parse.
6. **Multi-cursor is for editor tabs only.** Diff sides and the merge result keep one caret (open question 4).
7. **Edits go through AppKit's gate.** A batch calls `shouldChangeText(inRanges:replacementStrings:)`. Fold reveal, refusal and NSTextView undo registration all apply there. Then the storage edit runs in `buffer.performEditing` (every view's transaction), then `didChangeText()`. The spike's undo pattern wraps it: own top-level group, selection steps before and after, `setActionName` inside the group.
8. **Commands outside the spec's list** (⌥⌫, ⌘⌫, cut, paste, transpose) collapse to the primary and run once, as in the spike. Per-caret versions and paste distribution go on the backlog.
9. **Each multi-cursor keystroke is its own undo step** (spike gotcha 10). That meets the spec.

## Verify commands

- **LeoKit / LeoSyntax:** `swift test --package-path Packages/LeoKit --filter <Suite>` (and the same for `Packages/LeoSyntax`). Also `cd Packages/LeoKit && swiftlint lint --strict`, and the iOS check `xcodebuild -scheme LeoKit -destination 'generic/platform=iOS' build` (from `Packages/LeoKit`).
- **App targeted tests** (in the background):
  ```
  DERIVED_DATA=$PWD/macos/build/DD DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer \
  LEO_HOST_TESTS=1 LEO_TEST_FILTER=<Suite,Suite/test()> heavy bash .github/scripts/leo/run-unit-tests.sh
  ```
  `-only-testing` is ignored in the host, so filter with `LEO_TEST_FILTER`.
- **macOS 26.2, required for steps 4, 5, 7 and 8:** `HEAVY_IDLE_MIN=0 heavy scripts/tart/leo-tests-262.sh --all`, in the background.
  - `--group engine-m2` gives fast signal in fix rounds only.
  - A filtered 26.2 run proves nothing, because the hang needs a warm grammar.
  - Every direct `processEditing` stays inside `performEditingTransaction`.
- **Lint:** `cd macos && swiftlint lint --strict --quiet`.
- **GUI:**
  - Debug app with `LEO_EDITOR_FIXTURE` (step 0), driven by `scripts/ide-fixtures/editor-step.sh`.
  - Capture with `peekaboo see --mode window --app studio.blackpaw.leo.macos.debug --bridge-socket "$HOME/Library/Application Support/Peekaboo/bridge.sock" --capture-engine cg`.
  - No synthesized keystrokes: fixture steps call the same handlers the keys do. Inspect every image before posting.
- **Tests:**
  - Assert invariants, not pixels: hidden rows drawn = 0, caret y = fragment y, and counts of regenerated paragraphs.
  - No sleeps: debounces use injected clocks.
  - Timing budgets live only in `LEO_PERF=1` suites.
- **Commits:** one per step on the step's branch. The orchestrator merges into `feat/ide-engine-m2`. Never push, open PRs or create issues.

## Steps

**0. Test group, fixture core, large-file generator.** `implement`, effort low. A TDD exception (glue).
- Group: `leo-runtests.sh` gains `engine-m2` = `^(LeoFold|LeoMultiCursor|LeoCaretOverlay|LeoEditorKeys|LeoProjection|LeoParagraphRefresh|LeoEditorGutter|LeoEditorTextKit2|LeoEditorSharedBuffer|LeoEngineM2)`. Add the same group to the Tart script if it keeps its own list.
- Fixture: `Editor/Fixture/LeoEditorFixture.swift` (DEBUG).
  - Env: `LEO_EDITOR_FIXTURE=<host>:<abs file>?row=<agent>&side=<0|1>`.
  - Notification: `studio.blackpaw.leo.editor-fixture.step`, with object `<seq>|<step>`.
  - Verbs go in a registry so steps 5 and 8 add files.
  - Base verbs: `open`, `scrollTo:<line>`, `type:<text>`, `undo`, `redo`, `select:<line>:<col>[:<len>]`.
- Script: `scripts/ide-fixtures/editor-step.sh`.
- Generator: `scripts/ide-fixtures/make-large-swift.sh <bytes> <out>` writes deterministic Swift with nested types, methods and closures, about 120k lines at 5 MB (the spec's shape).
- Verify:
  - the group resolves;
  - the generator writes 5,000,000 ± 1% bytes;
  - `LeoEditorFixtureSpecTests/parsesSpecRejectsRelativePath` passes.

**1. Inline hidden ranges in `LeoTextProjection`.** `implement`, effort medium. LeoKit.
- `HiddenRange.presentation` (`.row` is the default, so diffs don't change).
- Counting:
  - `.inline` contributes 0 display rows.
  - `role(ofLine:)` returns `.hidden` for every line in the range.
  - New `inlineFold(endingAfterLine:)` lets the host line's fragment find its pill.
- An `.inline` range is dropped by `applying` when an edit removes or joins its host line (`lines.lowerBound − 1`).
- First failing tests, `LeoTextProjectionInlineTests`:
  - `inlineRangeHasNoDisplayRow` (12 → 15), `lineForDisplayRowSkipsInline`, `insertAboveShiftsInline`, `insertInsideBodyGrowsInline`, `deletingHostLineDropsInline`, `joiningHostToBodyDropsInline`, `rowAndInlineMixOutermostWins`.
- The existing 29 tests stay green.
- Verify: `swift test --package-path Packages/LeoKit --filter LeoTextProjection`, then the LeoKit lint and the iOS check.

**2. `LeoFoldModel`.** `implement`, effort high (state across edits). LeoKit `Editor/`. After step 1.
- `LeoFoldRange {startLine, endLine, hidesClosingLine}`, made by `LeoFoldRange.make(startLine:endLine:closingLineText:)` (decision 1). A range is foldable when it has at least 1 body line.
- `LeoFoldModel` (value type):
  - `ranges`, `folded: Set<startLine>`;
  - `folding(at line:)` (innermost range containing the line), `unfolding(at:)`, `foldingAll()`, `unfoldingAll()`, `toggling(startLine:)`;
  - `applying(_ edit: LeoLineEdit, in: LeoLineIndex)` through `LeoLineShift`, dropping folds whose header is deleted;
  - `reconciled(with newRanges:)`: a fold survives a reparse when a range still starts on its header line;
  - `projection(labels:) -> LeoTextProjection`: outermost folded, `.inline`.
- First failing tests, `LeoFoldModelTests`:
  - `closingBraceLineHiddenOnlyWhenDelimitersOnly`, `twoLineBlockNotFoldable`, `foldAtCaretPicksInnermost`, `unfoldOuterKeepsInnerFolded`, `foldAllProjectsOutermostOnly`, `editAboveShiftsFolds`, `deletingHeaderDropsFold`, `reparseKeepsFoldOnSameHeader`, `reparseDropsVanishedFold`, `labelSingularPlural`.
- Verify: LeoKit `--filter LeoFoldModel`, then the lint and the iOS check.

**3. `foldRanges` in LeoSyntax.** `implement`, effort high (tree-sitter queries).
- API: `LeoTreeSitterDocument.foldRanges(in lines: Range<Int>?) async -> [LeoFoldRange]`, computed off main and cached per tree revision (decision 5).
- Sources:
  - `folds.scm` from the grammar bundle where it ships (Swift, Zig);
  - otherwise a bracket-node fallback: a named node whose first and last children are matching `{}`, `[]` or `()` tokens on different lines;
  - plus the Leo-authored Python `folds.scm`, if open question 3 is approved.
- First failing tests, `LeoTreeSitterDocumentFoldTests`:
  - `swiftTypeFuncClosureAndArrayFold`, `bracketFallbackForGoJSONCTypeScript`, `singleLineNodesNeverFold`, `viewportQueryMatchesWholeDocumentSlice`, `cacheInvalidatesOnReparse`, (Python) `pythonDefClassIfBlocksFold`.
- Release-only `LEO_PERF=1` test: whole-document fold ranges on the step 0 5 MB file, off main, time recorded; the budget is set at the gate.
- Verify: `swift test --package-path Packages/LeoSyntax --filter LeoTreeSitterDocumentFold`, then the app build (proves the `folds.scm` resources land in the bundle).

**4. Fold presentation in the editor.** `implement.hard`, effort xhigh. After steps 1–3. **Tart 26.2 required.**
- Files (`Editor/Folding/`):
  - `LeoFoldController`, one per editor-tab view stack. It owns the `LeoFoldModel`, gets ranges from the document after each parse, applies through `stack.apply(_:anchorLine:)`, and follows edits through `textWillChange`.
  - `LeoFoldPillFragment` extends `renderingSurfaceBounds` past the line's text and draws the pill and the closing text.
  - `LeoEditorTextView+Mouse.swift`: one ordered `mouseDown` hook chain. A pill hit unfolds; step 8 adds ⌥.
  - The `onRevealHidden` reason (decision 3).
  - AX: the header row reads "<header text>, N lines folded". The pill is an AX button "Unfold N lines", reusing `LeoPillAccessibilityElement`.
  - `assertTextKit2()` runs after fold and unfold.
- First failing tests, `LeoFoldControllerTests` (window-backed, real buffer):
  - `foldDrawsNoHiddenRowsAndPillOnHeader`, `pillClickUnfolds`, `downFromHeaderLandsOnLineAfterFold`, `rightArrowAtHeaderEndSnapsPastFoldKeepsIt`, `typingAtHeaderEndKeepsFold`, `forwardDeleteAtHeaderEndUnfolds`, `findMatchInsideFoldUnfolds`, `foldUnfoldNeverEnterUndoAndStorageIdentical` (copy the storage string, spike gotcha 5), `editFoldUndoIsExact`, `foldInGroupACausesNoProcessEditingInB`, `foldAllMidFileKeepsTopLine` (re-anchor), `everyRefreshInsideTransaction` (`attributePassesOutsideTransaction == 0`), `foldWaitsForMarkedTextThenLands`, `headerRowAccessibilityReadsLinesFolded`, `textLayoutManagerSurvivesFold`.
- `LeoProjection*Tests` and `LeoDiffView*` stay green, so the diff's `.row` path is unchanged.
- Verify: `LEO_TEST_FILTER=LeoFoldControllerTests,LeoProjectionLayoutTests,LeoProjectionUndoTests,LeoParagraphRefreshTransactionTests`, then `leo-runtests.sh --group engine-m2` and `changes-review`, then Tart `--all`. Capture a pill against 02 through the fixture.

**5. Gutter fold lane and fold commands.** `implement`, effort high. After step 4. **Tart 26.2 required.**
- Lane: `LeoFoldLane: LeoGutterLane`. It shows ⌄ on expanded fold starts and › on folded ones, from the controller's viewport ranges. A click toggles. Each chevron is an AX button ("Fold lines 17–25" / "Unfold").
- Gutter: the header row keeps its number and the next row shows the line after the fold. Default lanes become `[changeBars, lineNumbers, folds]` (`LeoEditorContentHostView.swift:53`).
- Commands: Editor ▸ Code Folding (xib) with Fold, Unfold, Fold All and Unfold All. Key equivalents follow open question 1. Handlers and validation go in `LeoEditorMenuActions.swift` (:106); the items are disabled unless an editor tab has focus.
- Fixture verbs: `fold:<line>`, `unfold:<line>`, `foldAll`, `unfoldAll`.
- First failing tests:
  - `LeoEditorGutterFoldTests`:
    - `chevronOnEveryFoldStartInViewport`, `collapsedChevronOnFoldedHeader`, `clickTogglesFold`, `numbersSkipHiddenLines` (12 → 15), `chevronYEqualsHeaderFragmentY`.
  - `LeoFoldMenuTests`:
    - `validatedOnlyForFocusedEditor`, `foldKeyNotClaimedWhileTerminalFocused` (through `SurfaceView.performKeyEquivalent`).
- Verify: `LEO_TEST_FILTER=LeoEditorGutterFoldTests,LeoFoldMenuTests,LeoEditorGutterTests`, then Tart `--all`. Capture chevrons and numbers against 02.

**6. `LeoMultiSelection`.** `implement`, effort high. LeoKit `Editor/`. Runs in parallel with steps 1–3.
- Port the spike's `MultiSelection` shape:
  - `Caret {anchor, head, goalX?}` and a primary;
  - `edit(_ command: LeoMultiEditCommand, in text: NSString) -> LeoMultiEditBatch` (last-to-first edits plus the selection after);
  - `moving(_:extending:using: any LeoCaretNavigator)`, where the navigator protocol is injected and keeps goal-x (spike gotcha 6);
  - `togglingCaret(at:)`, which never removes the last caret;
  - `addingNextOccurrence(in:)`;
  - `addingCaret(.above|.below, using:)`;
  - `column(from:to:lines:tabWidth:)` in visual columns (spike gotcha 8);
  - `collapsed()`.
- First failing tests, in `LeoMultiSelectionTests` (spec §Testing plus the spike's 12):
  - `overlappingResultsMerge`, `batchIsLastToFirst`, `deleteBackwardAtLineStartJoinsPerCaret`, `movesAtLineEndsClamp`, `columnOverShortLinesPutsCaretAtEnd`, `columnUsesVisualColumnsWithTabs`, `nextOccurrenceSelectsWordThenWrapsSkippingSelected`, `newestOccurrenceBecomesPrimary`, `addAboveAtFirstLineIsNoOp`, `toggleNeverRemovesLastCaret`, `collapseKeepsPrimary`.
- Verify: LeoKit `--filter LeoMultiSelection`, then the lint and the iOS check.

**7. `LeoMultiCursorController`: editing core.** `implement.hard`, effort xhigh (text integrity). After step 6. **Tart 26.2 required.**
- Files: `Editor/MultiCursor/LeoMultiCursorController.swift`, plus `LeoEditorTextView+MultiCursor.swift`.
- Interception, per the spike's table:
  - `insertText` (multi, no marked text, `NSNotFound` replacement → batch; else collapse then super);
  - `setMarkedText` (collapse first);
  - `doCommand(by:)` (edit and move tables; anything else collapses, then super);
  - `deleteBackward:`/`deleteForward:`;
  - `cancelOperation:` (Esc collapses when there is more than one caret, otherwise super).
- Batches and undo:
  - Batches follow decision 7. The `isSyncing` guard covers mirroring and edits.
  - Model → AppKit mirror: every non-empty range, or `[primary]` when all carets are empty.
  - AppKit → model happens in the `setSelectedRanges` override, except while syncing or during an undo replay. Mind the 63c608f23 lesson: undo/redo caret moves aren't user moves.
- Other views and reloads:
  - Carets shift when another view or group edits, through the buffer's `textWillChange` path.
  - A reload or agent edit collapses to one clamped caret.
  - ⌘D into folded text unfolds it (decision 3).
- Status bar: `cursorCount` comes from the controller (`+Status.swift:107`).
- AX: report the primary (`accessibilitySelectedTextRange`, `accessibilityInsertionPointLineNumber`) and post "N cursors" when the count changes.
- Enabled only in editor tabs (decision 6).
- First failing tests, `LeoMultiCursorControllerTests` (window-backed, real buffer):
  - `typingAtThreeCaretsEditsAllOnce`, `oneUndoRestoresTextAndAllCarets`, `redoReappliesTextAndCarets`, `consecutiveKeystrokesAreSeparateUndoSteps`, `markedTextWithThreeCaretsCollapsesFirstNoLostText`, `escCollapsesToPrimary`, `shiftRightExtendsEach`, `downMovesEachKeepsGoalColumn`, `editInGroupBShiftsCaretsInA`, `reloadCollapsesToOneCaret`, `refusedEditLeavesTextAndCarets`, `editTouchingFoldUnfoldsFirst`, `statusShowsThreeCursors`, `accessibilityReportsPrimaryAndAnnouncesCount`, `everyStorageEditInsideTransaction`.
- Verify: `LEO_TEST_FILTER=LeoMultiCursorControllerTests,LeoEditorSharedBufferTests,LeoProjectionSelectionTests`, then `--group engine-m2`, then Tart `--all`.

**8. Carets, gestures and keys.** `implement.hard`, effort high. After steps 4 and 7. **Tart 26.2 required.**
- Files:
  - `LeoCaretOverlay`: pooled `NSTextInsertionIndicator`s, viewport only, refreshed on edit, scroll and frame. `displayMode` follows key window plus first responder (spike gotcha 5).
  - The ⌥ handlers in the `mouseDown` chain: a drag of 3 pt or more is a column selection, otherwise toggle a caret.
  - `LeoTextKitCaretNavigator`.
  - Keys per open question 1:
    - ⌘D: editor-first in `LeoFindableTextView.performKeyEquivalent`, plus an Edit ▸ Find ▸ "Select Next Occurrence" item.
    - ⌃⇧↑/↓: in `keyDown` only.
- Fixture verbs: `cursor:<line>:<col>`, `column:<l1>:<c1>:<l2>:<c2>`, `nextOccurrence`, `addAbove`, `addBelow`, `collapse`.
- First failing tests:
  - `LeoCaretOverlayTests`:
    - `drawsOnlyCaretsInViewport`, `caretRectMatchesTextSegment`, `hidesWhenWindowResignsKey`.
  - `LeoMultiCursorGestureTests`:
    - `optionClickAddsAndRemoves`, `optionDragColumnOverShortLine`.
  - `LeoEditorKeysTests`:
    - `cmdDInEditorSelectsNext`, `cmdDWithTerminalFocusedSplits` (through `SurfaceView.performKeyEquivalent`), `cmdDWithFilesFocusedUnchanged`, `ctrlShiftUpAddsCaretAbove`, `ctrlShiftUpInTerminalReachesSurface`.
- Verify: `LEO_TEST_FILTER=LeoCaretOverlayTests,LeoMultiCursorGestureTests,LeoEditorKeysTests,LeoFindBarRoutingTests`, then Tart `--all`. Capture three carets against 02.

**9. Budgets and the perf suite.** `implement`, effort medium. After steps 5 and 8.
- `LeoEngineM2BudgetTests` (default suite, counts only):
  - `keystrokeRegeneratesBoundedParagraphsPerViewAfterFoldAll`, with 2 views on 1 MB (shared-buffer Gotcha 1);
  - `foldAllRefreshIsOneSpan`, `twoHundredCaretsKeystrokeIsOneStorageEdit`.
- `LeoEngineM2PerfTests` (`.enabled(if: LEO_PERF=1)`, release, 5 MB from step 0):
  - fold all and unfold all ≤ 100 ms each, top and mid-file;
  - 200 carets (⌘D ×200) + one character ≤ 50 ms keystroke-to-display;
  - longest run-loop pass during a 3 s scripted scroll, folded, ≤ 50 ms.
- If `run-unit-tests.sh` can't build Release, this step adds a configuration passthrough to it.
- Verify: `LEO_TEST_FILTER=LeoEngineM2BudgetTests` (default). The perf suite runs only at the gate, on an idle host.

**10. Docs.** `implement`, effort low, during the gate.
- Spec "Decisions made during build": inline folds, `HiddenRange.presentation`, the reveal policy, final bindings, Fold menu, Python folds, editor-tab-only multi-cursor.
- Acceptance 7 mapping.

## Parallelism

- **Wave 1, from main:** steps 0, 1, 3 and 6 in parallel (separate packages and files), then step 2 once 1 lands.
- **Wave 2:**
  - step 4 (after 1–3) and step 7 (after 6), in parallel;
  - conflict surface: `LeoEditorTextView`, where step 4 owns `+Mouse`/`+Projection` and step 7 owns `+MultiCursor` and the `setSelectedRanges` override;
  - whichever lands second rebases.
- **Wave 3:**
  - step 5 (after 4) and step 8 (after 4 and 7), in parallel;
  - both edit `MainMenu.xib` (different menus), so the second rebases.
- **Wave 4:** step 9, then the gate, with step 10 alongside.
- Tart `--all` runs queue through `heavy`, with at most 2 VMs.

## Integration gate (step 11)

The orchestrator runs it. Fix rounds go to `implement`, effort medium.

1. Check the load, then run:
   - full LeoKit and LeoSyntax `swift test`;
   - the LeoKit lint and the iOS check;
   - `heavy bash macos/scripts/leo-runtests.sh`;
   - `swiftlint` in `macos`;
   - `HEAVY_IDLE_MIN=0 heavy scripts/tart/leo-tests-262.sh --all`;
   - `LEO_PERF=1` step 3 and step 9 perf, on an idle host (a Ghast VM run or Evan's laptop). Dionysus numbers at load > 30 are advisory only.
2. Reviews:
   - `review.concurrency` (data integrity) over steps 2, 4 and 7: fold state across edits, batch edits and undo, external edits during folds and carets;
   - `review` over the rest, plus one cross-step review of the whole branch, since earlier gates found P0s only there.
   - Bar: fix P0/P1 and anything a real user hits. That means:
     - text lost or wrong after a multi-cursor edit, undo or redo;
     - an edit landing in hidden text;
     - a fold hiding the wrong lines after edits;
     - a 26.2 hang;
     - a dropped IME composition;
     - ⌘D splitting the terminal while the editor has focus (or not splitting while the terminal has focus);
     - a beachball on 5 MB.
   - Record the rest as accepted risks.
3. GUI through the fixture, on Dionysus and on a local file:
   - 02 state: inline pills on lines 12 and 27, chevrons, three carets on `id`, "3 cursors" in the status bar, in light and dark;
   - 5 MB fold-all mid-file;
   - two groups with different folds on one file;
   - an SFTP file.
   - Compare each with the mockup.
4. Acceptance 7: map every spike-table row (both columns) to a test, capture or manual check in the merge commit message and the spec. The gap-field row maps to Changes review's existing comment-box tests and manual check.
5. Manual checks for Evan (agents can't drive real typing), in the debug app on macOS 26, on a local file and a Dionysus file:
   - Kotoeri: at a fold header's end, after a fold, inside an unfolded body; then 3 carets → collapses to 1.
   - VoiceOver: a folded header reads "N lines folded"; "3 cursors"; the primary's line.
   - Real-event undo: type `abc` at 3 carets, then ⌘Z ×3.
   - ⌥-drag with a mouse.
   - Caret blink phase and carets hidden on resign key.
   - ⌘D in the editor versus the terminal.
   - ⌃⇧↑/↓ versus Mission Control settings.
   - Feel: 5 MB folded/unfolded, 200 carets on the laptop, typing in group B after fold-all in group A.

## Risks

- **R1. Inline pill fragment is not spike-proven.** Risks: drawing past the line's text (`renderingSurfaceBounds`), hit-testing the pill, IME at the header's end reflowing the pill, AX of the composite row. Step 4's tests cover each. Fallback: `.row` with a `··· N lines` label (decision 1).
- **R2. Shared-buffer Gotcha 1.** A content storage whose paragraph cache was filled (fold-all after unfold-all mid-file) costs 170–400 ms per keystroke at 5 MB, in every view. Mitigations: narrow refreshes, never walk paragraphs, step 9's count budget. If the feel check fails, escalate rather than tune blindly.
- **R3. 26.2 TextKit hangs.** Every step that touches TextKit runs Tart `--all` before it is accepted.
- **R4. Selection re-entrancy.** Three things set selections: multi-cursor mirroring, the fold snap/reveal in `setSelectedRanges`, and undo replays. The `isSyncing` guard and the replay check must compose. Steps 4 and 7 both test across the seam.
- **R5. ⌘D routing.** Ghostty re-syncs menu shortcuts from config. The tests go through `SurfaceView.performKeyEquivalent` and the window, not the handler (the navigation gate's lesson).
- **R6. Fold-range cost on 5 MB.** A whole-document query runs off main after each parse. Until it is ready, chevrons can lag a parse and Fold All waits.
- **R7. Accepted limits:** column selection uses logical lines under soft wrap; commands outside the spec's list collapse to the primary (decision 8).

## Open questions (for the orchestrator)

1. **Key bindings (DECISION).** *Recommend:*
   - ⌥-click to add or remove a caret, ⌥-drag for a column, Esc to collapse. These are the spec's, spike-proven and clash-free.
   - ⌃⇧↑/↓ adds a caret above or below. It is free in Ghostty and Leo. It is handled in the editor's `keyDown` only, with no menu key equivalent, so terminal TUIs still receive it.
   - **⌘D, editor-first:** claimed in `LeoFindableTextView.performKeyEquivalent` only while an editor tab owns first responder, the same mechanism as ⌘F/⌘G. Everywhere else ⌘D stays Ghostty's Split Right. The Edit ▸ Find ▸ "Select Next Occurrence" item shows ⌘D.
   - Folding: ⌥⌘[ Fold and ⌥⌘] Unfold. These are VS Code's keys and free in both. Fold All and Unfold All are menu only.
   - Rejected alternatives:
     - Xcode's ⌥⌘E is Leo's Focus Editor.
     - Xcode's ⌥⌘←/→ fold keys are Ghostty `goto_split`.
     - ⌃⇧-click would collide with ⌃-click's context menu.
2. **Inline fold (decision 1)** versus the spike-proven `.row` pill. *Recommend* inline, because it is what mockup 02 shows, with the named fallback.
3. **Python, YAML and Markdown folding.** The spec's bracket fallback gives Python nothing, because its blocks are indentation. *Recommend* a Leo-authored Python `folds.scm` (function, class, if/for/while/with/try blocks) in step 3. YAML and Markdown get only what brackets give, and real queries go on the backlog.
4. **Multi-cursor scope.** *Recommend* editor tabs only for M2. Diff editable sides and the merge result keep one caret and go on the backlog.
5. **Chevron density.** Mockup 02 shows expanded chevrons only on member-level lines. *Recommend* chevrons on every fold start, with expanded ones dimmed and folded ones in the accent colour (the spec says "fold chevrons from `foldRanges()`").

## Orchestrator decisions (2026-12-08)

All five open questions are decided as recommended:

1. Bindings:
   - ⌥-click, ⌥-drag and Esc.
   - ⌃⇧↑/↓, in the editor's `keyDown` only.
   - ⌘D is editor-first, through `LeoFindableTextView.performKeyEquivalent`. It stays Split Right everywhere else.
   - ⌥⌘[ Fold and ⌥⌘] Unfold. Fold All and Unfold All are menu only.
2. Folds are inline, as mockup 02 draws them. The `.row` pill is the named fallback, and switching to it needs the orchestrator's sign-off.
3. Python gets a Leo-authored `folds.scm`. YAML and Markdown get bracket folds only, and real queries go on the backlog.
4. Multi-cursor is for editor tabs only. Diff sides and the merge result keep one caret, and multi-cursor there goes on the backlog.
5. Chevrons go on every fold start. Expanded ones are dimmed and folded ones are accent-coloured.
