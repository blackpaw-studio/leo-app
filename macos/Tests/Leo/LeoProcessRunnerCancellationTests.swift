import Darwin
import Foundation
import Testing

@testable import Ghostty

/// Cancelling a `runTerminatingOnCancel` call takes its child with it: a
/// superseded connection attempt must not leave ssh asking for a signature.
@Suite(.timeLimit(.minutes(1)))
struct LeoProcessRunnerCancellationTests {
    @Test func cancellingTerminatesTheChildBeforeTheCallReturns() async throws {
        try await withPIDFile { pidFile in
            let call = Task {
                try await LeoProcessRunner().runTerminatingOnCancel(
                    executable: "/bin/sh", arguments: ["-c", "echo $$ > \"$0\"; exec /bin/sleep 30", pidFile], timeout: 30
                )
            }
            try await until("the child never started") { Self.pid(in: pidFile) != nil }
            let pid = try #require(Self.pid(in: pidFile))

            call.cancel()

            await #expect(throws: CancellationError.self) { try await call.value }
            #expect(kill(pid, 0) == -1 && errno == ESRCH, "the child outlived its cancelled call")
        }
    }

    @Test func aCallCancelledBeforeItStartsLaunchesNothing() async throws {
        try await withPIDFile { pidFile in
            let call = Task {
                while !Task.isCancelled { await Task.yield() }
                return try await LeoProcessRunner().runTerminatingOnCancel(
                    executable: "/usr/bin/touch", arguments: [pidFile], timeout: 30
                )
            }
            call.cancel()

            await #expect(throws: CancellationError.self) { try await call.value }
            #expect(!FileManager.default.fileExists(atPath: pidFile))
        }
    }

    private static func pid(in path: String) -> pid_t? {
        (try? String(contentsOfFile: path, encoding: .utf8)).flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    private func withPIDFile(_ body: (String) async throws -> Void) async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("leo-cancel-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        try await body(path)
    }
}
