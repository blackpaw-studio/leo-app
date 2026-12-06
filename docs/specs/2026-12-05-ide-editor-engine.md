# Leo IDE — Editor Engine

Date: 2026-12-05 · Status: approved by Evan 2026-12-05 · Platform call: **Mac only** (AppKit text system). `LeoTextProjection`, `LeoLineDiff` and the multi-cursor edit model are pure Swift in LeoKit; tree-sitter stays in the app for now. Part of [`2026-12-05-ide-overview.md`](2026-12-05-ide-overview.md).

## Goal

Turn `LeoEditorTextView` into a code editor good enough for everyday work: tree-sitter highlighting, a real gutter, folding, multi-cursor, regex find/replace, and an IDE layout that keeps the agent in view. The same engine renders the diff and merge views in specs 3 and 5.

## Scope

- TextKit 2 migration of `LeoEditorTextView`.
- Tree-sitter highlighting (SwiftTreeSitter + Neon), with the regex highlighter as the fallback.
- Gutter: line numbers, git change bars, fold chevrons.
- `LeoTextProjection`: one display-only mechanism for folds, collapsed unchanged regions, alignment spacers, and gaps that host overlay views (hunk headers, comment boxes, conflict headers).
- Folding (M2, after its spike) and multi-cursor (M2, after its spike).
- A new find/replace bar: regex, match case, whole word, capture groups in replace.
- Status bar, jump bar (breadcrumbs plus symbols), and agent-change annotations.
- IDE layout 1a/1b, and two editor groups (Open to the Side).

## Non-goals

LSP, completion, minimap, soft-wrap settings UI (wrapping stays on), themes beyond the current `LeoSyntaxTheme` light/dark pair, vim mode, and editing files over 5 MB (they stay read-only, per `LeoEditorContentPolicy`).

## UX

- **01a-layout-dock.** Layout 1a. The navigator (Files · Changes · Search · Outline icons; the Changes icon carries a file-count badge) sits beside the editor column, with the tab bar, jump bar, code, and the status bar (branch, `<machine> · SFTP` or `This Mac`, cursor count when above 1, `Ln, Col`, indentation, encoding, line endings, language). The bottom dock holds **Agent · Terminal · Status**. Agent is the agent's own terminal surface, moved out of the main area; Terminal and Status are today's drawer tabs. The dock collapses to its tab strip, which shows the agent's activity line on the right ("Running tests…").
- **01b-layout-split.** Layout 1b: navigator and editor on the left, and the same Agent · Terminal · Status pane on the right at full height, with the agents sidebar collapsed. Switching between 1a and 1b uses the layout button in the toolbar's pane group (beside Files and Browser). The choice is global, like `LeoPaneDockLayout`, and persists in user defaults.
- **02-editor-detail.** Fold chevrons in the gutter; a folded block shows a `··· N lines` pill, and clicking it unfolds. Three cursors on `id`, and the status bar shows "3 cursors". The find bar has a query field with `.*` / `Aa` / `W` toggles, a match count ("2 of 3"), previous and next, and Done; a second row holds the replace field (with `$1` capture references), Replace, Replace All, and a disclosure for options. The jump bar's last segment opens the symbol outline popover, listing the file's symbols by kind with line numbers. The popover opens below the find bar when the find bar is showing, and never covers it.
- **Change bars** (01a, 02): blue = modified, green = added, red wedge = deleted lines, all against `HEAD`, updating as you type.
- **Agent-change annotation** (01a, line 35): `✦ <agent> · 2m ago` at the end of the caret line when that line came from a live reload in this session (spec 5). It disappears once you edit the line.

## Architecture

### Text system

- `LeoEditorTextView` is created with `NSTextView(usingTextLayoutManager: true)`. Nothing may touch `layoutManager`, because that silently drops the view to TextKit 1. A debug assertion and a unit test check that `textLayoutManager != nil` after load, edit, find and fold.
- Highlighting moves from the `NSTextStorageDelegate` pass to Neon's `TextViewHighlighter` / `TreeSitterClient` (pinned to a commit on `main`; Neon has no recent tag). Tokens map to `LeoSyntaxTheme` colors through a `LeoSyntaxCaptureMap` (capture name → `LeoSyntaxToken`). Highlights are rendering attributes on the `NSTextLayoutManager`, not storage attributes, so they never enter undo.
- **Grammars, v1:** Swift, Go, Python, JavaScript, TypeScript/TSX, JSON, YAML, TOML, Markdown, Bash, Zig, C. Each is an SPM package with an MIT or similar license, checked when added and listed in `ACKNOWLEDGEMENTS`. Every other `LeoEditorLanguage` keeps `LeoSyntaxHighlighter`. The existing regex grammars stay in the tree as the fallback until a tree-sitter grammar replaces each one.
- `LeoTreeSitterDocument` (app) owns one parse tree per open document, updated incrementally from `NSTextStorage` edits. It exposes `highlights`, `foldRanges()` (from each grammar's `folds.scm`, else from bracket nodes), `symbols()` (from `tags.scm`; used by spec 4) and `enclosingSymbols(at:)` (jump bar).

### Display projection (LeoKit `LeoTextProjection`)

A pure model that maps storage lines to display rows:

```swift
public struct LeoTextProjection: Equatable, Sendable {
    public enum Element: Equatable, Sendable {
        case hidden(lines: Range<Int>, placeholder: String)   // fold or collapsed region: one row showing the placeholder
        case gap(beforeLine: Int, height: CGFloat, id: String) // empty space an overlay view fills
    }
    public func displayRow(forLine: Int) -> Int
    public func line(forDisplayRow: Int) -> Int?
    public func applying(_ edit: LeoTextEdit) -> Self        // keeps elements anchored across edits
}
```

The app adapter (`LeoProjectionLayoutDelegate`) applies it in TextKit 2 through the `NSTextContentStorageDelegate` (display paragraphs for hidden ranges) and custom `NSTextLayoutFragment`s (gap height). Overlay views sit in a `LeoGapOverlayView` aligned to fragment frames. The storage is never changed, so undo, find, save and VoiceOver's text all see the real file. **Which TextKit 2 hook is used is decided by the projection spike.**

### Gutter

`LeoEditorGutterView`: a sibling view of the scroll view, synced to its clip view's bounds. It is not an `NSRulerView`, which forces TextKit 1 behaviour. It draws line numbers per display row (hidden lines have no number), change bars from `LeoLineDiff`, and fold chevrons from `foldRanges()`. Width fits the digit count of the largest line number.

- `LeoLineDiff` (LeoKit): Myers line diff returning `[LeoLineChange]` (`added`, `modified`, `deleted(afterLine:)`), plus a token-level intra-line diff that specs 3 and 5 use. Change bars diff the buffer against the `HEAD` blob (`git show HEAD:<path>` through `LeoGitWorkspace`, cached per file and refetched when Changes refreshes). The diff runs off the main actor, debounced 150 ms after an edit.

### Multi-cursor (LeoKit `LeoMultiSelection` + app controller)

- `LeoMultiSelection`: ordered, non-overlapping ranges with one primary. Its pure functions apply an edit command (insert text, delete backward/forward, move by character/word/line, select next occurrence) to every range, producing one `LeoTextEdit` batch applied last-to-first.
- `LeoMultiCursorController` (app) intercepts `insertText`, `deleteBackward:`/`deleteForward:`, `insertNewline:` and the movement selectors while more than one range is active. It applies the batch inside one undo group and keeps `selectedRanges` in sync so AppKit draws each caret. Marked text (IME composition) is allowed only with a single cursor: starting a composition with several cursors collapses to the primary first.
- Gestures: ⌥-click adds a cursor; ⌥-drag makes a column selection; ⌘D adds the next occurrence of the selection; ⌃⇧↑/↓ adds a cursor on the line above or below; Esc collapses to the primary.

### Find and replace

`LeoFindBar` replaces the system find bar (`usesFindBar = false`). Matching uses `NSRegularExpression` (literal mode when `.*` is off, `caseInsensitive` unless Aa, a `\b…\b` wrap for W). Replace supports `$0`–`$9`. Replace All is one undo group. Matches highlight through rendering attributes. The count updates as you type, capped at 10,000 ("10,000+"). Edit ▸ Find menu routing keeps `LeoFindableTextView`'s selectors, now sent to `LeoFindBar`.

### Tabs, groups and documents

- New `LeoEditorDocumentStore` per row: one `LeoEditorDocument` per `LeoEditorFileID`, reference-counted by its views (editor tabs, diff sides, merge). `LeoEditorTabs` asks the store for documents instead of opening them itself, and `LeoUnsavedEditorsGate` reads dirty documents from the store.
- **Editor groups:** at most two per row, side by side. Open to the Side (⌥↩ in Quick Open, ⌥-click in Files) opens the file in the second group, creating it if needed. Closing a group's last tab removes the group.

### Layout

- `LeoDetailColumnController` gains `LeoIDELayout` (`.dock` = 1a, `.split` = 1b), shown whenever the row's Files pane is open. In both, the main area hosts the navigator and editor groups, and the agent's terminal surface moves into the drawer as its first tab, **Agent**, ahead of Terminal and Status.
  - In `.dock`, the drawer sits below the editor and can collapse to its tab strip.
  - In `.split`, the drawer sits on the right edge at full height, beside the editor. The agents sidebar collapses on entering `.split` and is restored on leaving it.
- When Files is closed, the row looks exactly as it does today.
- The agent surface is re-parented without being recreated, so the terminal session and scrollback survive switching.

### Units changed

`LeoEditorTextView` (TextKit 2, projection, multi-cursor, gutter host), `LeoFindableTextView` (routes to `LeoFindBar`), `LeoSyntaxHighlighter` (fallback only), `LeoEditorTabs` + `LeoEditorPaneModel` (document store), `LeoRowPanes` (store per row), `LeoDetailColumnController` + `LeoPaneDockController` (IDE layout), `LeoToolbarToggleItems` (layout button), `LeoEditorHeaderView` (jump bar). New: `LeoTreeSitterDocument`, `LeoSyntaxCaptureMap`, `LeoEditorGutterView`, `LeoProjectionLayoutDelegate`, `LeoGapOverlayView`, `LeoMultiCursorController`, `LeoFindBar`, `LeoEditorStatusBar`, `LeoEditorDocumentStore`.

## Spike gates (must pass before M2 production work)

Each spike is a throwaway branch with a scratch window and a written result in `docs/plans/`. It passes only if every check holds on macOS 26, in the debug app, on a local file and on a Dionysus file:

| Check | Projection/folding spike | Multi-cursor spike |
|---|---|---|
| IME | Japanese Kotoeri composition inside and next to a folded region commits correct text; the candidate window sits at the caret | composition with one cursor is unchanged; starting one with 3 cursors collapses to 1 first, with no lost text |
| VoiceOver | reading lines skips hidden text and announces the placeholder ("12 lines folded"); the text VoiceOver reads for a gap is empty | VoiceOver announces the primary cursor's line and "3 cursors" |
| Undo | fold and unfold never enter undo; undoing an edit inside a just-unfolded region restores exact text | one ⌘Z undoes a multi-cursor keystroke across all cursors; redo re-applies it |
| 5 MB file | 5 MB Swift file (~120k lines): fold all at depth 1 and unfold all each ≤ 100 ms; scrolling has no visible hitch (Instruments: no main-thread stall > 50 ms) | 200 cursors (⌘D repeated) typing a character: keystroke-to-display ≤ 50 ms |
| Also | gaps of 120 pt host a live `NSTextField` that takes focus and typing | ⌘D, ⌥-drag column, Esc, and ⇧-arrow extension all behave as in Xcode |

If a spike fails, its feature is cut from M2 and the failure goes back to Evan with the alternative (for folding: storage-level fold with an undo-transparent replace). The diff and merge views in specs 3 and 5 depend on the projection spike. If it fails, those specs fall back to a stacked layout with one text view per hunk, and that change needs Evan's approval.

**Spike results (2026-12-05):** both spikes passed every automated check in a standalone harness on macOS 27 ([projection](../plans/2026-12-05-ide-spike-projection.md): hook A, content-storage `shouldEnumerate` + custom pill fragment + `paragraphSpacingBefore` gaps; [multi-cursor](../plans/2026-12-05-ide-spike-multicursor.md): model-owned carets drawn with `NSTextInsertionIndicator`). The checks that need a person (Kotoeri, VoiceOver speech, real keyboard/trackpad) and the macOS 26 debug-app run on a local and a Dionysus file move to the production acceptance of M2 and of Changes review, instead of being run on the throwaway harnesses. The diff and merge views proceed on hook A.

## Error and edge cases

- **Huge files:** over 5 MB, read-only and plain (no tree-sitter, no change bars). Lines over 4,096 characters stay plain (the existing `longLineLimit`).
- **Binary / non-UTF-8:** unchanged from today (preview or unavailable view). The engine never opens them.
- **Non-git folder, or HEAD blob unavailable** (untracked, unborn HEAD): no change bars. An untracked file shows every line as added.
- **Remote disconnect:** editing continues (spec 5). Change bars freeze at their last state, and the status bar shows `<machine> · offline`.
- **Grammar parse failure or timeout** (Neon's budget): fall back to the regex highlighter for that document and log once.
- **File deleted under you:** spec 5's banner. Change bars hide.

## Testing

- **TDD (LeoKit):** `LeoTextProjection` (row mapping, anchoring across inserts and deletes before, inside and after hidden ranges), `LeoLineDiff` (empty files, all-added, all-deleted, trailing-newline changes, CRLF), `LeoMultiSelection` (overlapping results merge, last-to-first application, moves at line ends, column selection over short lines).
- **App unit tests:** `LeoSyntaxCaptureMap` coverage per grammar (each capture in a grammar's `highlights.scm` maps to a token or is deliberately plain); the TextKit 2 assertion; find-bar matching options and `$n` replacement; document-store sharing (two views, one buffer, dirty state seen by the gate).
- **GUI captures** (real app, Peekaboo), compared to the mockups: 01a, 01b and 02 states, in light and dark; a 5 MB file scrolled to the middle; Japanese IME mid-composition; VoiceOver cursor on a folded line.

## Acceptance criteria

1. Opening a Swift file shows tree-sitter highlighting, line numbers, and change bars that match `git diff HEAD` for that file. Typing updates the bars within 300 ms.
2. `textLayoutManager` is non-nil for every editor in every test path.
3. A document whose tree-sitter grammar is missing or fails still highlights with the regex highlighter (tested by injecting a failing grammar; Leo has no regex-only language today).
4. Find with `.*` and `$1` replacement matches mockup 02's behaviour; Replace All is one undo.
5. Layout 1a puts the agent terminal in the dock as **Agent**; the toggle switches to 1b and back without restarting the terminal session.
6. Open to the Side shows two groups; a file open in both shares one buffer.
7. M2 only: folding and multi-cursor pass every check in the spike table on the production code, not just the spike.

## Open questions

None for Evan. The spikes decide the TextKit 2 hook for the projection.
