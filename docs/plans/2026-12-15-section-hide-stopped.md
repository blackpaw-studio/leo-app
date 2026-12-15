# Plan: per-section Hide Stopped (app side)

Spec: `docs/specs/2026-12-15-section-hide-stopped.md`. If this plan and the spec disagree, the spec wins. Platforms: both. Only the Mac can edit the flag. The daemon field ships in a separate PR from the leo agent.

## Daemon contract (sent to the leo agent on 2026-12-15)
- The daemon always sends `hide_stopped`, false included. The app detects support by the field being present, the same way `supportsStyle` works.
- A PUT that omits the field keeps the stored value, as `fillUnsetStyles` does.
- The field appears in GET responses, PUT responses, the 409 body and the `sidebar_layout_changed` event.

## Decisions (orchestrator, 2026-12-15)
- **Q1.** An agent that finished and then stopped counts as "stopped" only when it has no needs-input, errored or finished signal. This matches the Mac's Done tier. iOS follows the Mac.
- **Q2.** The unsupported-daemon tooltip reuses the Style menu's existing string ("Update leo on this machine"), not the wording in the spec.
- **Q3.** Add a `LeoWhatsNewRegistry` card ("Hide stopped agents per section: right-click a section header"). It uses the version that ships the feature.

## Steps

### Step 1. LeoKit: field and operation
Files: `Sections/LeoSectionLayout.swift`, `LeoSectionOperation.swift`, `LeoSectionError.swift`.

- Add `LeoAgentSection.hideStopped: Bool?` with the key `hide_stopped`, decoded with `decodeIfPresent` and encoded with `encodeIfPresent`.
- Add `supportsHideStopped` and `hidesStopped`. Init parameters default to nil.
- Add `case setHideStopped(id:, Bool)`. It throws `.hideStoppedUnsupported` when the section's field is nil.
- Both `with(...)` paths carry the field. A new section inherits `false` when any existing section supports the field.

Tests first, in `LeoSectionHideStoppedTests`:
- decode with the field present, absent, true and false
- an absent field encodes no key
- set the flag on and off
- setting it on an unsupported daemon throws
- setting it on a missing section throws
- every other operation keeps the flag, as a parameterized test
- a 409 retry through `LeoSectionLayoutWriter` reapplies the operation

Verify with `swift test --filter LeoSection` and `swiftlint lint --strict`, both in `Packages/LeoKit`.

### Step 2. LeoKit: shared filter
Add `Sections/LeoSectionStoppedFilter.swift` with `split(members:, isStopped:, keep:) -> (shown:, hiddenCount:)`. It preserves member order.

Callers take N from a split whose `keep` holds only the selected agent. A second split adds the revealed agents, so the row can still say "Hide N stopped".

Tests first: kept-selected, revealed, all stopped, none stopped, and order preserved.

### Step 3. Mac: layout filtering and reveal state
Files:
- `LeoSidebarLayout.swift`
- `LeoSidebarLayout+Sort.swift`
- `LeoSidebarView.swift` (`LeoSidebarSection`)
- `LeoSidebarModel.swift`
- `LeoSidebarModel+Machines.swift`
- new `LeoSidebarModel+HideStopped.swift`

Changes:
- Add `LeoStoppedVisibility { selected, revealed }`, keyed by host and section id. Pass it to `sections`, `visibleRows` and `orderedRows`, which must all agree.
- `orderedRows` currently hardcodes `host: .local`. Pass the real host instead.
- The stopped predicate is `sortStatus(of:) == .stopped`, which covers both stopped and moved agents. Needs-you agents are excluded upstream.
- Filter `group.members` before `sortedMembers`. `LeoSidebarSection` gains `stoppedRow: (count, isRevealed)?`.
- Add `@Published revealedStopped` to the model. `selection.didSet` clears the reveals of sections that don't contain the new agent. A nil selection, or the terminal, leaves them unchanged.
- Turning the flag on clears that section's reveal.

Tests first, in `LeoSidebarHideStoppedTests`:
- only sections with the flag are filtered
- moved agents are hidden
- an all-stopped section keeps its header
- search bypasses the filter
- a selected stopped agent stays visible
- `sections`, `visibleRows`, `orderedRows` and `navigableItems` agree
- the reveal survives selecting inside the section and ends when selecting outside it
- Focus picks its card from the shown agents

Verify with these targeted suites under `.github/scripts/leo/run-unit-tests.sh`: `LeoSidebarHideStoppedTests`, `LeoSidebarUserSectionsTests` and `LeoSidebarSectionSortTests`.

### Step 4. Mac: menu, "N stopped" row, drops
Files:
- `LeoSidebarView+Sections.swift`
- `LeoSidebarView.swift`
- `LeoSidebarListRows.swift`
- `LeoSidebarView+OffscreenAttention.swift`
- new `LeoSectionHideStoppedPresentation.swift`
- new `LeoStoppedRow.swift`

Changes:
- **Menu:** a Hide Stopped toggle between Sort By and the divider above Delete. When the daemon is unsupported, the toggle is disabled and shows the Q2 tooltip.
- **Stopped row:** a dim button row after the agent rows, in both list and grid styles. It is hidden while the section is collapsed.
  - It is untagged and can't be selected, so arrow keys skip it.
  - VoiceOver reads "Show/Hide N stopped agents".
- **List rows:** `LeoSidebarListRows.Group` gains `trailingRows`, so the off-screen attention count stays right.
- **Drops:** Manual sections use `.moveAgent` with the stored index, and derived sorts use `reorderSorted`. No production change is expected for either.

Tests first:
- presentation tests
- `LeoSidebarListRowsTests` for list, grid, all-hidden grid and collapsed sections
- characterization tests showing that dropping around hidden members keeps their relative order, for both Manual and derived sorts

Verify:
- the targeted suites and the root `swiftlint lint --strict`
- the debug build, by the orchestrator: toggle, reveal, select away and drag, in Rows, Tiles, Chips and Focus styles, light and dark

### Step 5. iOS: builder, reducer, cell
Files in `ios/LeoFeatures`:
- `AgentsSnapshotBuilder.swift`
- `AgentsLayoutPlan.swift`
- `AgentsItemRefresh.swift` (only if needed)
- `AppFeature.swift`

Files in `ios/Leo`:
- `AgentsViewController.swift`
- new `StoppedAgentsCell.swift`
- `SectionsFixture.swift`

Changes:
- **Builder:** `build(_:selected:revealed:)`. `block(of:)` splits before ordering and before `LeoSectionFocus.split`. The non-empty check runs on the unfiltered members.
- **Stopped part:** `AgentsListSection.ID.isHelpers` becomes `part` (`main`, `helpers`, `stopped`). The stopped row is its own trailing layout section in every style. Extend `sectionReloads` to cover it.
- **Data source:** the item type becomes `enum AgentsListItem { agent(AgentRef), stopped(AgentsListSection.ID) }`. Update the cell provider, selection, context menu, swipe and reload to match.
- **Reducer:** `AppFeature.State.revealedStopped` and `.stoppedRowTapped(id)`, held in memory only.
- **Empty state:** `updateEmptyState` counts hidden agents, so an all-hidden list doesn't say "No Agents".
- **Stopped predicate:** follows Q1.

Tests first:
- `AgentsSnapshotBuilderTests`:
  - hides stopped agents and shows the count
  - revealed agents show
  - the selected agent is kept
  - moved agents are hidden
  - all-hidden sections
  - focus picks from the shown agents
  - Q1's finished-then-stopped case
- `AgentsLayoutPlanTests`
- a reducer test for the toggle
- a `ChatSectionsTests` case confirming the flag doesn't change Chats

Verify:
- `swift test` in `ios/LeoFeatures`
- `xcodegen generate`, and commit the project
- a simulator build and `-sectionsFixture` screenshots
- shut the simulator down afterwards

### Step 6. Integration gate (orchestrator)
- Fresh-context review.
- Run the full LeoKit, Mac (serial) and iOS suites once each.
- Live checks, against an isolated daemon that has the field:
  - toggling on the Mac makes iOS follow over SSE
  - an older app's edits keep the flag
  - against an old daemon, the item is disabled and other edits still work
- Add the What's New card (Q3).

## Order
- Steps 1 and 2 come first. Then steps 3 → 4 (Mac) and step 5 (iOS) can run in parallel. All of these can merge before the daemon ships: without the field, nothing is filtered and nothing is sent.
- Step 6 waits for the leo release and the bundled-leo bump.

## Risks
- Rows above the click target can shift when selecting away from a kept or revealed stopped agent. Check double-click and drag.
- The Focus card can hop when its first stored agent is stopped and selected.
- iPhone: confirm whether `store.detail` outlives popping back to the list. If it does, that agent stays visible until another one is opened.
