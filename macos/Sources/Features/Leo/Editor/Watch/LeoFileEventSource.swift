import Foundation

/// What happened to a watched local file.
enum LeoFileEvent: Equatable, Sendable {
    /// Its bytes or attributes changed in place (a write, an extend, or a truncate).
    case modified
    /// It was deleted, renamed or revoked: the open descriptor no longer names the path, so the
    /// watcher has to arm again (an atomic save does exactly this on every write).
    case replaced
}

/// A watch on one local file path. A fake stands in for it in tests. Both calls may come from any
/// thread: the handler runs on the source's own queue, and the owner cancels from `deinit`.
protocol LeoFileEventSource: AnyObject, Sendable {
    /// Opens the path and starts delivering events to `handler`, closing whatever an earlier arm
    /// opened. False when the path can't be opened (it is absent); nothing is watched then.
    @discardableResult
    func arm(_ handler: @escaping @Sendable (LeoFileEvent) -> Void) -> Bool

    /// Stops delivering and closes the descriptor. Safe to call twice, and after `arm` failed.
    func cancel()
}

/// A `DispatchSource` on a descriptor opened with `O_EVTONLY`, which watches the file without
/// keeping a volume busy. The descriptor is closed by the dispatch source's cancel handler, so it
/// lives exactly as long as its source: `cancel()` and `deinit` both end it.
final class LeoDispatchFileEventSource: LeoFileEventSource, @unchecked Sendable {
    private static let mask: DispatchSource.FileSystemEvent = [.write, .extend, .attrib, .delete, .rename, .revoke]
    private static let replacingEvents: DispatchSource.FileSystemEvent = [.delete, .rename, .revoke]

    private let path: String
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var source: (any DispatchSourceFileSystemObject)?

    init(path: String, queue: DispatchQueue = DispatchQueue(label: "studio.blackpaw.leo.file-events")) {
        self.path = path
        self.queue = queue
    }

    deinit {
        source?.cancel()
    }

    @discardableResult
    func arm(_ handler: @escaping @Sendable (LeoFileEvent) -> Void) -> Bool {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else {
            cancel()
            return false
        }
        let next = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: Self.mask, queue: queue)
        next.setEventHandler { [weak next] in
            guard let data = next?.data else { return }
            handler(data.isDisjoint(with: Self.replacingEvents) ? .modified : .replaced)
        }
        next.setCancelHandler { close(descriptor) }
        let previous = lock.withLock { () -> (any DispatchSourceFileSystemObject)? in
            defer { source = next }
            return source
        }
        previous?.cancel()
        next.resume()
        return true
    }

    func cancel() {
        let current = lock.withLock { () -> (any DispatchSourceFileSystemObject)? in
            defer { source = nil }
            return source
        }
        current?.cancel()
    }
}
