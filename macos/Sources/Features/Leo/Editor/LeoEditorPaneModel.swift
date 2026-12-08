import Combine
import Foundation
import LeoKit

enum LeoUnsavedChangesChoice: Sendable {
    case save
    case discard
    case cancel
}

enum LeoEditorOpenOutcome: Equatable, Sendable {
    case opened
    /// The file was already open: its buffer (edits included) is kept.
    case alreadyOpen
    /// The user cancelled the unsaved-changes prompt, or saving failed.
    case cancelled
}

/// A request to put the caret on a line. Each request is distinct (`id`),
/// so asking for the same line twice still moves the caret back there.
struct LeoEditorReveal: Equatable, Sendable {
    let id = UUID()
    let fileID: LeoEditorFileID
    let line: Int
    let column: Int?
}

/// A preview the tab's view shows without moving the caret or editing the
/// text (plan decisions 6 and 12).
enum LeoEditorPreviewRequest: Equatable, Sendable {
    /// Scroll `line` (1-based) into view and band it.
    case line(Int)
    /// The band goes; with `restoringScroll`, so does the preview's scroll.
    case end(restoringScroll: Bool)
    /// Strike these UTF-16 ranges (the replace preview); empty clears.
    case strike([NSRange])
}

/// What the replace preview banner says: the planner's count on the buffer
/// (plan decision 5), and whether Replace in This File can run.
struct LeoReplacePreview: Equatable, Sendable {
    let count: Int
    var canReplace: Bool
}

/// One editor tab (B-273): at most one open document, taken from the row's
/// `LeoEditorDocumentStore` and shared with any other view of the same file.
/// Closing a document another view still shows only lets go of it: the
/// unsaved-changes prompt and the close lock apply to the last view. `LeoEditorTabs`
/// opens each file in a tab of its own, so a tab's document is never
/// replaced there; the replace path (asking first when the document has
/// unsaved edits) remains for a model used on its own. Closing a document
/// with unsaved edits asks first (`confirmUnsaved`: Save / Don't Save /
/// Cancel); a Save that fails or conflicts keeps the document. Operations
/// run one at a time.
@MainActor final class LeoEditorPaneModel: ObservableObject {
    static let recentsLimit = 10

    @Published private(set) var document: LeoEditorDocument? {
        // A replace preview belongs to the text it was planned on.
        didSet { if document !== oldValue { replacePreview = nil } }
    }
    /// Most recent first, the open document included.
    @Published private(set) var recents: [LeoEditorFileID] = []
    @Published private(set) var reveal: LeoEditorReveal?
    /// Presents the unsaved-changes prompt; the pane's view installs a
    /// sheet. Until then, never discards.
    var confirmUnsaved: @MainActor (LeoEditorDocument) async -> LeoUnsavedChangesChoice = { _ in .cancel }
    /// The sheet's Save was refused because a banner blocks saving (the
    /// file is in conflict or deleted): the pane flashes it, so the close
    /// that didn't happen isn't silent. Reached by every close, the quit
    /// gate's included.
    var onSaveBlocked: @MainActor () -> Void = {}
    /// While the unsaved-changes prompt is up (as opposed to waiting on the
    /// disk or network before or after it).
    private(set) var isConfirming = false
    /// While a close is waiting on the disk or connection -- queued behind
    /// an operation in flight, or saving after its prompt -- rather than on
    /// its prompt or on nothing at all. Set again on each pass of the wait
    /// for the document's work. Any close in flight counts.
    @Published private(set) var isWaitingToClose = false
    /// While a close is decided -- its prompt answered (or none needed) --
    /// and not yet done: the text is locked, since nothing typed now would
    /// be kept. Not while it merely waits its turn behind another operation.
    /// Any close in flight counts.
    @Published private(set) var isCommittedToClose = false
    /// The closes in flight that are waiting, or decided: each close
    /// changes only its own entry, so one ending never clears another's.
    private var waitingCloses: Set<UUID> = []
    private var committedCloses: Set<UUID> = []
    /// Set by `LeoUnsavedEditorsGate` while a quit that can't be asked
    /// again (logging out, Ghostty's quit review) is on this editor:
    /// offers to leave anyway (Keep Waiting / Quit Anyway). The pane shows
    /// it once the close `isWaitingToClose`.
    @Published var leaveAnyway: (@MainActor () -> Void)?
    /// Set by `LeoUnsavedEditorsGate` while an offer to leave (for this
    /// editor or another) is showing: `leaveAnyway` waits until it's
    /// answered, so the pane's button is disabled meanwhile.
    @Published var isOfferShowing = false

    private let makeAccess: @MainActor (LeoHostID) throws -> any LeoFileAccess
    private let policy: LeoEditorContentPolicy
    /// Where documents come from: the row's, shared with its other views.
    let store: LeoEditorDocumentStore
    private let queue = LeoEditorSerialQueue()
    /// This model's hold on its document's view edits while a close of it
    /// is decided; another view of the document can't release it.
    private var editLock: LeoEditorEditLock?

    /// `makeAccess` gives file access for a host (one per document, which
    /// the document releases when it closes). `store` is the row's; a model
    /// on its own gets one of its own.
    init(
        makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess, policy: LeoEditorContentPolicy = .default,
        store: LeoEditorDocumentStore? = nil
    ) {
        self.makeAccess = makeAccess
        self.policy = policy
        self.store = store ?? LeoEditorDocumentStore()
    }

    var isOpen: Bool { document != nil }

    /// Compare… asked for from outside the tab's view (the capture
    /// fixture's `compare` step): the view opens the resolve view.
    let compareRequests = PassthroughSubject<Void, Never>()

    func requestCompare() {
        compareRequests.send()
    }

    /// An arrow picked from outside the view (the capture fixture's `choose`
    /// step): the open resolve view takes `side` for its first unresolved conflict.
    let mergeChoiceRequests = PassthroughSubject<LeoMergeSession.Side, Never>()

    func requestMergeChoice(_ side: LeoMergeSession.Side) {
        mergeChoiceRequests.send(side)
    }

    /// Previews asked for from outside the tab's view (Go to Symbol, the
    /// search navigator): the view scrolls, bands and strikes; nothing
    /// moves the caret or edits the text.
    let previewRequests = PassthroughSubject<LeoEditorPreviewRequest, Never>()

    /// Shows `line` (1-based) in the editor without moving the caret. The
    /// first preview remembers the scroll it started from.
    func preview(line: Int) {
        previewRequests.send(.line(line))
    }

    /// Ends a preview: the band goes, and with `restoringScroll` the view
    /// scrolls back to where the first preview found it (Esc).
    func endPreview(restoringScroll: Bool) {
        previewRequests.send(.end(restoringScroll: restoringScroll))
    }

    /// Strikes `ranges` (UTF-16, in the document's text) as the replace
    /// preview; an empty list clears them. Any edit of the text clears them too.
    func strikePreview(_ ranges: [NSRange]) {
        previewRequests.send(.strike(ranges))
    }

    /// The search navigator's replace preview on this tab (mockup 04): its
    /// banner, "Previewing N replacements in this file". Set with the
    /// strikes and cleared with them; the text is never touched.
    @Published private(set) var replacePreview: LeoReplacePreview?

    /// The banner's Replace in This File, for whoever previewed it (step 10 writes).
    let replaceInFileRequests = PassthroughSubject<Void, Never>()

    func showReplacePreview(_ preview: LeoReplacePreview?) {
        if replacePreview != preview { replacePreview = preview }
    }

    func requestReplaceInFile() {
        guard replacePreview?.canReplace == true else { return }
        replaceInFileRequests.send()
    }

    /// Whether another view holds this model's document too: closing this
    /// one then only lets go of it. A diff's hold doesn't count: nothing asks
    /// about its edits, so this view's close still does.
    private var isSharedWithAnotherView: Bool {
        document.map { store.gatedReferenceCount(of: $0) > 1 } ?? false
    }

    /// Whether the user's typing is taken: not once a close is decided.
    var acceptsEdits: Bool { !isCommittedToClose }

    /// Opens `fileID`, replacing the current document. The new file is read
    /// before anything is asked, so a file that can't open (the error is
    /// thrown) never costs the user a prompt or their current document.
    /// `access` stands in for the pane's own file access for this open;
    /// `readDeadline` bounds its first read (see `LeoReadDeadline`).
    /// `isStillWanted` is re-checked where the open commits -- before a
    /// reveal, after the read, and after the unsaved-changes prompt -- and
    /// a `false` leaves the pane as it was (`.cancelled`).
    @discardableResult
    func open(
        _ fileID: LeoEditorFileID, line: Int? = nil, column: Int? = nil,
        access: (@MainActor (LeoHostID) throws -> any LeoFileAccess)? = nil,
        readDeadline: LeoReadDeadline? = nil,
        isStillWanted: @escaping @MainActor () -> Bool = { true }
    ) async throws -> LeoEditorOpenOutcome {
        let baseAccess = access ?? self.makeAccess
        let makeAccess: @MainActor (LeoHostID) throws -> any LeoFileAccess = { host in
            let access = try baseAccess(host)
            return readDeadline.map { $0.wrap(access) } ?? access
        }
        return try await queue.runThrowing {
            try await self.performOpen(fileID, line: line, column: column, makeAccess: makeAccess, isStillWanted: isStillWanted)
        }
    }

    /// Closes the document, asking first if it has unsaved edits. `false`
    /// when the user cancelled (or chose Save and it failed).
    @discardableResult
    func close() async -> Bool {
        let close = UUID()
        defer {
            setWaiting(close, false)
            setCommitted(close)
        }
        if queue.isBusy { setWaiting(close, true) }
        return await queue.run { await self.performClose(close) }
    }

    /// The window is gone: drops the document without asking (every close
    /// asks first, or keeps a window whose editor has unsaved edits) and
    /// releases its file access -- for a remote host, its `sftp` process.
    func release() async {
        await queue.run { await self.performRelease() }
    }

    /// Drops the document now, unsaved edits and all, without waiting for
    /// anything in flight: its disk or connection isn't answering, and the
    /// user chose to leave anyway. Its access closes in the background,
    /// which fails what's in flight.
    func abandon() {
        guard let document else { return }
        self.document = nil
        reveal = nil
        releaseEditLock()
        store.abandon(document)
    }

    /// The user's edit to the document, unless a close is decided
    /// (`isCommittedToClose`): nothing typed then would be kept, so it's
    /// refused here, whether or not the view has locked yet. `false` when
    /// refused; the view puts the document's text back.
    @discardableResult
    func edit(_ text: String, revision: Int) -> Bool {
        guard !isCommittedToClose else { return false }
        document?.edit(text, revision: revision)
        return true
    }

    // MARK: - Operations (serialized)

    private func performOpen(
        _ fileID: LeoEditorFileID, line: Int?, column: Int?,
        makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess,
        isStillWanted: @MainActor () -> Bool
    ) async throws -> LeoEditorOpenOutcome {
        if let document, document.fileID == fileID {
            guard isStillWanted() else { return .cancelled }
            requestReveal(fileID, line: line, column: column)
            return .alreadyOpen
        }
        let policy = policy
        let opened = try await store.acquire(fileID) {
            let access = try makeAccess(fileID.host)
            do {
                return try await LeoEditorDocument.open(fileID, access: access, policy: policy)
            } catch {
                await access.close()
                throw error
            }
        }
        guard isStillWanted(), await resolveUnsavedChanges(), isStillWanted() else {
            await store.release(opened)
            return .cancelled
        }
        let previous = document
        document = opened
        reveal = nil
        requestReveal(fileID, line: line, column: column)
        remember(fileID)
        if let previous { await store.release(previous) }
        return .opened
    }

    private func performClose(_ close: UUID) async -> Bool {
        setWaiting(close, false)
        guard let document else { return true }
        guard !isSharedWithAnotherView else {
            // Another view keeps it open, edits and all: nothing to ask.
            self.document = nil
            reveal = nil
            await store.release(document)
            return true
        }
        guard await resolveUnsavedChanges(closing: close) else { return false }
        setCommitted(close, true)
        // Something in flight on the document's own queue (⌘S, a disk
        // check) -- or queued there meanwhile -- is waited for with the
        // document still up, so a pending quit can still offer to leave
        // (`leaveAnyway`).
        while document.isBusy {
            setWaiting(close, true)
            await document.drain()
            // Left anyway meanwhile (`abandon`): already dropped.
            guard self.document === document else { return true }
        }
        setWaiting(close, false)
        // Another view of the document may have typed into it meanwhile: it
        // stays open with those edits (in that view, or here if that view is
        // gone too), never reverted or dropped unasked. A clean buffer that
        // moved (a silent reload landed) loses nothing and closes.
        if releaseEditLock(), document.isDirty, !isSharedWithAnotherView { return false }
        self.document = nil
        reveal = nil
        await store.release(document)
        return true
    }

    private func performRelease() async {
        guard let document else { return }
        self.document = nil
        reveal = nil
        await store.release(document)
    }

    // MARK: - Helpers

    /// `closing`: a Save waits on the disk or connection for that close
    /// (`isWaitingToClose`).
    private func resolveUnsavedChanges(closing close: UUID? = nil) async -> Bool {
        guard let document, document.isDirty, !isSharedWithAnotherView else { return true }
        isConfirming = true
        let choice = await confirmUnsaved(document)
        isConfirming = false
        switch choice {
        case .cancel: return false
        case .discard: return true
        case .save:
            if let close {
                setCommitted(close, true)
                setWaiting(close, true)
            }
            defer { if let close { setWaiting(close, false) } }
            let outcome = await document.save()
            if outcome == .needsResolution { onSaveBlocked() }
            return outcome == .saved
        }
    }

    /// Publishes on every call (even with no change), so each pass of a
    /// close's wait is announced.
    private func setWaiting(_ close: UUID, _ isWaiting: Bool) {
        if isWaiting { waitingCloses.insert(close) } else { waitingCloses.remove(close) }
        isWaitingToClose = !waitingCloses.isEmpty
    }

    private func setCommitted(_ close: UUID, _ isCommitted: Bool = false) {
        if isCommitted { committedCloses.insert(close) } else { committedCloses.remove(close) }
        isCommittedToClose = !committedCloses.isEmpty
        if isCommittedToClose, editLock == nil, let document {
            editLock = document.lockEdits()
        } else if !isCommittedToClose {
            releaseEditLock()
        }
    }

    /// Lets go of this model's edit lock, if it holds one. `true` when the
    /// buffer moved on from the text the close decided about.
    @discardableResult
    private func releaseEditLock() -> Bool {
        guard let editLock else { return false }
        self.editLock = nil
        return editLock.release()
    }

    private func requestReveal(_ fileID: LeoEditorFileID, line: Int?, column: Int?) {
        guard let line else { return }
        reveal = LeoEditorReveal(fileID: fileID, line: line, column: column)
    }

    private func remember(_ fileID: LeoEditorFileID) {
        recents = Array(([fileID] + recents.filter { $0 != fileID }).prefix(Self.recentsLimit))
    }
}
