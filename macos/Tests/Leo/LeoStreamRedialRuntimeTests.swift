import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A remote machine's stream blip is redialed over its live tunnel; only a
/// dead ssh process or three missed `/health` probes rebuild the tunnel.
@Suite(.serialized, .timeLimit(.minutes(1)))
@MainActor struct LeoStreamRedialRuntimeTests {
    private typealias Support = LeoMachineRegistryTestSupport
    private static let hello = hello(seq: 1)

    private static func hello(seq: Int = 1, boot: String = "boot") -> LeoObserveEvent {
        .hello(seq: seq, at: nil, version: "1", serverTime: nil, bootID: boot, features: [])
    }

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

    // MARK: - Chat resync

    /// A quiet redial (same boot, nothing missed) leaves Leo Chat alone; a
    /// redial that missed events, or a rebuilt tunnel, reloads it once.
    /// Every negative check ends with a hello that must resync: the stream
    /// is ordered, so by the time that one has landed the quiet one before
    /// it has either reloaded chat or never will.
    @Test func sameBootNoGapRedialSkipsChatResync() async throws {
        let chat = FakeChatClient()
        let rig = try Rig(chat: chat)
        defer { rig.runtime.shutdown() }
        try await rig.started()
        let seeded = try await rig.seed(chat)

        rig.streams.finish(0)
        try await rig.redial(into: 1)
        rig.streams.yield(1, Self.hello)
        rig.streams.finish(1)
        try await rig.redial(into: 2)
        rig.streams.yield(2, Self.hello(seq: 9))
        try await rig.expectOneResync(on: chat, after: seeded, "the quiet redial reloaded every thread for nothing")
    }

    @Test func gapRedialResyncsChatOnce() async throws {
        let chat = FakeChatClient()
        let rig = try Rig(chat: chat)
        defer { rig.runtime.shutdown() }
        try await rig.started()
        let seeded = try await rig.seed(chat)

        rig.streams.finish(0)
        try await rig.redial(into: 1)
        rig.streams.yield(1, Self.hello(seq: 9))
        try await rig.expectOneResync(on: chat, after: seeded)
    }

    @Test func bootChangeRedialResyncsChatOnce() async throws {
        let chat = FakeChatClient()
        let rig = try Rig(chat: chat)
        defer { rig.runtime.shutdown() }
        try await rig.started()
        let seeded = try await rig.seed(chat)

        rig.streams.finish(0)
        try await rig.redial(into: 1)
        rig.streams.yield(1, Self.hello(boot: "restarted"))
        try await rig.expectOneResync(on: chat, after: seeded)
    }

    @Test func tunnelRebuildResyncsChatOnce() async throws {
        let chat = FakeChatClient()
        let rig = try Rig(chat: chat)
        defer { rig.runtime.shutdown() }
        try await rig.started()
        let seeded = try await rig.seed(chat)

        rig.tunnels.tunnels("evan@a").first?.exit(stderr: "Connection closed")
        try await until { rig.reconnectSleeper.pendingCount == 1 }
        rig.reconnectSleeper.fireAll()
        try await until { rig.streams.subscribeCount == 2 }
        rig.streams.yield(1, Self.hello)
        try await rig.expectOneResync(on: chat, after: seeded, "the new connection has no history, so its hello reseeds chat, and the connect adds nothing")
    }

    /// This Mac's chat seeding is unchanged: its connect resyncs chat itself,
    /// whether or not its stream ever says hello.
    @Test func thisMacResyncsChatOnConnectEvenWithoutAHello() async throws {
        let chat = FakeChatClient()
        let directory = LeoMachineTunnelTestSupport.localSocketDirectory
        let runtime = LeoRuntime(
            daemon: RuntimeTestDaemon(), cli: .recordingForTests(),
            activitySource: .init(events: { AsyncStream { _ in } }, fetchState: { [] }),
            defaults: LeoInMemoryDefaults(), templateFetchRunner: LeoRecordingTemplateRunner(),
            machineRunner: LeoFakeHomeRunner(stdout: "/home/evan"),
            machineLegacySocketDirectory: directory, machineControlSocketDirectory: directory,
            chatClient: chat
        )
        defer { runtime.shutdown() }

        runtime.feeds.start(pollable: false)
        runtime.machines.start(flavor: .socketEvents)

        try await until("This Mac's connect never resynced chat") { await chat.threadRequestCount >= 1 }
    }

    /// Without an event stream there is no hello to reseed Leo Chat, so the
    /// connect itself does; with one, the hello does.
    @Test func connectResyncsChatOnlyForAMachineWithoutAnEventStream() async throws {
        let withStream = FakeChatClient()
        let rigWithStream = try Rig(chat: withStream)
        defer { rigWithStream.runtime.shutdown() }
        try await rigWithStream.started()
        _ = try await rigWithStream.seed(withStream)
        await rigWithStream.settleChat()
        #expect(await withStream.threadRequestCount == Rig.requestsPerResync, "the hello seeds it once; the connect added nothing")

        let without = FakeChatClient()
        let rigWithout = try Rig(chat: without, hasEventStream: false)
        defer { rigWithout.runtime.shutdown() }
        try await rigWithout.started(expectingStream: false)
        try await until { await without.threadRequestCount >= Rig.requestsPerResync }
        await rigWithout.settleChat()
        #expect(await without.threadRequestCount == Rig.requestsPerResync, "the connect itself seeds it once")
    }

    /// Everything the runtime tests share: one remote machine "a" whose
    /// event stream and `/health` answers the test scripts.
    @MainActor private struct Rig {
        let runtime: LeoRuntime
        let tunnels = LeoFakeTunnels()
        let streams = ScriptedStreams()
        let redialSleeper = LeoManualSleeper()
        let reconnectSleeper = LeoManualSleeper()

        init(probes: [Bool] = [], chat: FakeChatClient = FakeChatClient(), hasEventStream: Bool = true) throws {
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
                        chat: chat,
                        streamHealthProbe: hasEventStream ? { answers.next() } : nil,
                        hasEventStream: hasEventStream
                    )
                },
                machineRetrySleep: { try await reconnectSleeper.sleep($0) },
                streamRedialSleep: { try await redialSleeper.sleep($0) },
                chatClient: FakeChatClient()
            )
        }

        func started(expectingStream: Bool = true) async throws {
            runtime.feeds.start(pollable: false)
            runtime.machines.start(flavor: .socketEvents)
            try await until { @MainActor in
                runtime.model.snapshot(for: .remote("a"))?.connectivity == .connected && (!expectingStream || streams.subscribeCount == 1)
            }
        }

        /// Says hello on the first stream, waits for Leo Chat to be seeded, and returns its thread requests so far.
        func seed(_ chat: FakeChatClient) async throws -> Int {
            streams.yield(0, LeoObserveEvent.hello(seq: 1, at: nil, version: "1", serverTime: nil, bootID: "boot", features: []))
            try await until { await chat.threadRequestCount >= Self.requestsPerResync }
            await settleChat()
            return await chat.threadRequestCount
        }

        /// One seed asks the daemon for its threads once for the unread counts
        /// and once for the thread list; one resync is exactly that pair.
        static let requestsPerResync = 2

        /// Waits for one more resync after `seeded` requests, lets it land, and checks nothing else asked.
        func expectOneResync(on chat: FakeChatClient, after seeded: Int, _ why: Comment? = nil) async throws {
            try await until { await chat.threadRequestCount >= seeded + Self.requestsPerResync }
            await settleChat()
            #expect(await chat.threadRequestCount == seeded + Self.requestsPerResync, why)
        }

        /// Lets every chat signal sent so far reach the chat models.
        func settleChat() async {
            await runtime.chatRelay.settled()
            await runtime.unread.settled()
        }

        /// Fires the next redial wait and waits for the stream's `index`th subscription.
        func redial(into index: Int) async throws {
            try await until { redialSleeper.pendingCount == 1 }
            redialSleeper.fireAll()
            try await until { streams.subscribeCount == index + 1 }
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
