import Foundation
import LeoKit

/// The git a review changes the repository with: the light git of the Uncommitted scope (05a/07).
/// `LeoGitChangesSource` is the real one; every mutation runs serialized on its workspace actor and
/// throws what the workspace throws (`LeoGitError`).
protocol LeoChangesGitActions: Sendable {
    func stage(patch: Data) async throws
    func unstage(patch: Data) async throws
    func stageFiles(_ paths: [String]) async throws
    func unstageFiles(_ paths: [String]) async throws
    func commit(message: String) async throws
    /// Destructive: the caller has asked the user first.
    func discard(path: String, oldPath: String?) async throws
    /// A fresh index → worktree diff of the file, read right before a Stage: git's own for a
    /// tracked file, the all-added one for an untracked file. Nil when git has none.
    func indexToWorktree(_ file: LeoChangedFile, isUntracked: Bool, in set: LeoChangeSet) async throws -> LeoFileDiff?
    /// Fresh HEAD and index versions of the file, read right before an Unstage or a hunk count.
    func headAndIndex(_ file: LeoFileDiff, in set: LeoChangeSet) async throws -> (head: LeoFileBlob, index: LeoFileBlob)
    /// The working tree's file as text; nil when it is gone or isn't UTF-8.
    func worktreeText(_ path: String) async throws -> String?
}

extension LeoGitChangesSource: LeoChangesGitActions {
    /// Above this the hunk count isn't worked out (the file is too large to load anyway).
    static let maxCountedBytes = UInt64(LeoChangesLoad.maxFileBytes)

    func stage(patch: Data) async throws { try await guarded { try await workspace.stage(patch: patch) } }
    func unstage(patch: Data) async throws { try await guarded { try await workspace.unstage(patch: patch) } }
    func stageFiles(_ paths: [String]) async throws { try await guarded { try await workspace.stageFiles(paths) } }
    func unstageFiles(_ paths: [String]) async throws { try await guarded { try await workspace.unstageFiles(paths) } }
    func commit(message: String) async throws { try await guarded { try await workspace.commit(message: message) } }

    func discard(path: String, oldPath: String?) async throws {
        try await guarded { try await workspace.discard(path: path, oldPath: oldPath) }
    }

    func indexToWorktree(_ file: LeoChangedFile, isUntracked: Bool, in set: LeoChangeSet) async throws -> LeoFileDiff? {
        try await guarded {
            if isUntracked {
                let listed = LeoChangedFile(diff: file.diff, state: .listed, additions: nil, deletions: nil)
                let fresh = try await workspace.fileDiffs([listed], in: set, hideWhitespace: false, includeLarge: false)
                return fresh.first { $0.state == .loaded }?.diff
            }
            return try await workspace.diff(from: nil, paths: [file.path]).first { $0.path == file.path }
        }
    }

    func headAndIndex(_ file: LeoFileDiff, in set: LeoChangeSet) async throws -> (head: LeoFileBlob, index: LeoFileBlob) {
        try await guarded {
            // A new instance: what an earlier read cached is exactly what may have moved.
            let versions = await workspace.versions(of: file.path, oldPath: file.oldPath, in: set)
            return (try await versions.head(), try await versions.index())
        }
    }

    func worktreeText(_ path: String) async throws -> String? {
        let root = try await guarded { () async throws -> String? in
            if case .repository(let root) = try await workspace.repository() { return root }
            return nil
        }
        guard let root else { return nil }
        let contents = try await files.read(root + "/" + path, maxBytes: Self.maxCountedBytes)
        let decoded = LeoTextDecoding.decode(contents.data)
        return decoded.isValidUTF8 ? decoded.text : nil
    }
}
