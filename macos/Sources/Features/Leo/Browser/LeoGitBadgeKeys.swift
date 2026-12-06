import Foundation

/// Where the Files outline looks a badge up. Git reports paths relative to the repository root; the
/// outline keys files by the browser's root plus their place under it, whatever path got it there
/// (a symlink, say, which git would answer for with the resolved one).
enum LeoGitBadgeKeys {
    /// `badges` keyed by absolute path under `browserRoot`, which sits at `prefix` inside the repository
    /// (`git rev-parse --show-prefix`: empty at the top, else ends in a slash). Files outside the browser's
    /// root have no row to badge and are dropped.
    static func absolute(_ badges: [String: LeoGitBadge], browserRoot: String, prefix: String) -> [String: LeoGitBadge] {
        let base = browserRoot.hasSuffix("/") ? browserRoot : browserRoot + "/"
        var keyed: [String: LeoGitBadge] = [:]
        for (path, badge) in badges where path.hasPrefix(prefix) {
            keyed[base + path.dropFirst(prefix.count)] = badge
        }
        return keyed
    }
}
