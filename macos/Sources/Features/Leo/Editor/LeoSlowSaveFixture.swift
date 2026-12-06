#if DEBUG
import Foundation
import LeoKit

/// DEBUG builds only: holds every editor save for the seconds named by
/// `LEO_SLOW_SAVE_SECONDS`, so a close or quit waiting on a save that
/// hasn't come back -- its "Closing…" notice, its Quit Anyway banner -- can
/// be seen and screenshotted without a hung remote host. A save whose
/// access is closed meanwhile (left anyway) fails instead of writing.
enum LeoSlowSaveFixture {
    static let environmentKey = "LEO_SLOW_SAVE_SECONDS"

    static func delay(environment: [String: String] = ProcessInfo.processInfo.environment) -> Duration? {
        guard let value = environment[environmentKey], let seconds = Double(value), seconds > 0 else { return nil }
        return .seconds(seconds)
    }

    /// `access`, holding its saves if `LEO_SLOW_SAVE_SECONDS` is set.
    static func wrapIfSet(_ access: any LeoFileAccess) -> any LeoFileAccess {
        delay().map { wrap(access, delay: $0) } ?? access
    }

    /// `onHold`: a save has entered its hold (for tests).
    static func wrap(_ access: any LeoFileAccess, delay: Duration, onHold: @escaping @Sendable () -> Void = {}) -> any LeoFileAccess {
        SlowSaves(base: access, delay: delay, onHold: onHold)
    }

    private final class SlowSaves: LeoFileAccess, @unchecked Sendable {
        private let base: any LeoFileAccess
        private let delay: Duration
        private let onHold: @Sendable () -> Void
        private let lock = NSLock()
        private var isClosed = false
        /// Holds in progress, cut short by `close`.
        private var holds: [UUID: Task<Void, Never>] = [:]

        init(base: any LeoFileAccess, delay: Duration, onHold: @escaping @Sendable () -> Void) {
            self.base = base
            self.delay = delay
            self.onHold = onHold
        }

        func list(_ path: String) async throws -> [LeoFileEntry] { try await base.list(path) }
        func stat(_ path: String) async throws -> LeoFileStat { try await base.stat(path) }
        func homeDirectory() async throws -> String { try await base.homeDirectory() }
        func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents { try await base.read(path, maxBytes: maxBytes) }
        func read(_ path: String, into sink: any LeoFileByteSink) async throws -> LeoFileStat { try await base.read(path, into: sink) }
        func remove(_ path: String) async throws { try await base.remove(path) }

        /// Holds for `delay` (or until closed), then writes unless closed
        /// meanwhile: a save left anyway never lands.
        func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
            let id = UUID()
            let delay = delay
            let hold: Task<Void, Never>? = lock.withLock {
                guard !isClosed else { return nil }
                let hold = Task { _ = try? await Task.sleep(for: delay) }
                holds[id] = hold
                return hold
            }
            if hold != nil { onHold() }
            await hold?.value
            let isAbandoned = lock.withLock {
                holds[id] = nil
                return isClosed
            }
            guard !isAbandoned else { throw LeoFileAccessError.unavailable(reason: "the save was abandoned") }
            // Left anyway once the write is under way, it may still land: as
            // for any real save in flight under Quit Anyway (B-022).
            return try await base.write(data, to: path, expecting: expected)
        }

        func create(at path: String, from source: any LeoFileByteSource) async throws -> LeoFileStat {
            try await base.create(at: path, from: source)
        }

        func close() async {
            let cut = lock.withLock {
                isClosed = true
                defer { holds = [:] }
                return Array(holds.values)
            }
            cut.forEach { $0.cancel() }
            await base.close()
        }
    }
}
#endif
