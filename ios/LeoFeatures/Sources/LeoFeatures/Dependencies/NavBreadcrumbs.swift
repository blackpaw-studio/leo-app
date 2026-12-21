import ComposableArchitecture
import Foundation
import LeoKit

/// One navigation breadcrumb. Cases carry only ids, names and flags, never
/// message text, titles or bodies, so a log line cannot leak content.
public enum NavEvent: Sendable, Equatable {
    public enum PushStage: String, Sendable { case didReceive, willPresent }

    case push(stage: PushStage, applicationState: String, fields: PushFields)
    case select(AgentRef?)
    case didShow(stack: String)
    case selectionPopped
    case selectionPopSuppressed(reason: String)
    case scenePhaseChanged(isActive: Bool)
    case daemonsLoaded(ids: [String])
    case connected(daemonID: String, sessionCount: Int)
    case stateChanged(action: String, changes: [String])

    /// The routing fields of a push payload.
    public struct PushFields: Sendable, Equatable {
        var kind: String?
        var daemonID: String?
        var agent: String?
        var messageID: String?
        /// The ciphertext is still in the payload: the extension did not decrypt it.
        var isEncrypted: Bool
    }

    /// Builds a push breadcrumb from a payload, reading only the routing keys.
    public static func push(stage: PushStage, applicationState: String, userInfo: [AnyHashable: Any]) -> NavEvent {
        func string(_ key: String) -> String? { (userInfo[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        return .push(stage: stage, applicationState: applicationState, fields: PushFields(
            kind: string(LeoPushNotification.kindKey), daemonID: string(LeoPushNotification.daemonIDKey),
            agent: string(LeoPushNotification.agentKey), messageID: string(LeoPushNotification.messageIDKey),
            isEncrypted: userInfo[LeoPushNotification.ciphertextKey] != nil
        ))
    }

    /// One line, no newlines.
    public var line: String {
        let text: String
        switch self {
        case .push(let stage, let state, let fields):
            text = "push.\(stage.rawValue) state=\(state) kind=\(fields.kind ?? "absent") "
                + "daemon_id=\(fields.daemonID ?? "absent") agent=\(fields.agent ?? "absent") "
                + "message_id=\(fields.messageID ?? "absent") encrypted=\(fields.isEncrypted)"
        case .select(let ref):
            text = "split.select \(ref.map { "\($0.daemonID)/\($0.name)" } ?? "nil")"
        case .didShow(let stack): text = "split.didShow stack=[\(stack)]"
        case .selectionPopped: text = "split.selectionPopped"
        case .selectionPopSuppressed(let reason): text = "split.selectionPopped suppressed reason=\(reason)"
        case .scenePhaseChanged(let isActive): text = "scenePhaseChanged active=\(isActive)"
        case .daemonsLoaded(let ids): text = "daemonsLoaded ids=\(ids.joined(separator: ","))"
        case .connected(let id, let count): text = "connected daemon=\(id) sessions=\(count)"
        case .stateChanged(let action, let changes): text = "action \(action) \(changes.joined(separator: " "))"
        }
        return text.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
}

/// A capped, file-backed log of timestamped lines. The buffer is guarded by
/// a lock; file IO runs on a serial queue so appends never block the caller.
/// The file is rewritten trimmed only once it has outgrown the cap by a margin.
public final class NavBreadcrumbLog: @unchecked Sendable {
    private let url: URL
    private let capacity: Int
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "studio.blackpaw.leo.nav-breadcrumbs", qos: .utility)
    private var buffer: [String]
    /// Lines in the file once queued writes land; runs past `capacity` until the next rewrite.
    private var fileLineCount: Int

    public init(url: URL, capacity: Int = 500, now: @escaping @Sendable () -> Date = { Date() }) {
        self.url = url
        self.capacity = capacity
        self.now = now
        let stored = (try? String(contentsOf: url, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        buffer = Array(stored.suffix(capacity))
        fileLineCount = buffer.count
        if stored.count > capacity { Self.write(buffer, to: url) }
    }

    public func append(_ event: String) {
        let stamp = now().formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        let line = "\(stamp) \(event)"
        // Mutating and enqueueing under one lock keeps the file in buffer order.
        lock.lock()
        defer { lock.unlock() }
        buffer.append(line)
        if buffer.count > capacity { buffer.removeFirst(buffer.count - capacity) }
        fileLineCount += 1
        if fileLineCount > capacity + max(capacity / 4, 1) {
            let trimmed = buffer
            fileLineCount = trimmed.count
            ioQueue.async { [url] in Self.write(trimmed, to: url) }
        } else {
            ioQueue.async { [url] in Self.appendLine(line, to: url) }
        }
    }

    public func lines() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }

    /// Waits for queued writes to reach the file.
    public func flush() {
        ioQueue.sync {}
    }

    /// The file, trimmed to the cap, for sharing. Nil when it cannot be written.
    public func exportedFileURL() -> URL? {
        ioQueue.sync {
            lock.lock()
            let trimmed = buffer
            fileLineCount = trimmed.count
            lock.unlock()
            Self.write(trimmed, to: url)
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private static func appendLine(_ line: String, to url: URL) {
        let data = Data((line + "\n").utf8)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            try? data.write(to: url, options: .atomic)
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    private static func write(_ lines: [String], to url: URL) {
        let text = lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url, options: .atomic)
    }
}

/// The navigation breadcrumb log as an injected dependency. Tests get a
/// no-op; the app gets the file in Caches.
public struct NavBreadcrumbs: Sendable {
    public var record: @Sendable (NavEvent) -> Void
    /// The log file to share, trimmed, or nil if there is none.
    public var exportURL: @Sendable () -> URL?

    public init(record: @escaping @Sendable (NavEvent) -> Void, exportURL: @escaping @Sendable () -> URL?) {
        self.record = record
        self.exportURL = exportURL
    }

    /// A breadcrumb log backed by the file at `url`.
    public static func file(_ url: URL, capacity: Int = 500) -> NavBreadcrumbs {
        let log = NavBreadcrumbLog(url: url, capacity: capacity)
        return NavBreadcrumbs(record: { log.append($0.line) }, exportURL: { log.exportedFileURL() })
    }
}

extension NavBreadcrumbs: DependencyKey {
    public static let testValue = NavBreadcrumbs(record: { _ in }, exportURL: { nil })
    public static let previewValue = testValue

    public static var liveValue: NavBreadcrumbs {
        let manager = FileManager.default
        let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first ?? manager.temporaryDirectory
        return file(caches.appending(path: "nav-breadcrumbs.log"))
    }
}

extension DependencyValues {
    public var navBreadcrumbs: NavBreadcrumbs {
        get { self[NavBreadcrumbs.self] }
        set { self[NavBreadcrumbs.self] = newValue }
    }
}
