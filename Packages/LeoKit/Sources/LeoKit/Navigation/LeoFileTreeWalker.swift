import Foundation

/// A breadth-first listing of a folder through `LeoFileAccess`, for hosts where neither git nor
/// ripgrep can list files (SFTP-only remotes). It never follows symlinked directories, skips
/// the usual heavy folders, and stops after `limit` entries.
public struct LeoFileTreeWalker: Sendable {
    public static let entryLimit = 20_000
    public static let skippedDirectories: Set<String> = [".git", "node_modules", ".build", "DerivedData"]

    let files: any LeoFileAccess
    let limit: Int

    public init(files: any LeoFileAccess, limit: Int = LeoFileTreeWalker.entryLimit) {
        self.files = files
        self.limit = limit
    }

    /// File paths relative to `root`, in breadth-first order. Names that aren't valid UTF-8 never
    /// reach here: `LeoFileEntry.name` is already a `String`.
    public func walk(root: String) async throws -> LeoFileList {
        var queue = [""]
        var next = 0
        var paths: [String] = []
        var seen = 0
        while next < queue.count {
            let relative = queue[next]
            next += 1
            let absolute = relative.isEmpty ? root : Self.join(root, relative)
            let entries: [LeoFileEntry]
            do {
                entries = try await files.list(absolute)
            } catch is CancellationError {
                throw CancellationError()
            } catch where !relative.isEmpty {
                continue  // unreadable or vanished mid-walk: only the root's failure is the caller's
            }
            for entry in entries {
                try Task.checkCancellation()
                if seen >= limit { return LeoFileList(paths: paths, isTruncated: true) }
                seen += 1
                let path = relative.isEmpty ? entry.name : "\(relative)/\(entry.name)"
                switch await resolvedKind(of: entry, at: Self.join(root, path)) {
                case .file: paths.append(path)
                case .directory where !Self.skippedDirectories.contains(entry.name): queue.append(path)
                default: break
                }
            }
        }
        return LeoFileList(paths: paths, isTruncated: false)
    }

    /// A symlink counts as a file only when it points at one; a link to a directory (or a dangling
    /// one) is dropped, so the walk can't loop or leave the workspace.
    private func resolvedKind(of entry: LeoFileEntry, at path: String) async -> LeoFileKind {
        guard entry.kind == .symlink else { return entry.kind }
        guard let stat = try? await files.stat(path), stat.kind == .file else { return .other }
        return .file
    }

    private static func join(_ base: String, _ child: String) -> String {
        base.hasSuffix("/") ? base + child : "\(base)/\(child)"
    }
}
