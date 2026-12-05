# iOS Chats grouped by sidebar sections — implementation plan

Spec: `docs/specs/2026-12-04-ios-chat-sections.md` (spec wins on conflict). Platform: **iOS only**.

## Resolved questions (orchestrator, 2026-12-04; folded into spec §7)
- Q1: a stopped agent stays in its section. Only an agent missing from `daemon.agents` (`row.agent == nil` or a name not in the fleet) goes to "Other".
- Q2: mixed daemons. A daemon with no headed sections becomes a heading-less block keyed `.other(daemonID)` with heading nil, in daemon order, with the assistant still pinned.
- Q3: no daemon headed means one `.flat` block, byte-identical to today's merged list.

## Shape
- New pure model `ios/LeoFeatures/Sources/LeoFeatures/Models/ChatSections.swift`:
  `public static func build(_ visible: [ChatRow], daemons: [AgentSection], filter: ChatFilter, search: String) -> [ChatSection]`.
  `ChatSection { id: ID, heading: Heading?, rows: [ChatRow] }`. `ID` is `.flat`, `.section(daemonID:, sectionID:)` or `.other(daemonID:)`, stable per daemon and section. `Heading { daemonName: String?, title: .section(String) | .other }`. The VC localizes "Other" and joins the parts as "Dionysus · Assistants".
- `daemons` is `store.fleet.sections` (`Fleet.swift:114`). It carries the Agents-tab daemon order and each daemon's `layout`.
- Membership comes from `LeoSectionGrouping.groups(agentNames: daemon.agents.map(\.name), layout:, excluded: [])`. A row in no group goes to that daemon's `.other`.
- `ChatList.isOrderedBefore` (`ChatList.swift:466`) becomes internal `isOrderedBefore(_:_:pinsAssistant:)`. `rows(...)` passes `true`; grouped sections re-sort with `false`.

## Steps (TDD: each starts red)
Tests go in `ios/LeoFeatures/Tests/LeoFeaturesTests/ChatSectionsTests.swift`, reusing the fixture style of `AgentsSnapshotBuilderTests` and `ChatListTests`. Verify each step with `cd ios/LeoFeatures && swift test --filter ChatSectionsTests`. Steps 1 and 3 also run `--filter ChatListTests`.

1. Ordering hook in `ChatList.swift`: test `assistantIsPinnedOnlyWhenFlat`.
2. Group by section in layout order: test `groupsRowsBySectionInLayoutOrder` (layout [B, A] gives B then A; every row appears exactly once).
3. Other block: test `ungroupedRowsGoUnderOther`.
4. Drop empty sections: test `emptySectionsAreDropped` (if none is left, the daemon has no headings).
5. No layout means flat: test `noLayoutIsOneFlatListWithoutHeadings` (rows == input).
6. Filters: test `workingGroupsButNeedsYouDoneAndSearchAreFlat`.
7. Chat order inside a section: test `rowsInASectionKeepChatOrder` (ignores the section's sort and stored order).
8. Assistant not pinned when grouped: test `assistantIsNotPinnedWhenGrouped`.
9. Deleted vs stopped: test `deletedAgentGoesToOtherStoppedStays`.
10. Mixed daemons: test `headinglessDaemonIsUnheadedBlockWithAssistantPinned`. Also cover Q3: all-flat equals today's list.
11. Daemon prefix: test `headingsNameTheDaemonOnlyWithSeveralDaemons`.
12. Regroup on layout change: test `aLayoutChangeMovesTheRowAndKeepsSectionIDs`.
13. UIKit wiring in `ios/Leo/Chat/ChatsViewController.swift`:
    - `observe` (:83) also reads `store.fleet.sections`.
    - The data source becomes `<SectionKey, Item>` with `enum SectionKey { case rows(ChatSection.ID), cards(Int) }`.
    - `content(...)` (:233) maps the `.all`/`.working` case through `ChatSections.build`.
    - The filter bar keeps `title: sectionTitles.first`; section 1 and later keep `sectionHeader`.
    - Selection restore, reconfigure and the empty state stay keyed on `Item.row`.
    - Verify: `swiftlint lint --strict --fix ios/Leo/Chat`, then a background build with `heavy xcodebuild -project ios/Leo.xcodeproj -scheme Leo -destination 'platform=iOS Simulator,name=iPhone 17' build`. Use Xcode 26.x via DEVELOPER_DIR if 27.2 fails on LeoIOSBrowserTabs.swift.
14. Integration gate:
    - Check the host load first, then run `cd ios/LeoFeatures && heavy swift test` (full suite, in the background).
    - Orchestrator `review` of the branch diff. Bar: P0/P1 plus anything a real user can hit.
15. Visual check, isolated daemon only (`scripts/marketing/seed-demo-fleet.sh up`; never prod):
    - Create an "Assistants" section through that daemon's layout route and pair the simulator with it.
    - Screenshot Chats under All, under Working, and with a search active. Inspect each at native pixels.
    - Move an agent between sections live; the list regroups without a relaunch. On an iPad simulator the selection holds.
    - Run `down` when done.

## Risks
- Changing the section ID type: a duplicate ID crashes diffable `apply`. `build` must emit unique IDs; steps 2 and 12 guard this.
- Live regroup depends on `sidebar_layout_changed` updating `session.layout`. Verify it in step 15.
- Daemon order: grouped mode follows the Agents tab's order; flat mode keeps today's `sessions` order.
