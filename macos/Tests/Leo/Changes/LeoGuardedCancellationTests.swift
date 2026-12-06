import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A refresh that a newer one overtakes is cancelled: that is not a lost connection, and it must not
/// close the file access the next load uses.
@MainActor
struct LeoGuardedCancellationTests {
    private struct FailingRunner: LeoCommandRunner {
        let error: LeoCommandError
        func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult { throw error }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func bump() { lock.withLock { value += 1 } }
    }

    private func workspace(_ error: LeoCommandError) -> LeoGitWorkspace {
        LeoGitWorkspace(
            runner: FailingRunner(error: error), directory: "/repo", versionCache: LeoGitVersionCache(), files: LeoFileAccessor.local(),
            sleep: { _ in })
    }

    @Test func aCancelledCommandIsNotATransportFailure() async {
        let failures = Counter()
        let source = LeoGitChangesSource(
            workspace: workspace(.cancelled), files: LeoFileAccessor.local(), onTransportFailure: { failures.bump() })

        _ = try? await source.changeList(.allChanges, hideWhitespace: false)

        #expect(failures.count == 0)
    }

    @Test func aCommandThatCouldNotRunStillIs() async {
        let failures = Counter()
        let source = LeoGitChangesSource(
            workspace: workspace(.timedOut), files: LeoFileAccessor.local(), onTransportFailure: { failures.bump() })

        _ = try? await source.changeList(.allChanges, hideWhitespace: false)

        #expect(failures.count == 1)
    }

    @Test func aSupersededRefreshLeavesTheFileAccessOpenForTheNextLoad() async {
        let probe = LeoCloseProbe(LeoFileAccessor.local())
        let made = Counter()
        let provider = LeoChangesSourceProvider(
            scope: { (.local, "/repo") },
            make: { [workspace = workspace(.cancelled)] _, _ in
                made.bump()
                return (workspace, probe)
            })
        let first = provider.source()
        _ = try? await first?.changeList(.allChanges, hideWhitespace: false)
        for _ in 0..<50 { await Task.yield() }

        #expect(!probe.hasClosed)
        _ = provider.source()
        #expect(made.count == 1, "the same source serves the next load")
    }

    @Test func aRealTransportFailureStillReplacesTheSourceAndClosesItsAccess() async {
        let probe = LeoCloseProbe(LeoFileAccessor.local())
        let made = Counter()
        let provider = LeoChangesSourceProvider(
            scope: { (.local, "/repo") },
            make: { [workspace = workspace(.disconnected)] _, _ in
                made.bump()
                return (workspace, probe)
            })
        _ = try? await provider.source()?.changeList(.allChanges, hideWhitespace: false)

        await leoWaitUntil { probe.hasClosed }

        #expect(probe.hasClosed)
        _ = provider.source()
        #expect(made.count == 2)
    }
}
