# Leo IDE: Engine M1 implementation plan

Spec: `docs/specs/2026-12-05-ide-editor-engine.md` (the "engine spec"; it wins any conflict), with `docs/specs/2026-12-05-ide-overview.md` for context. Mockups: `docs/mockups/2026-12-05-ide-editor/` 01a, 01b, 02. **Mac only**, per the engine spec's header. `LeoLineIndex` and `LeoLineDiff` are pure Swift in LeoKit; tree-sitter stays Mac-side.

**Out of M1:** folding, multi-cursor and `LeoTextProjection` (the M2 spikes on `spike/ide-projection` and `leo/spike-ide-multicursor-*`). M1 leaves seams for them: `LeoGutterRowSource` and `LeoGutterLane` (step 7), and a buffer whose content storage is never rewritten for display (step 10).

## Preconditions
- Step 1 (Foundations) is merged. M1 uses only these parts of it: `LeoGitWorkspace` (repo root, the current branch, and reading the `HEAD:<path>` blob), the `LeoCommandError` cases, and the test-only `Process` runner. Everything goes through the adapter in step 8, so a rename in step 1 changes one file.
- If step 1 already shipped `LeoLineDiff`, skip step 4 and use it. The overview spec's Order (item 4) says "line diff … from 1", while the engine spec puts it in M1. Check `Packages/LeoKit/Sources/LeoKit` before starting.

## Verify commands (from `macos/` unless noted)
- **Package tests** (no app host or test-host lock; run from the repo root): `swift test --package-path Packages/LeoSyntax --filter <Suite>`; the same for `Packages/LeoKit`.
- **App build:** run in the background: `heavy xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc -skipMacroValidation -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO`
- **App targeted tests:** `xcodebuild test-without-building -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DD -parallel-testing-enabled NO -only-testing:GhosttyTests/<Suite>`
- **If Xcode 27.x fails:** prefix the command with `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer`, which LEO.md also requires.
- **Integration gate only** (step 14): `heavy bash macos/scripts/leo-runtests.sh ide-m1`, in the background, then `swiftlint lint --strict`.
- **GUI:** launch the debug app with `LEO_OPEN_FILE=<abs path>` and capture with `peekaboo see --mode window --app studio.blackpaw.leo.macos.debug --bridge-socket "$HOME/Library/Application Support/Peekaboo/bridge.sock" --capture-engine cg`. Send keystrokes only to an `autopilot-scratch` agent, after a screenshot confirms focus (a blind Return once started a real agent). Inspect every image before posting it.
- **New files:** the project uses synchronized groups (`PBXFileSystemSynchronizedRootGroup`), so new `.swift` files under `macos/Sources` and `macos/Tests` need no pbxproj edit. Each step is one commit.

## Dependencies and the Xcode project

**Recommended route:** a new local package, `Packages/LeoSyntax`. It is macOS 13+ and uses Swift 5 language mode to match the app target, the way LeoKit's `Package.swift` does. It depends on:
- SwiftTreeSitter `0.10.0` (exact)
- Neon, pinned with `.revision("<sha on main>")`
- the 12 grammar packages, each pinned to an exact tag or revision

LeoSyntax holds `LeoSyntaxToken` (moved out of `LeoSyntaxHighlighter.swift`), `LeoSyntaxCaptureMap`, `LeoTreeSitterLanguages` and `LeoTreeSitterDocument`.

The Xcode project then gets three entries, copying LeoKit's:
- an `XCLocalSwiftPackageReference "../Packages/LeoSyntax"` next to `1E0C17A12EA0000000000003`
- an `XCSwiftPackageProductDependency` in the Ghostty target's `packageProductDependencies` (pbxproj line ~377)
- a `PBXBuildFile` "LeoSyntax in Frameworks"

Why this route:
- It needs no per-grammar pbxproj surgery.
- Grammar and capture tests run with `swift test`, without the slow app host.
- `Package.resolved` lives in one place.

The orchestrator should confirm it (Q2). The alternative is twelve remote `XCRemoteSwiftPackageReference` blocks, each copied from Sparkle's (pbxproj 1394–1412).

**After either route:**
- Commit the updated `Ghostty.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`.
- Confirm a Ghast CI run resolves packages; the release workflow uses the same netrc provider.
- Add `import LeoSyntax` to each file that needs it. Under MemberImportVisibility this is required per file, as with LeoKit.

**License check, run per package in step 1 and recorded in the commit body:**
1. `gh api repos/<owner>/<repo>/license -q .license.spdx_id` at the pinned ref, plus a direct read of the LICENSE file at that ref. Only MIT, BSD-2/3, Apache-2.0 or ISC is accepted. Anything else (GPL, or no license) stops the step and goes to the orchestrator.
2. At the pinned ref, the repo has a `Package.swift` and a committed `src/parser.c`, and any `scanner.c` is C (a C++ scanner needs a decision). It also has `queries/highlights.scm`, and `tags.scm` where one exists.
3. Transitive packages from `Package.resolved` (tree-sitter runtime, Rearrange, any Neon sub-packages) pass the same check.
4. Every package's notice goes in `ACKNOWLEDGEMENTS.md` at the repo root, and in LeoSyntax's resource bundle so it ships inside Leo.app. BSD-3 requires the notice to ship with binary distributions.

| Package | Expected license (verify) | Watch for |
|---|---|---|
| tree-sitter/swift-tree-sitter | BSD-3 | runtime ABI vs grammar ABI 14/15 |
| ChimeHQ/Neon (now redirects) | BSD-3 | no tag; pin a `main` sha |
| alex-pinkus/tree-sitter-swift | MIT | `parser.c` only on generated-files tags |
| tree-sitter/tree-sitter-{go,python,javascript,typescript,json,bash,c} | MIT | typescript ships two parsers (ts, tsx) |
| tree-sitter-grammars/tree-sitter-{yaml,toml,markdown,zig} | MIT | markdown is block + inline (injection) |

## Steps

**1. LeoSyntax package, pins, licenses.** `implement`, effort medium.
- Files: `Packages/LeoSyntax/{Package.swift, Sources/LeoSyntax/LeoTreeSitterLanguages.swift, Resources/ACKNOWLEDGEMENTS.md}`, the pbxproj (3 entries), `ACKNOWLEDGEMENTS.md`.
- Interface: `LeoTreeSitterLanguages.configuration(for: LeoSyntaxLanguage, fileExtension:) -> LanguageConfiguration?`. TSX is chosen by extension. Add `c` (`.c`, `.h`) to `LeoEditorLanguage`.
- Failing test first: `LeoTreeSitterLanguagesTests/everyV1GrammarLoadsWithItsHighlightsQuery`. It covers all 12 grammars: the parser is set and the query compiles.
- Verify: package test, then the app build (proves the app links and resolves).

**2. Capture map.** `implement`, effort low.
- Files: `LeoSyntax/LeoSyntaxCaptureMap.swift`; `LeoSyntaxToken` moves here and `LeoSyntaxHighlighter.swift` imports it.
- Failing test first: `LeoSyntaxCaptureMapTests/everyCaptureInEveryHighlightsQueryMapsOrIsDeliberatelyPlain`, per engine spec §Testing. A capture missing from the map fails, naming the grammar and capture.
- Verify: package test.

**3. `LeoLineIndex` (LeoKit).** `implement`, effort low.
- Line starts over UTF-16, with `line(at offset)`, `range(ofLine:)` and `applying(edit:)`. The gutter, status bar and change bars use it.
- Failing tests first: `LeoLineIndexTests`, covering an empty text, a trailing newline, CRLF, an edit spanning lines, and an edit at the end of the document.
- Verify: `swift test --package-path Packages/LeoKit --filter LeoLineIndex`.

**4. `LeoLineDiff` (LeoKit),** unless step 1 shipped it. `implement`, effort medium.
- Interface: Myers line diff to `[LeoLineChange]` (`added`, `modified`, `deleted(afterLine:)`), plus the token diff, per engine spec §Gutter.
- It needs an edit-distance cap that returns `.tooLarge` and is checked for cancellation, so 120k-line files can't stall.
- Failing tests first: `LeoLineDiffTests`. Cases are taken from engine spec §Testing, plus one for the cap.
- Verify: LeoKit filter.

**5. TextKit 2 migration.** `implement`, effort high.
- `LeoEditorTextView.make(contentStorage: NSTextContentStorage? = nil)` builds the stack explicitly: content storage, then `NSTextLayoutManager`, then `NSTextContainer`, then `init(frame:textContainer:)`. The later shared buffer needs this; `textLayoutManager` stays non-nil, as the spec requires.
- Add `assertTextKit2()`, a debug-build check called after load, edit, revert, reveal, highlight and find.
- The regex highlighter writes spans through `LeoHighlightSink`, as rendering attributes on the layout manager instead of `NSTextStorage` attributes. The font stays a plain storage attribute.
- `textStorage.delegate` is replaced by an edit observer that Neon (step 6) can share, because a storage has only one delegate.
- `reveal(line:)` calls `ensureLayout` for the target range before scrolling.
- Keep the own undo stack, `revertEdit`, `fillVisibleHeight` and the 2 MB regex limit.
- Failing tests first: `LeoEditorTextKit2Tests`:
  - `textLayoutManagerSurvivesLoadEditRevertRevealHighlight`
  - `highlightingNeverEntersUndo`: after load, `canUndo == false`; after one keystroke and one undo, the text is back
  - `revealFarLineInLargeTextLandsOnIt`: line 100k
- Existing suites stay green: `LeoEditorTextViewTests`, `LeoSyntaxHighlighter*Tests`, `LeoEditorContentHostTests`, `LeoChatFileViewerTests` (it also uses `make()`), `LeoEditorPaneMarkdownToggleTests`.
- Verify: app build, then those suites with `-only-testing`.

**6. Tree-sitter highlighting.** `implement`, effort high.
- `LeoTreeSitterDocument` (LeoSyntax) wraps Neon's `TreeSitterClient`, one per document. It exposes `highlights` and stubs `symbols()` / `enclosingSymbols(at:)`, which step 12 fills. `foldRanges()` is deferred to M2.
- `LeoEditorHighlighting` (app, `Editor/Syntax/`) picks the highlighter:
  - tree-sitter when a configuration exists and the file is ≤ 5 MB
  - the regex highlighter when the file is ≤ 2 MB
  - plain otherwise
- On a parse failure or Neon budget timeout it falls back to regex and logs once (engine spec §Error).
- Failing tests first (app host, with the view sized in a window so Neon's viewport is non-empty):
  - `LeoEditorHighlightingTests/swiftKeywordGetsKeywordColorAsRenderingAttribute`
  - `typingReHighlightsIncrementally`
  - `failingGrammarFallsBackToRegexAndLogsOnce` (injected language provider)
  - `overFiveMegabytesStaysPlain`
  - `storageCarriesNoColourAttributes`
- Verify: targeted tests.

**7. Gutter view.** `implement`, effort high.
- `LeoEditorGutterView` (`Editor/UI/`) is a sibling of the scroll view inside `LeoEditorContentHostView`. It follows the clip view's `boundsDidChange` and is not an `NSRulerView`.
- Seam for M2: `protocol LeoGutterRowSource { func rows(in: NSRect) -> [LeoGutterRow] }`. The M1 implementation enumerates the TextKit 2 layout fragments in the viewport and maps each fragment's offset to a line through `LeoLineIndex`. M2's projection source replaces it.
- Lanes are `[LeoGutterLane]`: line numbers and change bars. M2 adds folds.
- Failing tests first: `LeoEditorGutterTests`. They assert invariants, not pixel values:
  - each row's y equals its fragment's minY in gutter coordinates
  - a wrapped line is numbered once
  - the gutter widens from 99 lines to 100
  - rows follow a scroll
  - bar rects cover exactly the lines in the given `[LeoLineChange]`
- GUI capture: mockup 02's gutter (numbers only) in light and dark.

**8. Change bars data.** `implement`, effort medium.
- `protocol LeoHeadBlobSource { func head(for: LeoEditorFileID) async -> LeoHeadBlob }`, where `LeoHeadBlob` is `.text(String)`, `.untracked` or `.unavailable`.
- `LeoGitHeadBlobSource` adapts `LeoGitWorkspace`. The row's agent workspace is the only repo. Files outside it, and rows that aren't agents, get `.unavailable` (Q9).
- `LeoChangeBarsModel` keeps one entry per document. It is debounced 150 ms through an injected clock and diffs off the main actor. A newer edit cancels the older diff. The HEAD blob is cached per file and refetched on save, reload and window key. When offline, the bars freeze.
- Failing tests first: `LeoChangeBarsModelTests`, with a fake clock and a fake source:
  - untracked → all lines added
  - not a repo → no bars
  - an edit updates after the debounce
  - a stale diff is dropped
  - offline freezes
- Also `LeoChangeBarsGitIntegrationTests/barsMatchGitDiffHEAD`: a temp repo, step 1's test `Process` runner, and a comparison with `git diff -U0 HEAD` hunk ranges (engine spec, acceptance criterion 1).
- GUI capture: 01a change bars on a modified Swift file.

**9. `LeoFindBar`.** `implement`, effort high.
- Pure part (app): `LeoFindQuery` → `NSRegularExpression`, per engine spec §Find. `LeoFindMatcher` runs off the main actor on a string snapshot, can be cancelled, and caps at 10,000.
- In literal mode the replacement template is escaped. `$0`–`$9` work only with `.*` on.
- View: `LeoFindBar`, two rows per mockup 02, at the top of `LeoEditorContentHostView`. Matches are highlighted with rendering attributes.
- Routing: `LeoFindableTextView` gains a `findInterface` hook. `LeoEditorTextView` sets `usesFindBar = false` only when hosted with a `LeoFindBar`. `owner(of:)` also resolves the field editor inside `LeoFindBar`. The rendered Markdown view and the chat file viewer keep the system bar (Q10).
- Replace All runs last to first in one undo group.
- Failing tests first:
  - `LeoFindMatcherTests`: literal, regex, case, whole word, `$1`, literal `$`, invalid regex → error state, `10,000+`
  - `LeoFindBarRoutingTests`: ⌘F shows the bar and focuses its field; ⌘G from the field selects the next match; `findHide:` validation; `replaceAllIsOneUndo`
- `LeoAgentBrowserFindRoutingTests` stays green.
- Verify: targeted tests. GUI capture: mockup 02's find bar state.

**10. `LeoEditorDocumentStore` and the shared buffer.** `implement.hard`.
- `LeoEditorDocumentStore` has one instance per `LeoRowPane`, with `acquire(fileID) async throws -> LeoEditorDocument` and a reference-counted `release(_:)`.
- `LeoEditorBuffer` exists once per document and owns the `NSTextContentStorage` and the `UndoManager`.
- `LeoEditorPaneModel.performOpen`, `performClose` and `performRelease` go through the store. The unsaved-changes prompt and the close lock (`isCommittedToClose`) apply only when the last reference closes.
- `LeoEditorPaneViewController.show` attaches the view to the buffer with `textLayoutManager.replace(_:)` instead of `load`. A reload with a new `contentRevision` replaces the buffer once, and each view clamps its own caret.
- `LeoEditorTabs` takes the store. `LeoUnsavedEditorsGate` reads `store.dirtyDocuments`, so a document open in two tabs is listed once.
- Failing tests first:
  - `LeoEditorDocumentStoreTests`: the same fileID gives the same instance; closing one of two views neither closes nor prompts; the last close prompts when dirty
  - `LeoEditorSharedBufferTests`: typing in view A shows in view B; one undo serves both; a reload replaces the text once
- `LeoEditorTabsTests`, `LeoEditorPaneModelTests`, `LeoUnsavedEditorsGateTests`, `LeoEditorQuitReviewTests` and `LeoEditorWindowTeardownTests` stay green.
- Fallback if a shared content storage misbehaves under TextKit 2 (R3): each view keeps its own storage, synced through `document.edit`. Raise this with the orchestrator before switching.

**11. Editor groups.** `implement`, effort high.
- `LeoRowPane.groups`: `tabs` stays the primary group, plus an optional `secondary: LeoEditorTabs`. Both share the row's store.
- `openToSide(_:)` is triggered by ⌥-click in Files. Quick Open's ⌥↩ arrives in the navigation step and calls the same API. With two groups open it targets the other group.
- Closing a group's last tab removes the group.
- The strip container hosts two `LeoEditorTabsViewController`s in a split. That split must not use the legacy delegate sizing methods, and its holding priorities stay in the 250–260 band.
- ⌘W, tab commands and focus follow the group that has focus.
- Failing tests first: `LeoEditorGroupsTests`, covering creation, the shared document across groups, last-tab removal, the two-group maximum, and the gate counting each dirty document once.
- GUI capture: two groups showing the same file (engine spec, acceptance criterion 6).

**12. Status bar and jump bar.** `implement`, effort medium.
- `LeoEditorStatus` is a pure model in the app:
  - the branch, from `LeoGitWorkspace`
  - `This Mac`, `<machine> · SFTP` or `<machine> · offline`
  - `Ln, Col` from `LeoLineIndex`
  - indentation from `LeoIndentationGuess` (first 1,000 lines)
  - UTF-8, and line endings from `LeoLineEndings.detect` (LF, CRLF or Mixed)
  - the language
  - the cursor count, hidden at 1
- `LeoEditorStatusBar` sits at the bottom of the pane stack.
- Jump bar: `LeoEditorHeaderView` gains breadcrumb segments (relative to the workspace root, else the host path) and a symbol segment from `enclosingSymbols(at:)`, which comes from `tags.scm`.
- The outline popover lists `symbols()` by kind. Its row view is shared with the navigation spec's `LeoSymbolNavigator`. When the find bar is showing, the popover opens below it (mockup 02).
- Failing tests first: `LeoEditorStatusTests`, `LeoIndentationGuessTests`, `LeoLineEndingsTests`, `LeoJumpBarModelTests`, and `LeoTreeSitterDocumentSymbolsTests` in LeoSyntax (a Swift fixture: kinds, lines, and enclosing `[type, method]`). Update `LeoEditorHeaderViewTests`.
- GUI capture: mockup 02's status bar, jump bar and popover.

**13a. IDE layout model and toolbar.** `implement`, effort medium.
- `LeoIDELayout` (`.dock` or `.split`) and `LeoIDELayoutStore`: user-defaults key `leo.ide.layout`, default `.dock`, with the same pattern as `LeoPaneDockStore`.
- `LeoIDEPlacement.resolve(filesOpen:isAgentRow:layout:)` → `.classic`, `.dock` or `.split`. The result is `.classic` unless Files is open on an agent row (Q4).
- `LeoAgentPaneTab.Kind.agent` comes first while the placement is `.dock` or `.split`.
- A toolbar spec `.leoIDELayout` in `LeoToolbarToggleItems`, visible only while Files is on, sends `TerminalController.toggleLeoIDELayout(_:)`.
- Failing tests first: `LeoIDELayoutTests` (resolve table, persistence) and `LeoAgentPaneTabsTests` (Agent tab first and only in IDE placements).

**13b. Re-parenting the agent surface.** `implement.hard`, effort xhigh.
- On entering `.dock` or `.split`, the main area (`LeoDetailColumnController`'s top item) hosts the Files outline and editor groups, moved there with `LeoDockSlotViewController.host(_:)`.
- The **same** terminal column controller instance (`dropHost`, which wraps `detailHosting`, terminal or chat) moves into the drawer as the Agent body.
- `.split` flips the column's split to vertical, with the drawer on the right at full height. It collapses the sidebar and restores it on leaving `.split`, but only when the IDE collapsed it.
- Back to `.classic` restores today's tree exactly.
- Keep focus on the surface if it had focus. When collapsed, the drawer's tab strip shows the agent's activity line.
- Failing tests first: `LeoIDEReparentTests`, using a real window and a real surface, as in `GhosttyAttachContentHostFocusTests`:
  - `agentHostIsTheSameInstanceAcrossClassicDockSplitClassic`
  - `surfaceIsNeverDeallocatedOrRecreated`, via a weak ref and the surface's `ObjectIdentifier`
  - `focusedSurfaceStaysFirstResponder`
  - `sidebarRestoredOnlyIfIDECollapsedIt`
- GUI capture: 01a and 01b in light and dark. In the scratch agent, run `seq 1 500`, then toggle dock → split → dock and check the scrollback is intact (engine spec, acceptance criterion 5).

**14. Integration gate.** The orchestrator runs the review gate, then `implement` effort medium handles fixes.
- Full suite plus lint.
- GUI captures per engine spec §Testing:
  - 01a, 01b and 02 in light and dark
  - a 5 MB Swift file scrolled to the middle, with no visible hitch
  - Japanese IME mid-composition in the editor (a TextKit 2 regression check, not the spike)
  - VoiceOver reading the editor's lines
  - a file on Dionysus over SFTP
  - the conflict banner, then Reload, with `LeoSlowSaveFixture` / `LeoOpenFileFixture`
  - chat file viewer highlighting still working
- Check each acceptance criterion 1–6 against a capture or test.

## Risks
- **R1. TextKit 2 regressions:**
  - Any `layoutManager` access, including inside AppKit helpers, silently drops to TextKit 1. The step 5 assertion and the step 14 suite catch it.
  - Large files: TextKit 2 estimates the height of unlaid text, so the scroller jumps and far reveals land wrong without `ensureLayout`.
  - Find: the system `NSTextFinder` leaves the editor.
  - Undo: the `undoManager` override must return the buffer's manager in both groups.
  - Conflict reload: one replace on the shared storage, then each view clamps its own caret.
  - `LeoChatFileViewer` shares `make()`.
- **R2. Rendering attributes can't change fonts.** Bold Markdown headings (`isBold(.heading)`) become colour-only (Q6).
- **R3. One `NSTextContentStorage` with two `NSTextLayoutManager`s** is documented but lightly used. Step 10 tests it first and has a named fallback.
- **R4. Re-parenting the Ghostty surface:**
  - It passes through `viewDidMoveToWindow(nil)` (renderer pause, occlusion, lost first responder).
  - The pty gets resized at intermediate sizes, so the agent's TUI redraws.
  - SwiftUI must not rebuild the `NSViewRepresentable`; only the same `NSHostingController` is moved, never its root view.
  - Split controllers must not use the legacy delegate sizing methods (launch crash), must keep holding priorities at 250–260, and must not call `setPosition` before the view is in a window.
  - `LeoWindowSession` rebuilds `agentPane` when plugins change, so re-parent state lives in the column controller, not the drawer model.
- **R5. Dependencies:**
  - Neon is pinned to a `main` sha.
  - The tree-sitter runtime ABI must match each grammar's ABI.
  - tree-sitter-swift's generated sources.
  - Swift 6 Sendable warnings, since the app target uses Swift 5 mode.
  - Package resolution on the Ghast VMs.
- **R6. Performance:** Neon's viewport parse on 5 MB, Myers on 120k lines (capped in step 4), and find over 5 MB (off main, cancellable).

## Open questions
1. **Acceptance criterion 3 (Ruby):** `LeoEditorLanguage` has no Ruby case and no Ruby regex grammar. All 10 regex languages also get tree-sitter grammars, so after M1 the regex fallback runs only on a grammar failure. *Recommend* rewording the criterion to "a document whose grammar fails or is missing highlights with the regex highlighter", tested by injection in step 6, rather than adding a Ruby grammar. This changes an approved criterion, so Evan decides.
2. **Packaging:** use the local `Packages/LeoSyntax` instead of 12 remote references in the pbxproj (*recommended*, see Dependencies). The orchestrator confirms.
3. **Agent tab body:** it is the whole terminal column (terminal or chat, with the drop overlay), re-parented, not a `SurfaceView` pulled out of SwiftUI. *Recommended.*
4. **Non-agent rows** (shells, start screen) have no drawer, so they keep today's layout even with Files open. *Recommended.*
5. **Files' dock edge** (B-439, right or below) is moot while the IDE layout is on, so hide "Move Files to…" then. Browser keeps its edge.
6. **Markdown headings** become colour-only, not bold, under tree-sitter (R2).
7. **Long-line limit:** the engine spec §Error says 10,000 characters is "the existing `longLineLimit`", but the code has 4,096. *Recommend* keeping 4,096 and fixing the spec text.
8. **Change bars** cover only files inside the agent's repo. Files outside it and non-agent rows get none in M1.
9. **Navigator icons:** M1 ships only the Files mode. Changes, Search and Outline arrive with specs 3 and 4.

## Orchestrator decisions on the open questions (2026-12-05)

1. **Criterion 3:** reworded in the engine spec to "a document whose grammar is missing or fails highlights with the regex highlighter", tested by injection. Same intent; the Ruby example was wrong. No Ruby grammar.
2. **Packaging:** local `Packages/LeoSyntax` package. Confirmed.
3. **Agent tab body:** the whole terminal column controller, re-parented. Confirmed.
4. **Non-agent rows:** keep today's layout even with Files open. Confirmed.
5. **"Move Files to…":** hidden while the IDE layout is on. Confirmed.
6. **Markdown headings:** colour-only under tree-sitter is accepted for M1; note it in the PR.
7. **Long-line limit:** keep 4,096; the spec text is fixed.
8. **Change bars:** only files inside the agent's repo in M1. Confirmed.
9. **Navigator:** only Files in M1. Confirmed.
10. **Sequencing:** steps 1–7, 9, 10, 11, 13a and 13b don't need step 1 (exec layer). Steps 8 and 12 (branch, HEAD blob) wait until feat/ide-exec-layer is merged, then rebase onto it. M1 runs on branch `feat/ide-engine-m1`.
11. **Highlights are display attributes, not rendering attributes** (2026-12-05, supersedes "rendering attributes" in steps 5 and 9 and the R2 note). `NSTextView` does not repaint fragments that are already laid out when `NSTextLayoutManager` rendering attributes change (Apple DTS reproduced it, developer.apple.com/forums/thread/817471; Neon issue #20). Measured here: colour showed 5–7 s after open in 2 of 3 opens and never in the third.
    - Syntax colours live in a span model (sorted, non-overlapping, shifted by edits). The `NSTextContentStorageDelegate` implements `textContentStorage(_:textParagraphWith:)` and returns an `NSTextParagraph` with `.foregroundColor` applied: storage stays clean and the paragraph keeps the source's length.
    - After a pass, the changed range is regenerated with `contentStorage.processEditing(for:edited: .editedAttributes, range:…)` (what the projection spike needed); `invalidateLayout(for:)` only if that proves not enough. The `displayIfNeeded` workaround is deleted.
    - One delegate composes paragraph decorators in order. M1 has one (syntax); the M2 projection adapter (engine spec line 57) becomes a second decorator. M1 does not build projection.
    - Find match highlights stay per view and are not attributes at all: an overlay drawn by the text view from `textLayoutManager.enumerateTextSegments`, viewport only.
    - Markdown headings stay colour-only (decision 6).
    - Amendment (live app): `processEditing` alone did not make the layout manager re-vend in the running app (the tests saw it; the window never did), so the refresh also calls `invalidateLayout(for:)` on every layout manager of the content storage.
12. **The buffer owns the shared highlighting state; views never set the delegate** (2026-12-05, a prerequisite of step 10). `LeoEditorTextView.configure()` sets `textContentStorage?.delegate` per view. With one content storage under two views (step 10), the second view overwrites the first's delegate, which is weak, and closing B leaves A with no colour.
    - `LeoEditorBuffer` owns, for the life of the content storage: the `NSTextContentStorageDelegate` (the paragraph decorator composition), the syntax decorator and its span model, the highlighting driver, and the edit observer. A view attaches a layout manager and reads; it never assigns the delegate or starts a highlighter.
    - Step 10 builds this and starts from a failing test: two views on one buffer, close one, the other keeps its colour and keeps highlighting new edits.
    - Per-view projection (folds, diff gaps) differs between views of one buffer; whether it is a second decorator per view or a buffer-level one is an open orchestrator item, not part of M1.
13. **Shared buffer = one `NSTextStorage`, a content storage per view** (2026-12-05, from the shared-buffer spike, `docs/plans/2026-12-05-ide-spike-shared-buffer.md` design (b); supersedes decision 12's delegate ownership and step 10's `textLayoutManager.replace(_:)`).
    - `LeoEditorBuffer` owns one `NSTextStorage`, and with it: the `UndoManager`, the shared colour span model and highlighting, the line index, the dirty state, and a `hasMarkedText` gate.
    - Each view gets its own `NSTextContentStorage`, paragraph-decorations delegate and `NSTextLayoutManager` from `buffer.makeViewStack()`.
    - A strongly held fan-out `NSTextStorageObserving`, owned by the buffer, is the storage's only observer and forwards every edit to each registered content storage, after updating the line index and spans (spike Gotcha 5). `makeViewStack` re-claims the observer slot after every attach (Gotcha 2).
    - `LeoEditorViewStack.close()` unregisters, because a content storage outlives its text view (Gotcha 4).
    - Per-view projection (folds, gaps) is M2. The per-view delegate is where it will go; M1 does not build projection.
    - External edits (load/reload) wait while `hasMarkedText` is set, and apply when composition ends (Gotcha 6).
    - Performance guard (Gotcha 1): never walk a view's paragraphs (use the buffer's line index), keep refresh ranges narrow, and a deterministic test asserts the paragraphs a keystroke regenerates per view stay bounded with two views on a 1 MB buffer (counts, not times).
