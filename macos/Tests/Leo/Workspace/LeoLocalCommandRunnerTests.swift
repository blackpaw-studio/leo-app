import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoLocalCommandRunnerTests {
    static let realLookup = LeoExecutableLookup()
    static var hasGit: Bool { realLookup.resolve("git") != nil }
    static var hasRipgrep: Bool { realLookup.resolve("rg") != nil }

    static func run(_ command: LeoCommand) async -> Result<LeoCommandResult, LeoCommandError> {
        await run(LeoLocalCommandRunner(), command)
    }

    static func run(_ runner: LeoLocalCommandRunner, _ command: LeoCommand) async -> Result<LeoCommandResult, LeoCommandError> {
        await LeoExecTestSupport.capture { () async throws(LeoCommandError) -> LeoCommandResult in try await runner.run(command) }
    }

    @Test(.enabled(if: hasRipgrep)) func outputPastLimitThrowsOutputTooLarge() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for index in 0..<200 { try Data().write(to: directory.appendingPathComponent("a-reasonably-long-file-name-\(index).txt")) }
        let result = await Self.run(LeoExecTestSupport.command(["rg", "--files"], directory: directory.path, limit: 256))
        #expect(result.failure == .outputTooLarge)
    }

    @Test(.enabled(if: hasGit)) func stdinReachesTool() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let command = LeoExecTestSupport.command(["git", "hash-object", "--stdin"], directory: directory.path, stdin: Data("hello\n".utf8))
        let result = try #require(await Self.run(command).success)
        #expect(String(bytes: result.stdout, encoding: .utf8) == "ce013625030ba8dba906f756967f9e9ca394464a\n")
    }

    @Test(.enabled(if: hasGit)) func runsInDirectory() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sub = directory.appendingPathComponent("a space")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        _ = try #require(await Self.run(LeoExecTestSupport.command(["git", "init", "-q"], directory: sub.path)).success)

        let result = try #require(await Self.run(LeoExecTestSupport.command(["git", "rev-parse", "--show-toplevel"], directory: sub.path)).success)
        #expect(String(bytes: result.stdout, encoding: .utf8) == LeoExecTestSupport.realPath(sub) + "\n")
    }

    @Test(.enabled(if: hasGit)) func aLeakedGitDirCannotRedirectGit() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try #require(await Self.run(LeoExecTestSupport.command(["git", "init", "-q"], directory: directory.path)).success)
        var base = ProcessInfo.processInfo.environment
        base["GIT_DIR"] = "/nonexistent/elsewhere"
        base["GIT_WORK_TREE"] = "/nonexistent/tree"
        let runner = LeoLocalCommandRunner(baseEnvironment: base)

        let result = try #require(await Self.run(runner, LeoExecTestSupport.command(["git", "rev-parse", "--show-toplevel"], directory: directory.path)).success)
        #expect(result.status == 0)
        #expect(String(bytes: result.stdout, encoding: .utf8) == LeoExecTestSupport.realPath(directory) + "\n")
    }

    @Test func missingToolThrowsToolMissingWithoutLaunching() async {
        let manual = LeoManualScheduler()
        let runner = LeoLocalCommandRunner(
            lookup: LeoExecutableLookup(isExecutable: { _ in false }, path: "/usr/bin", hasCommandLineTools: { true }),
            process: LeoExecProcess(scheduler: manual.scheduler))
        let result = await Self.run(runner, LeoExecTestSupport.command(["rg", "--files"], directory: "/"))
        #expect(result.failure == .toolMissing("rg"))
        #expect(manual.delays.isEmpty, "nothing was launched, so no timeout was scheduled")
    }

    @Test func invalidCommandsAreRefusedBeforeLaunching() async {
        let manual = LeoManualScheduler()
        let runner = LeoLocalCommandRunner(
            lookup: LeoExecutableLookup(isExecutable: { _ in true }, path: "/usr/bin", hasCommandLineTools: { true }),
            process: LeoExecProcess(scheduler: manual.scheduler))
        for command in [
            LeoExecTestSupport.command(["git", "status\u{0}"], directory: "/"),
            LeoExecTestSupport.command(["git", "status"], directory: "relative"),
            LeoExecTestSupport.command(["sh", "-c", "echo hi"], directory: "/"),
            LeoExecTestSupport.command([], directory: "/"),
        ] {
            guard case .launchFailed = await Self.run(runner, command).failure else {
                Issue.record("\(command.argv) should have been refused")
                continue
            }
        }
        #expect(manual.delays.isEmpty)
    }

    @Test func aMissingWorkspaceFolderIsALaunchFailureWithTheSharedMessage() async {
        let runner = LeoLocalCommandRunner(
            lookup: LeoExecutableLookup(isExecutable: { _ in true }, path: "/usr/bin", hasCommandLineTools: { true }),
            directoryExists: { _ in false })
        let result = await Self.run(runner, LeoExecTestSupport.command(["git", "status"], directory: "/gone"))
        #expect(result.failure == .launchFailed("workspace folder is missing"))
    }

    @Test func environmentDropsRepositoryOverridesAndExtendsPath() {
        let runner = LeoLocalCommandRunner(
            lookup: LeoExecutableLookup(isExecutable: { _ in false }, path: "/usr/bin:/bin", hasCommandLineTools: { true }),
            baseEnvironment: ["GIT_DIR": "/x", "GIT_INDEX_FILE": "/y", "GIT_OPTIONAL_LOCKS": "1", "HOME": "/Users/a", "PATH": "/usr/bin:/bin"])
        let environment = runner.environment()
        #expect(environment["GIT_DIR"] == nil)
        #expect(environment["GIT_INDEX_FILE"] == nil)
        #expect(environment["GIT_OPTIONAL_LOCKS"] == nil)
        #expect(environment["HOME"] == "/Users/a")
        #expect(environment["PATH"] == "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")
        #expect(environment["GIT_TERMINAL_PROMPT"] == "0")
    }

    // MARK: Streaming

    @Test func streamCancelKillsProcessGroup() async throws {
        let manual = LeoManualScheduler()
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let pidFile = directory.appendingPathComponent("grandchild")
        // The grandchild ignores SIGTERM, so only a SIGKILL to the whole group can end it.
        let script = "(trap '' TERM; exec /bin/sleep \(Int(LeoExecTestSupport.hangGuard * 2))) & echo $! > '\(pidFile.path)'; printf first; wait"
        let runner = LeoLocalCommandRunner(
            lookup: try LeoExecTestSupport.fakeRipgrep(script, in: directory), process: LeoExecProcess(scheduler: manual.scheduler))
        let log = LeoStreamLog()
        let consumer = Task { await log.consume(runner.stream(LeoExecTestSupport.command(["rg", "x"], directory: directory.path))) }
        await awaitCondition(timeout: LeoExecTestSupport.hangGuard, message: "the first chunk never arrived") {
            await log.stdout == Data("first".utf8)
        }
        let grandchild = try #require(LeoExecTestSupport.pid(in: pidFile))

        consumer.cancel()
        await consumer.value
        let ending = await (log.events, log.failure)
        #expect(await log.exit == nil, "a cancelled stream ends without an exit; got \(ending)")
        manual.fireAll()  // the grace period: SIGKILL to the group
        await awaitCondition(timeout: LeoExecTestSupport.hangGuard, message: "the grandchild outlived the cancel") { kill(grandchild, 0) != 0 }
    }

    @Test(.timeLimit(.minutes(1))) func streamHoldsLimiterPermitUntilEnd() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let go = directory.appendingPathComponent("go")
        let script = "printf first; while [ ! -e '\(go.path)' ]; do /bin/sleep 0.01; done; printf last"
        let limiter = LeoCommandLimiter(permits: 1)
        let runner = LeoLimitedCommandRunner(
            wrapping: LeoLocalCommandRunner(lookup: try LeoExecTestSupport.fakeRipgrep(script, in: directory)), limiter: limiter)
        let log = LeoStreamLog()
        let consumer = Task { await log.consume(runner.stream(LeoExecTestSupport.command(["rg", "x"], directory: directory.path))) }
        await awaitCondition(timeout: LeoExecTestSupport.hangGuard, message: "the first chunk never arrived") {
            await log.stdout == Data("first".utf8)
        }
        guard await log.stdout == Data("first".utf8) else { return }  // already recorded; nothing holds a permit

        let next = Task {
            try await limiter.acquire()
            await limiter.release()
        }
        await limiter.waitUntilQueued(1)  // the running stream still holds the only permit
        #expect(FileManager.default.createFile(atPath: go.path, contents: nil))
        await consumer.value
        #expect(await log.stdout == Data("firstlast".utf8))
        let ending = await (log.events, log.failure)
        #expect(await log.exit == .exit(status: 0, stderr: ""), "got \(ending)")
        try await next.value
    }

    @Test func streamRefusesWhatRunRefuses() async {
        let runner = LeoLocalCommandRunner(
            lookup: LeoExecutableLookup(isExecutable: { _ in false }, path: "/usr/bin", hasCommandLineTools: { true }))
        let log = LeoStreamLog()
        await log.consume(runner.stream(LeoExecTestSupport.command(["rg", "x"], directory: "/")))
        #expect(await log.failure == .toolMissing("rg"))
    }
}
