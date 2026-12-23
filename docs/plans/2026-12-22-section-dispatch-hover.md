# Plan: dispatches on hover in Tiles, Chips and Focus (Mac)

- **Spec (source of truth):** `docs/specs/2026-12-22-section-dispatch-hover.md`
- **Mockup:** option A in `docs/mockups/2026-12-22-section-dispatch-access/`. The spec wins where they differ, e.g. "2 open", not "2 finished".
- **Platform:** Mac now. The count goes in LeoKit; the iOS half goes to the backlog (step 10).
- **Status:** written from reading the code on this branch. Nothing has been built or run. "(inf)" marks an inference.

Paths are under `macos/Sources/Features/Leo/Sidebar/` unless rooted. New popover files go in `Sidebar/DispatchPopover/`. The Xcode project uses synchronized folders, so it needs no edits.

## Commands

**Once:** this worktree has no `macos/GhosttyKit.xcframework`. From the repo root:
`heavy env DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer zig build -Demit-macos-app=false`

**`MAC <suites>`** (background, repo root; builds, then runs only those comma-separated suites and resolves nested ones):
```
heavy env DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer DERIVED_DATA=$SCRATCH/dd-dh \
  LOG=$SCRATCH/dh-tests.log LEO_TEST_FILTER=<suites> .github/scripts/leo/run-unit-tests.sh
```
**`MACHOST <suites>`**: the same with `LEO_HOST_TESTS=1`. A skipped host test is not a pass.
**`KIT <suite>`**: `cd Packages/LeoKit && swift test --filter <suite> && swiftlint lint --strict`
**Before each commit:** `swiftlint lint --strict --fix` at the root. Delete `$SCRATCH/dd-dh` at the end.

## 1. Steps (one commit each)

### 1. fix: row navigation skips dispatches a grid doesn't draw
- `LeoSidebarModel+Navigation.swift:26-37`: iterate sections, not flattened rows. A section with `isGrid` contributes only its agents. This fixes ↓, ⌘1–9 and ⌃Tab together, since all three read `navigableItems`.
- **Failing test:** `LeoSidebarTileNavigationTests`, parameterized over tiles, chips and focus. An agent with an attachable dispatch yields only `.agent`, and the same agent in a Rows section still yields its dispatch.
- **Verify:** `MAC LeoSidebarTileNavigationTests,LeoSidebarNavigableItemsTests,LeoRowCommandsTests`

### 2. fix: an open grid dispatch keeps its agent's ring and steps from it
- `LeoSidebarSelection.swift`, new:
  `static func drawnItem(model:terminals:) -> LeoSidebarItemID?`. It equals `current`, except that a dispatch whose parent is in `gridAgentIDs` becomes `.agent(parent)`.
- Use it in four places:
  - `isSelected` in `agentRowView` (`LeoSidebarView.swift:601`)
  - the arrow-key `from:` (`:381`)
  - the `current:` passed to `shouldApplyListWrite` (`:500`), so the List's nil write can't clear the dispatch
  - `LeoRowCommands.perform` (`Integration/LeoRowCommands.swift:29`)
- `selectionBinding.get`, Return and content routing keep using `current`.
- `LeoSidebarModel+Subagents.swift:36`: `moveSelectionOutOfCollapsedAgent` does nothing for a grid agent, so Hide Subagents can't drop the open dispatch.
- **Failing tests:** new `LeoGridDispatchSelectionTests`:
  - The ring stays on the agent, and moves to the dispatch row in a Rows section.
  - ↓ and ⌃Tab from an open grid dispatch go to the next agent.
  - A nil list write is ignored.
  - Hide Subagents keeps the dispatch selected in a grid and still drops it in Rows.
- **Verify:** `MAC LeoGridDispatchSelectionTests,LeoSidebarTileNavigationTests,LeoRowCommandsTests,LeoDispatchAttachTests,LeoSubagentCollapseTests`

### 3. feat(LeoKit): dispatch count
- New `Packages/LeoKit/Sources/LeoKit/Observe/LeoDispatchCount.swift`:
```swift
public struct LeoDispatchCount: Equatable, Sendable {
    public enum Badge: Equatable, Sendable { case running(Int), listed(Int) }
    public let running: Int, listed: Int
    public init(_ dispatches: [LeoDispatch])
    public var badge: Badge?      // nil when listed == 0
    public var summary: String    // "4 of 7 running", "1 running" (all running), "2 open"
    public var spoken: String?    // "4 dispatches running", "1 dispatch open"
}
extension LeoDispatch { public var isCountedAsRunning: Bool }  // "running" && !stalled
```
- `runningSubagentCount` (`LeoSidebarModel+Subagents.swift:19`) uses `isCountedAsRunning`, so there is one rule.
- **Failing test:** `LeoDispatchCountTests`: stalled is excluded from running but listed, idle-only gives `.listed`, empty gives nil, singular and plural read correctly.
- **Verify:** `KIT LeoDispatchCountTests`, then `MAC LeoSubagentCollapseTests`

### 4. feat: count on tiles, chips and the Focus card
- `LeoSidebarModel+Subagents.swift`: `func dispatchCount(for: LeoAgentRow) -> LeoDispatchCount`, over all `dispatchChildren`. It ignores every collapse.
- New `LeoDispatchCountBadge.swift`: blue or gray capsule, opaque backing, no `.help`. `LeoRunningSubagentsBadge` has its own tooltip, so don't reuse it.
- Placement:
  - Tile and helper tile: bottom-leading overlay (`LeoAgentTile.swift`).
  - Chip: before `end(chip)` (`LeoAgentChip.swift`). A chip showing unread keeps the count beside it, as in the mockup and the spec.
  - Card: trailing on the state line, before unread (`LeoFocusCardView.swift`).
- `LeoAgentRowView` gains `var dispatchCount: LeoDispatchCount?`, set only for grid members.
- `LeoAgentAccessibility.value` gains `dispatches: LeoDispatchCount? = nil` and appends `spoken`.
- **Failing tests:**
  - `LeoAgentAccessibilityTests`: the value gains the phrase, and is unchanged without dispatches.
  - `LeoSubagentCollapseTests`: the count is the same when collapsed, hidden, or with a nested dispatch folded.
- **Verify:** `MAC LeoAgentAccessibilityTests,LeoSubagentCollapseTests,LeoAgentChipLayoutTests,LeoFocusCardTests`

### 5. refactor: share the dispatch row wiring
- New `LeoDispatchItemRow.swift`: a view with the three branches now private at `LeoSidebarView.swift:647-678` (selectable, clickable only, inert) plus disclosure.
  Inputs: `item, row, model, windowID, isHighlighted, endsGroup, baseIndent, opened: () -> Void`.
  `LeoSidebarView` still applies `.tag` and `.id` for selectable rows.
- `LeoSidebarModel+DispatchTree.swift`: move the body of `visibleDispatchRows` into `disclosedDispatchRows(for:)`, which skips the agent-level collapse check and keeps nested disclosure. `visibleDispatchRows` guards, then calls it.
- `LeoDispatchRowView` and `LeoDispatchRowPresentation.init` take `baseIndent: CGFloat = LeoAgentRowMetrics.nameColumnInset`; the popover passes 0.
- `dispatchClicked` becomes `@discardableResult … -> Bool`: true when it opened or brought forward something. A single ⌥-click only selects, so it returns false.
- `LeoSidebarView.swift` is at 779 lines. This step must shrink it; later wiring goes in `LeoSidebarView+Dispatches.swift`.
- **Failing tests:**
  - `LeoSubagentCollapseTests`: `disclosedDispatchRows` ignores collapse and Hide Subagents but respects a folded nested dispatch.
  - `LeoDispatchAttachTests`: the return value for click, ⌘-click, ⌥-click and an inert row.
- **Verify:** `MAC LeoSubagentCollapseTests,LeoDispatchAttachTests,LeoDispatchRowPresentationTests,LeoDispatchRowSpacingTests,LeoSidebarRowSpacingTests`

### 6. feat: hover state machine (pure)
- New `LeoDispatchHover.swift`, a value type fed events and times, like `LeoSidebarDragGesture`:
```swift
struct LeoDispatchHover: Equatable {
    enum Region: Equatable { case agent(LeoAgentRow.ID), popover, elsewhere }
    enum Input { case pointer(Region, CGPoint, popover: CGRect?), tick(Region, CGPoint), dismiss,
                 show(LeoAgentRow.ID), lost }
    enum Effect: Equatable { case open(LeoAgentRow.ID, byKeyboard: Bool), close }
    private(set) var state: State
    var deadline: ContinuousClock.Instant? { get }
    mutating func handle(_ input: Input, at now: ContinuousClock.Instant) -> Effect?
}
```
- New `LeoDispatchHoverGeometry.swift`: `region(at:popover:anchors:)` (popover first, then anchors) and `isHeading(from:to:toward:)`.
- **Failing tests:** `LeoDispatchHoverTests`, one per row of the table in section 2, with instants advanced by hand. `LeoDispatchHoverGeometryTests`: toward, away, parallel, jitter below the minimum, overlapping popover and anchor.
- **Verify:** `MAC LeoDispatchHoverTests,LeoDispatchHoverGeometryTests`

### 7. feat: popover presenter, with the focus check (gate)
- New `LeoDispatchPopoverPresenter.swift`:
```swift
@MainActor protocol LeoDispatchPopoverPresenting: AnyObject {
    var frame: CGRect? { get }        // screen coordinates; nil when closed
    var window: NSWindow? { get }
    func show(_ content: NSViewController, from anchor: NSView) -> Bool
    func close()
}
```
- `LeoNSPopoverPresenter`: `.applicationDefined`, `preferredEdge: .maxX`. Copy two lessons from `Tips/LeoTipCenter.swift:28-51`: measure content before `show`, and check `isShown` after it.
- **Failing test and gate:** `LeoDispatchPopoverFocusTests`, nested in `LeoAppEventQueueTests`, `.requiresActiveHost`. See section 3. **Don't start step 8 until it has run and passed**, or the panel has replaced the popover and passes it.
- **Verify:** `MACHOST LeoDispatchPopoverFocusTests`

### 8. feat: dispatch popover on hover
- `LeoSidebarModel+Dispatches.swift`: `var dispatchGridSlots: [LeoDispatchGridSlot]` (`agent`, `sectionID`, `style`), in display order. It covers grid agents with at least one dispatch, in open sections of unfolded, connected machines.
- New `LeoDispatchPopoverController.swift`, `@MainActor`, one per window:
  - Owned by `LeoWindowSession`, passed through `LeoSidebarSplit.swift:234` to a new optional `LeoSidebarView` init parameter. Nil means no popover.
  - `init(presenter:, pointer: () -> CGPoint = { NSEvent.mouseLocation }, now:, sleep:)`. One `Task` sleeps until `hover.deadline`, then sends `.tick` with the region measured at that moment.
  - Anchors: a weak table of `LeoDispatchPopoverAnchorView` (new, `hitTest` nil, behind each grid member), looked up by agent ID and clipped to `visibleRect`.
  - Tracking: one area over the sidebar list (`.activeInKeyWindow`). While open, it adds one on the window's content view and one on the popover's.
- Close signals, all sending `.dismiss`:

| Trigger | Source |
|---|---|
| Press on a draggable tile or header | `LeoSidebarDragController.pressDown` notifies weak `LeoSidebarPressObserver`s before consuming the event |
| Right-click or Control-click | `LeoSecondaryClickMenu` gets `willOpen`, called before `popUpContextMenu`, which blocks |
| Any other press | the controller's own monitor, installed only while resting or open; it ignores the popover's window |
| Esc | `LeoEscapeMonitor`, held only while open |
| Scroll | the clip view's `boundsDidChange`, as in `LeoSidebarViewportTracker.swift:49` |
| Filter | `.onChange(of: model.query)` |
| Sheet, lost key | `willBeginSheet` and `didResignKey` on the window |

- `.onChange(of: model.dispatchGridSlots)`: send `.lost` if the open agent's slot is gone or its section or style changed. Otherwise re-find its anchor, re-show if the view changed, and re-measure the pointer. No visible anchor also sends `.lost`.
- New `LeoDispatchPopoverContent.swift`: observes the model and the window's terminals.
  - Header: name, detail line, `summary`. Then `LeoDispatchItemRow`s in a `ScrollView`, height `min(rows × LeoDispatchRowMetrics.pitch, room in the window)`.
  - Highlight: accent fill plus `isSelected` on the keyboard row if there is one, else the open dispatch.
  - Inject `leoAgentBrowserBadges`; the hosting controller doesn't inherit it.
- Tooltips (`LeoAgentTile.swift:43`, `LeoAgentChip.swift:67`, `LeoFocusCardView.swift:61`): leave `.help` off when `dispatchCount?.badge != nil`.
- **Failing tests:**
  - `LeoDispatchPopoverControllerTests` (fake presenter, `LeoFiringClock`, fake pointer): opens after the rest; every trigger closes it and leaves no pending sleep; a re-sort under a still pointer never opens the wrong agent; a new anchor view for the same agent re-shows; the last dispatch ending closes it.
  - `LeoDispatchPopoverSignalTests` (nested in `LeoAppEventQueueTests`): a real mouse-down on a tile in `LeoSidebarView` closes it. For right-click, add a `popUp` seam so no menu blocks the test, and assert `willOpen` runs first.
  - `LeoSidebarTileNavigationTests`: `dispatchGridSlots` leaves out collapsed, folded, Rows and dispatch-less agents.
- **Verify:** `MAC LeoDispatchPopoverControllerTests,LeoDispatchPopoverSignalTests,LeoSidebarTileNavigationTests,LeoGridContextMenuTests,LeoSidebarDragGestureTests,LeoSidebarItemDragCommitTests`, then `MACHOST LeoDispatchPopoverFocusTests`

### 9. feat: keyboard and VoiceOver
- New `LeoDispatchPopoverKeys.swift`, pure: key (`up, down, left, right, return`), whether the popover was opened by keyboard, the highlight and the rows give `open`, `highlight(ref)`, `activate(ref)`, `close` or `passThrough`.
- `LeoSidebarArrowKeysView` offers each unmodified key to this first, behind its existing `isListFocused` check. Its local monitor runs before `LeoSidebarReturnKey.performKeyEquivalent`, so Return reaches the highlighted row.
- → opens for `drawnItem` when it is a grid agent with dispatches; otherwise the key passes through.
- The highlight moves over rows that can be opened. If the highlighted dispatch ends, it goes to the next such row, else the last. With none, the list opens unhighlighted.
- For a hover-opened popover, ↑, ↓, ← and Return keep their sidebar meaning.
- `LeoAgentRowView`: a "Show Dispatches" accessibility action (same pattern as `SubagentsAccessibilityAction`) that sends `.show`, then posts a layout-changed notification for the popover.
- **Failing test:** `LeoDispatchPopoverKeysTests`, covering each key in each mode, the ends of the list, an inert first row and an ended highlight.
- **Verify:** `MAC LeoDispatchPopoverKeysTests,LeoSidebarTileNavigationTests,LeoSidebarReturnKeyTests,LeoDispatchPopoverControllerTests`

### 10. feat: What's New entry; iOS backlog item
- The entry is in section 5. **Failing test:** new `LeoWhatsNewDispatchHoverTests`, modelled on `LeoWhatsNewApproveDeniedTests`.
- Add the next free ID (B-513 is the highest here) to `.autopilot/BACKLOG.md`: iOS decodes dispatch events, shows `LeoDispatchCount` on the agent, and adds a Dispatches submenu to the long-press menu.
- **Verify:** `MAC LeoWhatsNewDispatchHoverTests,LeoWhatsNewApproveDeniedTests`

**Merge gate:** section 4, the full Mac and LeoKit suites once, then a fresh-context review.

## 2. Hover state machine

Constants: `rest` 450 ms, `leave` 300 ms, `slop` 4 pt, `minHeading` 2 pt, `aim` 8 pt. Region `agent` only covers agents that have dispatches.

| State | Input | Next | Timer | Effect |
|---|---|---|---|---|
| idle | pointer on agent A, not muted | resting(A, origin) | now + rest | – |
| idle, A muted | pointer on A | unchanged | – | – |
| idle, A muted | pointer off A | idle, or resting(B) | none, or rest | – |
| resting(A) | on A, within `slop` of origin | unchanged | unchanged | – |
| resting(A) | on A, past `slop` | resting(A, new origin) | restart rest | – |
| resting(A) | on agent B | resting(B) | restart rest | – |
| resting(A) | elsewhere | idle | none | – |
| resting(A) | tick due, still on A | open(A, pointer) | none | open |
| resting(A) | tick due, not on A | as for a pointer move | – | – |
| resting(A) | dismiss | idle, A muted | none | – |
| open(A, pointer) | on A or popover | unchanged | none | – |
| open(A, pointer) | B or elsewhere | closing(A) | now + leave | – |
| open(A, keyboard) | on popover | open(A, pointer) | none | – |
| open(A, keyboard) | anywhere else | unchanged | none | – |
| closing(A) | on A or popover | open(A, pointer) | none | – |
| closing(A) | heading toward the popover | closing(A) | restart leave | – |
| closing(A) | any other move | closing(A) | unchanged | – |
| closing(A) | tick due | idle, or resting(B) if on B | none, or rest | close |
| open or closing | dismiss | idle, A muted | none | close |
| resting, open or closing | lost | idle | none | close if open |
| any | show(B) | open(B, keyboard) | none | open (replaces) |

A tick before the deadline does nothing, so a late timer is harmless.

**Muted** means A can't reopen by hover until the pointer leaves it. Without it, a 1 pt twitch after a click or Esc would reopen the popover 450 ms later.

**Heading toward the popover:** keep a reference point, set when `closing` begins.
1. Ignore moves until the pointer is at least `minHeading` from the reference, so jitter doesn't count.
2. Cast a ray from the reference through the new point. It is heading if the ray hits the popover's frame grown by `aim`.
3. Make the new point the reference.

Moving down a column of tiles beside the popover misses it, so the popover closes on time.

## 3. NSPopover or NSPanel

**`NSPopover`.** It gives the arrow, edge flipping, material and following its anchor for free. The repo also has evidence it stays non-key: `LeoEscapeMonitor` exists because the Tasks popover never becomes key and the terminal keeps the keyboard. That popover has buttons too.

**Early check (step 7), before any wiring:** a real key window whose first responder is a recording view, with the presenter showing real dispatch rows.
1. Post a click on a row, on the disclosure button and in the scroll area.
2. After each: the window is still key, its first responder is unchanged, and a posted key reaches the recording view.
3. The row's click and the toggle each fired exactly once.

**If it fails:** add a `LeoDispatchPopoverPresenting` conformer using a borderless `.nonactivatingPanel` with `canBecomeKey == false`, attached as a child window. Nothing else changes.

## 4. Live verification

**Isolation:** use the marketing demo fleet: its own daemon, socket, tmux server and stub `claude`. No real agent is listed.
1. Build with bundle ID `studio.blackpaw.leo.macos.demo` (`scripts/marketing/README.md:87`), then run `scripts/marketing/seed-demo-fleet.sh up`.
2. Create Tiles, Chips and Focus sections with `PUT /sidebar/layout` on the demo socket (`$DEMO_ROOT/main/home/.leo/state/leo.sock`), body `{"base_rev", "sections": [{"id", "name", "density": "tiles", "style": "" | "chips" | "focus", "agents"}]}`.
3. Copy `demo-fleet/fixtures/attention.json` to scratch and add `dispatches`: one agent with seven (nested, one stalled, one queued, one inert), one with only idle ones, one with none. Use IDs starting `dh-fixture-`. Use `dispatch_moves` to end a dispatch while the popover is open.
4. Launch with `launch-demo-app.sh <app> light|dark LEO_ATTENTION_FIXTURE=<copy>`.

**Input safety:** use `cliclick` or `peekaboo move`; both move the shared cursor, so first check that no other agent's window is in front. Before any key, take a screenshot and confirm that the demo window is key and lists only demo agents. If input is refused, report those checks as not done.

Do 1, 2 and 6 in all three styles, light and dark, at 220 and 300 pt. Do the rest once per style.

| AC | Check |
|---|---|
| 1 | Rest on the agent: the list opens. Click an entry: its attach starts and the popover closes. Fixture IDs aren't real, so the terminal shows an attach error, which is fine. |
| 2 | Sweep across the grid: nothing opens. Move from the agent to the last popover row, straight and diagonally: it stays open. |
| 3 | Trigger each close cause in the spec in turn. After each, wait with the pointer still: nothing reopens. |
| 4 | With it open, `PUT` a new agent order, then a move to another section: same agent's list, or closed. |
| 5 | In a ⌘T shell run `cat > $DEMO_ROOT/typed.txt`, then type a known string while hovering opens the popover and while clicking its disclosure. The file must match exactly. |
| 6 | Compare counts with the fixture. Repeat with Hide Subagents on. |
| 7 | Step through a grid with ↓, ⌘1–9 and ⌃Tab. Open a dispatch: the ring stays on its agent. |
| 8 | → ↑ ↓ Return ← Esc with sidebar focus. With VoiceOver, hear the count and run Show Dispatches; if VoiceOver can't be driven, read the action and value from the accessibility tree and say so. |
| 9 | Drag between sections, right-click, click and double-click a tile, chip and card, with the popover open and closed. |

Record 2, 3 and the drag in 9 as video and check the frames; stills can't show a flicker. **Clean up:** `seed-demo-fleet.sh down`, quit the demo app by its path, `defaults delete studio.blackpaw.leo.macos.demo`.

## 5. What's New entry

Append to `LeoWhatsNewRegistry.cards` (`macos/Sources/Features/Leo/WhatsNew/LeoWhatsNewRegistry.swift`):
- **id:** `grid-dispatch-hover` · **introducedIn:** `0.41.11` (the last tag is 0.41.10; check it at release) · **symbol:** `list.bullet.indent` · no action
- **Title:** "See dispatches from Tiles, Chips and Focus"
- **Body:** "Agents with dispatches now show a count. Rest the pointer on one to list its dispatches, and click one to open it. From the keyboard, select the agent and press →."

## 6. Risks and decision

**Risks**
- **Clicks in a non-key popover** may behave differently on macOS 13 than on 26. Step 7 only proves the OS it runs on.
- **Layout changes look like scrolling.** A live update that shifts the list can move the clip view and close the popover. The spec allows closing; if it happens often in the live run, compare the anchor's position before dismissing.
- **Double-clicking an entry:** the first click closes the popover, so the second lands on what is underneath. `LeoSidebarRepeatClickGuard` should drop it on a tile (inf); check it live.
- **Narrow chips:** at 84 pt the count takes room from the name. The mockup accepts this; check that names stay recognizable at 300 pt.
- **VoiceOver** may not move into a non-key popover by itself. If the notification isn't enough, report it before adding focus handling.

**Decided (orchestrator, 2026-12-22):** Esc closes an open popover and does not reach the terminal, even when a
terminal has focus, matching the Tasks popover and tips. Every other key still reaches the terminal.
