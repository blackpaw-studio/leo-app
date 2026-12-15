import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The sidebar model's side of the daemon's sections: adopting layouts by
/// rev, writing edits (optimistic, rolled back to the server's version on
/// failure), the Move to Section menu, deletion confirmation, the one-time
/// migration of local pins, and the assistants suggestion.
@MainActor struct LeoSidebarSectionsModelTests {
    private static let s1 = "11111111-1111-1111-1111-111111111111"
    private static let s2 = "22222222-2222-2222-2222-222222222222"

    private func makeSection(_ id: String, _ name: String = "Mine", _ density: LeoSectionDensity = .rows, _ agents: [String] = []) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name, density: density, agents: agents)
    }

    private func layout(_ rev: Int, _ sections: [LeoAgentSection]) -> LeoSectionLayout { LeoSectionLayout(rev: rev, sections: sections) }

    private func agentID(_ name: String, host: LeoHostID = .local) -> LeoAgentRow.ID { LeoAgentRow.ID(host: host, name: name) }

    private func row(_ name: String, host: LeoHostID = .local, repo: String? = nil) -> LeoAgentRow {
        LeoAgentRow(host: host, name: name, template: nil, status: .running, activity: .idle, actionDetail: nil, repo: repo)
    }

    private func makeModel(
        rows: [LeoAgentRow] = [], prefs: LeoSidebarPreferences = .init(), client: FakeLayoutClient = FakeLayoutClient()
    ) -> (LeoSidebarModel, FakeLayoutClient, LeoInMemorySidebarPreferencesStore) {
        let store = LeoInMemorySidebarPreferencesStore(prefs)
        let model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(rows: rows, connectivity: .connected, generation: 1), preferencesStore: store
        )
        model.sectionClients = { _ in client }
        return (model, client, store)
    }

    // MARK: Receiving layouts

    @Test func aHigherRevReplacesTheLayoutAndAnOlderOneIsIgnored() {
        let (model, _, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(3, [makeSection(Self.s1, "A")]), for: .local)
        model.receiveSectionLayout(layout(2, [makeSection(Self.s1, "Older")]), for: .local)
        #expect(model.layouts[.local]?.sections.first?.name == "A")
        model.receiveSectionLayout(layout(4, [makeSection(Self.s1, "Newer")]), for: .local)
        #expect(model.layouts[.local]?.sections.first?.name == "Newer")
    }

    @Test func aNilLayoutMeansUnsupportedAndClearsIt() {
        let (model, _, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(3, []), for: .local)
        model.receiveSectionLayout(nil, for: .local)
        #expect(model.layouts[.local] == nil)
    }

    @Test func aMachineThatLeavesLosesItsLayout() {
        let (model, _, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(3, []), for: .local)
        model.setMachines([.remote("box")])
        #expect(model.layouts.isEmpty)
    }

    // MARK: Writing

    @Test func aWriteShowsOptimisticallyThenAdoptsTheServersLayout() async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "A")]), for: .local)
        client.puts = [.success(layout(2, [makeSection(Self.s1, "A", .tiles)]))]
        await model.applySectionOperation(.setStyle(id: Self.s1, .tiles), host: .local)
        #expect(model.layouts[.local] == layout(2, [makeSection(Self.s1, "A", .tiles)]))
        #expect(client.putBaseRevs == [1])
        #expect(model.panelError == nil)
    }

    @Test func aFailedWriteKeepsTheServersVersionAndSurfacesAnError() async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "A")]), for: .local)
        let server = layout(5, [makeSection(Self.s1, "Theirs")])
        client.puts = [.failure(LeoSectionLayoutError.conflict(current: server)), .failure(LeoSectionLayoutError.conflict(current: server))]
        await model.applySectionOperation(.rename(id: Self.s1, name: "Mine"), host: .local)
        #expect(model.layouts[.local] == server)
        #expect(model.panelError != nil)
    }

    @Test func aReappliedEditThatNoLongerFitsAdoptsTheServersLayout() async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "A")]), for: .local)
        let server = layout(5, [makeSection(Self.s2, "Other")])
        client.puts = [.failure(LeoSectionLayoutError.conflict(current: server))]
        await model.applySectionOperation(.rename(id: Self.s1, name: "Mine"), host: .local)
        #expect(model.layouts[.local] == server)
        #expect(model.panelError != nil)
    }

    @Test func aTransportFailureRollsTheOptimisticEditBack() async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        let before = layout(1, [makeSection(Self.s1, "A")])
        model.receiveSectionLayout(before, for: .local)
        client.puts = [.failure(LeoDaemonError.hostUnavailable("offline"))]
        await model.applySectionOperation(.rename(id: Self.s1, name: "Mine"), host: .local)
        #expect(model.layouts[.local] == before)
        #expect(model.panelError != nil)
    }

    @Test func anEventThatLandsDuringAWriteIsNotRegressedByTheResponse() async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "A")]), for: .local)
        client.beforePut = { model.receiveSectionLayout(self.layout(3, [makeSection(Self.s1, "Newest")]), for: .local) }
        client.puts = [.success(layout(2, [makeSection(Self.s1, "Mine")]))]
        await model.applySectionOperation(.rename(id: Self.s1, name: "Mine"), host: .local)
        #expect(model.layouts[.local]?.rev == 3)
        #expect(model.layouts[.local]?.sections.first?.name == "Newest")
    }

    @Test func anInvalidEditSurfacesAnErrorWithoutAWrite() async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "A")]), for: .local)
        await model.applySectionOperation(.rename(id: Self.s1, name: "   "), host: .local)
        #expect(client.putBaseRevs.isEmpty)
        #expect(model.panelError != nil)
        #expect(model.layouts[.local]?.sections.first?.name == "A")
    }

    // MARK: Hide Stopped

    @Test(arguments: [true, false])
    func theMenusToggleWritesTheFlagToTheDaemon(hide: Bool) async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        let before = LeoAgentSection(id: Self.s1, name: "A", density: .rows, hideStopped: !hide, agents: ["x"])
        model.receiveSectionLayout(layout(1, [before]), for: .local)
        client.puts = [.success(layout(2, [LeoAgentSection(id: Self.s1, name: "A", density: .rows, hideStopped: hide, agents: ["x"])]))]

        await model.setHideStopped(hide, sectionID: Self.s1, host: .local)

        #expect(client.putBaseRevs == [1])
        #expect(client.lastPut?.first?.hideStopped == hide)
        #expect(model.layouts[.local]?.sections.first?.hidesStopped == hide)
    }

    @Test func theMenusToggleOnADaemonWithoutTheFieldWritesNothing() async {
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "A")]), for: .local)
        await model.setHideStopped(true, sectionID: Self.s1, host: .local)
        #expect(client.putBaseRevs.isEmpty)
        #expect(model.panelError != nil)
    }

    // MARK: Section dialogs

    @Test func renameTrimsAndNameValidationMirrorsTheDaemon() async {
        #expect(LeoSidebarModel.isValidSectionName("  Work  "))
        #expect(!LeoSidebarModel.isValidSectionName("   "))
        #expect(!LeoSidebarModel.isValidSectionName(String(repeating: "x", count: 41)))
        let (model, client, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "A")]), for: .local)
        client.puts = [.success(layout(2, [makeSection(Self.s1, "Work")]))]
        await model.applySectionOperation(.rename(id: Self.s1, name: "  Work  "), host: .local)
        #expect(client.lastPut?.first?.name == "Work")
    }

    @Test func deletingANonEmptySectionRequiresConfirmation() {
        let (model, _, _) = makeModel(prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, [makeSection(Self.s1, "Full", .rows, ["a"]), makeSection(Self.s2, "Empty")]), for: .local)
        #expect(model.deletionNeedsConfirmation(of: Self.s1, host: .local))
        #expect(!model.deletionNeedsConfirmation(of: Self.s2, host: .local))
    }

    // MARK: Move to Section menu

    @Test func menuOffersSectionsThenNewThenRemove() {
        let current = layout(1, [makeSection(Self.s1, "One", .rows, ["a"]), makeSection(Self.s2, "Two")])
        let items = LeoSectionMenu.items(layout: current, agent: "a", isPinned: false)
        #expect(items == [
            .section(id: Self.s1, name: "One", isCurrent: true), .section(id: Self.s2, name: "Two", isCurrent: false),
            .newSection, .removeFromSection,
        ])
        #expect(!LeoSectionMenu.items(layout: current, agent: "b", isPinned: false).contains(.removeFromSection))
    }

    @Test func menuFallsBackToPinWithoutLayout() {
        #expect(LeoSectionMenu.items(layout: nil, agent: "a", isPinned: false) == [.pin(isPinned: false)])
        #expect(LeoSectionMenu.items(layout: nil, agent: "a", isPinned: true) == [.pin(isPinned: true)])
    }

    // MARK: Migration

    @Test func migrationPutsPinnedSectionOnceAndClearsThatHostsPinsOnly() async {
        let prefs = LeoSidebarPreferences(pinned: [agentID("b"), agentID("a"), agentID("far", host: .remote("box"))])
        let (model, client, store) = makeModel(prefs: prefs)
        client.puts = [.success(layout(1, [makeSection(Self.s1, "Pinned", .rows, ["a", "b"])]))]
        await model.migrateLocalPins(for: .local, server: .empty)
        #expect(client.putBaseRevs == [0])
        #expect(client.lastPut?.first?.name == "Pinned")
        #expect(client.lastPut?.first?.agents == ["a", "b"])
        #expect(client.lastPut?.first?.density == .rows)
        #expect(store.load().pinned == [agentID("far", host: .remote("box"))])
        #expect(store.load().sectionsMigratedHosts == [.local])
        #expect(model.layouts[.local]?.rev == 1)

        await model.migrateLocalPins(for: .local, server: .empty)
        #expect(client.putBaseRevs == [0], "runs once per host")
    }

    @Test func anExistingServerLayoutClearsPinsWithoutMerging() async {
        let (model, client, store) = makeModel(prefs: .init(pinned: [agentID("a")]))
        await model.migrateLocalPins(for: .local, server: layout(4, [makeSection(Self.s1, "Theirs")]))
        #expect(client.putBaseRevs.isEmpty)
        #expect(store.load().pinned.isEmpty)
        #expect(store.load().sectionsMigratedHosts == [.local])
    }

    @Test(arguments: [
        LeoSectionLayoutError.conflict(current: LeoSectionLayout(rev: 2, sections: [])) as any Error,
        LeoDaemonError.daemon(code: "invalid_layout", message: "bad", matches: []) as any Error,
    ])
    func aRefusedMigrationPutDropsThePinsAndLetsTheDaemonWin(_ error: any Error) async {
        let (model, client, store) = makeModel(prefs: .init(pinned: [agentID("a")]))
        client.puts = [.failure(error)]
        await model.migrateLocalPins(for: .local, server: .empty)
        #expect(store.load().pinned.isEmpty)
        #expect(store.load().sectionsMigratedHosts == [.local])
    }

    @Test func aTransportFailureKeepsThePinsToTryAgain() async {
        let (model, client, store) = makeModel(prefs: .init(pinned: [agentID("a")]))
        client.puts = [.failure(LeoDaemonError.hostUnavailable("offline"))]
        await model.migrateLocalPins(for: .local, server: .empty)
        #expect(store.load().pinned == [agentID("a")])
        #expect(store.load().sectionsMigratedHosts.isEmpty)
    }

    // MARK: Assistants suggestion

    @Test func suggestionAppearsForThreeRepolessUnsectionedAgentsAndHidesAfterDismissPerHost() {
        let rows = [row("h"), row("m"), row("t"), row("code", repo: "r")]
        let (model, _, _) = makeModel(rows: rows, prefs: .init(sectionsMigratedHosts: [.local]))
        #expect(model.assistantSuggestion(for: .local) == nil, "no layout yet")
        model.receiveSectionLayout(layout(1, []), for: .local)
        #expect(model.assistantSuggestion(for: .local) == ["h", "m", "t"])
        model.dismissAssistantSuggestion(for: .local)
        #expect(model.assistantSuggestion(for: .local) == nil)
        model.receiveSectionLayout(nil, for: .remote("box"))
        #expect(model.assistantSuggestion(for: .remote("box")) == nil)
    }

    @Test func agentsMovedAwayAreNotSuggested() {
        let moved = LeoAgentRow(
            host: .local, name: "gone", template: nil, status: .stopped, activity: .idle, actionDetail: nil, movedTo: "other"
        )
        let (model, _, _) = makeModel(rows: [row("h"), row("m"), moved], prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, []), for: .local)
        #expect(model.assistantSuggestion(for: .local) == nil, "two live assistants and a dormant record is not three")
        let (withThird, _, _) = makeModel(rows: [row("h"), row("m"), row("t"), moved], prefs: .init(sectionsMigratedHosts: [.local]))
        withThird.receiveSectionLayout(layout(1, []), for: .local)
        #expect(withThird.assistantSuggestion(for: .local) == ["h", "m", "t"])
    }

    @Test func creatingTheAssistantsSectionPutsATilesSectionOfThoseAgents() async {
        let rows = [row("h"), row("m"), row("t")]
        let (model, client, _) = makeModel(rows: rows, prefs: .init(sectionsMigratedHosts: [.local]))
        model.receiveSectionLayout(layout(1, []), for: .local)
        client.puts = [.success(layout(2, [makeSection(Self.s1, "Assistants", .tiles, ["h", "m", "t"])]))]
        await model.createAssistantsSection(for: .local)
        #expect(client.lastPut?.first?.name == "Assistants")
        #expect(client.lastPut?.first?.density == .tiles)
        #expect(client.lastPut?.first?.agents == ["h", "m", "t"])
    }
}

/// A daemon that serves scripted PUT results and records what it was sent.
private final class FakeLayoutClient: LeoSectionLayoutClient, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: (puts: [Result<LeoSectionLayout, any Error>], baseRevs: [Int], last: [LeoAgentSection]?) = ([], [], nil)
    var beforePut: (@MainActor @Sendable () -> Void)?

    var puts: [Result<LeoSectionLayout, any Error>] {
        get { lock.withLock { stored.puts } }
        set { lock.withLock { stored.puts = newValue } }
    }
    var putBaseRevs: [Int] { lock.withLock { stored.baseRevs } }
    var lastPut: [LeoAgentSection]? { lock.withLock { stored.last } }

    func fetchLayout() async throws -> LeoSectionLayout? { nil }

    func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout {
        if let beforePut { await beforePut() }
        let next = lock.withLock { () -> Result<LeoSectionLayout, any Error> in
            stored.baseRevs.append(baseRev)
            stored.last = sections
            return stored.puts.isEmpty ? .failure(LeoDaemonError.hostUnavailable("no scripted result")) : stored.puts.removeFirst()
        }
        return try next.get()
    }
}
