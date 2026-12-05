import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A remote machine's stream blip is redialed over its live tunnel; only a
/// dead ssh process or three missed `/health` probes rebuild the tunnel.
@Suite(.serialized, .timeLimit(.minutes(1)))
@MainActor struct LeoStreamRedialRuntimeTests {
    private typealias Support = LeoMachineRegistryTestSupport
    private static let hello = LeoObserveEvent.hello(seq: 1, at: nil, version: "1", serverTime: nil, bootID: "boot", features: [])

    @Test func streamEndWithSSHAliveRedialsWithoutRebuild() async throws {
        let rig = try Rig()
        defer { rig.runtime.shutdown() }
        try await rig.started()
        rig.streams.yield(0, Self.hello)
        rig.streams.yield(0, .disconnected(reason: "Connection closed"))
        rig.streams.finish(0)

        try await until("the stream was never redialed") { rig.redialSleeper.pendingCount == 1 }
        rig.redialSleeper.fireAll()
        try await until { rig.streams.subscribeCount == 2 }
        rig.streams.yield(1, Self.hello)

        #expect(rig.runtime.machines.status(for: .remote("a")) == .connected)
        #expect(rig.tunnels.tunnels("evan@a").count == 1)
        #expect(rig.tunnels.tunnels("evan@a").map(\.terminationCount) == [0])
        #expect(rig.reconnectSleeper.requested.isEmpty, "a stream blip must not start the machine's reconnect backoff")
        #expect(rig.runtime.model.snapshot(for: .remote("a"))?.connectivity == .connected)
    }

    @Test func sshExitRebuildsTunnel() async throws {
        let rig = try Rig()
        defer { rig.runtime.shutdown() }
        try await rig.started()

        rig.tunnels.tunnels("evan@a").first?.exit(stderr: "Connection closed")

        try await until("the dead tunnel never failed the machine") { rig.reconnectSleeper.pendingCount == 1 }
        rig.reconnectSleeper.fireAll()
        try await until("the tunnel was never rebuilt") { @MainActor in
            rig.tunnels.tunnels("evan@a").count == 2 && rig.runtime.machines.status(for: .remote("a")) == .connected
        }
        #expect(rig.redialSleeper.requested.isEmpty, "an ssh exit is a rebuild, not a redial")
    }

    @Test func threeMissedProbesDuringRedialsRebuildTunnel() async throws {
        let rig = try Rig(probes: [false, false, false])
        defer { rig.runtime.shutdown() }
        try await rig.started()
        rig.streams.yield(0, Self.hello)
        rig.streams.finish(0)

        for redial in 1...3 {
            try await until { rig.redialSleeper.requested.count == redial && rig.redialSleeper.pendingCount == 1 }
            #expect(rig.runtime.machines.status(for: .remote("a")) == (redial == 3 ? .connecting : .connected))
            rig.redialSleeper.fireAll()
        }

        try await until("the third missed probe never rebuilt the tunnel") { rig.reconnectSleeper.pendingCount == 1 }
        #expect(rig.tunnels.tunnels("evan@a").first?.terminationCount == 1)
    }

    /// Everything the runtime tests share: one remote machine "a" whose
    /// event stream and `/health` answers the test scripts.
    @MainActor private struct Rig {
        let runtime: LeoRuntime
        let tunnels = LeoFakeTunnels()
        let streams = ScriptedStreams()
        let redialSleeper = LeoManualSleeper()
        let reconnectSleeper = LeoManualSleeper()

        init(probes: [Bool] = []) throws {
            let defaults = LeoInMemoryDefaults()
            try Support.save([Support.host("a")], to: defaults)
            let directory = LeoMachineTunnelTestSupport.localSocketDirectory
            let streams = streams, tunnels = tunnels, redialSleeper = redialSleeper, reconnectSleeper = reconnectSleeper
            let answers = ScriptedAnswers(probes)
            runtime = LeoRuntime(
                daemon: RuntimeTestDaemon(), cli: .recordingForTests(),
                activitySource: .init(events: { AsyncStream { _ in } }, fetchState: { [] }),
                defaults: defaults, templateFetchRunner: LeoRecordingTemplateRunner(),
                machineRunner: LeoFakeHomeRunner(stdout: "/home/evan"),
                machineLegacySocketDirectory: directory, machineControlSocketDirectory: directory,
                makeTunnel: tunnels.factory,
                remoteDaemon: { _, _ in
                    LeoMachineDaemon(
                        daemon: LeoListingDaemon(names: ["a-agent"]),
                        activitySource: .init(events: { streams.next() }, fetchState: { [] }),
                        chat: FakeChatClient(),
                        streamHealthProbe: { answers.next() },
                        hasEventStream: true
                    )
                },
                machineRetrySleep: { try await reconnectSleeper.sleep($0) },
                streamRedialSleep: { try await redialSleeper.sleep($0) },
                chatClient: FakeChatClient()
            )
        }

        func started() async throws {
            runtime.feeds.start(pollable: false)
            runtime.machines.start(flavor: .socketEvents)
            try await until { @MainActor in
                runtime.model.snapshot(for: .remote("a"))?.connectivity == .connected && streams.subscribeCount == 1
            }
        }
    }
}

/// Event streams the test opens one at a time, indexed by subscription.
final class ScriptedStreams: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [AsyncStream<LeoObserveEvent>.Continuation] = []
    var subscribeCount: Int { lock.withLock { continuations.count } }

    func next() -> AsyncStream<LeoObserveEvent> {
        AsyncStream { continuation in lock.withLock { continuations.append(continuation) } }
    }

    func yield(_ index: Int, _ event: LeoObserveEvent) { continuation(index)?.yield(event) }
    func finish(_ index: Int) { continuation(index)?.finish() }
    private func continuation(_ index: Int) -> AsyncStream<LeoObserveEvent>.Continuation? {
        lock.withLock { continuations.indices.contains(index) ? continuations[index] : nil }
    }
}

/// `/health` answers in order; healthy once the script runs out.
final class ScriptedAnswers: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: [Bool]

    init(_ script: [Bool]) { remaining = script }

    func next() -> Bool { lock.withLock { remaining.isEmpty ? true : remaining.removeFirst() } }
}
