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
    /// The buffer was clean, so it now shows the new contents.
    case reloaded
    case conflict
    case deleted
    /// The check itself failed (e.g. disconnected); nothing changed.
    case failed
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
/// machine. The disk is checked only when asked -- when the window becomes
/// key and immediately before saving (the access layer re-checks the
/// conflict token around its atomic write) -- never on a timer. A clean
/// buffer follows the disk silently; a dirty one gets a banner offering
/// Reload or Keep Mine, and can't save until one is chosen.
@MainActor final class LeoEditorDocument: ObservableObject {
    let fileID: LeoEditorFileID
    let language: LeoEditorLanguage
    /// The text, its undo and colours, shared by every view of the document
    /// (decision 13). Keystrokes publish nothing unless the dirty state flips.
    let buffer: LeoEditorBuffer
    /// The text: the buffer's, or what it was when edits were locked.
    var text: String { lockedText ?? buffer.text }
    @Published private(set) var isDirty = false
    /// Sent after each save that wrote the file.
    let didSave = PassthroughSubject<Void, Never>()
    @Published private(set) var diskState = LeoEditorDiskState.inSync
    @Published private(set) var readOnlyReason: LeoEditorReadOnlyReason?
    /// The last save or reload failure, until dismissed or superseded.
    @Published private(set) var errorMessage: String?
    /// Bumped whenever `text` is replaced from disk (never by `edit`), so a
    /// view knows to reload its storage.
    @Published private(set) var contentRevision = 0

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
    var isTooLarge: Bool {
        if case .tooLarge = readOnlyReason { return true }
        return false
    }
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

    /// Replaces the buffer with the file on disk, clearing any banner.
    func reload() async {
        await queue.run { await self.performReload(keepingEdits: false) }
    }

    /// Resolves a banner in favour of the buffer: the next save overwrites
    /// the version on disk now (or recreates a deleted file), while a
    /// further external change still raises the banner again.
    func keepMine() {
        guard !isPreview, diskState != .inSync, let observed else { return }
        base = observed
        self.observed = nil
        buffer.markSaved(nil)
        diskState = .inSync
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
    /// file was read banners the change instead.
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
                return .reloaded
            }
            diskState = .inSync
            observed = nil
            return .unchanged
        }
        if diskState != .inSync, current == observed { return diskState == .deleted ? .deleted : .conflict }
        if case .version(let version) = current, preview?.isFetched == true {
            refetch(at: version)
            return .reloaded
        }
        if current != .absent, !isDirty {
            switch await performReload(keepingEdits: true) {
            case .reloaded: return .reloaded
            case .keptEdits: return .conflict
            case .failed: return diskState == .deleted ? .deleted : .failed
            }
        }
        flag(current)
        return current == .absent ? .deleted : .conflict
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
            case .failure(let error): return fail(error)
            }
        }
        do {
            let written = try await access.write(Data(snapshot.utf8), to: fileID.path, expecting: expected)
            base = .version(written.version)
            buffer.markSaved(snapshot)
            // Locked edits don't follow the buffer: the text then was saved.
            if lockedText != nil { isDirty = text != snapshot }
            errorMessage = nil
            didSave.send()
            return .saved
        } catch LeoFileAccessError.conflict {
            if case .success(let current) = await currentDiskVersion() { flag(current) }
            return .conflict
        } catch {
            return fail(error)
        }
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
            if case .success(let current) = await currentDiskVersion() { flag(current) }
            return .conflict
        } catch {
            errorMessage = error.localizedDescription
            return .failed(error.localizedDescription)
        }
    }

    private enum ReloadOutcome {
        /// The buffer now holds the file on disk.
        case reloaded
        /// The buffer was edited while the file was read: it keeps the
        /// edits, and the change on disk is bannered.
        case keptEdits
        case failed
    }

    /// `keepingEdits`: a silent reload of a clean buffer, which mustn't land
    /// over edits typed while the file was read (keystrokes aren't queued).
    /// Otherwise the user chose to take the file on disk.
    @discardableResult
    private func performReload(keepingEdits: Bool) async -> ReloadOutcome {
        if preview?.isFetched == true { return await reloadPreview() }
        let before = text
        do {
            let contents = try await access.read(fileID.path, maxBytes: policy.readLimit)
            let content = await Self.decode(contents.data, with: evaluate)
            if keepingEdits, isDirty || text != before {
                flag(.version(contents.stat.version))
                return .keptEdits
            }
            // The new base lands with the text: while a composition holds the
            // reload back, saving still expects the old version (and conflicts).
            show(content, version: contents.stat.version)
            observed = nil
            diskState = .inSync
            errorMessage = nil
            contentRevision += 1
            return .reloaded
        } catch LeoFileAccessError.notFound {
            flag(.absent)
            return .failed
        } catch {
            errorMessage = error.localizedDescription
            return .failed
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

    private func reloadPreview() async -> ReloadOutcome {
        switch await currentDiskVersion() {
        case .success(.version(let version)):
            errorMessage = nil
            refetch(at: version)
            return .reloaded
        case .success(.absent):
            flag(.absent)
            return .failed
        case .failure(let error):
            errorMessage = error.localizedDescription
            return .failed
        }
    }

    // MARK: - Helpers

    /// Decoding up to `policy.readLimit` (20 MB) takes a while, so it runs
    /// off the main actor.
    private static func decode(_ data: Data, with evaluate: @escaping Evaluate) async -> LeoEditorContent {
        await Task.detached(priority: .userInitiated) { evaluate(data) }.value
    }

    private func diskVersion() async throws -> DiskVersion {
        do {
            return .version(try await access.stat(fileID.path).version)
        } catch LeoFileAccessError.notFound {
            return .absent
        }
    }

    private func currentDiskVersion() async -> Result<DiskVersion, Error> {
        do {
            return .success(try await diskVersion())
        } catch {
            return .failure(error)
        }
    }

    private func flag(_ current: DiskVersion) {
        observed = current
        diskState = current == .absent ? .deleted : .changed
    }

    private func fail(_ error: Error) -> LeoEditorSaveOutcome {
        let message = error.localizedDescription
        errorMessage = message
        return .failed(message)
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
