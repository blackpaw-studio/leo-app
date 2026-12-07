import Foundation

@testable import Ghostty
@testable import LeoKit

/// `base`, except that while `isOffline` every operation fails as
/// `.disconnected`, as over a dropped tunnel, before reaching `base`. Counts
/// the writes that reached `base`, and the most in flight at once; with
/// `gatesWrites`, each write waits for `release()` (after signalling
/// `waitUntilWriting()`).
final class LeoOfflineAccess: LeoFileAccess, @unchecked Sendable {
    private let base: any LeoFileAccess
    private let lock = NSLock()
    private var state = (offline: false, gating: false, writes: [String](), inFlight: 0, maxInFlight: 0)
    private let started = AsyncStream<Void>.makeStream()
    private let gate = AsyncStream<Void>.makeStream()

    init(_ base: any LeoFileAccess) {
        self.base = base
    }

    var isOffline: Bool {
        get { lock.withLock { state.offline } }
        set { lock.withLock { state.offline = newValue } }
    }

    var gatesWrites: Bool {
        get { lock.withLock { state.gating } }
        set { lock.withLock { state.gating = newValue } }
    }

    /// The paths of the writes and creates that reached `base`, in order.
    var writes: [String] { lock.withLock { state.writes } }
    var writesInFlight: Int { lock.withLock { state.inFlight } }
    var maxWritesInFlight: Int { lock.withLock { state.maxInFlight } }

    func waitUntilWriting() async {
        for await _ in started.stream { return }
    }

    func release() {
        gate.continuation.yield()
    }

    func list(_ path: String) async throws -> [LeoFileEntry] {
        try online()
        return try await base.list(path)
    }

    func stat(_ path: String) async throws -> LeoFileStat {
        try online()
        return try await base.stat(path)
    }

    func homeDirectory() async throws -> String {
        try online()
        return try await base.homeDirectory()
    }

    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents {
        try online()
        return try await base.read(path, maxBytes: maxBytes)
    }

    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        try await gatedWrite(path) { try await self.base.write(data, to: path, expecting: expected) }
    }

    func create(at path: String, from source: any LeoFileByteSource) async throws -> LeoFileStat {
        try await gatedWrite(path) { try await self.base.create(at: path, from: source) }
    }

    func remove(_ path: String) async throws {
        try online()
        try await base.remove(path)
    }

    func close() async { await base.close() }

    private func online() throws {
        if isOffline { throw LeoFileAccessError.disconnected }
    }

    private func gatedWrite(_ path: String, _ body: () async throws -> LeoFileStat) async throws -> LeoFileStat {
        try online()
        let isGated = lock.withLock {
            state.inFlight += 1
            state.maxInFlight = max(state.maxInFlight, state.inFlight)
            return state.gating
        }
        defer { lock.withLock { state.inFlight -= 1 } }
        if isGated {
            started.continuation.yield()
            for await _ in gate.stream { break }
        }
        let written = try await body()
        lock.withLock { state.writes.append(path) }
        return written
    }
}

/// A machine's tunnel for SFTP: while up, each launch is a real
/// `sftp-server`; `drop()` ends every live one and, until `restore()`,
/// launches fail the way ssh does with its ControlMaster gone (exit 255,
/// `.disconnected`).
final class LeoDroppableSFTPLauncher: LeoSFTPLaunching, @unchecked Sendable {
    private let up = LeoSFTPTestServer.launcher()
    private let down = LeoSFTPTestServer.script("exit 255")
    private let lock = NSLock()
    private var state = (isDown: false, live: [LeoSFTPChannel](), launches: 0)

    var launches: Int { lock.withLock { state.launches } }

    func launch() throws -> LeoSFTPChannel {
        let isDown = lock.withLock {
            state.launches += 1
            return state.isDown
        }
        guard !isDown else { return try down.launch() }
        let channel = try up.launch()
        lock.withLock { state.live.append(channel) }
        return channel
    }

    func drop() {
        let live = lock.withLock {
            state.isDown = true
            defer { state.live = [] }
            return state.live
        }
        live.forEach { $0.terminate() }
    }

    func restore() {
        lock.withLock { state.isDown = false }
    }
}
