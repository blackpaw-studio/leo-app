import Foundation

/// Where a search result's path leads, as far as writing it goes.
public enum LeoWorkspaceContainmentResult: Equatable, Sendable {
    /// A regular file inside the workspace, reached through folders only: its absolute path.
    case contained(String)
    /// Absolute, with a `..`, or through a symlink (a symlinked folder or the file itself).
    case outside
    /// Nothing there (deleted since the search).
    case missing
    /// A folder, a FIFO, a device: nothing Replace writes.
    case notAFile
}

/// Decides whether a path from rg or git output may be read and rewritten by Replace All: only a
/// relative path without `..`, joined to the workspace root, with no symlink anywhere below the
/// root (each folder is listed once, without following links). The root itself may be a symlink
/// (`/tmp`): it is the folder the user chose.
///
/// A symlink swapped in after the check and before the write is not caught (an accepted risk: it
/// needs something racing Leo on the host on purpose).
public actor LeoWorkspaceContainment {
    private let root: String
    private let access: any LeoFileAccess
    /// Entry kinds by name, per folder listed so far (absolute folder path). Both keyed by their
    /// UTF-8 bytes: `String` equality treats `é` precomposed and decomposed as one name, while a
    /// byte-exact filesystem (Linux over SFTP) holds both, so a file could mask a symlink sibling.
    private var listings: [ByteKey: [ByteKey: LeoFileKind]] = [:]

    public init(root: String, access: any LeoFileAccess) {
        self.root = root
        self.access = access
    }

    /// `relative` joined to `root`, or nil when it would name anything but a path inside it: empty,
    /// absolute, with a `..` component, or with a NUL. `.` and empty components are dropped.
    public static func resolve(_ relative: String, in root: String) -> String? {
        guard let parts = components(of: relative), let base = LeoWorkspacePath(root) else { return nil }
        return (try? base.resolve(parts.joined(separator: "/")))?.absolute
    }

    /// Whether Replace may read and write `relative`. Throws what listing a folder threw, except a
    /// folder that is gone (`.missing`).
    public func check(_ relative: String) async throws -> LeoWorkspaceContainmentResult {
        guard let parts = Self.components(of: relative), let absolute = Self.resolve(relative, in: root) else { return .outside }
        var folder = LeoWorkspacePath(root)?.absolute ?? root
        for (index, name) in parts.enumerated() {
            guard let kinds = try await listing(of: folder) else { return .missing }
            guard let kind = kinds[ByteKey(name)] else { return .missing }
            let isLast = index == parts.count - 1
            switch kind {
            case .symlink: return .outside
            case .directory where !isLast: folder = folder.hasSuffix("/") ? folder + name : folder + "/" + name
            case .file where isLast: return .contained(absolute)
            default: return .notAFile
            }
        }
        return .notAFile
    }

    private func listing(of folder: String) async throws -> [ByteKey: LeoFileKind]? {
        let key = ByteKey(folder)
        if let cached = listings[key] { return cached }
        let entries: [LeoFileEntry]
        do {
            entries = try await access.list(folder)
        } catch LeoFileAccessError.notFound, LeoFileAccessError.notADirectory {
            return nil
        }
        let kinds = Dictionary(entries.map { (ByteKey($0.name), $0.kind) }) { first, _ in first }
        listings[key] = kinds
        return kinds
    }

    /// A name or path compared by its exact UTF-8 bytes, never by Unicode canonical equivalence.
    private struct ByteKey: Hashable {
        let bytes: [UInt8]

        init(_ string: String) {
            bytes = Array(string.utf8)
        }
    }

    /// The path's names, `.` and empty ones dropped; nil for anything that isn't a plain relative path.
    private static func components(of relative: String) -> [String]? {
        guard !relative.hasPrefix("/"), !relative.contains("\0") else { return nil }
        let parts = relative.split(separator: "/").map(String.init).filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts
    }
}
