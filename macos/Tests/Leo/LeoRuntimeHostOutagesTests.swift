import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// `LeoRuntime.hostOutages`: which remote machines the offline UI calls unreachable. A machine
/// still on its first connection is not one; a failed, dropped or turned-off one is, with when it
/// was last seen.
@MainActor struct LeoRuntimeHostOutagesTests {
    private typealias Support = LeoMachineRegistryTestSupport
    private static let work = LeoHostID.remote("work")

    private final class Seen {
        var all: [[LeoHostID: LeoOfflineHost]] = []
        var latest: [LeoHostID: LeoOfflineHost] { all.last ?? [:] }
    }

    @MainActor private struct Fixture {
        let runtime: LeoRuntime
        let tunnels: LeoFakeTunnels
        let defaults: LeoInMemoryDefaults
        let seen = Seen()
        let subscription: AnyCancellable

        init() throws {
            let defaults = LeoInMemoryDefaults()
            try Support.save([Support.host("work")], to: defaults)
            let tunnels = LeoFakeTunnels()
            let activitySource = LeoSidebarActivitySource(events: { AsyncStream { $0.finish() } }, fetchState: { [] })
            let runtime = LeoRuntime(
                daemon: RuntimeTestDaemon(), cli: .recordingForTests(), activitySource: activitySource, defaults: defaults,
                templateFetchRunner: LeoRecordingTemplateRunner(), machineRunner: LeoRecordingTemplateRunner(),
                machineLegacySocketDirectory: LeoMachineTunnelTestSupport.localSocketDirectory,
                machineControlSocketDirectory: LeoMachineTunnelTestSupport.localSocketDirectory,
                makeTunnel: tunnels.factory,
                remoteDaemon: { _, _ in LeoMachineDaemon(daemon: RuntimeTestDaemon(), activitySource: activitySource, chat: FakeChatClient()) },
                machineRetrySleep: { _ in try await Task.sleep(for: .seconds(3600)) },
                feedsRemoteMachines: true,
                chatClient: FakeChatClient()
            )
            let seen = self.seen
            subscription = runtime.hostOutages.sink { seen.all.append($0) }
            self.runtime = runtime
            self.tunnels = tunnels
            self.defaults = defaults
        }

        func connect() async {
            runtime.machines.start(flavor: .socketEvents)
            await awaitCondition(timeout: 5, message: "work never connected") {
                await MainActor.run { runtime.machines.status(for: LeoRuntimeHostOutagesTests.work) == .connected }
            }
        }

        func drop() async {
            tunnels.tunnels("evan@work").first?.exit(stderr: "Connection reset by peer")
            await awaitCondition(timeout: 5, message: "work never failed") {
                await MainActor.run { runtime.machines.status(for: LeoRuntimeHostOutagesTests.work) == .failed("Connection reset by peer") }
            }
        }
    }

    @Test func connectedAndFirstConnectShowNothing() async throws {
        let fixture = try Fixture()
        defer { fixture.runtime.shutdown() }
        await fixture.connect()
        let outages = fixture.seen.all
        #expect(outages.allSatisfy { $0.isEmpty }, "connecting, then connected: \(outages)")
        #expect(fixture.seen.latest.isEmpty)
    }

    @Test func aDroppedMachineIsAnOutageWithItsLastSeen() async throws {
        let fixture = try Fixture()
        defer { fixture.runtime.shutdown() }
        await fixture.connect()
        await fixture.drop()
        let outage = try #require(fixture.seen.latest[Self.work])
        #expect(outage.machine == "work")
        #expect(outage.lastSeen != nil, "it was connected: last seen is stamped")
    }

    @Test func reconnectingClearsTheOutage() async throws {
        let fixture = try Fixture()
        defer { fixture.runtime.shutdown() }
        await fixture.connect()
        await fixture.drop()
        try #require(fixture.seen.latest[Self.work] != nil)

        fixture.runtime.machines.reconnect(Self.work)
        await awaitCondition(timeout: 5, message: "work never reconnected") {
            await MainActor.run { fixture.runtime.machines.status(for: Self.work) == .connected }
        }
        #expect(fixture.seen.latest.isEmpty)
    }

    @Test func aMachineThatFailsOnItsFirstConnectIsAnOutageWithoutALastSeen() async throws {
        let fixture = try Fixture()
        defer { fixture.runtime.shutdown() }
        fixture.tunnels.script("evan@work", .fails("no route to host"))
        fixture.runtime.machines.start(flavor: .socketEvents)
        await awaitCondition(timeout: 5, message: "work never failed") {
            await MainActor.run { fixture.runtime.machines.status(for: Self.work) == .failed("no route to host") }
        }
        let outage = try #require(fixture.seen.latest[Self.work])
        #expect(outage.lastSeen == nil)
    }

    @Test func aDisabledMachineIsAnOutage() async throws {
        let fixture = try Fixture()
        defer { fixture.runtime.shutdown() }
        await fixture.connect()

        try Support.save([Support.host("work", enabled: false)], to: fixture.defaults)
        fixture.runtime.machines.reload()

        await awaitCondition(timeout: 5, message: "work never went down") {
            await MainActor.run { fixture.runtime.machines.status(for: Self.work) == .disabled }
        }
        let outage = try #require(fixture.seen.latest[Self.work])
        #expect(outage.lastSeen != nil)
    }
}
