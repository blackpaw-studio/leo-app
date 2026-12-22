import Foundation
import LeoKit

/// Open documents by the file they are, not the path they were opened by: git names a repository root
/// with its symlinks resolved (/tmp, a symlinked ~/code), while a tab keeps the path the browser had.
extension LeoEditorDocumentStore {
    typealias MakeAccess = @MainActor (LeoHostID) throws -> any LeoFileAccess

    /// Those of `candidates` on `host` that are under `root` (symlinks resolved), with their paths in it.
    func located(
        _ candidates: [LeoEditorDocument], under root: String, host: LeoHostID, makeAccess: MakeAccess
    ) async -> [(path: String, document: LeoEditorDocument)] {
        var found: [(path: String, document: LeoEditorDocument)] = []
        var access: (any LeoFileAccess)?
        for document in candidates where document.fileID.host == host {
            var relative = LeoGitHeadBlobSource.relativePath(of: document.fileID.path, root: root, isLocal: false)
            if relative == nil {
                access = access ?? (try? makeAccess(host))
                if let resolved = try? await access?.realpath(document.fileID.path) {
                    relative = LeoGitHeadBlobSource.relativePath(of: resolved, root: root, isLocal: false)
                }
            }
            if let relative { found.append((relative, document)) }
        }
        await access?.close()
        return found
    }

    /// The open document that is `path` under `root`: the one with unsaved edits, if several are.
    func openDocument(_ path: String, under root: String, host: LeoHostID, makeAccess: MakeAccess) async -> LeoEditorDocument? {
        let name = (path as NSString).lastPathComponent
        let named = documents.filter { $0.fileID.name == name }
        let matches = await located(named, under: root, host: host, makeAccess: makeAccess).filter { $0.path == path }
        return (matches.first { $0.document.isDirty } ?? matches.first)?.document
    }

    /// The paths under `root` that have unsaved edits.
    func unsavedPaths(under root: String, host: LeoHostID, makeAccess: MakeAccess) async -> Set<String> {
        Set(await located(dirtyDocuments, under: root, host: host, makeAccess: makeAccess).map(\.path))
    }
}
