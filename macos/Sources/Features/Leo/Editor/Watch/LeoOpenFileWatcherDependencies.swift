import Combine
import Foundation
import LeoKit

/// What one stat of a watched file says.
enum LeoWatchStat: Equatable, Sendable {
    case version(LeoFileVersion)
    case absent
    /// The stat itself failed (the connection dropped, say): nothing is known.
    case failed
}

/// What the watcher needs of an open document, so a test can watch a fake. `LeoEditorDocument` is the real one.
@MainActor protocol LeoWatchedDocument: AnyObject {
    var fileID: LeoEditorFileID { get }
    /// The disk version the buffer is based on; nil when it is based on an absent file.
    var baseVersion: LeoFileVersion? { get }
    @discardableResult func checkDisk() async -> LeoEditorDiskCheck
    /// The file's version on its host, asked of the document's own file access (so a watched file
    /// costs no extra connection) and not queued behind its saves and reloads.
    func statDisk() async -> LeoWatchStat
}

extension LeoEditorDocument: LeoWatchedDocument {}

/// Everything a row's `LeoOpenFileWatcher` takes from outside, so a test can drive it with a fake
/// event source and stat, its own clock and its own streams.
struct LeoOpenFileWatcherDependencies {
    /// At most one `checkDisk` per document in this window: the first event runs at once (leading),
    /// events inside the window run once when it ends (trailing).
    static let throttle: Duration = .milliseconds(500)
    /// How often a remote document that is the user can see (window unoccluded and not minimized, key or not) is stat'ed.
    static let visibleInterval: Duration = .seconds(2)
    /// How often any other remote document is.
    static let hiddenInterval: Duration = .seconds(10)
    /// How often a local watch whose file is absent tries to open it again.
    static let rearmInterval: Duration = .milliseconds(500)

    var sleep: @Sendable (Duration) async throws -> Void
    var now: @Sendable () -> Date = { Date() }
    /// A watch on a local file, nil for a document that is polled instead (any remote one).
    var makeEventSource: @MainActor (LeoEditorFileID) -> (any LeoFileEventSource)?
    /// The file's version on its host; the document's own stat, unless a test swaps it.
    var stat: @MainActor (any LeoWatchedDocument) async -> LeoWatchStat = { await $0.statDisk() }
    /// Whether the user can see this file now, which makes its poll quick.
    var isShownToUser: @MainActor (LeoEditorFileID) -> Bool = { _ in true }
    /// Fires whenever the answer to `isShownToUser` may have changed for some file.
    var visibilityChanges: AnyPublisher<Void, Never> = Empty().eraseToAnyPublisher()
    /// Whether the agent's machine is reachable, as it changes. Nothing to say: always reachable.
    var reachability: AnyPublisher<Bool, Never> = Just(true).eraseToAnyPublisher()
    /// Whether the agent is Working, as it changes.
    var agentWorking: AnyPublisher<Bool, Never> = Empty().eraseToAnyPublisher()
    /// The agent's activity line, as it changes.
    var activityLines: AnyPublisher<String?, Never> = Empty().eraseToAnyPublisher()
}
