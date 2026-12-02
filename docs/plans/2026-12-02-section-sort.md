# Plan: Section Sort

Spec: docs/specs/2026-12-02-section-sort.md

Plan below for `docs/specs/2026-12-02-section-sort.md`. It has 4 tracks. Daemon and LeoKit can start in parallel. Mac and iOS start once LeoKit lands, and they can run in parallel with each other. Only open question: where the drop operation puts section members that aren't on screen (my default is in the last step of the LeoKit section).

**Daemon** (leo @ 605880c1, one PR for the `leo` agent; implement at medium effort)
1. **`sort` on sections.** Add `Sort string \`json:"sort"\`` to `observe.SidebarSection` (`internal/observe/event.go:280`) and `sidebarlayout.Section`. Add `SortManual|Name|Activity|Status|Created` constants and a check in `Validate` (`internal/sidebarlayout/validate.go`). `normalize` turns `""` into `manual`, so old files read as manual.
   - Failing tests first, in `store_test.go`: an unknown sort is a `ValidationError`, and a stored layout with no sort reads back as `manual`.
2. **A PUT that omits `sort` keeps the stored value.** Change `decodeSidebarLayoutPut` (`internal/web/handlers_sidebar_layout.go:92`) to decode into a wire type with `Sort *string`. Nil goes to the store as "unset". Inside `Store.Put`, while holding the lock, fill unset values from the stored section with the same id (compare case-insensitively, like `Validate`), or `manual` for a new id. Doing it under the lock avoids racing another write.
   - Failing tests: (a) a PUT with no `sort` on an existing id keeps `name`; (b) a new id gets `manual`; (c) `sort:"bogus"` → 400.
   - Confirm the socket route uses the same decoder. If it has its own, cover it too.
3. **`spawned_at` on the agent list.** Add `SpawnedAt *time.Time \`json:"spawned_at,omitempty"\`` to `agent.Record` (`internal/agent/manager.go:506`). It has to be a pointer because `omitempty` doesn't omit a zero `time.Time`. Fill it on every path that builds a list row: `manager.go:1304`, `manager.go:1329`, and `resolve.go:195-201`. Note that `started_at` is the restart time for running agents, which is why a separate field is needed.
   - Failing test: a running agent that has restarted lists `spawned_at` equal to its first spawn, in both `/agents` and `/api/v1/agents`.
- **Verify:** `go test ./internal/sidebarlayout/... ./internal/web/... ./internal/agent/...`, plus `go vet ./...`.

**LeoKit** (high effort; this is the shared core)
4. **`LeoSectionSort` type** (new file in `Sections/`): `manual, name, activity, status, created`.
   - `LeoAgentSection.sort` decodes a missing value as `.manual`.
   - Keep the raw string for unknown values and encode it back unchanged. That way an older app never overwrites a mode added by a newer daemon, which matches what the daemon does on its side. An unknown value displays as Manual.
   - Always encode `sort` in `LeoSectionLayoutPutBody`.
   - Failing tests (`LeoSectionSortCodingTests`): missing → manual; unknown → shown as manual, round-trips raw; the PUT body includes `sort`.
5. **`LeoAgent.spawnedAt: String?`** (`Models/LeoModels.swift:55`, next to `startedAt`), decoded with `decodeIfPresent`. Failing decode test.
6. **Shared ordering** (new `Sections/LeoAgentOrdering.swift`, pure):
   - `struct LeoAgentSortKey { name, displayName, lastActivity: Date?, activeSince: Date?, status: LeoAgentSortStatus (.needsYou/.working/.runningOrIdle/.stopped), spawnedAt: Date? }`
   - `ordered(_:by: LeoSectionSort) -> [String]` follows the spec table. Name sort uses `localizedCaseInsensitiveCompare`, then name. Missing times go last.
   - `activityOrdered(_:)` holds the moved active-streak tier: active rows first, then `activeSince ?? lastActivity` newest first, then name.
   - The global sort's "no row has a time → keep input order" rule (D-073) stays in the Mac caller. The spec says a section sorted by activity puts agents with no time last.
   - Failing tests (`LeoAgentOrderingTests`): each mode, ties, missing times, and a churn case (a streak holds its place when `lastActivity` ticks).
7. **`.setSort(id:, LeoSectionSort)`** in `LeoSectionOperation.applying`. It must not touch `agents`. Failing test: switching Name → Manual restores the previous `agents` order.
8. **`.reorderSorted(id:, agent:, toIndex:, shown: [String])`**, the operation a future drag calls. It sets `sort = .manual` and `agents = shown with the move applied`, then appends any stored members not in `shown` in their stored order. Those are Needs You agents and agents that were deleted. If they were dropped instead, a Needs You agent would silently leave its section.
   - Failing tests: (a) the dropped order matches the order shown; (b) an excluded member is kept; (c) a `.moveAgent` from another section into a sorted section keeps the sort.
- **Verify:** `swift test --package-path Packages/LeoKit --filter 'LeoSectionSort|LeoAgentOrdering|LeoSectionOperation'`

**Mac** (after LeoKit; medium effort)
9. **Global sort uses the shared rule.** `LeoSidebarLayout.sorted` (`LeoSidebarLayout.swift:29`) maps rows to `LeoAgentSortKey` and calls `LeoAgentOrdering.activityOrdered`, keeping its D-073 guard. There is no new test: `macos/Tests/Leo/LeoSidebarSortChurnTests.swift` must pass unchanged.
10. **Sections render in their sort.** In `LeoSidebarLayout.sections`, order each group's `members` with `LeoAgentOrdering.ordered(…, by: section.sort)`. Status comes from the existing attention/working classification, and `spawnedAt` is parsed with ISO 8601.
    - Failing test: a layout with a section sorted by name lists its members alphabetically while the stored order is reversed.
11. **"Sort By ▸" menu.** It goes between Density and Delete in the section header context menu. The implementer needs to find where that menu is built; `LeoSidebarSectionHeader.swift` doesn't contain it. It has checkmarks and sends `.setSort` through the existing writer, which already retries on 409.
    - The accessibility value becomes `"Expanded, sorted by name"` when the sort isn't Manual (`LeoSidebarSectionHeader.swift:32`).
    - Failing test: menu state and checkmark per sort, and the accessibility string.
- **Verify:** an `-only-testing` run for `LeoSidebarSortChurnTests`, the new layout/menu tests, then `swiftlint lint --strict`.

**iOS** (after LeoKit; medium effort; can run alongside Mac)
12. **Sorted section members.** `Agent` (`ios/LeoFeatures/Sources/LeoFeatures/Models/Agent.swift`) gains `spawnedAt`. `AgentsSnapshotBuilder` orders each section group with `LeoAgentOrdering.ordered`, using `lastActivityAt`. iOS has no `activeSince` today, so it passes nil: newest first, with no streak tier. Note that gap in the commit.
    - Failing test (`FleetTests` or a snapshot-builder test): a section sorted by Status lists working before stopped.
    - No sort control on iOS. "Move to Section" doesn't change.
- **Verify:** `swift test --package-path ios/LeoFeatures --filter 'Fleet|AgentsSnapshot'`

**Integration gate** (orchestrator)
13. Build a scratch daemon from the PR branch (memory: isolated-leo-daemon-recipe) and a Mac debug build:
    - Take a screenshot with one section sorted by Name and one by Status.
    - Check that the iOS Agents tab shows the same order.
    - Change the sort on the Mac and confirm iOS updates over SSE without a restart.
    - Run the full LeoKit, Mac and iOS suites under `heavy`.
    - Mark the `bump/leo-*` PR as a prerequisite before release.

**Parallel:** daemon (1–3) and LeoKit (4–8) run as 2 implementers at once. Then Mac (9–11) and iOS (12) as 2 more. Within the daemon track, steps 1 and 2 touch the same files, so one implementer does all three steps in order.

**Risks**
- **Needs You members:** step 8's "keep members not shown" rule stops a drop from evicting an agent that is in Needs You.
- **Older apps:** they never send `sort`, so a section an old app creates gets `manual`, which is correct. Step 2's per-id carry-over must run under the store lock, or a concurrent write could lose a sort.
- **Mac regression:** the churn rule moves to LeoKit, so a refactor slip there changes the Mac's global order. That's why step 9 is test-neutral.
- **Status with Needs You:** Needs You agents are pulled out of sections, so the Status tier "needs you" is almost always empty inside a section. That's harmless; keep it to match the spec.
- **iOS has no `activeSince`:** iOS activity order can reshuffle more than the Mac's. The spec says "same anti-churn rule"; the full rule needs a streak field on iOS, which would be a follow-up.

**Open question**
- **Where hidden members go on a drop:** the spec defines the new order as "the order shown", but doesn't say where section members that aren't shown (Needs You agents) end up when a drop rewrites a sorted section. My default is to append them in stored order (step 8). It's reversible, so it isn't a blocker.

## Resolved (orchestrator, 2026-12-02)

- **Hidden members on a drop:** append them in stored order, as step 8 says.
- **iOS has no `activeSince`:** accepted for v1. iOS sorts newest first without the streak tier, and the gap is noted in the commit and added to the backlog. Bringing the streak field to iOS is a follow-up.
- **Drag interaction:**
  - The AppKit drag plan (docs/plans/2026-12-02-appkit-agent-drag.md) lands first.
  - The Mac track (steps 9–11) then wires the drag's `isManual` seam: a drop inside a non-manual section calls `.reorderSorted` with the order shown.
- **Waves:**
  - Wave 1 runs in parallel: daemon (1–3), LeoKit (4–8), and the drag work.
  - Wave 2 starts once LeoKit and the drag work are merged: Mac (9–11) and iOS (12), in parallel.
