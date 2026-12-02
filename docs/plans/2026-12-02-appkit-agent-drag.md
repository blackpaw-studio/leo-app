# Plan: AppKit agent drag source

Spec: docs/specs/2026-12-01-sidebar-sections.md (Mac editing: drag agents)

**Recommendation: start agent drags from AppKit and keep drops on SwiftUI `.onDrop`.** A passive drag handle, built like `LeoRowClickCatcher`, starts an `NSDraggingSession`. The SwiftUI `List` never learns a drag happened, so its broken per-row drag tracking is out of the path.

**Why this avoids the once-per-launch failure:** `.onDrag` in a `List` goes through the table's own drag code and SwiftUI's drag state, and that state doesn't reset after the first session. Section-header drags don't use the row path, and they repeat fine. In the new design our own `NSView` is the drag source and starts the session from the raw mouse event. `draggingSession(_:endedAt:operation:)` always fires, so our drag state always resets.

**Lag and freeze, hypothesis (confirmed in step 1, not yet proven):**
1. The table's drag tracking snapshots heavy rows (spinners, timers).
2. Every row's drop delegate re-runs `LeoSectionDrop.operation` on each mouse move, while the polling timers keep firing during the drag. That keeps the main thread busy.
3. The freeze is the second drag stalling: SwiftUI starts tracking but no session ever begins, so the table sits in a mouse-tracking loop.

The plan avoids all three: one bitmap at drag start, a synchronous payload, drop answers cached per drag, and edits still deferred until the drag ends (the existing `afterDragSession`).

### Steps
1. **Spike, then root-cause the freeze** (no commit). On a596aab32, run `sample` on the app during a laggy drag to confirm or reject the hypothesis. On main, build a throwaway `LeoAgentDragHandle` on one rows-section row and check:
   - the local monitor receives `leftMouseDragged` in a `List` row;
   - `beginDraggingSession` from a view whose `hitTest` returns nil works;
   - after a drag, the next click still selects and the context menu still opens;
   - 4 drags in a row work;
   - `cacheDisplay` gives a usable bitmap of the row (it may come out blank because of vibrancy).

   If the monitor never sees the dragged events, use the fallback below.
2. **Click-vs-drag logic.** New file `LeoAgentDragGesture.swift` with a pure struct: `down(point, modifiers, region)`, `moved(point)`, `up()`, returning `.none` or `.beginDrag` once.
   - It arms only on a plain left-button down inside `LeoRowClickRegion` that isn't over a `LeoRowClickExempt` view (the task indicator), so the chevron area stays a click area as it is today.
   - Control-click (context menu) and right-click never arm.
   - The threshold is a named constant `dragThreshold = 4pt`, measured as distance from the down point.
   - Failing tests first (`macos/Tests/Leo/LeoAgentDragGestureTests.swift`): movement under the threshold is a click; crossing it starts a drag once; Control-click and right-click never drag; a down outside the region never drags.
3. **Drag state fixes** in `LeoSidebarItemDrag.swift`:
   - `pasteboardItem(for:)`: one `NSPasteboardItem` whose only type is `.leoSidebarAgent` and whose payload is the drag's UUID.
   - `sessionEnded(payload:)` clears the drag only if the payload is still the current drag's.
   - The drop delegate reads the payload synchronously from `NSPasteboard(name: .drag)` instead of `loadDataRepresentation`. Otherwise the drag can end before the async load finishes, and the drop is lost.

   Failing tests (extend `LeoSidebarItemDragCommitTests`): a session that ends without a drop clears the drag; an end for an old payload leaves the newer drag alone; four begin/end/commit cycles in a row each apply their edit.
4. **Sort-mode seam** in `LeoSectionDrop.swift`: `operation(dragged:target:layout:isManual: (String) -> Bool = { _ in true })`, with no sort logic.
   - Not manual, same section: no operation.
   - Not manual, drop on a member of another section: `.moveAgent(name, toSection:, index: nil)`.
   - Header and automatic-group targets: unchanged.

   Failing tests in `LeoSidebarSectionDragTests`: `reorderInNonManualSectionRejected`, `crossSectionDropOnNonManualMemberAppends`.
5. **Drag controller.** New file `LeoAgentDragController.swift`: one app-wide local monitor for left mouse down/dragged/up, owned by `LeoSidebarModel`, which is app-wide (`LeoRuntime.swift:214`).
   - Handles register weakly, together with what they drag.
   - On down, it finds the handle under the point in `event.window` and feeds the step-2 struct. On `.beginDrag` it calls `handle.beginDraggingSession(with:event:source:)` and swallows that one dragged event; it never swallows a down or an up.
   - It reads only the event itself, so drags start in windows that aren't key too.
6. **Drag handle.** New file `LeoAgentDragHandle.swift`: an `NSViewRepresentable` whose view is an `NSDraggingSource`.
   - `hitTest` returns nil; it is hidden from accessibility (`.accessibilityHidden(true)` and `setAccessibilityElement(false)`).
   - `sourceOperationMaskFor`: `.move` inside the app, nothing outside, so nothing lands in Finder.
   - `endedAt` calls `sessionEnded`.
   - Drag image: one `cacheDisplay` bitmap of the row or tile rect at drag start, shown at about 0.85 alpha. If step 1 finds it blank, use an `ImageRenderer` chip (state symbol and name) instead.
   - Re-wire it in `LeoSectionMemberModifier` (`LeoSidebarView+Sections.swift:101`) as a `.background`, for rows and for each tile.
7. **Drops stay in SwiftUI.** The existing `.leoItemDropTarget` takes AppKit-started drags through the pasteboard type. The one change: `accepts` is evaluated on `dropEntered` and cached, and `dropUpdated` returns the cached proposal. Moving drops to AppKit would need hit-testable overlays registered for drags on every row: more code and more risk, with no evidence that the drop side is broken.
8. **Gate.** Run the targeted tests, build with `heavy` xcodebuild, then a fresh-context review.

### GUI check
Isolated-daemon recipe, debug app, scratch agents only (keystroke-safety rule). Set up one user section in rows mode and one in tiles mode. In one launch, with Peekaboo (`--capture-engine cg`) driving the drags:
- reorder twice within the rows section;
- move a row into the tiles section;
- reorder within the tiles section;
- move a tile to an automatic group (removes it from its section);
- drag in a background (non-key) window.

After each drag:
- screenshot it and look at the screenshot;
- confirm the daemon layout `rev` went up;
- click to confirm selection, then check that double-click, right-click and Control-click menus still work.

Run `sample` during a drag: no main-thread saturation, and drags respond without delay. Also check that a drag released outside the app changes nothing.

### Fallback (only if step 1 shows the monitor never gets the dragged events)
The handle claims hit-testing only while `NSApp.currentEvent` is a plain left mouse-down and runs its own tracking loop. If the press ends as a click, it re-sends the down event and posts the up so the table still selects. The click catcher's local monitor never sees re-sent events, so this route needs extra wiring for clicks.

### Risks
- The table never receives the mouse-up after a session starts, and SwiftUI may keep a stuck pressed state. Step 1 checks this.
- `cacheDisplay` may draw vibrancy blank; the `ImageRenderer` chip covers it.
- The monitor costs a little on every left-mouse event (one point-in-rect check per registered handle).
- Rows re-sort live under the cursor. The controller ties a drag to the agent ID captured at mouse-down, not to the view.

### Accessibility and multi-window
- The handle is invisible to VoiceOver. "Move to Section ▸" in the context menu and menu bar stays the accessible path.
- The drag state is app-wide, so dropping into another window's sidebar works. Cross-machine drops stay rejected.

### Open questions
1. Should Move Up / Move Down accessibility actions on members come as a follow-up? Not in scope here.
2. Is the 4pt threshold acceptable, or should it match the table's own threshold if step 1 can measure it?
3. In a non-manual section, should the drop marker show a whole-section highlight instead of the insert line?

I read only the files the plan depends on. Steps 1 and 6 depend on how the `List` behaves at runtime, which I haven't tested; that is why the spike comes first.

## Resolved (orchestrator, 2026-12-02)

- **Step 4 is superseded by the approved Section Sort spec** (docs/specs/2026-12-02-section-sort.md, decision 3).
  - Dropping an agent to reorder within a non-manual section does not reject it. It switches that section to Manual, using the order shown with the move applied.
  - The drop calls LeoKit's `.reorderSorted(id:agent:toIndex:shown:)` from the Section Sort plan.
  - Until that lands, keep the seam (`isManual` and the order shown, passed into `LeoSectionDrop.operation`). Every section is manual today. The Mac track of the Section Sort work does the wiring.
- **Threshold:** 4 pt. Match the table's own threshold if the spike can measure it.
- **Drop marker:** keep the insert line everywhere. A drop inside a sorted section is a real reorder now.
- **Move Up / Move Down accessibility actions:** follow-up, not in scope.
- **Sequencing:** this lands before the Section Sort Mac track. Both edit `LeoSidebarView+Sections.swift`.
