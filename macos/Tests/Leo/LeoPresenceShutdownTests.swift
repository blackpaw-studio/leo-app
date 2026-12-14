import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Quitting withdraws presence from every connected host before the tunnels
/// that reach the remote ones are torn down.
@MainActor struct LeoPresenceShutdownTests {
    private typealias Support = LeoMachineRegistryTestSupport

    @Test func shutdownDeletesPresenceOnEveryHostBeforeAnyTunnelTeardown() async throws {
        let log = LeoOrderLog()
        let local = LeoFakePresenceDaemon(name: "local", log: log)
        let remote = LeoFakePresenceDaemon(name: "work", log: log)
        let tunnels = LeoFakeTunnels()
        tunnels.onTeardown("evan@work") { log.add("teardown:work") }
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("work")], to: defaults)
        defaults.set(true, forKey: "leo.attentionNotifications.enabled")
        let directory = LeoMachineTunnelTestSupport.localSocketDirectory
        let quiet = LeoSidebarActivitySource(events: { AsyncStream { $0.finish() } }, fetchState: { [] })
        let runtime = LeoRuntime(
            daemon: local, cli: .recordingForTests(), activitySource: quiet, defaults: defaults,
            templateFetchRunner: LeoRecordingTemplateRunner(), machineRunner: LeoFakeHomeRunner(stdout: "/home/evan"),
            machineLegacySocketDirectory: directory, machineControlSocketDirectory: directory,
            makeTunnel: tunnels.factory,
            remoteDaemon: { _, _ in LeoMachineDaemon(daemon: remote, activitySource: quiet, chat: FakeChatClient()) },
            presenceSystem: LeoFakePresenceSystem(clock: LeoStepClock()), notificationSettings: LeoFakeNotificationSettings(), sleepGate: LeoFakeSleepGate(), chatClient: FakeChatClient())

        runtime.machines.start(flavor: .socketEvents)
        runtime.presence.start()
        await awaitCondition(message: "presence never reached both hosts") {
            let putLocally = await local.calls == ["put"]
            let putRemotely = await remote.calls == ["put"]
            return putLocally && putRemotely
        }

        runtime.shutdown()

        let events = log.events
        let teardown = try #require(events.firstIndex(of: "teardown:work"), "the tunnel was never torn down: \(events)")
        let deletes = events.enumerated().filter { $0.element.hasPrefix("delete:") }
        #expect(Set(deletes.map(\.element)) == ["delete:local", "delete:work"], "got \(events)")
        #expect(deletes.allSatisfy { $0.offset < teardown }, "a DELETE came after the tunnel went: \(events)")
    }
}
