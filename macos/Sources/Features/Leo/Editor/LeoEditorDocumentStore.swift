import Combine
import Foundation
import LeoKit

/// A row's open documents (engine spec, "one buffer per file"): one
/// `LeoEditorDocument` per file, shared by every view of it -- editor tabs,
/// and later diff sides and the merge result -- and counted by them. The
/// last release closes the document; until then it stays open, edits and
/// all, whichever view let go.
@MainActor final class LeoEditorDocumentStore {
    typealias Open = @MainActor () async throws -> LeoEditorDocument

    private struct Entry {
        let document: LeoEditorDocument
        var references: Int
        /// How many of `references` are views no unsaved-edit gate asks about (a diff).
        var ungated = 0
    }

    /// An open in flight, and how many acquires wait on it.
    private struct Pending {
        let task: Task<LeoEditorDocument, Error>
        var waiters: Int
        var ungatedWaiters = 0
    }

    private var entries: [LeoEditorFileID: Entry] = [:]
    private var pending: [LeoEditorFileID: Pending] = [:]
    private var saveSubscriptions: [LeoEditorFileID: AnyCancellable] = [:]

    /// Every successful save of a document in this store, by file. The first save observer: the
    /// Changes model refreshes on it.
    let didSave = PassthroughSubject<LeoEditorFileID, Never>()

    /// The open documents, sent whenever one opens or the last view of one lets go (the file watcher follows it).
    var documentsDidChange: AnyPublisher<[LeoEditorDocument], Never> { membership.eraseToAnyPublisher() }
    private let membership = CurrentValueSubject<[LeoEditorDocument], Never>([])

    /// The row's change bars (nil for a store with no git workspace to ask).
    var changeBars: LeoChangeBarsModel?

    /// The row's agent workspace folder, for the jump bar's relative path (nil: none).
    var workspaceRoot: @MainActor () -> String? = { nil }

    /// Whether a host is connected, handed to every document here, open now and later
    /// (`LeoEditorDocument.isHostConnected`); set by `LeoPendingSaveCoordinator.register`.
    var isHostConnected: (@MainActor (LeoHostID) -> Bool)? {
        didSet { for document in documents { document.isHostConnected = isHostConnected } }
    }

    init() {}

    /// Every open document.
    var documents: [LeoEditorDocument] {
        entries.values.map(\.document).sorted { $0.fileID.path < $1.fileID.path }
    }

    /// The open documents with unsaved edits, each once however many views
    /// show it.
    var dirtyDocuments: [LeoEditorDocument] { documents.filter(\.isDirty) }

    func document(for fileID: LeoEditorFileID) -> LeoEditorDocument? {
        entries[fileID]?.document
    }

    /// How many views hold `document` that an unsaved-edit gate asks about: its editor tabs. A diff's
    /// hold doesn't count, so closing the last tab of a diff-edited document still asks.
    func gatedReferenceCount(of document: LeoEditorDocument) -> Int {
        guard let entry = entries[document.fileID], entry.document === document else { return 0 }
        return entry.references - entry.ungated
    }

    /// How many views hold `document` (0 once it's gone from the store).
    func referenceCount(of document: LeoEditorDocument) -> Int {
        guard let entry = entries[document.fileID], entry.document === document else { return 0 }
        return entry.references
    }

    /// The document for `fileID`, counted for the caller, who must
    /// `release` it. An open document is shared as is; otherwise `open`
    /// reads it, and acquires that arrive meanwhile share that one read
    /// (and its failure).
    ///
    /// `isGated` is whether an unsaved-edit gate asks about the caller's view (a tab is; a diff is
    /// not). A view that isn't must `release` with the same value.
    func acquire(_ fileID: LeoEditorFileID, isGated: Bool = true, open: @escaping Open) async throws -> LeoEditorDocument {
        if var entry = entries[fileID] {
            entry.references += 1
            if !isGated { entry.ungated += 1 }
            entries[fileID] = entry
            return entry.document
        }
        if var waiting = pending[fileID] {
            waiting.waiters += 1
            if !isGated { waiting.ungatedWaiters += 1 }
            pending[fileID] = waiting
            return try await waiting.task.value
        }
        // The references are counted where the open lands, all at once, so a
        // release by one waiter can't close it under another.
        let task = Task { @MainActor [weak self] () throws -> LeoEditorDocument in
            do {
                let document = try await open()
                document.isHostConnected = self?.isHostConnected
                let landed = self?.pending.removeValue(forKey: fileID)
                self?.entries[fileID] = Entry(
                    document: document, references: landed?.waiters ?? 1, ungated: landed?.ungatedWaiters ?? (isGated ? 0 : 1))
                self?.saveSubscriptions[fileID] = document.didSave.sink { [weak self] in self?.didSave.send(fileID) }
                self?.announceMembership()
                return document
            } catch {
                self?.pending[fileID] = nil
                throw error
            }
        }
        pending[fileID] = Pending(task: task, waiters: 1, ungatedWaiters: isGated ? 0 : 1)
        return try await task.value
    }

    /// Drops one reference to `document`; the last one closes it (waiting
    /// for what it has in flight, then releasing its file access).
    func release(_ document: LeoEditorDocument, isGated: Bool = true) async {
        guard takeLastReference(to: document, isGated: isGated) else { return }
        await document.close()
    }

    /// Like `release`, but the last reference abandons the document: what
    /// it has in flight isn't waited for (the user chose to leave).
    func abandon(_ document: LeoEditorDocument) {
        guard takeLastReference(to: document) else { return }
        Task { await document.abandon() }
    }

    /// `true` when that was the last reference: the document is gone from
    /// the store. A document the store doesn't hold counts as its own last.
    private func takeLastReference(to document: LeoEditorDocument, isGated: Bool = true) -> Bool {
        guard var entry = entries[document.fileID], entry.document === document else { return true }
        entry.references -= 1
        if !isGated { entry.ungated = max(0, entry.ungated - 1) }
        guard entry.references <= 0 else {
            entries[document.fileID] = entry
            return false
        }
        entries[document.fileID] = nil
        saveSubscriptions[document.fileID] = nil
        announceMembership()
        // Nothing shows it any more: its `HEAD` text goes too.
        changeBars?.close(document.fileID)
        return true
    }

    private func announceMembership() {
        membership.send(documents)
    }
}
