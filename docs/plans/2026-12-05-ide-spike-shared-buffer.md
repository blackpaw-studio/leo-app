# Spike: two TextKit 2 views on one buffer, each with its own projection

Date: 2026-12-05 · Branch: `spike/ide-shared-buffer` (from `spike/ide-projection`) · Harness: `spikes/shared-buffer/` · Builds on: [projection spike](2026-12-05-ide-spike-projection.md) (hook A) · Spec: [`2026-12-05-ide-editor-engine.md`](../specs/2026-12-05-ide-editor-engine.md) § document store ("a file open in both shares one buffer").

**Question.** Can two `NSTextView(usingTextLayoutManager: true)` views share one document (text, undo, dirty state) and still have different projections (folds, gaps)?

**Answer: yes, with design (b). All five checks pass.** The (b2) replica fallback was not needed and was not built.

- **(b):** one shared `NSTextStorage` and one `UndoManager`, owned by the buffer.
- Each view has its own `NSTextContentStorage`, projection delegate and `NSTextLayoutManager`.
- A strongly held fan-out object, owned by the buffer, is the storage's only `textStorageObserver` and forwards every `processEditing` to each view's content storage.
- Colours come from one shared span model that each view's delegate reads.

The spike found one serious cost. It is not caused by the shared buffer, but the shared buffer multiplies it:

- **A TextKit 2 edit costs O(cached paragraphs after the edit point), separately in every content storage.**
- On a 5 MB file, a view whose content storage has cached most of its paragraphs costs 170–400 ms per keystroke. That happens after a fold-all/unfold-all cycle mid-file, after a depth-2 fold, or after any full walk of the paragraphs.
- The cost also hits typing in the *other* view, because the edit is forwarded there.
- It reproduces with plain TK2 and no projection at all. At 1 MB it is about 50 ms per key.
- See Gotcha 1. M1 must design around it whichever buffer design ships.

Environment: macOS 27.0 (Darwin 27.0.0), Swift 6.4.2, Dionysus, load average 11–28 during the runs. This is a standalone SwiftPM app wrapped in an `.app`, not the Leo debug app. Two side-by-side 550 × 720 pt views share one window.

## Verdict per check

| # | Check | Verdict | Evidence |
|---|---|---|---|
| 1 | Typing in either view updates both: no double-processing, no crash, no exceptions under NSZombie or ASan | **PASS** | Each typed character in A or B gives exactly +1 storage notification, +1 fan-out forward, +1 `processEditing` in A and +1 in B. All 7 edit shapes stay consistent in both views: typing in A, typing in B, a direct storage edit, an edit inside `A/B.contentStorage.performEditingTransaction`, an inserted newline, two edits grouped in one `beginEditing`, and a delete across a newline. Consistent means the content-storage document length equals the storage, and every laid-out viewport fragment's text equals its storage line (48 of 48). The ASan + NSZombie run has 0 sanitizer reports, 0 zombie messages and 0 exceptions (`results/b-func-asan-zombie.txt`, `b-leak-asan-zombie.txt`). |
| 1a | `performEditingTransaction` with the fan-out in place | **PASS** | NSTextView wraps its own typing in **its own** content storage's transaction (`A.tx+3` when typing in A, `B.tx+0`). The other view gets `processEditing` outside any transaction and is fine. AppKit **never calls** the fan-out's `performEditingTransaction(for:using:)`; it ran only when called explicitly (it nests every view's transaction, which also works). |
| 1b | `automaticallySynchronizesTextLayoutManagers` | **Doesn't matter** | With it off in A or in B, both views stay consistent before and after `synchronizeTextLayoutManagers`. Each content storage has one layout manager, and forwarded `processEditing` updates it directly. Keep the default (`true`). |
| 1c | Observer lifetime when a view closes | **PASS** | After closing B, the observer is still the fan-out, and A types and stays consistent. A view closed **without** unregistering doesn't crash, but it stays in the fan-out (targets 2 instead of 1), because its `NSTextContentStorage` outlives it (Gotcha 4). Re-opening: the new content storage steals the observer on attach (Gotcha 2), `makeViewStack` re-asserts it, and the new view and A stay in sync. |
| 2 | One shared UndoManager: undo/redo from the unfocused view restores text in both | **PASS** | Type `XYZ` in A, focus B, ⌘Z (the first responder's `undoManager`, which is the shared one via `NSTextViewDelegate.undoManager(for:)`): restored exactly, both consistent, dirty → false. Redo, and the mirror case (edit in B, undo from A), pass too. Undo of an edit made in a view that has since **closed** also restores exactly. |
| 2a | Where selections end up | recorded | **The view that made the edit gets its selection restored, even when unfocused.** Undo from B of A's edit: A's caret goes to 358, the undo point; B's caret shifts by −3 to keep its place (718 → 715). Undo from A of B's edit: B's caret goes to the undo point (518), A's caret stays at 0. When the editing view has closed, A's caret goes to the undo point. **No cross-view coalescing:** type `abc` in A, then `xyz` in B; one ⌘Z removes only `xyz`. |
| 3 | IME: marked text in A while B is visible, then commit and cancel | **PASS** (synthetic) / Kotoeri manual | `setMarkedText("にほん")` in A puts the marked characters into the shared storage. B shows them (B has no marked text) and B's caret on the same line shifts +3. Commit `日本` gives +2 UTF-16 units, B's caret ends at +2, both views are consistent, and undo is exact. Cancel (`setMarkedText("")` + `unmarkText`) restores the text exactly, B's caret returns, and both views are consistent. |
| 3a | External edit during a composition | **Gotcha, not (b)-specific** | A storage edit from outside the view while A composes (an agent edit or a disk reload) **drops the composition**: `hasMarkedText` becomes false, the marked range jumps to the end of the document, and the marked characters stay in the text as plain text. The behaviour is identical with only one view open. A focus switch to B also commits the composition, which is normal AppKit behaviour. See Gotcha 6. |
| 4 | Per-view projection on 5 MB (5,000,004 bytes, 221,092 lines, 7,132 depth-1 folds) | **PASS** for projection and fold timings / **RISK** for typing (Gotcha 1) | With A folded, B shows every line (48 consecutive rows, 0 pills) and A draws 0 hidden rows. Fold/unfold in A causes **0** `processEditing` in B, 0 fan-out forwards and no undo. Caret ↓ in A: header → pill (line 3) → line 29, skipping hidden lines 4–28. B at the same place → line 3. Mid-file: A fold-all anchored at 15.9 ms, while B's top line stays put (110691 → 110691). Both views folded differently (A depth 1, B depth 2 with 21,396 folds) works, with 0 hidden rows drawn in either. An edit typed in B inside a range A hides lands in the storage and in B; A keeps its pill and draws 0 hidden rows. |
| 5 | Colour from the shared span model shows in both views without a forced display | **PASS** | Change the span model, then refresh each view (`processEditing(.editedAttributes)` + `invalidateLayout` on its own content storage), then only spin the run loop: no `display`, no `needsDisplay`. **Both views redraw the line in red**, measured by fragment `draw(at:in:)` reading the drawn colour. Settled, each view redraws 2 lines. Clearing redraws both. Typing before the span shifts it and the colour stays on its text in both views. No undo. Rendering-attribute colours (the spec's Neon plan) **do not redraw** on their own (Gotcha 3). |

### 5 MB timings with two views open (release)

Projection-spike numbers (one view, load 35–44) are in brackets. Every apply call is followed by layout and display of the whole window.

| Metric | Two views | [One view, projection spike] |
|---|---|---|
| Fold all in A, top (×3) | 22.6 / 13.3 / 10.3 ms (other runs 7.3–8.2 after the first) | [11.9 / 11.7 / 11.3] |
| Unfold all in A, top (×3) | 10.0 / 7.6 / 6.2 ms | [9.5 / 8.6 / 8.5] |
| Fold / unfold all from mid-file, anchored | 15.9 / 7.0 ms (other runs 11.0 / 6.2) | [13.6 / 10.2] |
| A depth 1 + B depth 2, applied separately | 9.3 + 7.2 ms | n/a |
| Typing, both views unfolded (per key, total incl. render) | p50 8.6 ms (`processEditing` A 0.42 + B 0.35 ms) | n/a |
| Typing, one view unfolded | p50 6.1 ms (`processEditing` 0.57 ms) | n/a |
| Typing in B while A holds fold-all in the "cached" state | p50 175–324 ms (A's `processEditing` 165–182 ms; B's 0.3 ms) | not measured |
| Typing, one view, fold-all, "cached" state | p50 412 ms (`processEditing` 240 ms) | not measured |
| Typing, one view, fold-all, uncached | p50 9.7 ms (`processEditing` 2.0 ms) | not measured |

The spike rebuilds its `LineIndex` on every character edit (about 3 ms at 5 MB). That is included in the typing totals, and production updates it incrementally.

## Gotchas

1. **A TextKit 2 edit costs O(cached paragraphs after the edit) in every content storage, and (b) has one content storage per view.**
   - `sample` of a slow keystroke: 95% of the time is in `-[NSTextContentStorage processEditingForTextStorage:…]` → `__NSTextContentStorageEnumerateCachedElementsInElementIndexRange` → `updateRangesForTextElement:locationDelta:`. It shifts the range of every cached `NSTextParagraph` after the edit (`results/b-typeprof*.txt`).
   - Plain TK2 with no projection, after one full `enumerateTextElements`: 380 ms per key on 5 MB, 75 ms per key on 1 MB, for typing at the top. A *second* open view with a full cache makes typing in the first view cost 256 ms (5 MB) or 52 ms (1 MB), even though the first view's own `processEditing` is 0.4 ms.
   - Fresh views, and views that only ever laid out their viewport, stay at 0.3–2 ms.
   - **What fills the cache:** fold-all after unfold-all with the viewport mid-file (230 ms per key afterwards); a depth-2 fold-all (21k folds) in B (508 ms per key in A afterwards); a full element walk (573 ms to walk 5 MB).
   - **What empties it:** a whole-document `processEditing(.editedAttributes)` refresh with no full walk after it (unfold-all: back to 0.3 ms). Closing the view also empties it, as long as the view is unregistered.
   - **For M1:** never walk all text elements of a view's content storage (AX, find, gutter, folding and minimap must use the buffer's line index, not `enumerateTextElements`). Keep projection refresh ranges narrow. Add a per-view `processEditing` time probe with a regression test at 1 MB. Keep the spec's ">5 MB = read-only" limit. The "≤ 5 MB edits smoothly" assumption needs an M1 measurement with real fold-all, not just one view.
   - (b2) would not avoid this: every replica has its own content storage too.
2. **Attaching a content storage steals the observer.** Setting `contentStorage.textStorage = shared` makes that content storage the storage's weak, single `textStorageObserver`. `makeViewStack` must re-assert `storage.textStorageObserver = fanOut` after **every** attach, including a later re-open. Verified: the observer stays the fan-out across close, unregistered close and re-open.
3. **Rendering attributes don't redraw in stock NSTextView TK2.** `invalidateRenderingAttributes(for:)` with a `renderingAttributesValidator`, or `add/removeRenderingAttribute` directly, plus any of `setNeedsDisplay(rect)`, `needsLayout = true`, `invalidateLayout(for:)` or `layoutViewport()`: none of these redraws the line. Only the projection refresh path works (`processEditing(.editedAttributes)` + `invalidateLayout` on that view's content storage), because it creates new fragments, and the validator then runs on them. This is the projection spike's Gotcha 1 again (`results/b-func-rendering-*.txt`).
   - **Spec impact:** Neon's `TextViewHighlighter` sets rendering attributes on one view's layout manager. With several views, highlights belong in a shared span model (`LeoTreeSitterDocument`). Each view applies them through its `LeoProjectionLayoutDelegate`, either by substituting attributes in `textParagraphWith` (one refresh path for folds, gaps and colour; what the spike used) or by rendering attributes plus the same regenerate kick.
   - Neither enters storage or undo.
   - Substitution cost with spans on *every* line of a large file was not measured.
4. **Unregister on close: weak references aren't enough.** `NSTextContentStorage` outlives its view, even for a stock `NSTextView(usingTextLayoutManager: true)` with no shared buffer: the text view frees, the content storage doesn't (`results/b-leak-asan-zombie.txt`, all 7 TK2 scenarios; the TK1 control frees). A closed but still registered content storage keeps receiving every forwarded edit (and Gotcha 1's cost).
   - Undo history does **not** keep a closed view alive. The text view frees with edits still undoable, and those undos still apply.
5. **Update shared models inside the fan-out, before forwarding.** Each view's delegate reads the line index and spans *during* the forwarded `processEditing` (`shouldEnumerate`, `textParagraphWith`). The fan-out updates them first, then forwards. A `didProcessEditing` observer is the wrong hook for this.
6. **Defer external edits during a composition.** Agent-follow and disk reload must not write to the storage while any view of the buffer has `hasMarkedText()`. Otherwise the IME composition is dropped and the half-typed kana stays behind as text. Queue the edit until `unmarkText`/commit. This matters for the agent-edit-merge spec ("a clean buffer follows the agent live").
7. **`NSTextView(frame:textContainer:)` keeps `maxSize` = the initial frame**, so the view never grows past one screen and can't scroll. The `usingTextLayoutManager:` convenience init sets this for you. Set `maxSize` to `.greatestFiniteMagnitude` and `minSize` to the scroll content height.
8. **Configure the view before attaching the storage** (`isRichText`, `allowsUndo`, delegate). `setFont:` or `setRichText:` on an attached view would rewrite attributes across the shared storage, as a real undoable edit visible in every view. This is a precaution; the spike configured first and never hit it. Set `typingAttributes` after attaching.
9. **Harness only:**
   - Top-level `main.swift` code has no run-loop autorelease pool. Lifetime checks run there report every closed view as leaked; checks run inside `NSApp.run()` show they free (LeakChecks).
   - With no main menu, `NSApp.sendAction(undo:)` is unhandled, so the harness calls `firstResponder.undoManager` directly, which is what the menu item does.
   - The harness window never becomes key (`key=false`).

## Recommended design: (b)

`LeoEditorBuffer` owns the storage, the undo manager, the shared models and the fan-out. Views come and go as `LeoEditorViewStack`s.

```swift
@MainActor
final class LeoEditorBuffer {
    let textStorage: NSTextStorage            // the one text; never shown directly
    let undoManager: UndoManager              // returned by every view's NSTextViewDelegate.undoManager(for:)
    let highlights: LeoSpanModel              // shared colours; LeoTreeSitterDocument writes, view delegates read
    private(set) var lines: LeoLineIndex      // updated incrementally inside the fan-out, before forwarding
    var isDirty: Bool                         // changeCount vs saved, from the fan-out
    var hasMarkedText: Bool { stacks.contains { $0.textView.hasMarkedText() } }  // gate for external edits

    /// Builds content storage + layout manager + container + LeoEditorTextView + projection delegate,
    /// configures the view, attaches `textStorage`, re-asserts the fan-out as observer, registers.
    func makeViewStack(projection: LeoTextProjection = .identity) -> LeoEditorViewStack

    /// Highlights changed in `range`: every live stack regenerates those paragraphs (no undo, no display call).
    func highlightsDidChange(in range: NSRange)

    /// Agent/disk edits: queued while `hasMarkedText`, then applied as one storage edit outside undo or as one undo group.
    func applyExternalEdit(_ edit: LeoTextEdit)
}

@MainActor
final class LeoEditorViewStack {            // owned by the tab / diff side / merge pane
    let textView: LeoEditorTextView
    let contentStorage: NSTextContentStorage
    let layoutManager: NSTextLayoutManager
    let projectionDelegate: LeoProjectionLayoutDelegate   // per view: folds, gaps, colour substitution
    func apply(_ projection: LeoTextProjection, changedLines: Range<Int>?, anchorLine: Int?)
    func close()                             // unregisters from the fan-out; idempotent; also called from deinit
}

/// Private to the buffer. The storage's only textStorageObserver; holds content storages weakly.
final class LeoStorageFanOut: NSObject, NSTextStorageObserving {
    // processEditing: update lines/highlights/dirty → forward to every registered content storage.
    // performEditingTransaction(for:using:): nest each content storage's transaction (AppKit doesn't call it).
}
```

The spike's version is `spikes/shared-buffer/Sources/SharedBufferSpike/Buffer.swift` (`SharedBuffer`, `StorageFanOut`) and `ViewStack.swift`. `LeoEditorDocumentStore` reference-counts buffers by their stacks, so the last `close()` lets the store release the document.

## Tests to port

Into LeoKit and app unit tests:

- Every view is consistent after edits from each view and from storage: document length plus viewport fragment text.
- Exactly one `processEditing` per view per edit.
- The observer is the fan-out after open, close and re-open.
- `close()` removes the view from forwarding.
- Undo from the unfocused view restores the text; the editing view gets the selection.
- No cross-view coalescing.
- Folding in one view causes zero `processEditing` in the others, and no undo.
- A colour change redraws both views with no display call.
- An external edit is queued while marked text exists.
- A regression probe for per-view `processEditing` time at 1 MB after fold-all (Gotcha 1).

## Needs manual check

Build and launch: `cd spikes/shared-buffer && ./run.sh debug`. It runs the automated checks and exits, so for hand checks run the same stack in the debug app once `LeoEditorBuffer` exists.

1. **Kotoeri** with the same file in two editor groups, both showing the same line. In A, type `nihon`. The candidate window sits under A's caret, and B shows the kana. Press Space, then Return: both views show `日本`. Repeat, but press Escape: both views go back to the original text. ⌘Z from B undoes the commit.
2. **Edit ▸ Undo from the real menu** with the unfocused group, after typing in the other one. The menu item is enabled and named "Undo Typing". Undo restores both groups. Check whether the focused group should scroll to reveal a change made off-screen; today only the editing view's caret moves (2a).
3. **Feel at 1 MB:** fold all, unfold all, fold all mid-file, then type in the *other* group. Watch for the Gotcha 1 lag, and run Instruments ▸ Hangs.

## Raw results

`spikes/shared-buffer/results/`:

- `b-func.txt`: functional checks 1, 2, 3 and 5.
- `b-func-asan-zombie.txt`: the same under ASan + NSZombie, plus the no-fan-out control: without the fan-out, the non-observer view desyncs immediately (`docLen 40688 != storage 40689`).
- `b-leak-asan-zombie.txt`: lifetime in the event loop.
- `b-perf-5MB-release.txt`: check 4.
- `b-typeprof.txt` / `b-typeprof-1MB.txt`: the Gotcha 1 bisection.
- `b-func-rendering-*.txt`: Gotcha 3, one file per redraw kick.
- Screenshots: `b-substitute-colour.png` (both views, red span), `b-substitute-5MB-A-folded-B-unfolded.png`.

Run commands:

- `./run.sh debug`: functional.
- `SAN=address ZOMBIE=1 SPIKE_CONTROL=1 ./run.sh debug`: functional under ASan + NSZombie, plus the control.
- `SPIKE_ONLY=leak ./run.sh debug`: lifetime.
- `SPIKE_ONLY=perf ./run.sh release --bytes 5000000`: check 4.
- `SPIKE_ONLY=typeprof ./run.sh release --bytes 5000000`: Gotcha 1.
- `./run.sh debug --color rendering` with `SPIKE_RENDER_KICK=regenerate|display|layout|direct|invalidateLayout|viewport`: Gotcha 3.
