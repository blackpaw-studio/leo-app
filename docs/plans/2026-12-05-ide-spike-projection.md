# Spike: display projection on stock TextKit 2 (folds + overlay gaps)

Date: 2026-12-05 · Branch: `spike/ide-projection` · Harness: `spikes/projection/` · Spec: [`2026-12-05-ide-editor-engine.md`](../specs/2026-12-05-ide-editor-engine.md) § Display projection, Spike gates (projection column).

**Question.** Can a stock `NSTextView(usingTextLayoutManager: true)` show (a) hidden line ranges as one placeholder row and (b) fixed-height gaps hosting a live, focusable `NSTextField`, without mutating `NSTextStorage`? Which TextKit 2 hook should we use?

**Answer: yes. The projection gate PASSES on the automated checks, with three manual checks still open (Kotoeri, VoiceOver, real-keyboard typing in the gap field).** Use **hook A**:

- `NSTextContentManagerDelegate.textContentManager(_:shouldEnumerate:options:)` hides the folded lines.
- A custom `NSTextLayoutFragment`, returned from `NSTextLayoutManagerDelegate`, draws the `··· N lines` pill over the first hidden line.
- Gaps come from an attribute-only `textContentStorage(_:textParagraphWith:)` substitution (`paragraphSpacingBefore`). A trailing-height fragment subclass also works.

Two things are required for this to work, and both are easy to get wrong (see Gotchas 1 and 2): you must regenerate the paragraphs after every projection change, and you must re-anchor the viewport.

The spike ran on macOS 27.0 (Darwin 27.0.0), Swift 6.4.2, on Dionysus with load average 35–44. The spec asks for macOS 26; this host is newer, so re-run on 26 in the debug app. Timings are therefore pessimistic. The harness is a standalone SwiftPM app, not the Leo debug app. See "Still to do on production code" for the spec's debug-app, local-file and Dionysus-file requirement.

## Verdict per check (hook A)

| Check (spike table) | Verdict | Evidence |
|---|---|---|
| Fold all at depth 1, ≤ 100 ms (5 MB) | **PASS** | 10.6–11.9 ms from the top. 12.8 ms from mid-file, with re-anchoring (Gotcha 2). |
| Unfold all ≤ 100 ms (5 MB) | **PASS** | 8.2–9.5 ms from the top, 10.0 ms from mid-file. |
| Scrolling, no main-thread stall > 50 ms | **PASS** for continuous scroll; **PARTIAL** for far jumps (same as baseline) | Timer-driven scroll for 3 s through the run loop: longest run-loop pass 9.7 ms folded, 8.3 ms unfolded, zero passes over 50 ms. Random far jumps (scroller drag): 3 of 300 over 50 ms folded (max 110 ms), and 1–4 of 300 unfolded with **no projection at all** (max 72–394 ms). That cost is TextKit 2 laying out an unestimated region, not the projection. |
| Undo: fold and unfold never enter undo | **PASS** | `canUndo` stays false after fold and after unfold. 0 `textDidChange`, 0 storage `processEditing`, storage byte-identical. |
| Undo: edit inside a just-unfolded region restores exact text | **PASS** | Insert → undo restores the exact string; redo re-applies it. Edit → fold over it → undo while folded: exact text, fold kept, no hidden rows drawn. |
| IME next to a fold (programmatic) | **PASS** (automated) / manual Kotoeri check pending | `setMarkedText("にほん")` + `insertText("日本")` at the end of the header line, at the start of the line after the fold, and inside a just-unfolded block. Commit is correct (+2 UTF-16 units), undo is exact, and `firstRect(forCharacterRange:)` lands on the visible row each time. |
| VoiceOver: hidden text skipped, placeholder announced | **PASS with a ~20-line AX override** (default is PARTIAL) / manual check pending | By default NSTextView's AX line API already counts *display* rows (the closing `}` after a 26-line fold is AX line 4, its storage line is 29). But the placeholder row reads the hidden first line's real text. Overriding `accessibilityRange(forLine:)` and `accessibilityString(for:)` makes it read "26 lines folded". `accessibilityValue` is still the full file, by design. |
| VoiceOver: gap reads as empty text | **PASS** | The gap adds no characters. AX line text around the gap is the real line. |
| 120 pt gap hosts a live NSTextField that takes focus and typing | **PASS** (synthesized events) / real-keyboard check pending | Text below the gap is offset by exactly 135 pt (15 + 120). The caret rect matches the text. A synthesized click focuses the field (field editor becomes first responder). keyDown events type `hello`. IME into the field gives `hello課`. Storage is untouched. The overlay hides off-screen and returns to the same frame after scrolling. A click below the gap puts the caret on the right line. |
| `textLayoutManager != nil` after load, edit, fold | **PASS** | Checked at start and end of every run. Nothing touches `layoutManager`. |

## Hook comparison (5 MB, 221,092 lines, 7,132 depth-1 folds, release build)

The generator wrote shorter lines than the spec assumed, so the 5 MB file has 221k lines, not ~120k. That makes it a harsher test.

| | **A: shouldEnumerate + pill fragment** | B: zero-height fragments only | C: substitute paragraphs only |
|---|---|---|---|
| Hidden rows drawn | 0 | 0 | 0 (rows of 0.01 pt) |
| Caret ↓ from header line | placeholder → line after fold ✅ | placeholder → **hidden line** ❌ | placeholder → **hidden line** ❌ |
| Pill click unfolds | ✅ | ✅ | ❌ (no custom fragment to hit-test) |
| Fold all / unfold all (top) | 11 / 8 ms | 18 / 9 ms | 20 / 9 ms |
| Continuous scroll, folded: longest pass | **9.7 ms** | 35.5 ms, half the frames (178 of 360 ticks) | 26.9 ms |
| Far-jump sweep, folded: max | 110 ms | 38 ms | **1,939 ms** |
| Folded height estimate vs exact (642k pt) | 686k (+7%), converges to 664k | **2,985k (+365%)** | 406k (−37%) |
| Placeholder text length = storage length | yes (real text, drawn as pill) | yes | **no**: caret offsets inside the row don't map |
| Crash risk | none seen | none seen | an empty substitute paragraph **crashes** NSTextContentStorage |
| Undo / IME / gap field | all pass | all pass | all pass |

- **B** keeps every hidden paragraph as a laid-out, zero-height fragment. Selection navigation still walks through hidden lines, layout cost grows with the hidden text, and the scroller estimate is unusable.
- **C** cannot remove a row (a substitute must keep its paragraph separator), the placeholder length breaks location mapping, and far jumps stall for seconds.
- **A** removes hidden elements from enumeration entirely, so TextKit's own selection navigation, hit-testing, line counting for AX, and estimates all skip them for free.

Gap variants under hook A both pass with the same numbers:

- `paragraphSpacingBefore` on line L: the gap belongs to line L, a click in the gap margin goes to line L, and **a gap before line 0 works**.
- `TrailingGapFragment` on line L−1: a click in the gap margin goes to L−1, and a gap before line 0 is impossible.

**Recommend paragraphSpacingBefore.** Hunk headers often sit above the first line.

## Key code (from `spikes/projection/Sources/ProjectionSpike/Hooks.swift`)

```swift
// Hide: hidden elements are never enumerated, so layout, navigation and AX lines skip them.
func textContentManager(_ m: NSTextContentManager, shouldEnumerate e: NSTextElement,
                        options: NSTextContentManager.EnumerationOptions = []) -> Bool {
    guard let l = line(of: e) else { return true }
    return projection.role(of: l) != .hidden
}

// Placeholder row: the first hidden line keeps its real text (same length → offsets map) but
// its fragment draws the pill instead.
func textLayoutManager(_ lm: NSTextLayoutManager, textLayoutFragmentFor loc: NSTextLocation,
                       in e: NSTextElement) -> NSTextLayoutFragment {
    if case .placeholder(let r) = projection.role(of: line(of: e)!) {
        let f = PlaceholderFragment(textElement: e, range: e.elementRange); f.hiddenCount = r.count; return f
    }
    return NSTextLayoutFragment(textElement: e, range: e.elementRange)
}

// Gap: attribute-only substitution (same string, so storage offsets are unchanged).
func textContentStorage(_ s: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
    guard let gap = projection.gaps[lines.line(containing: range.location)] else { return nil }
    let a = NSMutableAttributedString(attributedString: s.textStorage!.attributedSubstring(from: range))
    let ps = NSMutableParagraphStyle(); ps.paragraphSpacingBefore = gap
    a.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: a.length))
    return NSTextParagraph(attributedString: a)
}

// Apply: swap the model, regenerate paragraphs (forces new fragments), invalidate layout.
func apply(_ new: Projection, changedLines: Range<Int>?) {
    projection = new
    let ns = changedLines.map { lines.range(ofLines: $0) } ?? NSRange(location: 0, length: lines.length)
    contentStorage.processEditing(for: storage, edited: .editedAttributes, range: ns,
                                  changeInLength: 0, invalidatedRange: ns)
    layoutManager.invalidateLayout(for: textRange(ns)!)
}
// …then the caller re-anchors: textView.scrollRangeToVisible(<range of the top visible line>)
```

The overlay views are subviews of the text view. They are placed from `layoutFragmentFrame` + `textContainerOrigin` in `layout()` and on clip-view `boundsDidChange`, and only for gaps inside `textViewportLayoutController.viewportRange`. Placing all of them takes 0.03 ms.

## Gotchas (each one cost a debugging round)

1. **`invalidateLayout(for:)` alone keeps the old `NSTextLayoutFragment` objects.** The layout delegate is never asked again, so a newly folded line keeps its plain fragment (no pill) and a gap fragment never appears. Fix: call `contentStorage.processEditing(for:edited:.editedAttributes, range:, changeInLength: 0, invalidatedRange:)` for the changed range first. That regenerates the paragraphs, which produces new fragments, which calls the delegate.
   - It fires **no** storage notifications, no `textDidChange` and no undo.
   - The alternative, `textStorage.edited(.editedAttributes…)` inside `performEditingTransaction`, also works, but it posts storage `didProcessEditing` (Neon and tree-sitter would re-highlight). It was also 3–5× slower (52–56 ms fold-all, 628 ms mid-file). Don't use it.
2. **Re-anchor after every projection change, or fold-all from mid-file stalls for 18 s.** Folding everything while scrolled to the middle of the 5 MB file, then rendering, took **18,252 ms** (hook A, release). TextKit keeps the top location but walks a huge run of skipped elements to place it.
   - `scrollRangeToVisible(topLineRange)` right after `apply` cuts it to **12.8–15 ms** and keeps the top line (110689 → 110672, its fold header).
   - `textViewportLayoutController.relocateViewport(to:)` took **7.4 s** and landed at line 0.
   - `textLayoutFragment(for:)` straight after invalidation returns a stale frame (y = 0).
   - Unfold also needs the anchor, or the view jumps (top line 110672 → 24371 without it).
   - Production should record the first visible storage line before `apply` (mapped to its fold header if it becomes hidden) and restore it with `scrollRangeToVisible`, or with a precise scroll to that fragment's frame once it is laid out.
3. **An empty substitute paragraph crashes the content storage**: `-[NSTextParagraph setParagraphSeparatorRange:]` index out of bounds, inside `enumerateTextElementsFromLocation`. A substitute must keep its separator. This is one more reason not to use hook C.
4. **Document height is an estimate and moves on every fold.** Folding one 26-line block at the top changed the estimated height by 369,045 pt, about 9%. A no-op invalidation of the same range changed it by 0, so the change comes from the fold. Exact height needs a full `ensureLayout`: 8.7 s unfolded, 3.2 s folded, on the main thread. Not viable.
   - Accept scroller-thumb jumps. They also happen today without folding, as the estimate converges while you scroll.
   - Don't size the gutter from `frame.height`. Draw line numbers from the viewport fragments.
5. **`NSTextStorage.string` is live.** Keeping it as a "before" snapshot let it change under the test in release builds, which faked "+0 length" IME results until the snapshot was copied. Production tests must copy (`(s as NSString).copy()`).
6. **NSTextView does not list subviews as AX children.** The gap `NSTextField`'s `accessibilityParent` is the text view, but the text view's `accessibilityChildren` doesn't include it, and `accessibilityHitTest` inside the gap returns the text view. Override `accessibilityChildren` (done in the spike: the field then appears) **and** `accessibilityHitTest` (not done) so VoiceOver can reach comment boxes.
7. **`characterIndexForInsertion(at:)` returned mirrored lines** (screen-y flipped) in the bare TK2 view, even with no projection. The harness worked around it by clicking. Check it in the debug app before relying on it. Dictation and handwriting input use it.
8. **Harness only:** a bare SwiftPM binary started from a non-GUI shell never becomes key, and synthesized clicks are swallowed as first-mouse clicks. `run.sh` wraps the binary in an `.app` and launches it with `open`. `NSApp.sendEvent(keyDown)` passes local monitors but doesn't reach the field editor, and `CGEvent.postToPid` is dropped (no event-post permission). Typing was driven through `firstResponder.keyDown(with:)`, the field editor's normal `interpretKeyEvents` path.

## What production code should copy

- `LeoProjectionLayoutDelegate` = one object that is the content storage delegate (`shouldEnumerate` + attribute-only `textParagraphWith` for gaps) **and** the layout manager delegate (pill fragment). Map element → line through a line-start index, using `contentStorage.offset(from:documentRange.location, to:)` plus binary search, and keep the index updated incrementally from `LeoTextProjection.applying(_:)`. The spike rebuilt it on every edit.
- `apply(projection, changedLines:)` = `processEditing(.editedAttributes)` over the changed range, then `invalidateLayout(for:)`, then re-anchor with `scrollRangeToVisible`. Pass the narrowest changed range. Fold-all uses the whole document and is still ~11 ms.
- The pill is a `PlaceholderFragment` that keeps the real first hidden line (same length) and draws the label. Clicks are caught in `mouseDown` by `textLayoutFragment(for: point) is PlaceholderFragment` → unfold. The pill row's text is the hidden line, so **the editor must treat the row as atomic**: unfold on click, and keep typing out of it. The automated ↓/↑ navigation lands on the pill row and then steps past the fold correctly, but if the caret sits on the pill row and the user types, the edit goes into hidden line 1. Production should either unfold when the selection enters the row, or move the caret off it.
- AX overrides on `LeoEditorTextView`: `accessibilityRange(forLine:)` (the placeholder row returns the whole hidden range), `accessibilityString(for:)` (that range returns "N lines folded"), `accessibilityChildren` + `accessibilityHitTest` (overlay views). Leave `accessibilityLine(for:)` as the default: it already counts display rows.
- Overlays: subviews of the text view, positioned in `layout()` and on clip `boundsDidChange`, only for gaps in `viewportRange`, hidden otherwise.
- Tests to port into LeoKit and the app: hidden rows never drawn (viewport fragments vs projection), row order and no holes, caret ↓/↑ never lands on a hidden line, fold and unfold leave `canUndo` false and storage identical, edit → fold → undo is exact, text offset under a gap = gap + line height, caret Y = text Y under a gap.

## Still to do on production code (outside this spike)

- The spec requires the gate on the **debug app** with a **local file** and a **Dionysus (remote) file**. The text system doesn't care where the bytes come from, but re-run the harness checks against `LeoEditorTextView` there.
- Nested folds: the spike model keeps outermost folds only. Folding inside a folded range, and a gap inside a hidden range, are untested.
- Edits that add or remove lines while a fold or gap is active (`applying(_:)` anchoring) are untested. The spike's edits didn't change line count.
- Find match inside a hidden range (should unfold), and copy of a selection that spans a fold (copies the hidden text: Xcode-like). Not exercised.
- Instruments run (Time Profiler + Hangs) to confirm the run-loop numbers.

## Needs manual check (exact steps)

Build and launch: `cd spikes/projection && ./run.sh debug --hook A --gap spacing --ax-override --interactive` (on the console of a Mac you can see; `--bytes 5000000` is the default). Buttons along the bottom: **Fold all**, **Unfold all**, **Toggle gap (line 21)**. The window title shows the last apply time.

1. **Kotoeri IME.** Turn on Japanese – Romaji input. Click **Fold all**.
   - Click at the end of `struct Type0: Equatable, Sendable {`, type `nihon`, and check the candidate window sits under the caret on that row. Press Space, then Return. Expect `日本` at the end of the header line, and the pill still showing `··· 26 lines`.
   - Repeat at the start of the `}` line below the pill.
   - Click the pill to unfold, then compose inside the body.
   - ⌘Z after each commit restores the text.
2. **VoiceOver.** ⌘F5, then **Fold all**. Put the caret on the header line and press VO-↓ (or Down arrow) line by line. Expect: the header, then "26 lines folded" (not `var identifier…`), then `}`. Hidden lines must not be read.
   - **Toggle gap**, then move the VO cursor into the comment box with VO-→ or VO-⇧-↓. The spike added the AX child, but not hit-testing, so moving the VoiceOver cursor there by mouse may fail (Gotcha 6).
   - The lines above and below the gap read normally, and the gap itself reads nothing.
3. **Real keyboard in the gap field.** **Toggle gap**, click the comment box, and type on the hardware keyboard. Tab and ⇧Tab should move between the box and the text view. Typing must not change the file: after clicking back into the text view, Edit ▸ Undo stays disabled.
4. **Scroll feel.** With a 5 MB file folded and unfolded: trackpad fling top to bottom, and drag the scroller thumb. No visible hitch on flings. Expect the thumb to jump slightly as the estimate converges (Gotcha 4). Optionally run Instruments ▸ Hangs on the harness.

## Measurements (raw)

Raw harness output is in `spikes/projection/results/`: `*-5MB.txt` (full runs including perf) and `*-func-release.txt` (functional rows rerun after the live-string fix; these supersede the undo and IME rows in the `-5MB` files, whose IME rows show the bogus `lenDelta=0`).

Hook A, `paragraphSpacingBefore` gaps, release, 5,000,004 bytes / 221,092 lines / 7,132 folds:

| Metric | Value |
|---|---|
| Fold one block (26 lines) | 4.6 ms |
| Fold all, top (×3) | 11.9 / 11.7 / 11.3 ms |
| Unfold all, top (×3) | 9.5 / 8.6 / 8.5 ms |
| Fold / unfold all from mid-file, anchored | 13.6 / 10.2 ms |
| Fold all from mid-file, **not** anchored | 18,629 ms |
| Continuous scroll 3 s, folded | 360 ticks, longest run-loop pass 8.2 ms, 0 > 50 ms |
| Continuous scroll 3 s, unfolded | 360 ticks, longest run-loop pass 9.9 ms, 0 > 50 ms |
| 600 jumps + pages, folded | p50 9.5, p95 12.7, max 105 ms; 3 of 600 > 50 ms (far jumps) |
| 600 jumps + pages, unfolded (baseline TK2) | p50 9.3, p95 14.0, max 72 ms; 1 of 600 > 50 ms (other runs: up to 394 ms) |
| Full `ensureLayout`, unfolded / folded | 8,746 / 3,171 ms |
| Overlay placement | 0.03 ms |

Run it yourself: `./run.sh release --hook A|B|C --gap spacing|fragment [--ax-override] [--bytes N]`. `SPIKE_ONLY=func|middle|perf|ensure` runs one group.
