#if os(macOS)
import Foundation

@testable import LeoKit

/// A real-process `LeoCommandRunner` for integration tests against a throwaway repository.
/// It is the test-side stand-in for the app's runners: no timeouts or limits, a scrubbed
/// environment (`HOME` in the temp dir, no system git config), and blocking pipe reads off the
/// cooperative pool.
struct LeoTestProcessRunner: LeoCommandRunner {
    let home: URL
    /// Extra environment for later commands, e.g. a fixed `GIT_COMMITTER_DATE`. Shared by copies.
    let overrides = Locked<[String: String]>([:])

    /// Every run parks three GCD global-queue threads (the run, and a reader per pipe). With
    /// more concurrent runs than the pool has threads, the readers never start and every test
    /// stalls, so runs share a few permits (a hang of the whole suite otherwise).
    private static let gate = LeoCommandLimiter(permits: 8)

    private static let searchPath = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]

    static func executable(named tool: String) -> URL? {
        searchPath.map { URL(fileURLWithPath: $0).appendingPathComponent(tool) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    static var gitIsInstalled: Bool { executable(named: "git") != nil }
    static var ripgrepIsInstalled: Bool { executable(named: "rg") != nil }

    private var environment: [String: String] {
        let base: [String: String] = [
            "HOME": home.path, "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_TERMINAL_PROMPT": "0", "LC_ALL": "C",
            "PATH": Self.searchPath.joined(separator: ":"),
            "GIT_AUTHOR_NAME": "Test Author", "GIT_AUTHOR_EMAIL": "author@example.com",
            "GIT_COMMITTER_NAME": "Test Committer", "GIT_COMMITTER_EMAIL": "committer@example.com",
        ]
        return base.merging(overrides.value) { _, new in new }
    }

    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        if let reason = command.invalidReason { throw .launchFailed(reason) }
        guard let tool = command.argv.first, let executable = Self.executable(named: tool) else {
            throw .toolMissing(command.argv.first ?? "")
        }
        try await Self.gate.acquire()
        let outcome: Result<LeoCommandResult, LeoCommandError> = await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: blockingRun(command, executable: executable))
            }
        }
        await Self.gate.release()
        return try outcome.get()
    }

    private func blockingRun(_ command: LeoCommand, executable: URL) -> Result<LeoCommandResult, LeoCommandError> {
        let process = Process()
        process.executableURL = executable
        process.arguments = Array(command.argv.dropFirst())
        process.currentDirectoryURL = URL(fileURLWithPath: command.directory)
        process.environment = environment
        let stdout = Pipe()
        let stderr = Pipe()
        let stdin = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        process.standardInput = command.stdin == nil ? FileHandle.nullDevice : stdin
        do { try process.run() } catch { return .failure(.launchFailed("\(error)")) }

        let group = DispatchGroup()
        let output = Locked<Data>(Data())
        let errors = Locked<Data>(Data())
        for (pipe, sink) in [(stdout, output), (stderr, errors)] {
            group.enter()
            DispatchQueue.global().async {
                sink.set(pipe.fileHandleForReading.readDataToEndOfFile())
                group.leave()
            }
        }
        if let data = command.stdin {
            try? stdin.fileHandleForWriting.write(contentsOf: data)
            try? stdin.fileHandleForWriting.close()
        }
        process.waitUntilExit()
        group.wait()
        return .success(
            LeoCommandResult(status: process.terminationStatus, stdout: output.value, stderr: String(lossyUTF8: errors.value)))
    }
}

final class Locked<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value { lock.withLock { stored } }
    func set(_ value: Value) { lock.withLock { stored = value } }
}

/// A throwaway directory that is removed when the test ends.
final class LeoTempDirectory: @unchecked Sendable {
    let url: URL

    init() throws {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("leo-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        // Resolve symlinks (/var → /private/var) so paths match what git reports. Foundation's
        // resolvingSymlinksInPath() strips /private, so this uses realpath.
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(base.path, &buffer) != nil else { throw CocoaError(.fileNoSuchFile) }
        url = URL(fileURLWithPath: String(cString: buffer), isDirectory: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    var path: String { url.path }
}
#endif
