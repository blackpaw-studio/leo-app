import Combine
import Foundation
import LeoKit

/// The files Quick Open lists: workspace-relative, without the lossily decoded names
/// (listed by git, but never to be opened).
struct LeoQuickOpenListing: Equatable, Sendable {
    var paths: [String]
    var isTruncated: Bool
    var origin: LeoFileListOrigin

    init(_ loaded: LeoLoadedFileList) {
        let lossy = loaded.list.lossyPaths
        paths = lossy.isEmpty ? loaded.list.paths : loaded.list.paths.filter { !lossy.contains($0) }
        isTruncated = loaded.list.isTruncated
        origin = loaded.origin
    }
}

/// A row's Quick Open file list, kept between openings so the panel never starts empty
/// (plan decision 9). It reloads in the background on every opening, and when the key
/// set of the row's git badges gains or loses an untracked, added or deleted file: the
/// only signal that a refresh would find a different list.
@MainActor final class LeoQuickOpenFileCache: ObservableObject {
    typealias Load = @MainActor () async throws -> LeoLoadedFileList

    @Published private(set) var loaded: LeoQuickOpenListing?
    @Published private(set) var isRefreshing = false
    /// Why the last refresh failed; the list shown is then the one from before.
    @Published private(set) var lastError: String?

    private let load: Load
    /// The files whose badge says the list may have changed (untracked, added, deleted).
    private var badgeSignature: Set<String>?
    private var badgeSubscription: AnyCancellable?
    /// A refresh asked for while one was running: run once more when it ends.
    private var refreshAgain = false

    init(load: @escaping Load) {
        self.load = load
    }

    /// Lists the workspace again. A call during a refresh waits for it, and asks for one more
    /// after it, so a change that landed mid-listing is never missed.
    func refresh() async {
        guard !isRefreshing else {
            refreshAgain = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshAgain = false
            do {
                let fresh = try await LeoQuickOpenListing(load())
                // A refresh that found the same files changes nothing: no redraw, no reset of
                // what the user has selected.
                if fresh != loaded { loaded = fresh }
                if lastError != nil { lastError = nil }
            } catch {
                let message = LeoWorkspaceBrowserModel.message(for: error)
                if lastError != message { lastError = message }
            }
        } while refreshAgain
    }

    /// Drops `path` (a file found gone) until the next refresh.
    func drop(path: String) {
        guard var current = loaded, current.paths.contains(path) else { return }
        current.paths.removeAll { $0 == path }
        loaded = current
    }

    /// The row's badges changed. The first set seen is the baseline; after that a different set
    /// of untracked, added or deleted files refreshes the list.
    func noteBadges(_ badges: [String: LeoGitBadge]) async {
        let signature = Set(badges.filter { Self.changesTheList($0.value) }.keys)
        defer { badgeSignature = signature }
        guard let previous = badgeSignature, previous != signature else { return }
        await refresh()
    }

    /// Feeds the cache the row's badges as they change.
    func observe(badges: some Publisher<[String: LeoGitBadge], Never>) {
        badgeSubscription = badges.sink { [weak self] badges in
            Task { await self?.noteBadges(badges) }
        }
    }

    private static func changesTheList(_ badge: LeoGitBadge) -> Bool {
        switch badge {
        case .untracked, .added, .deleted: true
        case .modified, .renamed: false
        }
    }
}
