import Combine
import Foundation
import LeoKit

/// A file on a host: what the editor pane opens, and what its recents list.
struct LeoEditorFileID: Hashable, Sendable {
    let host: LeoHostID
    let path: String

    var name: String { (path as NSString).lastPathComponent }
}

/// Whether the file on disk still matches what the buffer is based on.
/// Anything but `.inSync` shows a banner and blocks saving until resolved.
enum LeoEditorDiskState: Equatable, Sendable {
    case inSync
    /// Changed by someone else while the buffer had unsaved edits.
    case changed
    case deleted
}

enum LeoEditorDiskCheck: Equatable, Sendable {
    case unchanged
    /// The buffer was clean, so it now shows the new contents. Nil when
    /// only a preview was fetched again (an image, a binary file).
    case reloaded(LeoReloadReport?)
    case conflict
    case deleted
    /// The check itself failed (e.g. disconnected); nothing changed.
    case failed

    /// The reload's report, for `.reloaded` of text.
    var report: LeoReloadReport? {
        if case .reloaded(let report) = self { return report }
        return nil
    }
}

enum LeoEditorSaveOutcome: Equatable, Sendable {
    case saved
    /// Nothing to save.
    case unchanged
    case readOnly
    /// A banner is up: Reload or Keep Mine first.
    case needsResolution
    /// The file changed (or vanished) since it was read; now bannered.
    case conflict
    /// The backend's error message, also in `errorMessage`.
    case failed(String)
    /// The machine is offline: nothing was written. The document is
    /// `isPendingSave`, and saves (through the conflict check) on reconnect.
    case pending
}

enum LeoEditorReplaceOutcome: Equatable, Sendable {
    /// Written; the buffer holds the new text, saved at this version.
    case saved(LeoFileVersion)
    /// Written at this version, but the buffer was typed into while it was: those edits
    /// stay in the buffer, unsaved against the new text.
    case savedWithEditsPending(LeoFileVersion)
    /// The buffer isn't clean on the expected text (and version) any more: nothing was written.
    case stale
    /// The file changed on disk since the buffer read it: nothing was written; now bannered.
    case conflict
    /// The backend's error message, also in `errorMessage`.
    case failed(String)
}

/// One open file: its buffer, dirty state, and the external-change state
/// machine. The disk is checked only when asked (`checkDisk`: on focus, by
/// the open-file watcher) and around every write (the access layer
/// re-checks the conflict token around its atomic write). A clean buffer
/// follows the disk as one undoable reload with a report; a dirty one is
/// never changed by it: the agent's text is kept beside it, and it can't
/// save until Keep Mine, Take Agent's (or a merge) resolves the conflict.
@MainActor final class LeoEditorDocument: ObservableObject {
    let fileID: LeoEditorFileID
    let language: LeoEditorLanguage
    /// The text, its undo and colours, shared by every view of the document
    /// (decision 13). Keystrokes publish nothing unless the dirty state flips.
    let buffer: LeoEditorBuffer
    /// The text: the buffer's, or what it was when edits were locked.
    var text: String { lockedText ?? buffer.text }
    @Published private(set) var isDirty = false {
        // Nothing left to save: no save is waiting either.
        didSet { if !isDirty, isPendingSave { isPendingSave = false } }
    }
    /// Sent after each save that wrote the file.
    let didSave = PassthroughSubject<Void, Never>()
    /// Sent just before a clean reload of text replaces the buffer's (each
    /// view notes its caret and scroll against the old text).
    let reloadWillApply = PassthroughSubject<Void, Never>()
    /// Each clean reload of text, once the buffer holds the new text.
    let reloads = PassthroughSubject<LeoReloadReport, Never>()
    /// The lines agents changed, kept until edited; made with the first view
    /// that shows them.
    private(set) lazy var agentEdits = LeoAgentEditAnnotations(buffer: buffer, reloads: reloads.eraseToAnyPublisher())
    @Published private(set) var diskState = LeoEditorDiskState.inSync
    @Published private(set) var readOnlyReason: LeoEditorReadOnlyReason?
    /// The last save or reload failure, until dismissed or superseded.
    @Published private(set) var errorMessage: String?
    /// Bumped whenever `text` is replaced from disk (never by `edit`), so a
    /// view knows to reload its storage.
    @Published private(set) var contentRevision = 0
    /// A save is waiting for the machine to reconnect: ⌘S (or Save Merge)
    /// found it offline, so nothing was written, and the buffer stays dirty.
    /// `LeoPendingSaveCoordinator` saves it on reconnect (`savePending`),
    /// through the conflict check. Edits meanwhile keep it pending; a write,
    /// a conflict or deleted banner, a failed save, or a buffer left with
    /// nothing to save ends it.
    @Published private(set) var isPendingSave = false
    /// Whether the machine registry has a host connected, from whoever
    /// saves pending documents on reconnect (`LeoPendingSaveCoordinator`,
    /// through the document's store). A save goes pending only when it says
    /// the file's machine is not connected; nil (no reconnect will come to
    /// save it), every failure fails.
    var isHostConnected: (@MainActor (LeoHostID) -> Bool)?

    /// What the disk holds, as far as the buffer is concerned.
    private enum DiskVersion: Equatable {
        case version(LeoFileVersion)
        case absent
    }

    /// Decodes a file's bytes (`policy.evaluate`, unless a test watches it).
    typealias Evaluate = @Sendable (Data) -> LeoEditorContent

    private let access: any LeoFileAccess
    private let policy: LeoEditorContentPolicy
    private let evaluate: Evaluate
    private let cache: LeoFilePreviewCache
    private let queue = LeoEditorSerialQueue()
    /// Set while edits are locked (a close is decided): the text then.
    private var lockedText: String?
    /// The closes holding the lock; only a holder releases its own.
    private var editLocks: Set<ObjectIdentifier> = []
    /// While a close is decided and view edits are locked.
    var isEditLocked: Bool { !editLocks.isEmpty }
    /// The disk version the buffer is based on (or that Keep Mine accepted
    /// overwriting); saving expects exactly this.
    private var base: DiskVersion
    /// What the disk showed when the banner went up.
    private var observed: DiskVersion?

    /// How the pane shows it (B-278).
    let kind: LeoFilePreviewKind
    /// Set for a file shown as a preview rather than text: an image, movie
    /// or document fetched into the cache, or a binary that can't be shown.
    @Published private(set) var preview: LeoFilePreview?

    var displayName: String { fileID.name }
    var isPreview: Bool { preview != nil }
    /// Opened read-only because it is past the policy's editable limit.
    var isTooLarge: Bool { readOnlyReason?.isTooLarge ?? false }
    var isReadOnly: Bool { readOnlyReason != nil || isPreview }

    private init(
        fileID: LeoEditorFileID,
        access: any LeoFileAccess,
        policy: LeoEditorContentPolicy,
        evaluate: @escaping Evaluate,
        cache: LeoFilePreviewCache,
        content: LeoEditorContent,
        version: LeoFileVersion
    ) {
        self.fileID = fileID
        self.access = access
        self.policy = policy
        self.evaluate = evaluate
        self.cache = cache
        kind = LeoFilePreviewKind(path: fileID.path)
        language = LeoEditorLanguage(path: fileID.path)
        buffer = LeoEditorBuffer(language: language, fileExtension: (fileID.path as NSString).pathExtension)
        readOnlyReason = nil
        base = .version(version)
        show(content)
        buffer.onDirtyChange = { [weak self] dirty in
            guard let self, lockedText == nil, dirty != isDirty else { return }
            isDirty = dirty
        }
    }

    /// Reads the file (failing for folders, missing files and files over
    /// `policy.readLimit`). An image, movie or document (B-278) is only
    /// stat'd: the document comes back at once, its preview loading into
    /// `cache` (never through the text read or its limit). The caller
    /// hands over `access`: `close()` releases it.
    static func open(
        _ fileID: LeoEditorFileID,
        access: any LeoFileAccess,
        policy: LeoEditorContentPolicy,
        evaluate: Evaluate? = nil,
        cache: LeoFilePreviewCache = .shared
    ) async throws -> LeoEditorDocument {
        let evaluate = evaluate ?? { policy.evaluate($0) }
        guard !LeoFilePreviewKind(path: fileID.path).isFetched else {
            let stat = try await access.stat(fileID.path)
            try LeoFileExport.requireRegularFile(stat, path: fileID.path)
            let document = LeoEditorDocument(
                fileID: fileID, access: access, policy: policy, evaluate: evaluate, cache: cache,
                content: LeoEditorContent(text: "", readOnlyReason: nil), version: stat.version
            )
            document.startPreview(size: stat.size)
            return document
        }
        let contents = try await access.read(fileID.path, maxBytes: policy.readLimit)
        let content = await decode(contents.data, with: evaluate)
        return LeoEditorDocument(
            fileID: fileID, access: access, policy: policy, evaluate: evaluate, cache: cache, content: content, version: contents.stat.version
        )
    }

    /// Replaces the text from outside the views (no undo: the history is
    /// forgotten). `revision` is the `contentRevision` the caller saw: an
    /// edit of text a reload has since replaced is ignored, so it can't mark
    /// the buffer dirty with stale text. Ignored for read-only documents.
    /// It goes through while view edits are locked, and is what `text` is
    /// locked to from then on.
    func edit(_ newText: String, revision: Int) {
        guard !isReadOnly, revision == contentRevision else { return }
        buffer.setText(newText)
        buffer.undoManager.removeAllActions()
        guard lockedText != nil else { return }
        lockedText = newText
        if isDirty != buffer.isDirty { isDirty = buffer.isDirty }
    }

    /// Locks view edits while a close is decided: `text` and `isDirty` stay
    /// as they are now, whatever a view puts in the buffer, until the lock
    /// is released -- by its holder only.
    func lockEdits() -> LeoEditorEditLock {
        let lock = LeoEditorEditLock(document: self)
        if editLocks.isEmpty { lockedText = buffer.text }
        editLocks.insert(ObjectIdentifier(lock))
        return lock
    }

    /// Releases `lock`. The last release keeps the buffer as it is -- edits
    /// another view of the document made meanwhile included, never reverted
    /// -- and its dirty state follows the buffer again. `true` when the
    /// buffer then differs from the text the close decided about.
    @discardableResult
    func release(_ lock: LeoEditorEditLock) -> Bool {
        guard editLocks.remove(ObjectIdentifier(lock)) != nil, editLocks.isEmpty, let decided = lockedText else { return false }
        lockedText = nil
        if isDirty != buffer.isDirty { isDirty = buffer.isDirty }
        return buffer.text != decided
    }

    /// Compares the disk with the buffer's base: a clean buffer reloads
    /// silently, a dirty one (or a deleted file) gets a banner. Failures
    /// are quiet -- this runs on every focus, and saving reports them.
    @discardableResult
    func checkDisk() async -> LeoEditorDiskCheck {
        await queue.run { await self.performCheck() }
    }

    @discardableResult
    func save() async -> LeoEditorSaveOutcome {
        await queue.run { await self.performSave() }
    }

    /// Writes `newText` in place of a clean buffer's `expected` text (a hunk's
    /// Revert, and its Undo), conflict-checked like a save: only while the
    /// buffer is clean, in sync and holds exactly `expected` (and, given
    /// `version`, is based on that version), and only over the version on
    /// disk the buffer is based on. The buffer then holds `newText`, saved.
    func replaceSaved(with newText: String, expecting expected: String, version: LeoFileVersion? = nil) async -> LeoEditorReplaceOutcome {
        await queue.run { await self.performReplace(with: newText, expecting: expected, version: version) }
    }

    /// Save Merge: writes `result` over exactly the agent's version the
    /// conflict shows (`observedVersion`); only once it is written does it
    /// become the buffer (one undoable edit: Undo brings yours back, unsaved)
    /// and the base. A newer change on disk refuses it (`.conflict`): the
    /// buffer is untouched, and the conflict shows the newer version.
    /// Offline, the result is adopted as an unsaved edit based on the
    /// agent's version, and the save is pending (`.pending`). `.unchanged`,
    /// writing nothing, without a text conflict to resolve, while a view
    /// composes, or while a close is decided. Given `theirs` (the agent's
    /// text the result was merged with), a conflict now showing other text
    /// -- a check that landed first -- is `.conflict`, with nothing written:
    /// the result would overwrite the newer change. Given `mine` (yours as it
    /// was merged), a buffer that has moved on since -- typing in another
    /// pane showing the file -- is `.conflict` too: nothing is written, and
    /// the buffer keeps the typing.
    func saveMerge(_ result: String, mergedWith theirs: String? = nil, mine: String? = nil) async -> LeoEditorSaveOutcome {
        await queue.run { await self.performSaveMerge(result, mergedWith: theirs, mine: mine) }
    }

    /// The reconnect's save: `save()`, but only while a save is pending (a
    /// conflict, a manual save or a clean buffer since has ended it).
    func savePending() async -> LeoEditorSaveOutcome {
        await queue.run { () async -> LeoEditorSaveOutcome in
            guard self.isPendingSave else { return .unchanged }
            return await self.performSave()
        }
    }

    /// Replaces the buffer with the file on disk, clearing any banner
    /// (undo is forgotten).
    func reload() async {
        await queue.run { await self.performReload() }
    }

    /// Resolves a conflict in favour of the buffer by saving it at once,
    /// over exactly the version the banner showed (a deleted file is
    /// recreated, never replacing one made since). `theirsText` stays, so
    /// the agent's version is still viewable. A newer change is a conflict
    /// again, and nothing is written.
    func keepMine() async -> LeoEditorSaveOutcome {
        await queue.run { await self.performKeepMine() }
    }

    /// Restore (a clean buffer) or Save to Recreate (a dirty one) for a
    /// deleted file: writes the buffer back with an exclusive create. A
    /// folder, link or other non-file in the way refuses it with the access
    /// layer's error.
    func restore() async -> LeoEditorSaveOutcome {
        await queue.run { () async -> LeoEditorSaveOutcome in
            guard self.diskState == .deleted else { return .unchanged }
            return await self.performKeepMine()
        }
    }

    /// Resolves a conflict in favour of the agent: the buffer takes
    /// `theirsText` as one undoable edit (Undo brings yours back, unsaved),
    /// based on the version the banner showed. False when nothing was
    /// taken (no conflict, or a view is composing).
    @discardableResult
    func takeTheirs() async -> Bool {
        await queue.run { await self.performTakeTheirs() }
    }

    /// The reload notice went away: the next reload starts a new burst
    /// (Undo Reload then restores only what came before it).
    func endReloadBurst() {
        buffer.endReloadBurst()
    }

    /// The agent's text from the last change found under unsaved edits;
    /// kept after Keep Mine until the document closes. Nil when it couldn't
    /// be read (or isn't text).
    @Published private(set) var theirsText: String?

    /// The disk version the conflict banner shows (`theirsText`'s).
    var observedVersion: LeoFileVersion? {
        if case .version(let version)? = observed { return version }
        return nil
    }

    /// The text of the disk version the buffer is based on.
    var baseText: String? { buffer.savedString }

    /// The disk version the buffer is based on; nil while that is "absent".
    var baseVersion: LeoFileVersion? {
        if case .version(let version) = base { return version }
        return nil
    }

    func dismissError() {
        errorMessage = nil
    }

    /// While a save, reload or disk check is queued or in flight.
    var isBusy: Bool { queue.isBusy }

    /// Waits for any operation in flight.
    func drain() async {
        await queue.drain()
    }

    /// Waits for any operation in flight, then releases the file access.
    /// A preview's fetch is cancelled first, never waited for, and its
    /// folder is deleted once the fetch has stopped.
    func close() async {
        buffer.detachAllViews()
        preview?.cancel()
        await queue.drain()
        await access.close()
        await preview?.close()
    }

    /// Releases the file access without waiting for what's in flight (which
    /// then fails): the user chose to leave while it wasn't coming back.
    func abandon() async {
        buffer.detachAllViews()
        preview?.cancel()
        await access.close()
        await preview?.close()
    }

    /// Waits for the preview's fetch in flight, if any.
    func settlePreview() async {
        await preview?.settle()
    }

    /// Downloads the file into `folder` (keeping both on a name clash) and
    /// returns where it landed.
    func download(into folder: URL) async throws -> URL {
        let name = LeoFilePreviewCache.storedName(for: fileID.path)
        return try await LeoFileExport.download(remotePath: fileID.path, to: folder.appendingPathComponent(name, isDirectory: false), access: access)
    }

    // MARK: - Operations (serialized)

    /// `.reloaded` only when the reload went through; one that failed
    /// leaves the buffer as it was, and one the user typed into while the
    /// file was read is a conflict instead.
    private func performCheck() async -> LeoEditorDiskCheck {
        let current: DiskVersion
        do {
            current = try await diskVersion()
        } catch {
            return .failed
        }
        if current == base {
            // macOS clears $TMPDIR files left untouched: fetch it again.
            if case .version(let version) = current, preview?.isMissingFile == true {
                refetch(at: version)
                return .reloaded(nil)
            }
            diskState = .inSync
            observed = nil
            return .unchanged
        }
        if diskState != .inSync, current == observed { return diskState == .deleted ? .deleted : .conflict }
        if case .version(let version) = current, preview?.isFetched == true {
            refetch(at: version)
            return .reloaded(nil)
        }
        guard current != .absent else {
            buffer.endReloadBurst()
            flag(.absent)
            return .deleted
        }
        return await reloadOrConflict(current)
    }

    /// Reads the changed file. If the buffer is still clean once it is read,
    /// decoded and diffed -- checked on the main actor with no suspension
    /// before the text lands, a composition counting as an edit -- it takes
    /// it as one undoable reload. Otherwise the buffer is never touched: the
    /// agent's text is kept beside it as a conflict (or, when it matches the
    /// buffer, becomes the new base).
    private func reloadOrConflict(_ current: DiskVersion) async -> LeoEditorDiskCheck {
        let before = buffer.text
        let contents: LeoFileContents
        let content: LeoEditorContent
        do {
            contents = try await access.read(fileID.path, maxBytes: policy.readLimit)
            content = await Self.decode(contents.data, with: evaluate)
        } catch LeoFileAccessError.notFound {
            buffer.endReloadBurst()
            flag(.absent)
            return .deleted
        } catch {
            guard isCleanForReload(since: before) else { return unreadConflict(current) }
            errorMessage = error.localizedDescription
            return .failed
        }
        let reason = content.readOnlyReason
        if reason != .binary, content.text == before, isCleanForReload(since: before) {
            return adoptUnchangedText(at: contents.stat.version)
        }
        let hasLines = reason != .binary && !(reason?.isTooLarge ?? false)
        let diff = hasLines ? await LeoReloadReport.diff(from: before, to: content.text) : nil
        // No suspension from here until the text lands.
        let version = contents.stat.version
        guard isCleanForReload(since: before) else { return conflict(at: version, with: content) }
        guard reason != .binary else {
            buffer.endReloadBurst()
            landReload(content, version: version)
            return .reloaded(nil)
        }
        return .reloaded(applyReload(content, version: version, before: before, diff: diff))
    }

    /// Lands a clean buffer's reload: undoably when both texts are
    /// editable, else (a read-only file) replacing it with undo forgotten.
    private func applyReload(_ content: LeoEditorContent, version: LeoFileVersion, before: String, diff: LeoReloadReport.Diff?) -> LeoReloadReport {
        let isUndoable = !isReadOnly && content.readOnlyReason == nil
        reloadWillApply.send()
        var burstStart = before
        if isUndoable, let start = buffer.reloadUndoably(to: content.text) {
            burstStart = start
            base = .version(version)
            settleReload()
        } else {
            buffer.endReloadBurst()
            landReload(content, version: version)
        }
        let report = LeoReloadReport(
            oldText: before, newText: content.text, lineDiff: diff?.lineDiff, changedLineCount: diff?.changedLineCount,
            reloadDiff: diff?.reloadDiff, burstStartText: burstStart, isHuge: content.readOnlyReason?.isTooLarge ?? false,
            isUndoable: isUndoable
        )
        reloads.send(report)
        return report
    }

    /// Whether a reload may land now: no unsaved edits, nothing typed since
    /// `before` was taken, and no composition under way.
    private func isCleanForReload(since before: String) -> Bool {
        !isDirty && !buffer.isDirty && !buffer.hasMarkedText && buffer.text == before
    }

    /// The same text again (a formatter, an agent saving what it wrote): no
    /// reload, so no report, no notice and no undo step. Only the version
    /// the buffer is based on moves on; a reload burst carries on.
    private func adoptUnchangedText(at version: LeoFileVersion) -> LeoEditorDiskCheck {
        base = .version(version)
        observed = nil
        diskState = .inSync
        errorMessage = nil
        return .unchanged
    }

    /// The file changed under unsaved edits: the buffer keeps them, and the
    /// agent's text is kept beside it. Text matching the buffer is no
    /// conflict: it becomes the new base, and the buffer clean.
    private func conflict(at version: LeoFileVersion, with content: LeoEditorContent) -> LeoEditorDiskCheck {
        buffer.endReloadBurst()
        let theirs = content.readOnlyReason == nil ? content.text : nil
        if let theirs, !buffer.hasMarkedText, buffer.text == theirs {
            base = .version(version)
            buffer.markSaved(theirs)
            observed = nil
            diskState = .inSync
            return .unchanged
        }
        flag(.version(version))
        theirsText = theirs
        return .conflict
    }

    /// A change under unsaved edits that couldn't be read: still a conflict
    /// (saving would overwrite it), with no agent's text to offer.
    private func unreadConflict(_ current: DiskVersion) -> LeoEditorDiskCheck {
        buffer.endReloadBurst()
        theirsText = nil
        flag(current)
        return current == .absent ? .deleted : .conflict
    }

    /// A write was refused because the file changed (or appeared) since the
    /// version it expected: reads what is there now. Something that isn't a
    /// file refuses the write with the access layer's error.
    private func refusedWrite() async -> LeoEditorSaveOutcome {
        let current: LeoFileStat
        do {
            current = try await access.stat(fileID.path)
            try LeoFileExport.requireRegularFile(current, path: fileID.path)
        } catch LeoFileAccessError.notFound {
            _ = unreadConflict(.absent)
            return .conflict
        } catch {
            return fail(error)
        }
        do {
            let contents = try await access.read(fileID.path, maxBytes: policy.readLimit)
            let content = await Self.decode(contents.data, with: evaluate)
            return conflict(at: contents.stat.version, with: content) == .unchanged ? .unchanged : .conflict
        } catch {
            _ = unreadConflict(.version(current.version))
            return .conflict
        }
    }

    private func performSave() async -> LeoEditorSaveOutcome {
        guard !isReadOnly else { return .readOnly }
        guard diskState == .inSync else { return .needsResolution }
        guard isDirty else { return .unchanged }
        let snapshot = text
        let expected: LeoFileVersion?
        switch base {
        case .version(let version):
            expected = version
        case .absent:
            // Recreating a deleted file: someone may have recreated it since.
            switch await currentDiskVersion() {
            case .success(.absent): expected = nil
            case .success(let current): flag(current); return .conflict
            case .failure(let error): return isOffline(error) ? pend() : fail(error)
            }
        }
        do {
            let written = try await access.write(Data(snapshot.utf8), to: fileID.path, expecting: expected)
            didWrite(snapshot, at: written.version)
            return .saved
        } catch LeoFileAccessError.conflict {
            return await refusedWrite()
        } catch let error where isOffline(error) {
            return pend()
        } catch {
            return fail(error)
        }
    }

    private func performSaveMerge(_ result: String, mergedWith merged: String?, mine: String?) async -> LeoEditorSaveOutcome {
        guard !isReadOnly else { return .readOnly }
        guard diskState == .changed, case .version(let theirsVersion)? = observed, let theirs = theirsText,
            !isEditLocked, !buffer.hasMarkedText
        else { return .unchanged }
        if let merged, merged != theirs { return .conflict }
        if let mine, mine != text { return .conflict }
        do {
            let written = try await access.write(Data(result.utf8), to: fileID.path, expecting: theirsVersion)
            // A composition begun while it was written keeps the buffer as
            // it is: unsaved edits on top of the merge, which is on disk.
            if !buffer.hasMarkedText { landMerge(result) }
            didWrite(result, at: written.version)
            return .saved
        } catch LeoFileAccessError.conflict {
            return await refusedWrite()
        } catch let error where isOffline(error) {
            guard !buffer.hasMarkedText, !isEditLocked else { return fail(error) }
            landMerge(result)
            base = .version(theirsVersion)
            buffer.markSaved(theirs)
            observed = nil
            diskState = .inSync
            return isDirty ? pend() : .unchanged
        } catch {
            return fail(error)
        }
    }

    /// The buffer takes a merge's result as one undoable edit.
    private func landMerge(_ result: String) {
        buffer.endReloadBurst()
        buffer.replaceUndoably(with: result, actionName: "Merge", isOwnGroup: true)
        contentRevision += 1
    }

    private func performKeepMine() async -> LeoEditorSaveOutcome {
        guard !isReadOnly else { return .readOnly }
        guard diskState != .inSync, let observed else { return .unchanged }
        let snapshot = text
        do {
            let written: LeoFileStat
            switch observed {
            case .version(let version):
                written = try await access.write(Data(snapshot.utf8), to: fileID.path, expecting: version)
            case .absent:
                written = try await access.create(Data(snapshot.utf8), at: fileID.path)
            }
            didWrite(snapshot, at: written.version)
            return .saved
        } catch LeoFileAccessError.conflict {
            return await refusedWrite()
        } catch {
            return fail(error)
        }
    }

    private func performTakeTheirs() async -> Bool {
        guard !isReadOnly, diskState == .changed, case .version(var version)? = observed, !buffer.hasMarkedText else { return false }
        var theirs = theirsText
        if theirs == nil {
            // Not read when the change was found: take the file as it is now.
            guard let current = await readTheirs() else { return false }
            if let reason = current.content.readOnlyReason {
                // Not editable text: it could only replace the buffer with undo
                // forgotten. Refused; Reload from Disk takes it, explicitly.
                errorMessage = "\(reason.notice) Reload from Disk to take it in place of your edits (they can\u{2019}t be undone)."
                return false
            }
            (theirs, version) = (current.content.text, current.version)
        }
        guard let theirs, !buffer.hasMarkedText else { return false }
        buffer.endReloadBurst()
        theirsText = theirs
        base = .version(version)
        buffer.replaceUndoably(with: theirs, actionName: "Take Agent\u{2019}s Version", isOwnGroup: true)
        buffer.markSaved(theirs)
        settleReload()
        return true
    }

    /// The file's text now, for Take Agent's; nil (with the error shown,
    /// or the deleted banner) when it can't be read.
    private func readTheirs() async -> (content: LeoEditorContent, version: LeoFileVersion)? {
        do {
            let contents = try await access.read(fileID.path, maxBytes: policy.readLimit)
            return (await Self.decode(contents.data, with: evaluate), contents.stat.version)
        } catch LeoFileAccessError.notFound {
            flag(.absent)
        } catch {
            errorMessage = error.localizedDescription
        }
        return nil
    }

    /// `snapshot` was written at `version`: it is the new base.
    private func didWrite(_ snapshot: String, at version: LeoFileVersion) {
        base = .version(version)
        buffer.markSaved(snapshot)
        // Locked edits don't follow the buffer: the text then was saved.
        if lockedText != nil { isDirty = text != snapshot }
        observed = nil
        diskState = .inSync
        errorMessage = nil
        isPendingSave = false
        didSave.send()
    }

    /// The buffer now holds the disk's text: the banner (if any) goes, and
    /// views learn the text was replaced.
    private func settleReload() {
        observed = nil
        diskState = .inSync
        errorMessage = nil
        contentRevision += 1
    }

    /// Replaces the text with `content` the way opening does (undo is
    /// forgotten; a composition holds it back).
    private func landReload(_ content: LeoEditorContent, version: LeoFileVersion) {
        // The new base lands with the text: while a composition holds the
        // reload back, saving still expects the old version (and conflicts).
        show(content, version: version)
        settleReload()
    }

    private func performReplace(with newText: String, expecting expected: String, version: LeoFileVersion?) async -> LeoEditorReplaceOutcome {
        guard !isReadOnly, !isEditLocked, diskState == .inSync, !isDirty, buffer.text == expected,
            case .version(let current) = base, version == nil || version == current
        else { return .stale }
        do {
            let written = try await access.write(Data(newText.utf8), to: fileID.path, expecting: current)
            base = .version(written.version)
            let isTypedInto = isDirty || buffer.text != expected
            if isTypedInto {
                // Typed into while the file was written: the edits stay, unsaved against it.
                buffer.markSaved(newText)
            } else {
                buffer.applyExternalText(newText) { [weak self] in self?.buffer.markSaved(newText) }
                contentRevision += 1
            }
            errorMessage = nil
            didSave.send()
            return isTypedInto ? .savedWithEditsPending(written.version) : .saved(written.version)
        } catch LeoFileAccessError.conflict {
            // Refused like any write: the conflict reads the newer text, never
            // keeping an earlier conflict's agent text beside it.
            switch await refusedWrite() {
            case .failed(let message): return .failed(message)
            // The disk already holds the buffer's text, now its base: nothing was written.
            case .unchanged: return .stale
            default: return .conflict
            }
        } catch {
            errorMessage = error.localizedDescription
            return .failed(error.localizedDescription)
        }
    }

    /// The user chose to take the file on disk.
    private func performReload() async {
        if preview?.isFetched == true { return await reloadPreview() }
        do {
            let contents = try await access.read(fileID.path, maxBytes: policy.readLimit)
            let content = await Self.decode(contents.data, with: evaluate)
            buffer.endReloadBurst()
            landReload(content, version: contents.stat.version)
        } catch LeoFileAccessError.notFound {
            flag(.absent)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Previews

    /// Shows `content` as text, or -- binary by sniff -- as Can't Preview
    /// (B-278), never as garbled text. The buffer takes it once, after any
    /// input-method composition in a view of it; only then does it count as
    /// saved, and `version` (if given) become the base.
    private func show(_ content: LeoEditorContent, version: LeoFileVersion? = nil) {
        let isBinary = content.readOnlyReason == .binary
        let text = isBinary ? "" : content.text
        buffer.applyExternalText(text) { [weak self] in
            self?.buffer.markSaved(text)
            if let version { self?.base = .version(version) }
        }
        readOnlyReason = content.readOnlyReason
        if !isBinary {
            if preview != nil { preview = nil }
        } else if preview == nil {
            preview = LeoFilePreview(unsupported: LeoFilePreviewKind.typeName(forPath: fileID.path))
        }
    }

    private func startPreview(size: UInt64) {
        let path = fileID.path
        let access = access
        let cache = cache
        preview = LeoFilePreview(
            typeName: LeoFilePreviewKind.typeName(forPath: path),
            fetch: { progress in try await cache.fetch(path, access: access, progress: progress) },
            discard: { cache.discard($0) }
        )
        refetch(at: nil, size: size)
    }

    /// Fetches the preview again for the disk's `version` (nil: the one
    /// opened), which becomes the base; the fetch's own pre-read stat
    /// replaces it when the bytes land.
    private func refetch(at version: LeoFileVersion?, size: UInt64? = nil) {
        if let version { base = .version(version) }
        observed = nil
        diskState = .inSync
        preview?.refresh(size: size ?? version?.size ?? 0) { [weak self] stat in
            self?.base = .version(stat.version)
        }
    }

    private func reloadPreview() async {
        switch await currentDiskVersion() {
        case .success(.version(let version)):
            errorMessage = nil
            refetch(at: version)
        case .success(.absent):
            flag(.absent)
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Helpers

    /// Decoding up to `policy.readLimit` (20 MB) takes a while, so it runs
    /// off the main actor.
    private static func decode(_ data: Data, with evaluate: @escaping Evaluate) async -> LeoEditorContent {
        await Task.detached(priority: .userInitiated) { evaluate(data) }.value
    }

    /// Anything at the path but a regular file (a folder, a FIFO, a link to
    /// one) counts as the file being gone: it is never read.
    private func diskVersion() async throws -> DiskVersion {
        do {
            let stat = try await access.stat(fileID.path)
            return stat.kind == .file ? .version(stat.version) : .absent
        } catch LeoFileAccessError.notFound {
            return .absent
        }
    }

    /// The file watcher's poll: one stat on this document's own access, outside the operation queue
    /// (a save in flight must not hold a poll back). A failure says nothing about the file.
    func statDisk() async -> LeoWatchStat {
        do {
            return .version(try await access.stat(fileID.path).version)
        } catch LeoFileAccessError.notFound {
            return .absent
        } catch {
            return .failed
        }
    }

    private func currentDiskVersion() async -> Result<DiskVersion, Error> {
        do {
            return .success(try await diskVersion())
        } catch {
            return .failure(error)
        }
    }

    /// A banner goes up: it, not a reconnect, decides what is saved now.
    /// `theirsText` is only ever the text of the version a conflict shows:
    /// flagging a version drops it, and a caller that read the file sets it
    /// after, so Take Agent's and Save Merge never act on an older one.
    private func flag(_ current: DiskVersion) {
        if case .version = current, theirsText != nil { theirsText = nil }
        observed = current
        diskState = current == .absent ? .deleted : .changed
        isPendingSave = false
    }

    private func fail(_ error: Error) -> LeoEditorSaveOutcome {
        let message = error.localizedDescription
        errorMessage = message
        isPendingSave = false
        return .failed(message)
    }

    /// Nothing was written: the save waits for the machine to reconnect.
    private func pend() -> LeoEditorSaveOutcome {
        errorMessage = nil
        isPendingSave = true
        return .pending
    }

    /// The save can wait for the machine: a connection error while the
    /// registry has the machine disconnected. With it connected (sshd's
    /// session limit, an sftp-server that died) no reconnect would come, so
    /// the real error shows. This Mac never reconnects: its failures fail.
    private func isOffline(_ error: Error) -> Bool {
        guard fileID.host != .local, let isHostConnected, !isHostConnected(fileID.host) else { return false }
        switch error as? LeoFileAccessError {
        case .disconnected?, .unavailable?: return true
        default: return false
        }
    }
}

/// A close's hold on a document's view edits (`LeoEditorDocument.lockEdits`):
/// only its holder can release it.
@MainActor final class LeoEditorEditLock {
    private weak var document: LeoEditorDocument?

    fileprivate init(document: LeoEditorDocument) {
        self.document = document
    }

    /// See `LeoEditorDocument.release(_:)`; false once the document is gone.
    @discardableResult
    func release() -> Bool {
        document?.release(self) ?? false
    }
}
