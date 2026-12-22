import AppKit
import LeoKit

/// What a diff view shows for one file: its diff, both of its texts, and
/// HEAD's (which tells committed hunks from uncommitted ones).
struct LeoDiffContent {
    enum NewSide {
        /// The working tree's file: the row's document, shared with its editor tabs.
        case document(LeoEditorDocument)
        /// A fixed version (a commit's file; nothing, for a deleted file): read-only.
        case text(String)
    }

    var file: LeoChangedFile
    /// The scope the diff really is, a fallback applied.
    var scope: LeoDiffScope
    var oldText: String
    var newSide: NewSide
    /// HEAD's text, in All changes; nil elsewhere (no origin to tell).
    var headText: String?
    /// The index's text, in Uncommitted (the hunks' stage chips and a hunk's stage state); nil elsewhere.
    var indexText: String?
    /// A turn's working file under the turn's root, which a hunk's Revert writes into. The new side
    /// is the turn's fixed version, so this is held but never shown.
    var revertDocument: LeoEditorDocument?
    /// The folder `file.path` was read under (nil: not read from git).
    var root: String?

    var document: LeoEditorDocument? {
        if case .document(let document) = newSide { return document }
        return nil
    }

    /// Whether the content still belongs to the folder `current` names.
    func isUnder(_ current: String?) -> Bool { root == nil || root == current }

    /// The document this content has a hold on: the shown one, or the one Revert writes into.
    var heldDocument: LeoEditorDocument? { document ?? revertDocument }
}

/// The git a diff view reads beyond the change set: a file's versions, and
/// blame for the committed chip. `LeoGitChangesSource` is the real one.
protocol LeoDiffTextSource: Sendable {
    func versions(of file: LeoFileDiff, in set: LeoChangeSet) async -> LeoFileVersions
    /// The file's index version, read now (never a cached one): what Revert checks before it acts.
    func index(of file: LeoFileDiff) async throws -> LeoFileBlob
    /// The newest commit among HEAD's `lines` (1-based) of `path`.
    func newestCommit(path: String, lines: ClosedRange<Int>) async throws -> String?
}

extension LeoGitChangesSource: LeoDiffTextSource {
    func versions(of file: LeoFileDiff, in set: LeoChangeSet) async -> LeoFileVersions {
        await workspace.versions(of: file.path, oldPath: file.oldPath, in: set)
    }

    func index(of file: LeoFileDiff) async throws -> LeoFileBlob {
        LeoFileBlob(try await workspace.indexBlob(path: file.path))
    }

    func newestCommit(path: String, lines: ClosedRange<Int>) async throws -> String? {
        try await workspace.newestCommit(path: path, lines: lines)
    }
}

/// The row's documents, as a diff view takes them: the working tree's file is
/// the one every editor tab of it shares (one buffer per file). The diff's hold is
/// not one the unsaved-edit gates ask about (`LeoEditorDocumentStore.acquire`).
struct LeoDiffDocuments {
    var acquire: @MainActor (LeoEditorFileID) async throws -> LeoEditorDocument
    var release: @MainActor (LeoEditorDocument) async -> Void
    /// Hands a document with unsaved edits to a background editor tab, before the diff lets go of
    /// it: the diff is never the last holder of edits nobody has saved. `false` when no tab took it.
    var keepEdits: @MainActor (LeoEditorDocument) async -> Bool = { _ in true }
    /// The file already open for a path under a repository root, however it was opened.
    var openFile: @MainActor (String, String, LeoHostID) async -> LeoEditorFileID? = { _, _, _ in nil }

    /// Documents from a row's store, opened the way an editor tab opens them.
    static func store(
        _ store: LeoEditorDocumentStore, makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess,
        policy: LeoEditorContentPolicy = .default
    ) -> LeoDiffDocuments {
        var documents = LeoDiffDocuments(
            acquire: { fileID in
                try await store.acquire(fileID, isGated: false) {
                    let access = try makeAccess(fileID.host)
                    do {
                        return try await LeoEditorDocument.open(fileID, access: access, policy: policy)
                    } catch {
                        await access.close()
                        throw error
                    }
                }
            },
            release: { await store.release($0, isGated: false) })
        documents.openFile = { path, root, host in
            await store.openDocument(path, under: root, host: host, makeAccess: makeAccess)?.fileID
        }
        return documents
    }
}

/// Everything a diff view takes from its row: one factory input, so the
/// pinned Changes tab builds it from what the row already has.
struct LeoDiffViewDependencies {
    /// The row's review: files, scope, expanded regions, Viewed.
    var model: LeoChangesModel
    /// The row's git for versions and blame; nil while its machine has none.
    var texts: @MainActor () -> (any LeoDiffTextSource)?
    var documents: LeoDiffDocuments
    /// Open in Editor: the repository-relative path and a 1-based line.
    var openInEditor: @MainActor (String, Int?) -> Void = { _, _ in }
    /// Waits out the pause after an edit before the diff is worked out again.
    var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    /// Works a diff out from a snapshot, off the main actor.
    var compute: @MainActor (LeoDiffInput) async -> LeoDiffComputation = { await LeoDiffComputation.detached($0) }
    /// Asks "Discard this comment?" before a box with words in it closes; true to discard. The window is where the sheet goes.
    var confirmDiscardComment: @MainActor (NSWindow?) async -> Bool = { await LeoCommentDiscardPrompt.confirm(in: $0) }
}

extension LeoDiffViewDependencies {
    /// A row's dependencies: its model's git, and documents from its store.
    @MainActor
    static func row(
        model: LeoChangesModel, documents: LeoEditorDocumentStore,
        makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess,
        openInEditor: @escaping @MainActor (String, Int?) -> Void,
        keepEdits: @escaping @MainActor (LeoEditorDocument) async -> Bool = { _ in true }
    ) -> LeoDiffViewDependencies {
        var documents = LeoDiffDocuments.store(documents, makeAccess: makeAccess)
        documents.keepEdits = keepEdits
        return LeoDiffViewDependencies(
            model: model, texts: { model.activeSource() as? any LeoDiffTextSource },
            documents: documents, openInEditor: openInEditor)
    }
}

/// What loading a file for the diff view came to.
enum LeoDiffLoad {
    case content(LeoDiffContent)
    /// No two texts to show side by side, and why.
    case message(String)
}

/// Fetches what a file's diff shows: the old side from the scope's base, the
/// new side as the row's document (or a commit's file), and HEAD for origins.
@MainActor
enum LeoDiffLoader {
    static let lossyPathMessage = LeoHunkActions.lossyPathReason

    /// The path (or the path it was renamed from) was decoded with U+FFFD: git can't be given it.
    static func isLossy(_ file: LeoChangedFile) -> Bool {
        file.path.contains("\u{FFFD}") || file.diff.oldPath?.contains("\u{FFFD}") == true
    }

    static func load(path: String, dependencies: LeoDiffViewDependencies) async -> (LeoDiffLoad, acquired: LeoEditorDocument?) {
        let model = dependencies.model
        guard let set = model.changeSet, let file = set.files.first(where: { $0.path == path }) else {
            return (.message("This file has no changes in this scope"), nil)
        }
        if let message = message(for: file, sizes: model.binarySizes[path]) { return (.message(message), nil) }
        guard let texts = dependencies.texts(), let root = model.pathRoot else { return (.message("Git isn't reachable on this machine right now"), nil) }
        let versions = await texts.versions(of: file.diff, in: set)
        let scope = model.effectiveScope
        do {
            guard let old = try await oldText(of: file, versions: versions) else { return (.message(undecodable), nil) }
            let head = scope == .allChanges ? classifiable(try await versions.head()) : nil
            // Uncommitted: the index tells a staged hunk (Revert waits for Unstage). One that
            // can't be read leaves the stage states unknown (Revert disabled), not the diff unshown.
            let index = scope == .uncommitted ? classifiable(try? await versions.index()) : nil
            switch try await newSide(of: file, scope: scope, versions: versions, root: root, dependencies: dependencies) {
            case .none:
                return (.message(undecodable), nil)
            case .some(let side):
                // A working file opened read-only (not UTF-8, too large) can't be diffed or edited here.
                if case .document(let document) = side, let message = message(forReadOnly: document.readOnlyReason) {
                    await dependencies.documents.release(document)
                    return (.message(message), nil)
                }
                var content = LeoDiffContent(file: file, scope: scope, oldText: old, newSide: side, headText: head, indexText: index, root: root)
                if case .turn = scope { content.revertDocument = await revertDocument(for: file, root: root, dependencies: dependencies) }
                return (.content(content), content.heldDocument)
            }
        } catch {
            return (.message("Couldn't load this file: \(error.localizedDescription)"), nil)
        }
    }

    static let undecodable = LeoFileNote.undecodableMessage
    static let tooLargeMessage = LeoFileNote.largeMessage
    static let binaryMessage = "Binary file changed"

    /// Why a working file that opened read-only gets no diff.
    static func message(forReadOnly reason: LeoEditorReadOnlyReason?) -> String? {
        switch reason {
        case .none: nil
        case .notUTF8: undecodable
        case .tooLarge: tooLargeMessage
        case .binary: binaryMessage
        }
    }

    /// The git texts of a shown file, read again after a stage, an unstage or a commit moved them:
    /// the old side (Uncommitted only: a commit moves HEAD, which is its old side; nil when it can't
    /// be shown), HEAD (All changes) and the index (Uncommitted). A version that can't be read is nil
    /// (unknown: no origins, Revert disabled); nil overall when the old side can't be read.
    struct GitTexts: Equatable {
        var old: String?
        var head: String?
        var index: String?
    }

    static func reloadGitTexts(
        of file: LeoChangedFile, scope: LeoDiffScope, in set: LeoChangeSet, texts: any LeoDiffTextSource
    ) async -> GitTexts? {
        let versions = await texts.versions(of: file.diff, in: set)
        switch scope {
        case .allChanges:
            return GitTexts(old: nil, head: classifiable(try? await versions.head()), index: nil)
        case .uncommitted:
            guard let old = try? await oldText(of: file, versions: versions) else { return nil }
            return GitTexts(old: old, head: nil, index: classifiable(try? await versions.index()))
        case .commit, .turn:
            return nil
        }
    }

    /// A version's text for telling origins and stage states apart: a file the version
    /// doesn't have is empty there; nil when it isn't text or couldn't be read.
    static func classifiable(_ blob: LeoFileBlob?) -> String? {
        switch blob {
        case .absent?: ""
        case .text(let text)?: text
        case .undecodable?, nil: nil
        }
    }

    /// Why a file has no texts to show side by side, if it has none (`LeoFileNote` says what a
    /// file with no diff shows, and what can be done about it).
    static func message(for file: LeoChangedFile, sizes: LeoBinarySizes? = nil) -> String? {
        LeoFileNote.describe(file, sizes: sizes)?.message
    }

    /// The scope's base text; "" for an added file; nil when it isn't text.
    private static func oldText(of file: LeoChangedFile, versions: LeoFileVersions) async throws -> String? {
        guard file.diff.status != .added else { return "" }
        switch try await versions.mergeBase() {
        case .absent: return ""
        case .text(let text): return text
        case .undecodable: return nil
        }
    }

    private static func newSide(
        of file: LeoChangedFile, scope: LeoDiffScope, versions: LeoFileVersions, root: String, dependencies: LeoDiffViewDependencies
    ) async throws -> LeoDiffContent.NewSide? {
        if file.diff.status == .deleted { return .text("") }
        let isFixed = switch scope {
        case .commit, .turn: true
        case .allChanges, .uncommitted: false
        }
        if isFixed {
            switch try await versions.head() {
            case .absent: return .text("")
            case .text(let text): return .text(text)
            case .undecodable: return nil
            }
        }
        let fileID = LeoEditorFileID(host: dependencies.model.dependencies.host, path: (root as NSString).appendingPathComponent(file.path))
        return .document(try await dependencies.documents.acquire(fileID))
    }

    /// The working file a turn's Revert writes into, under the turn's root. Nil, which disables
    /// Revert, when the turn deleted it or it can't be opened as text.
    private static func revertDocument(for file: LeoChangedFile, root: String, dependencies: LeoDiffViewDependencies) async -> LeoEditorDocument? {
        guard file.diff.status != .deleted, !isLossy(file) else { return nil }
        let host = dependencies.model.dependencies.host
        // A tab of the file, however it was opened, is where the Revert belongs: never a second buffer.
        let fileID = await dependencies.documents.openFile(file.path, root, host)
            ?? LeoEditorFileID(host: host, path: (root as NSString).appendingPathComponent(file.path))
        guard let document = try? await dependencies.documents.acquire(fileID) else { return nil }
        guard document.readOnlyReason == nil else {
            await dependencies.documents.release(document)
            return nil
        }
        return document
    }
}

/// The hunks a diff view lays out: git's when they still describe the two
/// texts shown (so comments anchor on the diff the model holds), else rebuilt
/// from those texts, since alignment needs hunks that match them exactly.
enum LeoDiffHunks {
    static func resolve(_ hunks: [LeoHunk], old: String, new: String, hideWhitespace: Bool) -> [LeoHunk] {
        let oldLines = old.components(separatedBy: "\n")
        let newLines = new.components(separatedBy: "\n")
        guard !describe(hunks, old: oldLines, new: newLines, hideWhitespace: hideWhitespace) else { return hunks }
        guard case .hunks(let rebuilt)? = try? LeoHunkBuilder.hunks(old: old, new: new, ignoringWhitespace: hideWhitespace)
        else { return hunks }
        return rebuilt
    }

    /// Whether every line the hunks show is the line of the text at its number.
    /// With whitespace hidden, a context line may differ in whitespace from its old line.
    static func describe(_ hunks: [LeoHunk], old: [String], new: [String], hideWhitespace: Bool) -> Bool {
        hunks.allSatisfy { hunk in
            hunk.lines.allSatisfy { line in
                switch line.kind {
                case .removed: return old[safe: (line.oldNumber ?? 0) - 1] == line.text
                case .added: return new[safe: (line.newNumber ?? 0) - 1] == line.text
                case .context:
                    return new[safe: (line.newNumber ?? 0) - 1] == line.text
                        && (hideWhitespace || old[safe: (line.oldNumber ?? 0) - 1] == line.text)
                case .noNewlineMarker: return true
                }
            }
        }
    }
}
