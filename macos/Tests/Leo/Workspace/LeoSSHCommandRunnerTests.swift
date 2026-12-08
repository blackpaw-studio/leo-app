import Foundation
import LeoKit
import Testing

@testable import Ghostty

/// `LeoSSHCommandRunner` against a fake `ssh`: a script that records its arguments and plays a
/// scripted exit status, so the status mapping is checked without a network.
struct LeoSSHCommandRunnerTests {
    static let controlPath = "/tmp/leo-ctl/abc.sock"

    final class Sandbox: @unchecked Sendable {
        let directory: URL
        let argvFile: URL

        init(exit status: Int32, stderr: String = "", stdout: String = "", echoStdin: Bool = false) throws {
            directory = try LeoExecTestSupport.temporaryDirectory()
            argvFile = directory.appendingPathComponent("argv")
            let body = echoStdin ? "cat\n" : ""
            let script = """
                #!/bin/sh
                printf '%s\\0' "$@" > '\(argvFile.path)'
                \(body)printf '%s' '\(stdout)'
                printf '%s' '\(stderr)' >&2
                exit \(status)
                """
            let ssh = directory.appendingPathComponent("ssh")
            try script.write(to: ssh, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ssh.path)
        }

        deinit { try? FileManager.default.removeItem(at: directory) }

        var ssh: URL { directory.appendingPathComponent("ssh") }
        var wasLaunched: Bool { FileManager.default.fileExists(atPath: argvFile.path) }

        var recordedArguments: [String] {
            guard let data = try? Data(contentsOf: argvFile) else { return [] }
            return data.split(separator: 0, omittingEmptySubsequences: false).dropLast().map { String(bytes: $0, encoding: .utf8) ?? "" }
        }
    }

    static let configuration = LeoHostConfiguration(name: "work", sshTarget: "evan@work")

    static func runner(
        _ sandbox: Sandbox, sockets: [LeoControlSocketState] = [.live, .live]
    ) -> LeoSSHCommandRunner {
        let remaining = LockedQueue(sockets)
        return LeoSSHCommandRunner(
            sshExecutable: sandbox.ssh, command: LeoSSHCommand(configuration: configuration), controlPath: controlPath,
            // Capturing the sandbox ties the fake ssh's directory to the runner's lifetime.
            inspectSocket: { _ in withExtendedLifetime(sandbox) { remaining.next() } })
    }

    static let status = LeoExecTestSupport.command(["git", "status"], directory: "/srv/repo")

    static func run(_ runner: LeoSSHCommandRunner, _ command: LeoCommand = status) async -> Result<LeoCommandResult, LeoCommandError> {
        await LeoExecTestSupport.capture { () async throws(LeoCommandError) -> LeoCommandResult in try await runner.run(command) }
    }

    @Test func exit127IsToolMissing() async throws {
        let sandbox = try Sandbox(exit: 127)
        let result = await Self.run(Self.runner(sandbox), LeoExecTestSupport.command(["rg", "--files"], directory: "/srv/repo"))
        #expect(result.failure == .toolMissing("rg"))
    }

    @Test func exit125IsMissingFolder() async throws {
        let result = await Self.run(Self.runner(try Sandbox(exit: 125)))
        #expect(result.failure == .launchFailed("workspace folder is missing"))
    }

    @Test func exit255WithConnectionGoneIsDisconnected() async throws {
        // Live when the run starts, gone when ssh fails.
        let result = await Self.run(Self.runner(try Sandbox(exit: 255, stderr: "Control socket connect: No such file"), sockets: [.live, .stale]))
        #expect(result.failure == .disconnected)
        let absent = await Self.run(Self.runner(try Sandbox(exit: 255), sockets: [.live, .absent]))
        #expect(absent.failure == .disconnected)
    }

    @Test func exit255WithLiveConnectionIsLaunchFailedWithSanitizedDetail() async throws {
        let stderr = "mux_client_request_session: session request failed: Session open refused by peer\nsecond line"
        let result = await Self.run(Self.runner(try Sandbox(exit: 255, stderr: stderr)))
        #expect(result.failure == .launchFailed("ssh: mux_client_request_session: session request failed: Session open refused by peer"))
    }

    @Test func serverTextCannotInjectControlCharactersIntoTheDetail() async throws {
        let result = await Self.run(Self.runner(try Sandbox(exit: 255, stderr: "bad\u{1b}[31m thing")))
        guard case .launchFailed(let message) = result.failure else {
            Issue.record("expected launchFailed")
            return
        }
        #expect(message.hasPrefix("ssh: "))
        #expect(!message.unicodeScalars.contains { $0.value == 0x1b })
    }

    @Test func absentSocketFailsBeforeLaunch() async throws {
        let sandbox = try Sandbox(exit: 0)
        let result = await Self.run(Self.runner(sandbox, sockets: [.absent]))
        #expect(result.failure == .disconnected)
        #expect(!sandbox.wasLaunched, "ssh must never be started without a master: it would dial")
    }

    @Test(arguments: [LeoControlSocketState.stale, .notASocket, .foreign])
    func anUnusableSocketFailsBeforeLaunch(state: LeoControlSocketState) async throws {
        let sandbox = try Sandbox(exit: 0)
        let result = await Self.run(Self.runner(sandbox, sockets: [state]))
        #expect(result.failure != nil)
        #expect(!sandbox.wasLaunched)
    }

    @Test func argvMatchesExecArguments() async throws {
        let sandbox = try Sandbox(exit: 0)
        let request = LeoExecTestSupport.command(["git", "diff", "--", "a b"], directory: "/srv/my repo")
        _ = try #require(await Self.run(Self.runner(sandbox), request).success)
        let expected = try LeoSSHCommand(configuration: Self.configuration).execArguments(
            controlPath: Self.controlPath, directory: "/srv/my repo", argv: ["git", "diff", "--", "a b"])
        #expect(sandbox.recordedArguments == expected)
    }

    @Test func outputStatusAndStdinPassThroughOnSuccess() async throws {
        let sandbox = try Sandbox(exit: 1, stdout: "", echoStdin: true)
        let request = LeoExecTestSupport.command(["git", "apply"], directory: "/srv/repo", stdin: Data("patch".utf8))
        let result = try #require(await Self.run(Self.runner(sandbox), request).success)
        #expect(result.stdout == Data("patch".utf8))
        #expect(result.status == 1, "an ordinary git exit status is the caller's to interpret")
    }

    @Test func invalidCommandsNeverReachSsh() async throws {
        let sandbox = try Sandbox(exit: 0)
        for command in [
            LeoExecTestSupport.command(["git", "a\u{0}b"], directory: "/srv"),
            LeoExecTestSupport.command(["git"], directory: "relative"),
            LeoExecTestSupport.command(["bash", "-c", "x"], directory: "/srv"),
        ] {
            guard case .launchFailed = await Self.run(Self.runner(sandbox), command).failure else {
                Issue.record("\(command.argv) should be refused")
                continue
            }
        }
        #expect(!sandbox.wasLaunched)
    }

    // MARK: Streaming

    static func stream(_ runner: LeoSSHCommandRunner, _ command: LeoCommand) async -> LeoStreamLog {
        let log = LeoStreamLog()
        await log.consume(runner.stream(command))
        return log
    }

    @Test func streamMaps127ToToolMissing() async throws {
        let log = await Self.stream(Self.runner(try Sandbox(exit: 127)), LeoExecTestSupport.command(["rg", "x"], directory: "/srv/repo"))
        #expect(await log.failure == .toolMissing("rg"))
        #expect(await log.exit == nil, "the mapped failure replaces the exit")
    }

    @Test func streamMaps255WithConnectionGoneToDisconnected() async throws {
        let log = await Self.stream(Self.runner(try Sandbox(exit: 255), sockets: [.live, .absent]), Self.status)
        #expect(await log.failure == .disconnected)
    }

    @Test func streamPassesOutputAndStatusThrough() async throws {
        let sandbox = try Sandbox(exit: 1, stderr: "warn", stdout: "found")
        let log = await Self.stream(Self.runner(sandbox), LeoExecTestSupport.command(["rg", "x"], directory: "/srv/repo"))
        #expect(await log.stdout == Data("found".utf8))
        #expect(await log.exit == .exit(status: 1, stderr: "warn"))
        let expected = try LeoSSHCommand(configuration: Self.configuration).execArguments(
            controlPath: Self.controlPath, directory: "/srv/repo", argv: ["rg", "x"], stopsWhenStdinCloses: true)
        #expect(sandbox.recordedArguments == expected)
    }

    @Test func aStreamRunsTheScriptThatStopsWhenSshGoesAway() async throws {
        let sandbox = try Sandbox(exit: 0)
        _ = await Self.stream(Self.runner(sandbox), LeoExecTestSupport.command(["rg", "x"], directory: "/srv/repo"))
        let ssh = LeoSSHCommand(configuration: Self.configuration)
        let streamed = try ssh.execArguments(controlPath: Self.controlPath, directory: "/srv/repo", argv: ["rg", "x"], stopsWhenStdinCloses: true)
        let plain = try ssh.execArguments(controlPath: Self.controlPath, directory: "/srv/repo", argv: ["rg", "x"])
        #expect(sandbox.recordedArguments == streamed)
        #expect(sandbox.recordedArguments != plain, "a buffered run keeps the plain exec script")
    }

    @Test func streamWithoutALiveConnectionNeverLaunches() async throws {
        let sandbox = try Sandbox(exit: 0)
        let log = await Self.stream(Self.runner(sandbox, sockets: [.absent]), Self.status)
        #expect(await log.failure == .disconnected)
        #expect(!sandbox.wasLaunched)
    }
}

/// Hands out scripted values in order, repeating the last one.
final class LockedQueue<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Value]

    init(_ values: [Value]) { self.values = values }

    func next() -> Value {
        lock.withLock { values.count > 1 ? values.removeFirst() : values[0] }
    }
}
