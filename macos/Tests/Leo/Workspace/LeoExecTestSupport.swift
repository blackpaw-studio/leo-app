import Darwin
import Foundation
import LeoKit

@testable import Ghostty

/// Holds scheduled actions until the test fires them, in order.
final class LeoManualScheduler: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [(delay: TimeInterval, action: @Sendable () -> Void)] = []

    var scheduler: LeoProcessScheduler {
        LeoProcessScheduler { [self] delay, action in lock.withLock { pending.append((delay, action)) } }
    }

    var delays: [TimeInterval] { lock.withLock { pending.map(\.delay) } }

    func fireNext() {
        let next = lock.withLock { pending.isEmpty ? nil : pending.removeFirst() }
        next?.action()
    }

    /// Fires everything, including what firing schedules.
    func fireAll() {
        while !delays.isEmpty { fireNext() }
    }
}

/// A weak reference a test can poll to see an object go away.
final class LeoWeakBox: @unchecked Sendable {
    private let lock = NSLock()
    private weak var stored: AnyObject?
    var value: AnyObject? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}

/// A run's typed outcome, filled in when it ends.
actor LeoRunOutcome {
    private(set) var value: Result<LeoCommandResult, LeoCommandError>?
    func set(_ result: Result<LeoCommandResult, LeoCommandError>) { value = result }
}

enum LeoExecTestSupport {
    /// Only turns a hang into a failure: nothing is timed against it.
    static let hangGuard: TimeInterval = 60

    static func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("leo-exec-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The directory's real path (/var → /private/var), which is what tools report.
    static func realPath(_ url: URL) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(url.path, &buffer) != nil else { return url.path }
        return String(cString: buffer)
    }

    static func pid(in file: URL) -> pid_t? {
        guard let text = try? String(contentsOf: file, encoding: .utf8), text.hasSuffix("\n") else { return nil }
        return pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func capture(
        _ body: @escaping @Sendable () async throws(LeoCommandError) -> LeoCommandResult
    ) async -> Result<LeoCommandResult, LeoCommandError> {
        do throws(LeoCommandError) { return .success(try await body()) } catch { return .failure(error) }
    }

    static func command(
        _ argv: [String], directory: String, stdin: Data? = nil, timeout: Duration = .seconds(30), limit: Int = 1 << 20
    ) -> LeoCommand {
        LeoCommand(argv: argv, directory: directory, stdin: stdin, timeout: timeout, outputLimit: limit)
    }
}

extension Result where Failure == LeoCommandError {
    var failure: LeoCommandError? { if case .failure(let error) = self { error } else { nil } }
    var success: Success? { if case .success(let value) = self { value } else { nil } }
}
