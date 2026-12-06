import Foundation
import LeoKit
import Testing

@testable import Ghostty

/// `makeCommandRunner(for:)` mirrors `makeFileAccess(for:)`: the same validation and errors,
/// plus one shared limiter per host.
@Suite(.serialized, .timeLimit(.minutes(1)))
@MainActor struct LeoMachineRegistryExecTests {
    private typealias Support = LeoMachineRegistryTestSupport

    private func limited(_ runner: any LeoCommandRunner) throws -> LeoLimitedCommandRunner {
        try #require(runner as? LeoLimitedCommandRunner)
    }

    @Test func thisMacUsesALocalRunner() throws {
        let registry = LeoMachineRegistry.isolatedForTesting()
        let runner = try limited(try registry.makeCommandRunner(for: .local))
        #expect(runner.inner is LeoLocalCommandRunner)
    }

    @Test func remoteUsesItsOwnControlPath() async throws {
        let defaults = LeoInMemoryDefaults()
        let machines = [Support.host("a"), Support.host("b")]
        try Support.save(machines, to: defaults)
        let tunnels = LeoFakeTunnels()
        machines.forEach { tunnels.script($0.sshTarget, .hangs) }
        let registry = LeoMachineRegistry.isolatedForTesting(defaults: defaults, tunnels: tunnels)
        registry.start(flavor: .socketEvents)
        try await until { tunnels.all.count == 2 }

        for configuration in machines {
            let runner = try limited(try registry.makeCommandRunner(for: .remote(configuration.name)))
            let ssh = try #require(runner.inner as? LeoSSHCommandRunner)
            #expect(ssh.controlPath == registry.environment.controlPath(for: configuration))
            #expect(ssh.command.configuration == configuration)
            #expect(ssh.sshExecutable == registry.environment.sshExecutable)
        }
        registry.shutdown()
    }

    @Test func disabledMachineThrowsDisconnected() throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("off", enabled: false)], to: defaults)
        let registry = LeoMachineRegistry.isolatedForTesting(defaults: defaults)

        #expect(throws: LeoFileAccessError.disconnected) { try registry.makeCommandRunner(for: .remote("off")) }
        #expect(throws: LeoFileAccessError.disconnected) { try registry.makeCommandRunner(for: .remote("gone")) }
    }

    @Test func aConnectedMachineWhoseControlSocketVanishedSaysToReconnect() async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("a")], to: defaults)
        let registry = LeoMachineRegistry.isolatedForTesting(defaults: defaults)
        registry.start(flavor: .socketEvents)
        try await until { @MainActor in registry.status(for: .remote("a")) == .connected }

        #expect(throws: LeoFileAccessError.unavailable(reason: LeoMachineRegistry.missingControlSocket)) {
            try registry.makeCommandRunner(for: .remote("a"))
        }
        registry.shutdown()
    }

    @Test func foreignOrOccupiedSocketThrowsUnavailable() async throws {
        // Something that isn't a socket sits where the master's socket belongs: `.unavailable`,
        // never a runner that would dial.
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("a")], to: defaults)
        let registry = LeoMachineRegistry.isolatedForTesting(defaults: defaults)
        let configuration = Support.host("a")
        let path = registry.environment.controlPath(for: configuration)
        try LeoControlSocketDirectory.prepare(registry.environment.controlSocketDirectory)
        FileManager.default.createFile(atPath: path, contents: Data())  // a regular file where the socket belongs
        defer { try? FileManager.default.removeItem(atPath: path) }

        #expect(throws: LeoFileAccessError.unavailable(reason: LeoMachineRegistry.occupiedControlPath)) {
            try registry.makeCommandRunner(for: .remote("a"))
        }
    }

    @Test func sameHostSharesOneLimiter() throws {
        let registry = LeoMachineRegistry.isolatedForTesting()
        let first = try limited(try registry.makeCommandRunner(for: .local))
        let second = try limited(try registry.makeCommandRunner(for: .local))
        #expect(first.limiter === second.limiter)
        #expect(registry.gitVersionCache(for: .local) === registry.gitVersionCache(for: .local))
    }

    @Test func differentHostsDoNot() async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("a")], to: defaults)
        let tunnels = LeoFakeTunnels()
        tunnels.script(Support.host("a").sshTarget, .hangs)
        let registry = LeoMachineRegistry.isolatedForTesting(defaults: defaults, tunnels: tunnels)

        #expect(registry.commandLimiter(for: .local) !== registry.commandLimiter(for: .remote("a")))
        #expect(registry.gitVersionCache(for: .local) !== registry.gitVersionCache(for: .remote("a")))
    }
}
