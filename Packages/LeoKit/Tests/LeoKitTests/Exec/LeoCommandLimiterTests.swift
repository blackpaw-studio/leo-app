import Foundation
import Testing

@testable import LeoKit

struct LeoCommandLimiterTests {
    static func command(_ tag: String) -> LeoCommand {
        LeoCommand(
            argv: ["git", tag], directory: "/repo", stdin: nil,
            timeout: LeoCommandTimeout.read, outputLimit: LeoCommandOutputLimit.small)
    }

    /// A runner whose commands finish only when their per-tag gate opens.
    static func gatedRunner(gates: [String: LeoTestGate]) -> LeoFakeCommandRunner {
        LeoFakeCommandRunner { command in
            await gates[command.argv[1]]?.wait()
            return .ok(command.argv[1])
        }
    }

    /// Starts `command` on `runner`, capturing the typed outcome so it can be compared.
    static func outcome(of runner: any LeoCommandRunner, _ command: LeoCommand)
        -> Task<Result<LeoCommandResult, LeoCommandError>, Never>
    {
        Task { await leoCapture { () async throws(LeoCommandError) -> LeoCommandResult in try await runner.run(command) } }
    }

    @Test func fifthCommandWaitsForAFreeSlot() async throws {
        let gates = Dictionary(uniqueKeysWithValues: (1...5).map { ("c\($0)", LeoTestGate()) })
        let fake = Self.gatedRunner(gates: gates)
        let limiter = LeoCommandLimiter(permits: 4)
        let runner = LeoLimitedCommandRunner(wrapping: fake, limiter: limiter)

        var tasks: [Task<Result<LeoCommandResult, LeoCommandError>, Never>] = []
        for index in 1...4 {
            tasks.append(Self.outcome(of: runner, Self.command("c\(index)")))
            await fake.waitForCommands(index)
        }
        tasks.append(Self.outcome(of: runner, Self.command("c5")))
        await limiter.waitUntilQueued(1)
        // The fifth is queued, not started: only 4 are in flight.
        #expect(await fake.commands.count == 4)

        await gates["c1"]!.open()
        await fake.waitForCommands(5)
        #expect(await fake.commands.map { $0.argv[1] } == ["c1", "c2", "c3", "c4", "c5"])

        for gate in gates.values { await gate.open() }
        for task in tasks { #expect(await task.value.isSuccess) }
    }

    @Test func cancelledWaiterThrowsCancelledAndLeaksNoPermit() async throws {
        let blocker = LeoTestGate()
        let fake = LeoFakeCommandRunner { command in
            if command.argv[1].hasPrefix("hold") { await blocker.wait() }
            return .ok()
        }
        let runner = LeoLimitedCommandRunner(wrapping: fake, limiter: LeoCommandLimiter(permits: 4))

        let holders = (1...4).map { index in Task { try await runner.run(Self.command("hold\(index)")) } }
        await fake.waitForCommands(4)
        let waiter = Self.outcome(of: runner, Self.command("waiter"))
        waiter.cancel()
        #expect(await waiter.value.isFailure(.cancelled))
        #expect(await fake.commands.count == 4, "a cancelled waiter must never start")

        await blocker.open()
        for holder in holders { _ = try await holder.value }

        // Every permit is back: four new commands all run at once.
        let gate = LeoTestGate()
        let second = LeoFakeCommandRunner { _ in await gate.wait(); return .ok() }
        let again = LeoLimitedCommandRunner(wrapping: second, limiter: runner.limiter)
        let fresh = (1...4).map { index in Task { try await again.run(Self.command("n\(index)")) } }
        await second.waitForCommands(4)
        await gate.open()
        for task in fresh { _ = try await task.value }
    }

    @Test func slotsAreGrantedInArrivalOrder() async throws {
        let limiter = LeoCommandLimiter(permits: 1)
        let gate = LeoTestGate()
        let fake = LeoFakeCommandRunner { command in
            if command.argv[1] == "first" { await gate.wait() }
            return .ok()
        }
        let runner = LeoLimitedCommandRunner(wrapping: fake, limiter: limiter)

        let first = Task { try await runner.run(Self.command("first")) }
        await fake.waitForCommands(1)
        var rest: [Task<Result<LeoCommandResult, LeoCommandError>, Never>] = []
        for tag in ["second", "third", "fourth"] {
            rest.append(Self.outcome(of: runner, Self.command(tag)))
            // Wait until this waiter is queued before enqueuing the next.
            await limiter.waitUntilQueued(rest.count)
        }
        await gate.open()
        _ = try await first.value
        for task in rest { #expect(await task.value.isSuccess) }
        #expect(await fake.commands.map { $0.argv[1] } == ["first", "second", "third", "fourth"])
    }

    @Test func failedCommandReleasesItsSlot() async throws {
        let limiter = LeoCommandLimiter(permits: 1)
        let failing = LeoFakeCommandRunner { (_: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult in
            throw .timedOut
        }
        let runner = LeoLimitedCommandRunner(wrapping: failing, limiter: limiter)
        #expect(await Self.outcome(of: runner, Self.command("x")).value.isFailure(.timedOut))

        let ok = LeoLimitedCommandRunner(wrapping: LeoFakeCommandRunner.succeeding(), limiter: limiter)
        let result = try await ok.run(Self.command("y"))
        #expect(result.status == 0)
    }
}
