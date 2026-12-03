# Plan: Section Styles (Compact, Chips, Focus)

Spec: docs/specs/2026-12-02-section-styles.md (approved 2026-12-02 with all three recommended decisions: Focus is manual-first with "Make Focus Agent" and drop-on-card on the Mac; `style` is a separate field and `density` is the fallback; the "Density ▸" menu becomes "Style ▸").
Mockups: docs/mockups/2026-12-02-section-styles/index.html.

**Platform call:** both. The style model, fallback decoding, focus rule and operations live in LeoKit. The Mac gets the views, the Style menu, Make Focus Agent and drop-on-card. iOS renders all three styles but has no style picker (that stays in the existing iOS section-editing backlog item).

## Tracks and waves

- **Wave 1 (in parallel):**
  - Part A, daemon. 1 `implement`, medium effort.
  - B1–B5, LeoKit. 1 `implement`, high effort, because this is the compatibility-sensitive shared core.
- **Wave 2 (after LeoKit merges; A only needs to be built, not released):**
  - Mac M1–M6. 1 `implement`, high effort. One implementer because M1, M5 and M6 all edit `LeoSidebarView.swift`.
  - iOS I1–I3. 1 `implement`, medium effort. Runs in parallel with Mac.
- **Gate (orchestrator):** G1–G4.

## Part A: daemon (leo @ 33a83db7, branch `feat/section-style`; PR reviewed and merged by the `leo` agent)

A1. **`style` field and validation.**
- Add `Style string \`json:"style"\`` with no `omitempty` to `observe.SidebarSection` (`internal/observe/event.go:285`). `sidebarlayout.Section` is an alias of it, so the store picks it up.
- In `internal/sidebarlayout/validate.go`, add `stylePattern = ^[a-z][a-z0-9-]{0,23}$`. `Validate` accepts `""` or a match.
- Failing tests first (`store_test.go`):
  - `""`, `focus` and `cards-2` are accepted.
  - `Focus`, `1x`, `a_b` and a 25-character token each return a `ValidationError`.

A2. **A PUT that omits `style`.**
- In `internal/web/handlers_sidebar_layout.go:92-136`, `sidebarLayoutWire` gains `Style *string`.
- Unlike `sort`, an explicit `""` is valid: it means "clear the style". So the store needs an "unset" marker that is separate from `""`.
- Recommended shape: `Store.Put(baseRev int, sections []Section, styleGiven []bool)`, aligned by index with `sections`. `Put` has a single caller, `handlers_sidebar_layout.go:67`.
- Add `fillUnsetStyles(sections, given, stored)` and call it beside `fillUnsetSorts` (`store.go:95`), under the lock. For each section where `!given[i]`:
  - same id in `stored` (compared case-insensitively) and the same `Density` as stored → keep the stored `Style`
  - otherwise → `""` (density changed, or new id)
- Failing tests (`handlers_sidebar_layout_test.go`):
  - (a) An omitted style on an existing id is kept.
  - (b) An omitted style together with a density change is cleared.
  - (c) A new id gets `""`.
  - (d) An explicit `""` clears the style.
  - (e) `style:"Bad"` returns 400 `invalid_layout`.
  - (f) An unrelated unknown field is still rejected by `DisallowUnknownFields`.

A3. **`style` is always emitted.**
- Failing tests:
  - A layout file written before `style` existed reads back with `"style":""` on GET and in the `sidebar_layout_changed` payload.
  - `RemoveAgent` and `RenameAgent` keep a section's style.

- **Verify:** `go test ./internal/sidebarlayout/... ./internal/web/... ./internal/observe/...` and `go vet ./...`.
- **After merge:** the `leo` agent releases; the app takes it through the usual `bump/leo-*` PR. The app does not need that release to develop or ship safely: B2's capability gating covers older daemons.

## Part B: app

**Developing before A is released.** Build the daemon from A's branch (`go build -o <scratch>/leo ./cmd/leo` in the leo checkout) and run it under the isolated-daemon recipe (memory `isolated-leo-daemon-recipe`):
- `-c` scratch config, scratch cwd, `TMUX_TMPDIR`, a short socket path.
- A second debug app with its own bundle id.
- Stub-claude scratch agents.
- Seed sections with `curl -X PUT …/sidebar/layout` using each style value.
- Run the shipped bundled leo 0.92.1 the same way to check the old-daemon gating.

### LeoKit (`Packages/LeoKit/Sources/LeoKit/Sections/`)

B0. **Compatibility guard, written first, before any decoder change.**
- Fixture `Tests/LeoKitTests/Fixtures/sidebar-layout-style-focus.json`: a section with `density:"tiles"`, `style:"focus"`.
- The test asserts it decodes to `.tiles` with today's decoder.
- It passes immediately, on purpose. It is the spec's regression guard for shipped apps, and it must still pass after B2.

B1. **`LeoSectionStyle`** (new `LeoSectionStyle.swift`), following the `LeoSectionSort` pattern.
- Cases: `rows, compact, tiles, chips, focus, unknown(String)`.
- Members:
  - `selectable` in menu order: Rows, Compact, Tiles, Chips, Focus
  - `layoutKind`: `.list` for rows and compact; `.grid` for tiles, chips and focus
  - `fallbackDensity`: compact→rows; chips and focus→tiles
  - `storedValue`: `""` for rows and tiles, the raw string otherwise
  - `needsDaemonSupport`: true for compact, chips and focus
- Failing tests (`LeoSectionStyleTests`): raw values round-trip, including unknown; `layoutKind`; `fallbackDensity`; `storedValue`.

B2. **`LeoAgentSection` decoding and encoding** (`LeoSectionLayout.swift:11-40`).
- Add `styleRaw: String?`. `nil` means the daemon sent no `style`. Add `supportsStyle` (`styleRaw != nil`).
- Computed `style`: a known non-empty `styleRaw` wins; otherwise the style follows `density`.
- `density` decodes from the raw string. An unknown value reads as `.rows` and never throws, but the raw string is kept and encoded back unchanged (see Undecided 1).
- `style` is encoded only when `styleRaw != nil`.
- Failing tests (`LeoSectionLayoutModelTests`):
  - no `style` → density fallback
  - each known style decodes to itself
  - unknown style → density
  - unknown density → `.rows`, and re-encodes its raw value
  - encoding omits `style` when the daemon sent none, and sends `""` when it sent `""`

B3. **`.setStyle(id:, LeoSectionStyle)` replaces `.setDensity`** (`LeoSectionOperation.swift:16,56`).
- It writes `density = fallbackDensity` and `styleRaw = storedValue`.
- Picking `.rows` or `.tiles` on an old daemon changes only `density`; `styleRaw` stays nil.
- A new style on an old daemon throws a new `LeoSectionError.styleUnsupported`. The menu disables these items as well; this is defense in depth.
- `.create` sets `styleRaw = ""` when any section in the layout `supportsStyle`, so a new section's menu is enabled right away.
- Failing tests (`LeoSectionOperationTests`): both fields are written; the old-daemon throw; rows/tiles on an old daemon; the `create` capability inheritance.
- Delete `setDensity` and fix its callers (the Mac one is `LeoSidebarView+Sections.swift:73`).

B4. **`.makeFocus(id:, agent:)`.**
- Moves `agent` to `agents[0]` of section `id`, even when it comes from another section. `sort` is unchanged.
- Failing tests: sort stays Activity; moving in from another section; the agent is already first.

B5. **Focus split** (new `LeoSectionFocus.swift`, pure).
- `split(stored: [String], shown: [String]) -> (focus: String?, helpers: [String])`.
  - `shown` is the visible members in sorted order.
  - `focus` is the first entry of `stored` that is in `shown`.
  - `helpers` is `shown` minus `focus`.
- Failing tests (`LeoSectionFocusTests`):
  - Under each sort mode, focus is the first manual member.
  - A Needs You member (absent from `shown`) is skipped, and focus returns to it when it is back.
  - An empty section.
  - **Motion invariant:** 20 activity snapshots under `.activity` with helpers changing state; the focus agent is constant in every frame.

- **Verify:** `swift test --package-path Packages/LeoKit --filter 'LeoSectionStyle|LeoSectionLayoutModel|LeoSectionOperation|LeoSectionFocus|LeoSectionEvent|LeoSectionLayoutClient'`

### Mac (paths under `macos/Sources/Features/Leo/Sidebar/`)

M1. **Layout kind replaces density checks.** Behavior stays the same for rows and tiles.
- Change these call sites to use `style.layoutKind`:
  - `LeoSidebarView.swift:28` and `:484`
  - `LeoSidebarModel+Sections.swift:22-23`: `tileAgentIDs` becomes `gridAgentIDs` (non-collapsed `.grid` sections)
  - `LeoSidebarScrollTarget.swift:11-23`
  - `LeoSidebarView+OffscreenAttention.swift:15,17,49,180`
  - `LeoTerminalsSectionExit.swift:90,101-104`
  - the selection list-write guard at `LeoSidebarView.swift:470-479`
- Failing test (`LeoSidebarSectionsModelTests`): chips and focus members are in `gridAgentIDs`; compact members aren't; the scroll target for a chips agent is its section's tiles row.
- `LeoSidebarTileNavigationTests` and `LeoSidebarSectionDragTests` must pass unchanged.

M2. **"Style ▸" menu** (`LeoSidebarView+Sections.swift:69-76`).
- New `LeoSectionStylePresentation.menuItems(current:supportsStyle:)`, mirroring `LeoSectionSortPresentation`.
- Items carry a checkmark, an `isEnabled` flag, and the tooltip "Update leo on this machine". They send `.setStyle`.
- Failing tests (`LeoSectionStylePresentationTests`): checkmark per style; the three new items disabled when `!supportsStyle`; an unknown style checks its density fallback.

M3. **"Make Focus Agent".**
- Add it to the agent menu (`LeoAgentRow.swift:245-251` and `Integration/LeoSidebarArrangementMenuActions.swift:55,104`).
- It shows only in a Focus section, and not on the current focus agent. It sends `.makeFocus`.
- Failing test: in `LeoSectionMenuBuilderTests`, or a new presentation test.

M4. **Drop onto the card.**
- `LeoSectionDrop.Target` (`LeoSectionDrop.swift:11-17`) gains `.focusCard(host:, sectionID:)`.
- `operation(…)` maps it to `.makeFocus` in any sort. This is the spec's exception to the sorted-section rules.
- Attach the card's drop target the same way as `LeoSectionMemberModifier` (`LeoSidebarView+Sections.swift:101-106`).
- Failing tests (`LeoSidebarSectionDragTests`):
  - A card drop in a section sorted by Activity → `.makeFocus`, sort kept.
  - A drop on a helper tile behaves as tiles do today.
  - A card drop from another section → moves the agent in as focus.

M5. **Views.** Layout styling is TDD-exempt. The logic in them is test-first.
- **Compact:** `LeoAgentRowView` gets a compact presentation flag that hides the detail line. Height comes from `LeoAgentRowMetrics` (24 pt). The tooltip carries the detail line and the progress percent. Dispatch child rows stay.
  - Test (`LeoAgentRowHeightTests`): compact height is smaller than the rows height and at least the name line. This checks the invariant, not pixel values.
- **Chips:** new `LeoAgentChip.swift`, built from glyph/dot/badge subviews extracted out of `LeoAgentTile.swift:43-65` (the extraction must not change tile behavior). Laid out in `LeoTileFlowLayout`.
  - Test-first on `columns(width:…)` (`LeoAgentTile.swift:90`) with chip metrics: 2 columns at 200 and 220 pt, 3 at 300 pt.
- **Focus:** new `LeoFocusCardView` (glyph, name, 3-line detail, task bar) plus helper `LeoAgentTileView`s in one list row, the way `tileRows` works (`LeoSidebarView.swift:512-527`). It uses `LeoSectionFocus.split`. A selected chip or card gets the accent fill.
- **VoiceOver:** a shared `LeoAgentAccessibility.value(row:)` that covers state, unread, progress and detail. The card's label adds "focus agent".
  - Failing tests first for both strings.

M6. **Keyboard.** `LeoSidebarArrowKeys` and `LeoSidebarKeyStep` walk grid sections in display order: card first, then helpers or chips in reading order.
- Failing test (`LeoSidebarTileNavigationTests`): the arrow keys reach the card and then every chip.

- **Verify (per step):** run the touched suites with `cd macos && DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild test -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -skipMacroValidation CODE_SIGNING_ALLOWED=NO -only-testing:GhosttyTests/<Suite> -parallel-testing-enabled NO`, then `swiftlint lint --strict`. Run builds under `heavy`, in the background.
- **GUI (M5 done):** against the scratch daemon from A's branch, one section in each of Compact, Chips and Focus at 220 and 300 pt, light and dark: 12 shots.
  - Capture with Peekaboo, `--capture-engine cg` (memory `gui-verification-constraint`).
  - Inspect every image before posting it (memory `inspect-every-screenshot`).
  - Follow the keystroke-safety memory: filter to scratch agents only.
  - Add one shot against bundled leo 0.92.1 showing the disabled items.

### iOS (`ios/`)

I1. **Snapshot builder** (`LeoFeatures/.../Models/AgentsSnapshotBuilder.swift`).
- `AgentsListSection.density` (lines 6-42) becomes `style: LeoSectionStyle`.
- A Focus section carries `focus: AgentRef?` plus helpers, from `LeoSectionFocus.split`, applied after the sort at lines 85-87. The ungrouped block stays `.rows`.
- Failing tests (`AgentsSnapshotBuilderTests`): the style is carried through; under `.activity` focus is the first manual member and the helpers are sorted; ungrouped stays rows.

I2. **Layout** (`Agents/AgentsViewController.swift:64-105, 110-160, 196-211`).
- A pure `AgentsLayoutPlan.sections(for:)` maps each block to layout sections:
  - Focus becomes **two** diffable sections: a full-width hero section with the header, then a helpers section with orthogonal horizontal scrolling. `AgentsListSection.ID` gains a helpers variant.
  - Chips: a 2-column grid of a new `AgentChipCell`, 44 pt.
  - Compact: list config; `AgentCell` in a compact mode with no subtitle, 44 pt, unread or time as the trailing accessory.
- Restyle detection (lines 196-199) watches `style`.
- Failing tests:
  - `AgentsLayoutPlanTests` (LeoFeatures): section kinds per style; Focus splits into two.
  - `LeoTests/AgentCellTests`: compact mode has no subtitle and a height of at least 44 pt.
- No snapshot library; see Undecided 5.

I3. **Live update.** Failing test (`FleetSectionsTests`): a `sidebar_layout_changed` event that changes only `style` updates that section's style in state.

- **Verify:**
  - `cd ios/LeoFeatures && swift test --filter 'AgentsSnapshotBuilder|AgentsLayoutPlan|FleetSections'`
  - `cd ios && xcodebuild … -only-testing:LeoTests/AgentCellTests` (simulator)
  - Simulator screenshots of each style, light and dark, against the scratch daemon.

## Integration gate (orchestrator)

G1. A fresh-context review of each PR or range:
- Part A → `review`.
- LeoKit → `review.concurrency`: it touches data integrity, because every PUT can now overwrite stored fields.
- Mac and iOS → `review`.
- Severity bar: fix P0/P1 and anything a real user can hit.

G2. **Compatibility matrix:**
- new app with new daemon
- new app with bundled 0.92.1: items disabled, no 400s
- current release app with new daemon: sections render their density fallback, and a density change clears the style

G3. **Cross-device:** change the style on the Mac; the iOS Agents tab updates over SSE without a restart.

**Motion:** a windowed capture of a Focus section sorted by Activity, with stub helpers changing state. The frame trace shows the card never changes agent.

G4. Run the full LeoKit, Mac and iOS suites under `heavy` (check the load average first). Mark the `bump/leo-*` PR as a release prerequisite.

## Undecided by the spec (planner defaults, accepted by the orchestrator; all reversible)

1. **Unknown density round-trip.** The spec says an unknown density decodes as rows. If the app also *sent* `rows` back, a future daemon would see a density change and clear that section's style. Default: display it as rows and encode the raw value (B2).
2. **Daemon "unset" marker.** `""` is a valid explicit style, so the store needs a separate flag. Default: a `styleGiven []bool` argument on `Store.Put` (A2). The implementer may choose an equivalent shape.
3. **When to clear the style.** A PUT that omits `style` clears it only if `density` differs from the stored value, compared byte-for-byte. A PUT that sends `style` explicitly is never cleared.
4. **iOS Focus uses two collection sections.** An orthogonally scrolling helper row can't share a layout section with the full-width hero cell.
5. **No iOS snapshot library.** Builder, layout-plan and cell tests plus simulator screenshots; adding swift-snapshot-testing would be scope growth.
6. **Disabled-item tooltip.** SwiftUI context menus may not show `.help` on a disabled item. If it doesn't render, M2 bridges to `NSMenuItem.toolTip`. Check it in the GUI shot.
7. **Chips below 200 pt** drop to 1 column.
8. **Make Focus Agent while `agents[0]` is in Needs You.** The chosen agent becomes `[0]` and the Needs You agent moves to `[1]`, so it does not get the card back when it returns. This follows from the manual-first rule.
9. **New sections.** They inherit style capability from their siblings (B3), so the menu isn't disabled until the round-trip completes.

## Risks

- **Overwriting stored fields.** Every PUT now writes whole sections. B2's raw round-trip, plus omitting `style` on old daemons, keeps the app from clobbering what a newer or older client stored. G2 is the check.
- **Wide refactor in M1.** Every density call site changes. Behavior must stay neutral for rows and tiles; the existing tile navigation, drag and churn suites are the guard.
- **Pane shuffling on iOS.** Focus helpers in an orthogonal section can reset their scroll offset when the snapshot reloads. Reconfigure items instead of reloading the section when only state changes.
