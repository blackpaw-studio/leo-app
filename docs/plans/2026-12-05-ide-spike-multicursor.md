# Spike: multi-cursor on a stock TextKit 2 NSTextView

Date: 2026-12-05 · Branch: `spike/ide-multicursor` (not pushed) · Spec: [`2026-12-05-ide-editor-engine.md`](../specs/2026-12-05-ide-editor-engine.md), "Multi-cursor" and the "Spike gates" multi-cursor column.
Harness: `spikes/multicursor/` (SwiftPM, its own window, not the Leo debug app). Host: Dionysus, macOS 27.0 (26A428), Xcode 27.2, Swift 6.4.2. Load average during runs was 35–97.

## Answer

**Yes, with one structural condition.** A stock `NSTextView(usingTextLayoutManager: true)` can do real multi-cursor editing, but AppKit will not hold or draw more than one caret. So the model (`MultiSelection`) has to be the source of truth, AppKit's `selectedRanges` becomes a partial mirror of it, and **we draw the secondary carets ourselves** using the system `NSTextInsertionIndicator` view (macOS 14+). Every other piece (edits, undo, movement, IME, accessibility) goes through public NSTextView/TextKit 2 API. `textLayoutManager` stays non-nil throughout, and the harness never touches `layoutManager`.

What stock AppKit does (probed, `evidence/selftest-report-*.txt`):

| Probe | Result |
|---|---|
| `setSelectedRanges` with 3 zero-length ranges | reads back `[{0,0}]`: AppKit keeps a zero-length range only when it sorts **first** and drops the rest. `[(0,0),(6,0),(12,2)]` → `[{0,0},{12,2}]`. |
| `textLayoutManager.textSelections = [3 carets]` | TK2 keeps 3, but `selectedRanges` reports 1 and only **one** `NSTextInsertionIndicator` exists |
| stock `insertText` with 3 non-empty ranges | replaces **only the first** range |
| stock `moveRight:` / `deleteForward:` with 3 TK2 selections | collapses to one selection, edits once |

## Verdict per gate check

| Check (spec spike table) | Verdict | Evidence |
|---|---|---|
| Undo: one ⌘Z undoes a multi-cursor keystroke across all cursors; redo re-applies | **PASS** | 3 carets and 200 selections: ⌘Z restores the text **and** every caret; ⌘⇧Z re-applies both. Consecutive keystrokes are separate undo steps. |
| 200 cursors (⌘D ×200) typing a character: keystroke-to-display ≤ 50 ms | **PARTIAL** | Main-thread CPU per keystroke is 9–28 ms (max) in every run. Wall-clock: median 13.5 ms / max 19.5 ms at load 49 (**pass**), but median 28–40 ms / max 83–96 ms at load 85–97 (fail). The single-caret baseline also spikes to 28 ms at that load. Needs one run on an idle Mac (manual check 1). |
| ⌘D adds next occurrence | **PASS** | Empty caret → selects the word; then adds matches after the newest one, wrapping and skipping ones already selected; the newest becomes primary; typing replaces all. |
| ⌥-click adds a cursor | **PASS** | Adds a caret; ⌥-clicking an existing caret removes it (the last one is never removed). A plain click resets to one caret through the AppKit→model path. |
| ⌥-drag column selection | **PASS** | 3 lines, columns 3→6 with a short middle line → `[3,3] [11,0] [15,3]`. The short line gets a caret at its end. |
| Esc collapses to the primary | **PASS** | Esc arrives through `doCommand(by:)` (handled as `cancelOperation:` or `complete:`) and collapses to the primary, not the first caret. |
| ⇧-arrow extension | **PASS** | ⇧→×2 gives three 2-char selections, all highlighted by AppKit; ⇧← shrinks from the head; → collapses to the right edge; ↓ moves each caret one visual line (the last one clamps to the document end). |
| IME: one cursor unchanged | **PASS (programmatic)** | `setMarkedText` "に"→"にほ" then commit "日本" behaves as stock. |
| IME: starting a composition with 3 cursors collapses to 1, no lost text | **PASS (programmatic)** / real Kotoeri: manual | `setMarkedText` with 3 carets collapses to the primary first; marked text appears only there; commit lands only there; no other text changes. |
| VoiceOver announces the primary caret's line and "3 cursors" | **PARTIAL** | Through both `NSAccessibility` and the AX client API (`AXUIElement` on our own pid): `AXInsertionPointLineNumber` and `AXSelectedTextRange` report the **primary**. A count change posts `announcementRequested` "N cursors". Actual speech needs a manual check. |
| AppKit draws every caret | **FAIL for stock / PASS with overlay** | Stock draws one. The overlay draws the rest in the system caret style (`evidence/demo-4-cursors.png`: 3 overlay carets plus a selection). |

Not covered, as gate rules require: the gate says "macOS 26, in the debug app, on a local file and a Dionysus file". The spike ran on macOS 27.0 in a standalone harness with in-memory text. The remote-file axis doesn't touch the text view; the spec already re-runs the gate on production code (acceptance criterion 7).

## Interception design (what goes where, and why)

| Point | Role | Why here |
|---|---|---|
| `var multi: MultiSelection` (model) | Source of truth | AppKit can't represent more than one caret (see probe). |
| `setMulti(_:)` → `super.setSelectedRanges(…)` | Model → AppKit mirror: all **non-empty** ranges, or `[primary]` when every caret is empty | AppKit then highlights every selection and draws the primary caret itself in the common all-carets case. |
| `setSelectedRanges(_:affinity:stillSelecting:)` override | AppKit → model (click, Select All, find, single-caret typing), skipped while `isSyncing` | This is the funnel AppKit uses for selection changes, including mouse clicks under TK2 (verified). |
| `insertText(_:replacementRange:)` | Multi + no marked text + `NSNotFound` → one batch. A real `replacementRange` (press-and-hold accents) or marked text → collapse, then `super` | Typed characters arrive here from the input context. |
| `setMarkedText(_:selectedRange:replacementRange:)` | Multi → collapse to the primary, then `super` | The input method calls this first when a composition starts, so collapsing here means nothing is lost. |
| `doCommand(by:)` | Selector tables: edits (`deleteBackward:`, `deleteForward:`, `insertNewline:`, `insertTab:`, …), 30 movement selectors (plain and `AndModifySelection`), `cancelOperation:`/`complete:` → collapse. Anything else → collapse, then `super` | Every key-bound command comes through this one funnel. |
| `deleteBackward(_:)`, `deleteForward(_:)`, `cancelOperation(_:)` overrides | The same handling for menu items and direct calls | These calls bypass `doCommand(by:)`. |
| `mouseDown(with:)` with ⌥ | Local tracking loop: a drag of 3 pt or more → column selection, otherwise toggle a caret | Stock TK2 ⌥-drag gives no usable column model. |
| Menu item "Select Next Occurrence" ⌘D → `selectNextOccurrence(_:)` | Action on the first responder | Standard menu routing. |
| `CaretOverlay` | Pooled `NSTextInsertionIndicator` subviews for empty carets that AppKit doesn't draw, **only inside the visible character range**; refreshed on edit, scroll (clip view bounds notification) and frame change | Asking TK2 for an off-screen caret rect forces layout there; see measurements. |
| `TextKitNavigator` (`CaretNavigator`) | Moves each caret with `textLayoutManager.textSelectionNavigation.destinationSelection(for:direction:destination:extending:confined:)` | Word, visual-line and wrap rules then match AppKit exactly; the pure model stays layout-free. |
| `accessibilitySelectedTextRange/Ranges`, `accessibilityInsertionPointLineNumber` overrides + `announcementRequested` | Report the primary; announce the count | NSTextView would otherwise report AppKit's first range. |

### Key snippets

Apply a batch as one undo step that restores carets in both directions:

```swift
breakUndoCoalescing()
let ownsTopLevel = undo.groupingLevel == 0 && undo.groupsByEvent   // gotcha 2
if ownsTopLevel { undo.groupsByEvent = false }
defer { if ownsTopLevel { undo.groupsByEvent = true } }
undo.beginUndoGrouping()
registerSelectionStep(apply: before, next: nil)          // runs last on undo
isSyncing = true
if shouldChangeText(inRanges: ascendingRanges, replacementStrings: strings) {
    storage.beginEditing()
    batch.edits.forEach { storage.replaceCharacters(in: $0.range, with: …) }  // last-to-first
    storage.endEditing()
    didChangeText()
}
isSyncing = false
registerSelectionStep(apply: nil, next: batch.selectionAfter)  // runs last on redo
undo.setActionName("Typing")                                  // inside the group (gotcha 3)
undo.endUndoGrouping()
setMulti(batch.selectionAfter)

// Each step applies its selection and registers its mirror image, so the
// selection is set after NSTextView's own text undo/redo, which resets it to one range.
func registerSelectionStep(apply: MultiSelection?, next: MultiSelection?) {
    undoManager?.registerUndo(withTarget: self) { v in
        if let apply { v.setMulti(apply) }
        v.registerSelectionStep(apply: next, next: apply)
    }
}
```

Mirror the model into AppKit:

```swift
let nonEmpty = selection.carets.filter { !$0.isEmpty }.map(\.range)
super.setSelectedRanges((nonEmpty.isEmpty ? [selection.primary.range] : nonEmpty).map(NSValue.init),
                        affinity: .downstream, stillSelecting: false)
```

Caret rect for the overlay (in visible range only):

```swift
tlm.enumerateTextSegments(in: NSTextRange(location: loc), type: .standard, options: [.rangeNotRequired]) { _, r, _, _ in
    found = r; return false
}   // → NSRect(x: r.minX + origin.x, y: r.minY + origin.y, width: 0, height: r.height)
```

## Measurements (release build, in-process synthesized `NSEvent`s, wall time = event → `displayIfNeeded` + `CATransaction.flush`)

| Measurement | Load ≈ 49 | Load ≈ 85–97 |
|---|---|---|
| 200 empty carets, typing `x` (20 keystrokes): wall median / max | **13.5 / 19.5 ms** | 27.7–40.1 / 83–96 ms |
| same: main-thread CPU median / max | 8.9 / 12.8 ms | 17–19 / 23–28 ms |
| first keystroke replacing 200 selections | 14.2 ms | 74–108 ms |
| our code per keystroke (model + undo + storage + mirror + overlay) | ≈ 3–6 ms | 3–10 ms |
| single-caret keystroke baseline: median / max | 1.9 / 16 ms | 3–7 / 11–28 ms |
| ⌘D action at 200 selections (direct) | 5–7 ms | — |
| model `addingNextOccurrence` / `setSelectedRanges` with 200 ranges | 0.06 ms / 1.6–3 ms | — |
| overlay refresh, 199 carets, **all** positioned (before the viewport limit) | 16–100 ms | — |
| overlay refresh, viewport-limited | 0.8–2 ms | 1.5–9 ms |

⌘D sent as a key event waited 100–330 ms with only 3–6 ms CPU. This is menu key-equivalent dispatch on this host, not our code: stock ⌘C through `mainMenu.performKeyEquivalent` took 106 ms in the same session, and ⌘A took 9 ms in another. The perf loop sends the first 5 ⌘D presses as key events and calls the action directly for the rest.

## Gotchas

1. **AppKit drops every zero-length selected range after the first** and draws one caret, even when TK2's `textSelections` holds several. Don't try to carry carets in `selectedRanges` or `textSelections`.
2. **Undo groups merged across keystrokes.** A `beginUndoGrouping()` at level 0 with `groupsByEvent` also opened the automatic event group, and that group never closed between our synthesized events. Two keystrokes then undid together. Owning the top-level group (toggling `groupsByEvent` off for the duration) fixed it. Whether the real HID event loop shows the same thing isn't verified (manual check 2); the fix is harmless either way.
3. **`setActionName` after `endUndoGrouping()` throws** `NSInternalInconsistencyException`. During key handling AppKit logs "Exception detected while handling key input" and **swallows** it, so a broken undo looks like slowness (symbolicating the stack costs ~300 ms) instead of a crash.
4. **Off-screen caret rects force TK2 layout**: 16–100 ms for 199 carets. Position only carets in the visible range and refresh on scroll.
5. **Overlay carets don't hide when the window resigns key** (visible in the screenshot: the window is inactive and its carets still show). Production must tie the indicators' `displayMode` to key-window + first-responder state.
6. **Up/down loses the goal column**: each move builds a fresh `NSTextSelection`, so its `anchorPositionOffset` (x memory) is lost. Production should keep an `NSTextSelection` (or goal x) per caret across vertical moves.
7. When non-empty secondary selections exist and the primary is an empty caret, AppKit's `selectedRange` (its first range) **is not the primary**. Anything that reads `selectedRange` (scroll-to-selection, Find "use selection", Services, `firstRect` for the IME) must ask the model. The IME is safe because we collapse before composition.
8. Column selection uses logical lines and a monospace x→column conversion. Soft-wrapped lines and tabs need visual columns in production.
9. Commands not in the tables (⌥⌫ `deleteWordBackward:`, ⌘⌫, `transpose:`, `paste:`, `cut:`) collapse to the primary and run once. Production should add per-caret word/line deletes and paste distribution (N clipboard lines → N carets).
10. Each multi-cursor keystroke is its own undo step, while stock single-caret typing coalesces a run ("Undo Typing" removed both `y` and `z`). That meets the spec as written. Coalescing multi-cursor typing runs would be a product choice.
11. The bindings in the spec (⌘D, ⌥-click) are VS Code-style. To my knowledge Xcode uses ⌥⌘E for Select Next Occurrence and ⌃⇧-click to add a cursor. I haven't verified that here. The harness implements the spec's bindings with Xcode-like semantics.

## What production should copy

- **`MultiSelection` → LeoKit `LeoMultiSelection`** as is in shape: sorted, merged carets with anchor/head and a primary; `edit(_:in:)` returns a last-to-first `EditBatch` plus the selection after; `moving(_:extending:using:)` with an injected `CaretNavigator`; `togglingCaret`, `addingNextOccurrence`, `column`. Port the 12 unit tests (`Tests/MultiCursorModelTests`) and add the spec's list.
- **`LeoMultiCursorController` interception points** exactly as in the table above, including the `isSyncing` guard around both selection mirroring and text edits.
- **The undo pattern** (owned top-level group, selection steps before and after, `setActionName` inside the group).
- **`CaretOverlay`** with `NSTextInsertionIndicator`, limited to the viewport, plus the key-state fix (gotcha 5).
- **`TextKitNavigator`** for movement, plus goal-x memory (gotcha 6).
- **Accessibility overrides** reporting the primary, and the count announcement.
- Don't copy: setting `textLayoutManager.textSelections` directly, or any reliance on stock multi-range typing.

## Needs manual check (exact steps)

Build first: `cd spikes/multicursor && swift build -c release`. Run interactively with `.build/release/MultiCursorHarness`. The window subtitle shows the cursor count.

1. **Perf on an idle Mac** (load < 5, e.g. the laptop): `STEPS=perf .build/release/MultiCursorHarness --selftest /tmp/mc-perf.txt; cat /tmp/mc-perf.txt`. Pass when the "keystroke-to-display wall ≤ 50 ms" line says PASS. The run takes ~10 s and moves focus to the harness window; events stay inside the process.
2. **Real event loop undo**: ⌥-click two more cursors on lines 3 and 4, type `abc`, press ⌘Z three times. Expect `c`, `b`, `a` removed one at a time on all three lines, with all three carets back after each step. ⌘⇧Z re-applies.
3. **Kotoeri**: System Settings ▸ Keyboard ▸ Input Sources ▸ add Japanese – Romaji. Place 3 carets (⌥-click), switch to Japanese, type `nihon`. Expect the count to drop to "1 cursor" when the first letter is typed, the underlined composition only at the primary caret (the last one added), and the candidate window at that caret. Return commits 日本 there only; the other lines are unchanged. Repeat with 1 caret: composition is unchanged.
4. **VoiceOver**: ⌘F5. ⌥-click twice → hear "2 cursors", then "3 cursors". Press ↓ → VO reads the line of the primary (last-added) caret. VO-L reads the primary's line. Esc → "1 cursor".
5. **Visuals**: secondary carets blink in phase with AppKit's primary caret (independent `NSTextInsertionIndicator`s might not); ⌥-drag with a real mouse shows a live column; ⇧-arrow highlights match AppKit's; carets hide when the window loses focus (expected to **fail**, gotcha 5).
6. **Gate conditions**: repeat 1–5 on the production `LeoEditorTextView` in the debug app on macOS 26, on a local file and on a Dionysus file (acceptance criterion 7).

## How the automated checks ran

`.build/release/MultiCursorHarness --selftest <out>` runs 47 checks in-process. Key and mouse events are synthesized `NSEvent`s sent through `NSApp.sendEvent`, with drags queued through `postEvent`; nothing leaves the process (no `CGEventPost`). IME is driven through `setMarkedText`/`insertText` the way the input context drives it, and AX through `NSAccessibility` plus `AXUIElementCreateApplication(getpid())`. One run step per run-loop pass, so undo groups close as they would between real events. `STEPS=a,b` filters by step name. Reports: `spikes/multicursor/evidence/selftest-report-load49.txt` (all pass) and `selftest-report-load97.txt` (only the wall-clock perf check fails). Model unit tests: `swift test` (12 pass). TDD note: this is a spike, so the model tests were written alongside the model, not test-first.
