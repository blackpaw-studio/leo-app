import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// Long press > Move to Section: one write, retried once on a conflict, and
/// the daemon's newest layout wins when it can't be made to fit.
@MainActor
struct FleetSectionMoveTests {
    // The daemon's validation wants UUID section ids, and so does the writer.
    private static let a = "00000000-0000-4000-8000-00000000000A"
    private static let b = "00000000-0000-4000-8000-00000000000B"
    private static let c = "00000000-0000-4000-8000-00000000000C"
    private let id = PairedDaemon.dionysus.id
    private let ref = AgentRef(daemonID: PairedDaemon.dionysus.id, name: "zeus")

    private func store(
        layout: LeoSectionLayout?, put: @escaping @Sendable (Int, [LeoAgentSection]) async throws -> LeoSectionLayout
    ) -> TestStore<Fleet.State, Fleet.Action> {
        var state = Fleet.State(daemons: [.dionysus])
        state.sessions[id: id]?.connection = .connected
        state.sessions[id: id]?.layout = layout
        return TestStore(initialState: state) {
            Fleet()
        } withDependencies: {
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.daemonClient.putSectionLayout = { _, baseRev, sections in try await put(baseRev, sections) }
        }
    }

    private let start = LeoSectionLayout(rev: 4, sections: [.make(Self.a, agents: ["zeus"]), .make(Self.b, agents: ["hera"])])

    @Test func moveToSectionWritesTheMoveAgainstTheSessionsRev() async {
        let sent = LockIsolated<(Int, [LeoAgentSection])?>(nil)
        let written = LeoSectionLayout(rev: 5, sections: [.make(Self.a), .make(Self.b, agents: ["hera", "zeus"])])
        let store = store(layout: start) { rev, sections in
            sent.setValue((rev, sections))
            return written
        }
        await store.send(.moveToSection(ref, sectionID: Self.b))
        await store.receive(\.sectionLayoutWritten) { $0.sessions[id: id]?.layout = written }
        #expect(sent.value?.0 == 4)
        #expect(sent.value?.1.map(\.agents) == [[], ["hera", "zeus"]])
    }

    @Test func removeFromSectionTakesTheAgentOut() async {
        let sent = LockIsolated<[LeoAgentSection]>([])
        let written = LeoSectionLayout(rev: 5, sections: [.make(Self.a), .make(Self.b, agents: ["hera"])])
        let store = store(layout: start) { _, sections in
            sent.setValue(sections)
            return written
        }
        await store.send(.moveToSection(ref, sectionID: nil))
        await store.receive(\.sectionLayoutWritten) { $0.sessions[id: id]?.layout = written }
        #expect(sent.value.map(\.agents) == [[], ["hera"]])
    }

    @Test func moveToSectionRetriesOnceOnConflict() async {
        let puts = LockIsolated<[Int]>([])
        // Another device added "c" and moved hera there since this one last looked.
        let server = LeoSectionLayout(rev: 7, sections: [.make(Self.a, agents: ["zeus"]), .make(Self.b), .make(Self.c, agents: ["hera"])])
        let written = LeoSectionLayout(rev: 8, sections: [.make(Self.a), .make(Self.b, agents: ["zeus"]), .make(Self.c, agents: ["hera"])])
        let store = store(layout: start) { rev, sections in
            puts.withValue { $0.append(rev) }
            if rev == 4 { throw LeoSectionLayoutError.conflict(current: server) }
            #expect(sections.map(\.agents) == [[], ["zeus"], ["hera"]])
            return written
        }
        await store.send(.moveToSection(ref, sectionID: Self.b))
        await store.receive(\.sectionLayoutWritten) { $0.sessions[id: id]?.layout = written }
        #expect(puts.value == [4, 7])
        #expect(store.state.sectionError == nil)
    }

    @Test func failedMoveKeepsServerLayoutAndAlerts() async {
        // Another device deleted "b": the move can't be re-applied, so the
        // daemon's layout is adopted and the user is told.
        let server = LeoSectionLayout(rev: 7, sections: [.make(Self.a, agents: ["zeus"])])
        let puts = LockIsolated(0)
        let store = store(layout: start) { _, _ in
            puts.withValue { $0 += 1 }
            throw LeoSectionLayoutError.conflict(current: server)
        }
        await store.send(.moveToSection(ref, sectionID: Self.b))
        await store.receive(\.sectionLayoutWriteFailed) {
            $0.sessions[id: id]?.layout = server
            $0.sectionError = LeoSectionLayoutError.reapplyFailed(.sectionMissing(Self.b), server: server).localizedDescription
        }
        #expect(puts.value == 1)

        await store.send(.sectionErrorShown) { $0.sectionError = nil }
    }

    @Test func aWriteThatFailsOutrightAlertsAndKeepsTheLayout() async {
        struct Offline: LocalizedError { var errorDescription: String? { "The network connection was lost." } }
        let store = store(layout: start) { _, _ in throw Offline() }
        await store.send(.moveToSection(ref, sectionID: Self.b))
        await store.receive(\.sectionLayoutWriteFailed) { $0.sectionError = "The network connection was lost." }
        #expect(store.state.sessions[id: id]?.layout == start)
    }

    @Test func aDaemonWithoutALayoutIgnoresTheMove() async {
        let store = store(layout: nil) { _, _ in
            Issue.record("wrote a layout to a daemon without one")
            return .empty
        }
        await store.send(.moveToSection(ref, sectionID: Self.b))
    }

    @Test func twoConflictsAdoptTheNewestLayoutAndAlert() async {
        // Every attempt hits a newer layout: the second conflict's is the one kept.
        let first = LeoSectionLayout(rev: 7, sections: [.make(Self.a, agents: ["zeus"]), .make(Self.b)])
        let newest = LeoSectionLayout(rev: 9, sections: [.make(Self.a, agents: ["zeus"]), .make(Self.b, agents: ["hera"])])
        let puts = LockIsolated<[Int]>([])
        let store = store(layout: start) { rev, _ in
            puts.withValue { $0.append(rev) }
            throw LeoSectionLayoutError.conflict(current: rev == 4 ? first : newest)
        }
        await store.send(.moveToSection(ref, sectionID: Self.b))
        await store.receive(\.sectionLayoutWriteFailed) {
            $0.sessions[id: id]?.layout = newest
            $0.sectionError = LeoSectionLayoutError.retryFailed(server: newest).localizedDescription
        }
        #expect(puts.value == [4, 7])
    }

    @Test func aFailureForAnUnpairedDaemonRaisesNoAlert() async {
        // The daemon was forgotten while the write was in flight.
        let store = store(layout: start) { _, _ in .empty }
        await store.send(.sectionLayoutWriteFailed("d-forgotten", message: "offline", server: nil))
    }
}
