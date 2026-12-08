import Foundation
import Testing

@testable import Ghostty

/// A thread that runs one closure at a time, synchronously for the caller. Swift concurrency
/// can't pin work to a thread, and this test is about which thread does what.
private final class LeoPinnedThread: @unchecked Sendable {
    private let ready = DispatchSemaphore(value: 0)
    private let finished = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var job: (() -> Void)?
    private var isStopped = false

    init() {
        let thread = Thread { [self] in
            while true {
                ready.wait()
                let (next, stop) = lock.withLock { (job, isStopped) }
                if stop { return }
                autoreleasepool { next?() }
                finished.signal()
            }
        }
        thread.start()
    }

    /// Runs `body` on the thread and returns its result, or nil if it hasn't finished within `timeout`.
    func run<T>(timeout: TimeInterval = LeoExecTestSupport.hangGuard, _ body: @escaping () -> T) -> T? {
        let box = LeoResultBox<T>()
        lock.withLock { job = { box.value = body() } }
        ready.signal()
        guard finished.wait(timeout: .now() + timeout) == .success else { return nil }
        return box.value
    }

    func stop() {
        lock.withLock { isStopped = true }
        ready.signal()
    }
}

private final class LeoResultBox<T>: @unchecked Sendable {
    var value: T?
}

struct LeoProcessExitTests {
    static func trueProcess() -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return process
    }

    static func address(of object: AnyObject) -> UInt {
        UInt(bitPattern: Unmanaged.passUnretained(object).toOpaque())
    }

    /// Foundation keeps, per thread, the addresses of the tasks launched there, unretained and never
    /// pruned, and `waitUntilExit()` on a thread that lists the task's address waits for a
    /// completion queued on that thread's run loop. A new task at a freed task's address, launched
    /// on another thread, then never finishes waiting there: what a Swift test sees when an
    /// `await` moves it to a pool thread that once launched a task.
    @Test func waitReturnsOnAThreadThatLaunchedAFreedTaskAtTheSameAddress() throws {
        let waiter = LeoPinnedThread()
        let launcher = LeoPinnedThread()
        defer { waiter.stop(); launcher.stop() }

        let launchedHere = try #require(waiter.run { () -> Set<UInt>? in
            var addresses = Set<UInt>()
            for _ in 0..<8 {
                let process = Self.trueProcess()
                guard (try? process.run()) != nil else { return nil }
                process.waitUntilExit()  // safe: launched on this same thread
                addresses.insert(Self.address(of: process))
            }
            return addresses
        } ?? nil, "the setup tasks never ran")

        // The allocator hands a freed task's memory back quickly; take the first task that lands on it.
        let search = try #require(waiter.run { () -> Process? in
            for _ in 0..<10_000 {
                let process = Self.trueProcess()
                if launchedHere.contains(Self.address(of: process)) { return process }
            }
            return nil
        }, "the address search never ran")
        // No reuse means another allocator (an older macOS, a VM): the interleaving can't be set up
        // there, so there is nothing to check. Not a failure; this toolchain has no Test.cancel.
        guard let reused = search else { return }

        let exit = LeoProcessExit(watching: reused)
        let launched = launcher.run { (try? reused.run()) != nil }
        try #require(launched == true, "the task did not launch")

        let returned = waiter.run(timeout: LeoExecTestSupport.hangGuard) { exit.wait() }
        #expect(returned == true, "waiting for the exit hung on the thread that launched a task at this address")
    }
}
