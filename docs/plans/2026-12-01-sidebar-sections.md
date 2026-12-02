# Sidebar Sections: Implementation Plan

**Spec:** `docs/specs/2026-12-01-sidebar-sections.md` (source of truth) · **Date:** 2026-12-01
**Platform call:** both Mac and iOS. The layout model, operations, grouping, migration and suggestion logic, and client all live in LeoKit. Mac and iOS each keep only their UI and glue. They differ in four ways: iOS has no section editing, no tooltip, no drag, and no migration or suggestion.

## Phases and parallelism

| Phase | Repo | Depends on | Parallel with |
|---|---|---|---|
| 1 Daemon PR | leo | — | 2 |
| 2 LeoKit | leoterm `Packages/LeoKit` | wire contract below | 1 |
| 3 Mac UI | leoterm `macos/` | 2 merged | 4 |
| 4 iOS | leoterm `ios/` | 2 merged | 3 |
| 5 E2E gate | both | 1 built from PR branch, 3, 4 | — |

Phases 1 and 2 start together against the contract below. Phases 3 and 4 run concurrently once Phase 2 is on main. Unit tests in Phases 3 and 4 use stubbed clients. Only Phase 5 needs a real daemon, and that can be a scratch daemon built from the Phase 1 PR branch before it is released.

## Wire contract

**Routes.** Each route is registered on both servers. The handler functions are shared, following the existing `AgentAppearanceHandler` pattern.
- Socket mux, `internal/daemon/server.go`: `GET /sidebar/layout` and `PUT /sidebar/layout`. The Mac reaches every machine through this mux.
- Web `apiMux`, `internal/web/web.go`: `GET /api/v1/sidebar/layout` and `PUT /api/v1/sidebar/layout` (iOS). Wrap them with the same auth wrappers the agent move and appearance routes use (`requireOperator` for GET, `requireOperatorToken` for PUT), so paired iOS devices can write.

**GET 200** (existing `apiResponse` envelope):
```json
{"ok":true,"data":{"rev":7,"sections":[
  {"id":"5C1E…-UUID","name":"Assistants","density":"tiles","agents":["home","health","trader"]},
  {"id":"9A0B…-UUID","name":"Pinned","density":"rows","agents":["leo-app"]}]}}
```
A daemon that has never stored a layout returns `{"ok":true,"data":{"rev":0,"sections":[]}}`.

**PUT request:** `{"base_rev":7,"sections":[…same Section shape…]}`
- **200:** `{"ok":true,"data":{"rev":8,"sections":[…as stored, names trimmed…]}}`
- **409:** `{"ok":false,"code":"conflict","error":"stale base_rev","data":{"rev":9,"sections":[…]}}`. Built with `ConfigError{Status:409, Data: layout}`.
- **400:** `{"ok":false,"code":"invalid_layout","error":"<human message>"}`. Returned for:
  - duplicate ids, or an empty or non-UUID id
  - a trimmed name outside 1–40 characters
  - `density` other than `rows` or `tiles`
  - an agent name that is empty or appears in two sections
  - more than 20 sections, or more than 200 agents in total
  - unknown fields, or a body over 64 KiB

  Unknown agent names are accepted, because an agent can be deleted while a PUT is in flight.
- **Old daemon:** 404, or the feature flag below is absent.

**Revision rules**
- `rev` increases by exactly 1 on every stored change: a PUT, a prune, or a rename.
- A no-op prune, where the agent is in no section, does not bump `rev` and publishes no event.
- The first PUT with `base_rev:0` against the empty layout stores `rev:1`.

**Change stream (SSE `/api/v1/events` and the socket event stream, via `observe.Bus.Publish`)**
```
event: sidebar_layout_changed
data: {"seq":1234,"at":"2026-12-01T…Z","rev":8,"sections":[…]}
```
- Published after every stored change: PUT, prune and rename.
- The full layout is carried in the event, so clients do not refetch.
- Clients drop any event whose `rev` is ≤ their current `rev`.
- Capability: add `"sidebar_layout"` to `observe.Features()` (`internal/observe/event.go:154`). Clients gate on this flag first and treat a 404 the same as a missing flag.

**Storage:** `<HomePath>/state/sidebar_layout.json`, holding `{rev, sections}`. Writes are atomic (temp file + fsync + rename, mode 0600, the same as `agentstore.replaceFile`) and serialized under one mutex.

## Phase 1: Daemon (leo repo; PR reviewed and merged by the `leo` agent)

**1.1 Store package `internal/sidebarlayout`**
- Interface: `type Layout struct{Rev int; Sections []Section}`, `type Section struct{ID, Name, Density string; Agents []string}`, and `func Open(homePath string, pub observe.Publisher) (*Store, error)`.
- Methods:
  - `Get() Layout`
  - `Put(baseRev int, sections []Section) (Layout, error)`, which returns `*ConflictError{Current Layout}` or `*ValidationError`
  - `RemoveAgent(name string)`
  - `RenameAgent(old, new string)`
- `func Validate([]Section) error` holds the spec limits as named constants.
- Failing test first: `TestStore_PutStaleBaseRevReturnsConflictWithCurrent`, then one test per case:
  - empty file returns rev 0
  - rev bumps by 1
  - persists across `Open`
  - each validation rule
  - names are trimmed
  - prune removes the agent and bumps rev
  - prune of an absent agent is a no-op without an event
  - rename
  - an event is published on change, using a fake `Publisher`
- Verify: `go test -race ./internal/sidebarlayout/`

**1.2 Event type.** Add `EventSidebarLayoutChanged = "sidebar_layout_changed"` and `SidebarLayoutChangedPayload{Meta; Rev; Sections}` in `internal/observe/event.go`, and add `"sidebar_layout"` to `Features()`.
- Failing test: a features test asserting the flag, plus a payload JSON-shape test.
- Verify: `go test -race -run 'Features|SidebarLayout' ./internal/observe/...`

**1.3 Handlers** in `internal/web/handlers_sidebar_layout.go`: `SidebarLayoutGetHandler(s SidebarLayoutService) http.HandlerFunc` and `SidebarLayoutPutHandler(...)`. The service is an interface so tests can inject it. Register both on the socket mux and on `apiMux` with the auth above.
- Failing test: `TestSidebarLayoutPut_StaleRev409CarriesCurrentLayout`. Then:
  - GET returns rev 0 when empty
  - PUT returns 200 with the new rev
  - 400 envelope
  - oversize body
  - web PUT without an operator token returns 403
  - socket route is reachable
- Verify: `go test -race -run TestSidebarLayout ./internal/web/ ./internal/daemon/`

**1.4 Lifecycle hooks.** Inject a small interface `AgentNameObserver{AgentRemoved(name); AgentRenamed(old,new)}` into `agent.Manager`. This avoids an import cycle.
- Call `AgentRemoved` right after `agentstore.Remove` in `Manager.Delete` (`internal/agent/manager.go:~2083`).
- Call `AgentRenamed` after a successful `agentstore.Rename` in `Manager.Rename` (`:2225`).
- Wire the store in during daemon construction.
- Failing test: `TestManagerDelete_NotifiesNameObserver` and `TestManagerRename_NotifiesNameObserver` with a fake observer, plus one daemon-level test: DELETE an agent, then GET the layout, and the agent no longer appears.
- Verify: `go test -race -run 'NameObserver|SidebarLayout' ./internal/agent/ ./internal/daemon/`

**1.5 Docs and PR**
- Add a contract section to `docs/specs/2026-07-31-observability-api.md` for the event and flag, and a new `docs/specs/2026-12-01-sidebar-layout.md` for the routes.
- Add a `CHANGELOG.md` entry under `[Unreleased] › Added`.
- Gate: `make test` (run with `heavy` if it exceeds ~2 min), then open the PR and hand it to the `leo` agent for review and merge. Do not merge it yourself.

## Phase 2: LeoKit (`Packages/LeoKit`)

Name the types to avoid a clash with the Mac `LeoSidebarLayout` enum. New folder `Sources/LeoKit/Sections/`.

**2.1 Model.** Add `LeoSectionLayout{rev: Int; sections: [LeoAgentSection]}`, `LeoAgentSection{id: String; name: String; density: LeoSectionDensity; agents: [String]}`, and `enum LeoSectionDensity: String {rows, tiles}`. All are Codable, Equatable, Sendable, Identifiable, with `base_rev` in CodingKeys.
- Add `static let empty` and `func section(containing name: String) -> LeoAgentSection?`.
- Failing test: decode the contract JSON verbatim, and round-trip the PUT body.

**2.2 Pure operations**
- Interface:
  - `enum LeoSectionOperation { case moveAgent(String, toSection: String, index: Int?), removeAgent(String), create(id: String, name: String, density: LeoSectionDensity, agents: [String], index: Int?), rename(id: String, name: String), setDensity(id: String, LeoSectionDensity), moveSection(id: String, toIndex: Int), delete(id: String) }`
  - `extension LeoSectionLayout { func applying(_ op: LeoSectionOperation) throws(LeoSectionError) -> LeoSectionLayout; func validated() throws(LeoSectionError) }`
- Behavior:
  - `moveAgent` removes the agent from any other section first. That keeps the at-most-one invariant.
  - `create` with agents takes those agents out of their current sections.
  - An op that names a missing section throws `.sectionMissing`. That can happen after a 409 when another client deleted the section.
  - Validation mirrors the daemon's rules, using the same constants.
- Failing test: `moveAgentBetweenSectionsKeepsAtMostOneMembership`. Then one test per op and edge case:
  - index clamped
  - move to the same section reorders it
  - delete returns members to no section
  - each validation limit
  - missing section throws

**2.3 Grouping (shared by Mac and iOS)**
- Interface: `enum LeoSectionGrouping { static func groups(agentNames: [String], layout: LeoSectionLayout, excluded: Set<String>) -> (sections: [(LeoAgentSection, members: [String])], ungrouped: [String]) }`
- Behavior:
  - Sections keep stored order and stored member order.
  - Names of agents that don't exist are dropped.
  - `excluded` holds Needs You agents. They are taken out of their section and left to the caller.
  - Ungrouped keeps the input order.
- Failing test: `needsYouAgentLeavesItsSectionWhileAttentionIsUp`, plus stale names ignored and stored order kept.

**2.4 Migration and suggestion**
- `enum LeoSectionMigration { static func plan(server: LeoSectionLayout, localPins: [String]) -> Plan }`, where `Plan` is `.nothing`, `.put(LeoSectionLayout)` or `.clearLocalOnly`.
  - `rev == 0` with pins: put a "Pinned" `rows` section with a new UUID.
  - `rev > 0`: clear local only.
  - No pins: nothing.
- `static func assistantSuggestion(agents: [LeoAgent], layout:, minimum: Int = 3) -> [String]?`: returns the agents with `repo == nil` that are in no section, or nil when there are fewer than the minimum.
- Failing tests: one per branch, plus "repo-bound agents are never suggested".

**2.5 Client and retry**
- `protocol LeoSectionLayoutClient: Sendable { func fetchLayout() async throws -> LeoSectionLayout?; func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout }`
  - `fetchLayout` returns nil for 404, meaning unsupported.
  - `putLayout` throws `LeoSectionLayoutError.conflict(current:)` on 409.
- Conformances: extensions on `LeoSocketDaemonClient` (`/sidebar/layout`) and `LeoWebDaemonClient` (`/api/v1/sidebar/layout`). Decode the 409 `data` the way `LeoConfigHTTPClient` does.
- Writer: `struct LeoSectionLayoutWriter { func apply(_ op: LeoSectionOperation, to current: LeoSectionLayout, via client: any LeoSectionLayoutClient) async throws -> LeoSectionLayout }`
  - On a conflict, apply `op` to `current` from the 409 and retry once.
  - If the retry also fails, throw `.retryFailed(server: LeoSectionLayout?)` so the caller can adopt the server's version.
- Failing test: `writerReappliesOperationOnConflictAndRetriesOnce`, using `FakeWebTransport` and a fake socket transport. Also cover:
  - a second 409 throws carrying the server layout
  - 400 surfaces the message
  - 404 on fetch returns nil
  - op invalid after the conflict throws `.sectionMissing` without retrying

**2.6 Events and feature flag**
- Add `LeoObserveEvent.sidebarLayoutChanged(LeoSectionLayout)` and its branch in `LeoActivityClient.decode` (`Observe/LeoActivityClient.swift:328`).
- Add a `sidebarLayout` flag to `LeoDaemonFeatures` (`Observe/LeoDaemonFeatures.swift`).
- Failing test: decode the contract SSE frame, plus feature parsing.

Verify each step with `swift test --package-path Packages/LeoKit --filter 'LeoSection'`, then `swiftlint lint --strict` in `Packages/LeoKit`.

## Phase 3: Mac (`macos/Sources/Features/Leo/Sidebar`)

Run targeted tests from `macos/`:
- Build: `heavy xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc -skipMacroValidation -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO`. Run it in the background.
- Test: `xcodebuild test-without-building … -only-testing:GhosttyTests/<Suite> -parallel-testing-enabled NO`
- Build with Xcode 26.3; see the memory note `leo-build-toolchain`.

**3.1 Per-host layout state**
- Add `layouts: [LeoHostID: LeoSectionLayout]` to the model. The value is absent when the host's daemon is unsupported.
- `LeoSidebarFeed` fetches the layout after `hello`, but only when the `sidebarLayout` feature is present. It refetches after `gap` or a reconnect, and applies `.sidebarLayoutChanged` only when `rev` is higher.
- Clients come from `LeoMachineClients.daemon(for:)` as `LeoSectionLayoutClient`, injected.
- Failing test, in `LeoSidebarFeedTests`: `layoutEventWithHigherRevReplacesLayout`; also an older rev is ignored and no fetch happens without the feature.

**3.2 Grouping and old-daemon fallback**
- Extend `LeoSidebarLayout.sectionID(of:preferences:)` and `sections(rows:query:preferences:host:)` (`LeoSidebarLayout.swift:56-103`) to take `LeoSectionLayout?`.
- Section ids become `section:<uuid>`.
- Rank order: needs-you, then user sections in stored order, then the existing auto groups. The local `sectionOrder` (B-438) keeps ordering the auto groups among themselves only.
- A user section with no visible members still renders its header, so it can take drops.
- When the layout is nil, keep today's `pinned` path unchanged.
- Failing test, in `LeoSidebarGroupingTests` or a new `LeoSidebarUserSectionsTests`: `userSectionsSitBetweenNeedsYouAndAutoGroupsInStoredOrder`. Also:
  - `nilLayoutKeepsLocalPinnedSection` (the fallback)
  - with a filter active, the result is still one flat list

**3.3 Tiles rendering**
- New `LeoAgentTile.swift`, `LeoAgentTileGrid.swift`.
- A `tiles` section renders as one `List` row holding a wrapping flow layout (SwiftUI `Layout`). Each tile reuses:
  - `leadingEmoji`, with initials as the fallback
  - `barColor` as the accent
  - `LeoAgentStateSymbolView` for the status dot
  - `LeoUnreadCountBadge` and attention colors
  - dimming for stopped agents
  - `.help(name + detail)` for the tooltip
- Selection highlight comes from model selection. Click and context menu reuse `LeoAgentRow`'s actions.
- Update the row-count math (`LeoSidebarView+SectionOrder.swift` `rowCounts`/`rowOffset`, `LeoSidebarListRows`, `LeoSidebarViewportTracker`) so that a tiles section counts as 1 table row and maps each member agent to that row.
- Keyboard and Jump order (`visibleRows`/`orderedRows`) still list every agent.
- Failing test, in `LeoSidebarListRowsTests`: `tilesSectionOccupiesOneTableRowAndMapsMembersToIt`; also offscreen attention resolves to the tile row. The tile visuals are UI styling, so no test-first; verify them with a screenshot.

**3.4 Move to Section menu**
- Replace Pin/Unpin in the row context menu (`LeoAgentRow.swift:212`) and the menu bar (`LeoSidebarArrangementMenuActions.swift:8-35`, `LeoMenuCommands.swift:74,100`) with "Move to Section ▸": one item per section, a separator, "New Section…", then "Remove from Section".
- Pin/Unpin stays only when the host's layout is nil.
- All writes go through `model.applySectionOperation(_:host:)`, which wraps `LeoSectionLayoutWriter`. Its behavior:
  - optimistic local apply
  - roll back to the server layout on failure
  - show an error using the sidebar's existing error surface (the implementer locates it)
- Failing test: `menuOffersSectionsThenNewThenRemove`, `menuFallsBackToPinWithoutLayout`, and a model test: a failed write keeps the server version and surfaces an error.

**3.5 Section header menu and dialogs**
- Header context menu: Rename (sheet with a text field, using the 1–40 validation), Density ▸ Rows/Tiles (checkmark on the current one), Delete.
- Delete confirms when the section is non-empty. Use an `NSAlert`-backed confirmation, not a SwiftUI `.alert`; see memory `settings-sidebar` for the SwiftUI alert lesson.
- "New Section…" uses the same sheet and then moves the agent into the new section.
- Failing test: model-level tests for `deleteNonEmptyRequiresConfirmation` and that rename trims.

**3.6 Drag and drop**
- New UTType `studio.blackpaw.leo.sidebar-agent`, exported in Info.plist, with an in-process payload modeled on `LeoSidebarSectionDrags`.
- Drops:
  - on a row or tile position in a user section → `moveAgent(index:)`
  - on an auto group → `removeAgent`
- Header drag among user sections → `moveSection`. Existing auto-group header drag stays local.
- Cross-machine drops are rejected; moving agents between machines stays with the existing Move flow.
- Failing test, in `LeoSidebarSectionDragTests`: `dropOnAutoGroupRemovesFromSection`, `crossHostDropRejected`, and `headerDropBetweenUserSectionsEmitsMoveSection`.

**3.7 Migration and suggestion**
- `LeoSidebarPreferences` gets new fields, decoded leniently:
  - `sectionsMigratedHosts: Set<LeoHostID>`
  - `dismissedAssistantSuggestionHosts: Set<LeoHostID>`
- The first successful fetch per host runs `LeoSectionMigration.plan` against the local pins for that host, filtered from the global `pinned` set by host. It then clears only those pins and marks the host.
- The inline suggestion row uses the existing `machineNote`-style row inside the machine group: "Group N assistants as tiles?" with [Create] and [Not now].
- Collapsed state for a user section reuses the per-host `collapsed[host]` keyed by `section:<uuid>`.
- Failing test: `migrationPutsPinnedSectionOnceAndClearsThatHostsPinsOnly`, `existingServerLayoutClearsPinsWithoutMerging`, `suggestionHiddenAfterDismissPerHost`.

**3.8 Gate.** Run the full `GhosttyTests` with `heavy` in the background, then `swiftlint lint --strict --fix`. Fresh-context `review` of the diff.

## Phase 4: iOS (`ios/`)

**4.1 DaemonClient and session state**
- Add closures `sectionLayout(DaemonID) async throws -> LeoSectionLayout?` and `putSectionLayout(DaemonID, Int, [LeoAgentSection]) async throws -> LeoSectionLayout` to `LeoFeatures/.../Dependencies/DaemonClient.swift`. The live value is backed by the `LeoWebDaemonClient` conformance.
- Add `DaemonSession.layout: LeoSectionLayout?`. Fetch it on `.connected` and on `.refreshRequested`. `DaemonSession.apply(.sidebarLayoutChanged)` replaces it when `rev` is higher.
- Failing test (TestStore): `connectedDaemonWithFeatureLoadsLayout` and `layoutEventUpdatesSession`.
- Verify: `cd ios/LeoFeatures && swift test --filter Fleet`

**4.2 Move reducer**
- `Fleet.Action.moveToSection(AgentRef, sectionID: String?)`: nil means remove from the section. It runs `LeoSectionLayoutWriter`, then dispatches `.sectionLayoutWritten` or `.sectionLayoutWriteFailed(server:)`. A failure adopts the server layout and sets an alert state.
- Failing test: `moveToSectionRetriesOnceOnConflict` and `failedMoveKeepsServerLayoutAndAlerts`.
- Verify: `swift test --filter FleetSectionMoveTests`

**4.3 Agents tab rendering**
- The diffable section id becomes `daemonID` plus `section:<uuid>` or `ungrouped`, computed with `LeoSectionGrouping`. iOS has no Needs You group, so `excluded` is empty.
- Daemon header appears on the first sub-section of each daemon. The visibility rule stays: shown only when there is more than one daemon.
- Each user section gets a small section-name header.
- `makeLayout()` returns an adaptive grid group for `tiles` sections, with a new `AgentTileCell` using the `AgentRowTile` image and a one-line name caption. `rows` sections use the existing list.
- Empty user sections are hidden on iOS.
- Test: a pure snapshot-mapping function, `AgentsSnapshotBuilder`, tested in `ios/LeoTests` with `tilesSectionYieldsGridSectionUnderDaemonHeader`. Visual verification by simulator screenshot.

**4.4 Long-press menu**
- In `AgentContextMenu.elements(for:offering:store:)` (`:49`), add "Move to Section ▸" listing the sections and "Remove from Section" (only when the agent is in one).
- Hidden when `layout == nil`.
- Extend `Offering` accordingly.
- Failing test: `AgentContextMenuTests.sectionMenuListsSectionsAndRemove` and `noSectionMenuForOldDaemon`.

**4.5 Gate.** Run `xcodegen` if files were added (CI checks for drift). Build: `heavy xcodebuild build-for-testing -project Leo.xcodeproj -scheme Leo -destination 'platform=iOS Simulator,name=<SIM>'`. Then `test-without-building -only-testing:LeoTests/...`. Fresh-context `review`.

## Phase 5: E2E gate (orchestrator)

1. Start a scratch daemon built from the Phase 1 branch, following memory `isolated-leo-daemon-recipe`: `-c`, scratch cwd, its own `TMUX_TMPDIR`, short socket path, and the web port set before spawning. Use stub agents: 3 repo-less and 2 repo-bound.
2. Mac debug app with its own bundle id. Check that:
   - local pins migrate into a "Pinned" section
   - the suggestion appears, and Create makes a tiles section
3. Pair the iOS simulator to the scratch daemon's web API. Move an agent on iOS; the Mac updates through the event.
4. Screenshots of the Mac tiles section and the iOS Agents tab, audited at native pixels before posting (memory `inspect-every-screenshot`). Avoid blind keystrokes (memory `debug-app-keystroke-safety`).

## Risks

- **Tiles inside a single `List` row.** This is the riskiest Mac piece: row-index math, the viewport tracker, keyboard selection and focus rings all assume one agent per row. If 3.3's test shows the mapping can't be made clean, the fallback is one `List` row per line of tiles, with column count from the sidebar width. That is width-dependent but keeps one selection tag per row line. Decide inside 3.3 and don't stack fixes.
- **iOS write auth.** Verify that a paired-device token passes the PUT route's wrapper; match whatever `move` uses. If it doesn't pass, iOS writes return 403.
- **Optimistic Mac updates against events.** An event arriving between the optimistic apply and the PUT response must not regress. The rev-monotonic rule covers this; the 3.4 model test asserts it.
- **Phase 5 timing.** E2E depends on the leo PR branch building locally. Release of the Mac or iOS apps waits on a leo release that includes Phase 1; until then, the fallback path is what users see.

## Open questions (not settled by the spec)

1. **Agent rename.** The daemon has `Manager.Rename`. This plan renames the agent inside the layout, so it keeps its section, rather than pruning it. Confirm.
2. **Moving an agent to another machine.** The source daemon's delete prunes it, and it lands in no section on the destination. Accept for v1?
3. **⌥⌘P shortcut.** Pin/Unpin's shortcut has no clear equivalent. Plan: drop it on layout-capable hosts and keep it for the old-daemon fallback.
4. **iOS tile caption.** Plan: a one-line name under each tile, because iOS has no tooltip. Confirm, or go emoji-only to match the Mac.

## Resolved (orchestrator, 2026-12-01)

1. Rename keeps the agent in its section (layout entry renamed, not pruned).
2. Moving an agent to another machine: it lands in no section on the destination. Accepted for v1.
3. ⌥⌘P: dropped on layout-capable hosts; kept for the old-daemon Pin fallback.
4. iOS tiles get a one-line name caption (no tooltip on iOS).
