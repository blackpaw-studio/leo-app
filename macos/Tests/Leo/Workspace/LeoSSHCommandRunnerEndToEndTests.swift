import Foundation
import LeoKit
import Testing

@testable import Ghostty

/// Opt-in: runs the real exec transport (`LeoSSHCommandRunner` over a real ControlMaster
/// built from the app's own argv) against sshd on this machine. Not part of the default suite.
///
///     TEST_RUNNER_LEO_SSH_E2E_HOST=localhost xcodebuild test-without-building … \
///       -only-testing:GhosttyTests/LeoSSHCommandRunnerEndToEndTests
///
/// Not covered: `.toolMissing` through ssh. The fixed remote script extends `PATH`, so a tool
/// can only be missing on a host without it; that mapping is covered by `LeoSSHCommandRunnerTests`.
@Suite(.hostOnly, .serialized, .enabled(if: LeoSSHEndToEnd.isEnabled), LeoSSHEndToEnd.trait)
struct LeoSSHCommandRunnerEndToEndTests {
    static let hostileNames = [
        "-rf", "--force", "$(touch pwned)", "a\"b", "a'b", "new\nline", ":(top)x", "*", "sp ace", "back\\slash",
        "tab\there", "ünï",
    ]

    struct Scratch {
        let url: URL
        let runner: LeoSSHCommandRunner
        let workspace: LeoGitWorkspace

        static func make(_ connection: LeoSSHEndToEndConnection) throws -> Scratch {
            let url = URL(fileURLWithPath: connection.remoteDirectory).appendingPathComponent("repo-\(UUID().uuidString.prefix(6)) q")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            let runner = connection.makeCommandRunner()
            let workspace = LeoGitWorkspace(runner: runner, directory: url.path, versionCache: LeoGitVersionCache(), sleep: { try? await Task.sleep(for: $0) })
            return Scratch(url: url, runner: runner, workspace: workspace)
        }

        @discardableResult
        func git(_ arguments: String...) async throws -> LeoCommandResult {
            try await runner.run(LeoExecTestSupport.command(["git"] + arguments, directory: url.path))
        }
    }

    static func connection() throws -> LeoSSHEndToEndConnection {
        try #require(LeoSSHEndToEnd.current, "the suite trait should have started a connection")
    }

    /// Whether a process whose command line matches `pattern` is running on this machine (the
    /// end-to-end host is localhost).
    static func isRunning(_ pattern: String) -> Bool {
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        probe.arguments = ["-f", pattern]
        probe.standardOutput = FileHandle.nullDevice
        probe.standardError = FileHandle.nullDevice
        guard (try? probe.run()) != nil else { return false }
        probe.waitUntilExit()
        return probe.terminationStatus == 0
    }

    @Test func cancellingAStreamStopsTheRemoteCommand() async throws {
        let scratch = try Scratch.make(try Self.connection())
        let fifo = scratch.url.appendingPathComponent("block.fifo")
        try #require(mkfifo(fifo.path, 0o600) == 0)
        // rg blocks opening a FIFO with no writer, so it runs until something kills it.
        let sentinel = "leo-e2e-\(UUID().uuidString)"
        let pattern = "^rg -e \(sentinel)"
        defer {
            let cleanup = Process()
            cleanup.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
            cleanup.arguments = ["-f", pattern]
            try? cleanup.run()
            cleanup.waitUntilExit()
        }
        let log = LeoStreamLog()
        let command = LeoExecTestSupport.command(["rg", "-e", sentinel, "--", "block.fifo"], directory: scratch.url.path)
        let consumer = Task { await log.consume(scratch.runner.stream(command)) }
        await awaitCondition(timeout: LeoExecTestSupport.hangGuard, message: "the remote rg never started") { Self.isRunning(pattern) }

        consumer.cancel()
        await consumer.value
        await awaitCondition(timeout: LeoExecTestSupport.hangGuard, message: "the remote rg outlived the cancel") { !Self.isRunning(pattern) }
    }

    @Test func aStreamedSearchFindsMatchesOverSSH() async throws {
        let scratch = try Scratch.make(try Self.connection())
        try "a needle here\n".write(to: scratch.url.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        var paths: [String] = []
        var summary: LeoSearchSummary?
        for try await update in scratch.workspace.searchStream(LeoSearchQuery(pattern: "needle")) {
            switch update {
            case .file(let file): paths.append(file.path)
            case .finished(let finished): summary = finished
            }
        }
        #expect(paths == ["a.txt"])
        #expect(summary?.engine == .ripgrep)
        #expect(summary?.isTruncated == false)
    }

    @Test func gitStagesCommitsAndDiscardsHostileNamesOverSSH() async throws {
        let scratch = try Scratch.make(try Self.connection())
        try await scratch.git("init", "-q")
        try await scratch.git("symbolic-ref", "HEAD", "refs/heads/main")
        for (key, value) in [("user.name", "E2E"), ("user.email", "e2e@example.com"), ("commit.gpgsign", "false")] {
            try await scratch.git("config", key, value)
        }
        try "base\n".write(to: scratch.url.appendingPathComponent("base.txt"), atomically: true, encoding: .utf8)
        try await scratch.workspace.stageFile("base.txt")
        try await scratch.workspace.commit(message: "base")

        for name in Self.hostileNames { try "one\n".write(to: scratch.url.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        for name in Self.hostileNames { try await scratch.workspace.stageFile(name) }
        #expect(Set(try await scratch.workspace.status().entries.map(\.path)) == Set(Self.hostileNames))
        try await scratch.workspace.commit(message: "#1 hostile")
        #expect(Set(try await scratch.workspace.listFiles().paths) == Set(Self.hostileNames + ["base.txt"]))

        for name in Self.hostileNames { try "two\n".write(to: scratch.url.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        #expect(Set(try await scratch.workspace.diff(from: "HEAD").map(\.path)) == Set(Self.hostileNames))
        for name in Self.hostileNames {
            try await scratch.workspace.discard(path: name)
            #expect(try String(contentsOf: scratch.url.appendingPathComponent(name), encoding: .utf8) == "one\n")
        }
        let leaked = (FileManager.default.enumerator(atPath: try Self.connection().remoteDirectory)?.allObjects as? [String] ?? [])
            .filter { $0.hasSuffix("pwned") }
        #expect(leaked.isEmpty)
        #expect(try await scratch.workspace.status().entries.isEmpty)
    }

    @Test func ripgrepFindsAPatternThatStartsWithADash() async throws {
        let scratch = try Scratch.make(try Self.connection())
        try "a line with -needle inside\nnothing here\n".write(to: scratch.url.appendingPathComponent("f.txt"), atomically: true, encoding: .utf8)
        // Needs rg on the E2E host (the not-a-repository search path); a missing rg fails with `.toolMissing`.
        let results = try await scratch.workspace.search(LeoSearchQuery(pattern: "-needle"))
        #expect(results.files.map(\.path) == ["f.txt"])
        #expect(results.files.first?.matches.first?.ranges == [12..<19])
    }

    @Test func aMissingDirectoryMapsToTheMissingFolderError() async throws {
        let runner = try Self.connection().makeCommandRunner()
        let missing = try Self.connection().remoteDirectory + "/does-not-exist"
        let result = await LeoExecTestSupport.capture { () async throws(LeoCommandError) -> LeoCommandResult in
            try await runner.run(LeoExecTestSupport.command(["git", "status"], directory: missing))
        }
        #expect(result.failure == .launchFailed("workspace folder is missing"))
    }

    @Test func killingTheConnectionGivesDisconnectedWithoutDialling() async throws {
        let own = try await LeoSSHEndToEndConnection.start(host: LeoSSHEndToEnd.allowedHost)
        let runner = own.makeCommandRunner()
        let request = LeoExecTestSupport.command(["git", "--version"], directory: own.remoteDirectory)
        let before = await LeoExecTestSupport.capture { () async throws(LeoCommandError) -> LeoCommandResult in try await runner.run(request) }
        #expect(before.success?.status == 0)

        await own.endConnection()
        let after = await LeoExecTestSupport.capture { () async throws(LeoCommandError) -> LeoCommandResult in try await runner.run(request) }
        #expect(after.failure == .disconnected)
        #expect(own.controlSocketState != .live, "the runner must not have opened a connection of its own")
        await own.stop()
    }
}
