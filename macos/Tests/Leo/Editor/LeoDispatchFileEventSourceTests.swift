import Darwin
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// What a source reported, as the test reads it from another thread.
private final class Events: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [LeoFileEvent] = []
    func record(_ event: LeoFileEvent) { lock.withLock { seen.append(event) } }
    var all: [LeoFileEvent] { lock.withLock { seen } }
}

private func canonical(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// How many descriptors this process holds on `path` right now (what `lsof` would list for it).
private func descriptorCount(on path: String) -> Int {
    let target = canonical(path)
    let pid = getpid()
    let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
    guard bytes > 0 else { return 0 }
    var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / MemoryLayout<proc_fdinfo>.stride)
    let filled = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, bytes)
    let count = Int(filled) / MemoryLayout<proc_fdinfo>.stride
    var matches = 0
    for fd in fds.prefix(count) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
        var info = vnode_fdinfowithpath()
        let size = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, Int32(MemoryLayout<vnode_fdinfowithpath>.size))
        guard size > 0 else { continue }
        let opened = withUnsafePointer(to: info.pvip.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        if opened == target { matches += 1 }
    }
    return matches
}

/// The production file watch against the real file system. Waits are on the condition, bounded by
/// the suite's time limit, never on a sleep.
@Suite(.timeLimit(.minutes(1)))
struct LeoDispatchFileEventSourceTests {
    private func inTempDirectory(_ body: (String) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-fes-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await body(directory.path)
    }

    private func append(_ text: String, to path: String) throws {
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: path))
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    @Test
    func aWriteFires() async throws {
        try await inTempDirectory { directory in
            let path = directory + "/a.txt"
            try "one".write(toFile: path, atomically: false, encoding: .utf8)
            let source = LeoDispatchFileEventSource(path: path)
            let events = Events()
            #expect(source.arm { events.record($0) })

            try append(" two", to: path)

            try await until { events.all.contains(.modified) }
            source.cancel()
        }
    }

    @Test
    func truncatingToEmptyFires() async throws {
        try await inTempDirectory { directory in
            let path = directory + "/a.txt"
            try "something".write(toFile: path, atomically: false, encoding: .utf8)
            let source = LeoDispatchFileEventSource(path: path)
            let events = Events()
            #expect(source.arm { events.record($0) })

            #expect(truncate(path, 0) == 0)

            try await until { !events.all.isEmpty }
            source.cancel()
        }
    }

    @Test
    func anAtomicSaveReportsReplacedAndArmingAgainWatchesTheNewFile() async throws {
        try await inTempDirectory { directory in
            let path = directory + "/a.txt"
            try "one".write(toFile: path, atomically: false, encoding: .utf8)
            let source = LeoDispatchFileEventSource(path: path)
            let first = Events()
            #expect(source.arm { first.record($0) })

            // What an editor's or an agent's atomic save does: write a sibling, rename it over the path.
            try "two".write(toFile: directory + "/a.txt.tmp", atomically: false, encoding: .utf8)
            #expect(rename(directory + "/a.txt.tmp", path) == 0)
            try await until { first.all.contains(.replaced) }

            let second = Events()
            #expect(source.arm { second.record($0) })
            try append(" three", to: path)
            try await until { second.all.contains(.modified) }
            // The old descriptor went with the old file: one is open on the path, not two.
            try await until { descriptorCount(on: path) == 1 }
            source.cancel()
        }
    }

    @Test
    func armingAnAbsentPathFailsAndHoldsNothing() async throws {
        try await inTempDirectory { directory in
            let source = LeoDispatchFileEventSource(path: directory + "/missing.txt")

            #expect(source.arm { _ in } == false)
            source.cancel()
        }
    }

    @Test
    func cancelClosesTheDescriptor() async throws {
        try await inTempDirectory { directory in
            let path = directory + "/a.txt"
            try "one".write(toFile: path, atomically: false, encoding: .utf8)
            let source = LeoDispatchFileEventSource(path: path)
            #expect(source.arm { _ in })
            #expect(descriptorCount(on: path) == 1)

            source.cancel()

            try await until { descriptorCount(on: path) == 0 }
        }
    }

    @Test
    func droppingTheSourceClosesTheDescriptor() async throws {
        try await inTempDirectory { directory in
            let path = directory + "/a.txt"
            try "one".write(toFile: path, atomically: false, encoding: .utf8)
            var source: LeoDispatchFileEventSource? = LeoDispatchFileEventSource(path: path)
            #expect(source?.arm { _ in } == true)
            #expect(descriptorCount(on: path) == 1)

            source = nil

            try await until { descriptorCount(on: path) == 0 }
        }
    }
}
