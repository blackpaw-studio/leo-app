import Foundation

/// Waits for a `Foundation.Process` to exit, from whatever thread the caller is on. Use it instead
/// of `waitUntilExit()` wherever an `await` can come between `run()` and the wait.
///
/// Foundation lists each task, per thread, in an unretained array it never prunes. On a thread
/// whose list holds the task's address, `waitUntilExit()` waits for a completion that Foundation
/// queues on the run loop of the thread that launched it. After an `await`, a Swift test can wake
/// on a pool thread that once launched a task, since freed, at the same address, while this task
/// was launched elsewhere. Nothing ever runs that completion there, so the wait never returns even
/// though `isRunning` is false. A termination handler takes Foundation's other path, which needs no
/// run loop.
final class LeoProcessExit: @unchecked Sendable {
    private let exited = DispatchSemaphore(value: 0)

    /// Watches `process`. It sets the termination handler, so create it before `process.run()`.
    init(watching process: Process) {
        process.terminationHandler = { [exited] _ in exited.signal() }
    }

    /// Whether the process exited within `timeout`. Call it once.
    func wait(timeout: TimeInterval = LeoExecTestSupport.hangGuard) -> Bool {
        exited.wait(timeout: .now() + timeout) == .success
    }
}
