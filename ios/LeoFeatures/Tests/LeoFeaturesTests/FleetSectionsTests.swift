import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

extension LeoAgentSection {
    static func make(_ id: String, _ name: String = "S", _ density: LeoSectionDensity = .rows, hideStopped: Bool? = nil, agents: [String] = []) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name, density: density, hideStopped: hideStopped, agents: agents)
    }
}

/// Sections on the Agents tab: the layout a connected daemon advertises, and
/// the events that change it.
@MainActor
struct FleetSectionsTests {
    private let id = PairedDaemon.dionysus.id

    private func connect(
        features: [String], layout: @escaping @Sendable () async throws -> LeoSectionLayout?
    ) async -> (TestStore<Fleet.State, Fleet.Action>, StreamQueue) {
        let streams = StreamQueue(count: 1)
        let store = TestStore(initialState: Fleet.State(daemons: [.dionysus])) {
            Fleet()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.daemonClient.events = { streams.next($0) }
            $0.daemonClient.fetchState = { _ in LeoObservedState(agents: []) }
            $0.daemonClient.sectionLayout = { _ in try await layout() }
        }
        await store.send(.scenePhaseChanged(isActive: true)) {
            $0.isActive = true
            $0.sessions[id: id]?.connection = .connecting
        }
        streams[0].yield(.hello(seq: 1, at: nil, version: "0.92.0", serverTime: nil, features: features))
        return (store, streams)
    }

    private func disconnect(_ store: TestStore<Fleet.State, Fleet.Action>) async {
        await store.send(.scenePhaseChanged(isActive: false)) {
            $0.isActive = false
            $0.sessions[id: id]?.connection = .offline
        }
    }

    @Test func connectedDaemonWithFeatureLoadsLayout() async {
        let layout = LeoSectionLayout(rev: 3, sections: [.make("a", agents: ["zeus"])])
        let (store, _) = await connect(features: ["sidebar_layout"]) { layout }
        await store.receive(\.connected) {
            $0.sessions[id: id]?.connection = .connected
            $0.sessions[id: id]?.features = LeoDaemonFeatures(["sidebar_layout"])
        }
        await store.receive(\.layoutLoaded) {
            $0.sessions[id: id]?.layout = layout
        }
        await disconnect(store)
    }

    @Test func aDaemonWithoutTheFeatureIsNeverAskedForALayout() async {
        let (store, _) = await connect(features: ["machine_stats"]) {
            Issue.record("fetched a layout from a daemon without sidebar_layout")
            return nil
        }
        await store.receive(\.connected) {
            $0.sessions[id: id]?.connection = .connected
            $0.sessions[id: id]?.features = LeoDaemonFeatures(["machine_stats"])
        }
        #expect(store.state.sessions[id: id]?.layout == nil)
        await disconnect(store)
    }

    @Test func aDaemonThatHasNoLayoutToGiveShowsNoSections() async {
        let (store, _) = await connect(features: ["sidebar_layout"]) { nil }
        await store.receive(\.connected) {
            $0.sessions[id: id]?.connection = .connected
            $0.sessions[id: id]?.features = LeoDaemonFeatures(["sidebar_layout"])
        }
        await store.receive(\.layoutLoaded)
        #expect(store.state.sessions[id: id]?.layout == nil)
        await disconnect(store)
    }

    @Test func layoutEventUpdatesSession() async {
        let (store, streams) = await connect(features: ["sidebar_layout"]) { .empty }
        await store.receive(\.connected) {
            $0.sessions[id: id]?.connection = .connected
            $0.sessions[id: id]?.features = LeoDaemonFeatures(["sidebar_layout"])
        }
        await store.receive(\.layoutLoaded) { $0.sessions[id: id]?.layout = .empty }

        let next = LeoSectionLayout(rev: 1, sections: [.make("a", "Assistants", .tiles, agents: ["home"])])
        streams[0].yield(.sidebarLayoutChanged(seq: 2, layout: next))
        await store.receive(\.eventReceived) { $0.sessions[id: id]?.layout = next }

        // A replayed or older event never regresses the layout.
        streams[0].yield(.sidebarLayoutChanged(seq: 3, layout: LeoSectionLayout(rev: 1, sections: [])))
        await store.receive(\.eventReceived)
        streams[0].yield(.sidebarLayoutChanged(seq: 4, layout: .empty))
        await store.receive(\.eventReceived)
        #expect(store.state.sessions[id: id]?.layout == next)
        await disconnect(store)
    }

    @Test func aLayoutEventThatChangesOnlyTheStyleUpdatesTheSectionsStyle() async {
        let first = LeoSectionLayout(rev: 1, sections: [LeoAgentSection(id: "a", name: "S", density: .tiles, styleRaw: "", agents: ["zeus"])])
        let (store, streams) = await connect(features: ["sidebar_layout"]) { first }
        await store.receive(\.connected) {
            $0.sessions[id: id]?.connection = .connected
            $0.sessions[id: id]?.features = LeoDaemonFeatures(["sidebar_layout"])
        }
        await store.receive(\.layoutLoaded) { $0.sessions[id: id]?.layout = first }
        let next = LeoSectionLayout(rev: 2, sections: [LeoAgentSection(id: "a", name: "S", density: .tiles, styleRaw: "focus", agents: ["zeus"])])
        streams[0].yield(.sidebarLayoutChanged(seq: 2, layout: next))
        await store.receive(\.eventReceived) { $0.sessions[id: id]?.layout = next }
        #expect(store.state.sessions[id: id]?.layout?.sections.first?.style == .focus)
        await disconnect(store)
    }

    @Test func aSequenceGapRefetchesTheLayout() async {
        let fetches = LockIsolated(0)
        let (store, streams) = await connect(features: ["sidebar_layout"]) {
            fetches.withValue { $0 += 1 }
            return LeoSectionLayout(rev: fetches.value, sections: [])
        }
        await store.receive(\.connected) {
            $0.sessions[id: id]?.connection = .connected
            $0.sessions[id: id]?.features = LeoDaemonFeatures(["sidebar_layout"])
        }
        await store.receive(\.layoutLoaded) { $0.sessions[id: id]?.layout = LeoSectionLayout(rev: 1, sections: []) }

        streams[0].yield(.other(seq: 5, type: "task_run_started"))
        await store.receive(\.sequenceGap, id)
        await store.receive(\.snapshotLoaded)
        await store.receive(\.eventReceived)
        await store.receive(\.layoutLoaded) { $0.sessions[id: id]?.layout = LeoSectionLayout(rev: 2, sections: []) }
        await disconnect(store)
    }

    @Test func aRefreshReloadsTheLayout() async {
        let layout = LeoSectionLayout(rev: 5, sections: [.make("a", agents: ["zeus"])])
        var state = Fleet.State(daemons: [.dionysus])
        state.sessions[id: id]?.connection = .connected
        state.sessions[id: id]?.features = LeoDaemonFeatures(["sidebar_layout"])
        let store = TestStore(initialState: state) {
            Fleet()
        } withDependencies: {
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.daemonClient.fetchState = { _ in LeoObservedState(agents: []) }
            $0.daemonClient.sectionLayout = { _ in layout }
        }
        // The snapshot and the layout arrive in either order.
        store.exhaustivity = .off
        await store.send(.refreshRequested(id))
        await store.receive(\.layoutLoaded)
        #expect(store.state.sessions[id: id]?.layout == layout)
    }

    @Test func aReconnectToADaemonWithoutTheFeatureDropsItsLayout() async {
        var state = Fleet.State(daemons: [.dionysus])
        state.sessions[id: id]?.layout = LeoSectionLayout(rev: 5, sections: [.make("a")])
        let streams = StreamQueue(count: 1)
        let store = TestStore(initialState: state) {
            Fleet()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.daemonClient.events = { streams.next($0) }
            $0.daemonClient.fetchState = { _ in LeoObservedState(agents: []) }
        }
        await store.send(.scenePhaseChanged(isActive: true)) {
            $0.isActive = true
            $0.sessions[id: id]?.connection = .connecting
        }
        streams[0].yield(.hello(seq: 1, at: nil, version: "0.60.0", serverTime: nil, features: ["machine_stats"]))
        await store.receive(\.connected) {
            $0.sessions[id: id]?.connection = .connected
            $0.sessions[id: id]?.features = LeoDaemonFeatures(["machine_stats"])
            $0.sessions[id: id]?.layout = nil
        }
        await disconnect(store)
    }
}
