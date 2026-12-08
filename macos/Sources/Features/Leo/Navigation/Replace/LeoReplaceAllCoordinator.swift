import Combine
import Foundation
import LeoKit
import OSLog

/// Replace All, Replace in This File and Undo Replace All for one row's search (spec 04, plan
/// step 10, decisions 5 and 8). Data integrity first:
///
/// - **Planning** runs the planner on the real content: an open document's buffer, else the file
///   read through `LeoFileAccess` with its version. Its counts, never rg's, are what the
///   confirmation shows and what is replaced. A plan that is cancelled or runs past its budget
///   stops the whole operation; it never counts as "no matches".
/// - **The pause.** Planning ends in `confirmation` (the sheet). Nothing is written until
///   `confirm()`; the capture fixture holds the operation there.
/// - **Writing.** An open buffer gets one undoable edit, left dirty and unsaved, and only if its
///   text is still exactly the text planned on. Any other file is written with
///   `write(_:to:expecting:)` against the version read, and only if it is still not open. Every
///   path resolves inside the workspace with no `..`, absolute path or symlink
///   (`LeoWorkspaceContainment`), before it is read.
/// - **Skipped files are listed**: over 5 MB, read-only, not UTF-8, a lossy name, deleted,
///   outside the workspace, or changed between planning and writing.
/// - **Undo Replace All** writes each file back only if it is still at the version Leo wrote, and
///   undoes a buffer only if Leo's step is still the top of its undo stack; it lists the rest.
/// - Offline (the search's machine unreachable), nothing starts and a planned replace writes nothing.
@MainActor final class LeoReplaceAllCoordinator: ObservableObject {
    static let replaceAllActionName = "Replace All"
    static let replaceInFileActionName = "Replace in File"
    /// Files planned at once: reads overlap (an SFTP round trip each), within the host's limits.
    static let planningWidth = 4
    static let cancelledMessage = "Replace All was cancelled. Nothing was changed."
    static let searchChangedMessage = "The search changed while Replace All was planning. Nothing was changed."
    static let tooMuchTextMessage = "Too much text to replace at once. Narrow the search."
    static let notAResultMessage = "This file isn’t in the search results"
    static let outsideWorkspaceMessage = "This file is outside the workspace"
    /// Bytes of original and rewritten text a plan may hold before confirming: about 256 MB.
    static let defaultPlanTextBudget = 256 << 20
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    /// Set while a planned Replace All waits to be confirmed (the sheet shows it).
    @Published private(set) var confirmation: LeoReplaceAllConfirmation?
    /// What the last replace or undo did, for the navigator; `canUndo` offers Undo Replace All.
    @Published private(set) var notice: LeoReplaceNotice?
    /// Planning, writing or undoing.
    @Published private(set) var isBusy = false

    private let search: LeoProjectSearchModel
    private let host: LeoHostID
    private let root: String
    private let store: @MainActor () -> LeoEditorDocumentStore?
    private let makeAccess: @MainActor (LeoHostID) throws -> any LeoFileAccess
    private let policy: LeoEditorContentPolicy
    private let planTextBudget: Int
    private let now: @Sendable () -> ContinuousClock.Instant

    private var pending: Pending?
    private var undoLog: UndoLog?
    private var task: Task<Void, Never>?
    private var planningTask: Task<Result<Pending, Refusal>, Never>?
    /// The search fields a running plan was started with; a change to them cancels it.
    private var planningInput: LeoProjectSearchInput?
    private var inputWatch: AnyCancellable?

    /// `store` is the row's open documents (nil: none); `makeAccess` gives a file access for the
    /// host, closed after each operation; `policy` decides what is text and its size limit;
    /// `planTextBudget` caps the original and rewritten text a plan holds until it is confirmed.
    init(
        search: LeoProjectSearchModel, host: LeoHostID, root: String,
        store: @escaping @MainActor () -> LeoEditorDocumentStore?,
        makeAccess: @escaping @MainActor (LeoHostID) throws -> any LeoFileAccess,
        policy: LeoEditorContentPolicy = .default,
        planTextBudget: Int = LeoReplaceAllCoordinator.defaultPlanTextBudget,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.search = search
        self.host = host
        self.root = root
        self.store = store
        self.makeAccess = makeAccess
        self.policy = policy
        self.planTextBudget = planTextBudget
        self.now = now
        // `$input` publishes before the change lands, with the new value, on the main actor.
        inputWatch = search.$input.dropFirst().sink { [weak self] input in
            MainActor.assumeIsolated { self?.searchInputWillChange(to: input) }
        }
    }

    // MARK: Replace All

    /// Plans Replace All over the search's results and waits for `confirm()`. Refused while
    /// offline, while the results can't be replaced all (`canReplaceAll`), or when planning stops.
    func replaceAll() async -> LeoReplaceAllStart {
        if let reason = offlineReason { return .refused(reason) }
        guard search.canReplaceAll else { return .refused(search.replaceDisabledReason ?? "There is nothing to replace") }
        guard !isBusy else { return .refused("A replace is already running") }
        cancel()
        isBusy = true
        defer { isBusy = false }
        let access: any LeoFileAccess
        do { access = try makeAccess(host) } catch { return .refused(Self.describe(error)) }
        let input = search.input
        let results = search.files
        let previousNotice = notice
        let planning = Task { [weak self] () -> Result<Pending, Refusal> in
            guard let self else { return .failure(Refusal(message: Self.cancelledMessage)) }
            return await plan(results, input: input, access: access)
        }
        planningTask = planning
        planningInput = input
        let planned = await planning.value
        planningTask = nil
        planningInput = nil
        // The fields stay editable while a (remote) plan runs: only what is on screen is written.
        guard searchIsStill(input) else {
            await access.close()
            show([Self.searchChangedMessage])
            return .refused(Self.searchChangedMessage)
        }
        if planning.isCancelled {
            await access.close()
            show([Self.cancelledMessage])
            return .refused(Self.cancelledMessage)
        }
        switch planned {
        case .failure(let refusal):
            await access.close()
            show([refusal.message])
            return .refused(refusal.message)
        case .success(let pending) where pending.files.isEmpty:
            await access.close()
            let lines = ["Nothing to replace."] + LeoReplaceText.lines(for: pending.skipped, context: .replaced)
            show(lines)
            return .refused(lines.joined(separator: "\n"))
        case .success(let pending):
            self.pending = pending
            notice = previousNotice
            let confirmation = LeoReplaceAllConfirmation(
                replacements: pending.files.reduce(0) { $0 + $1.edits.count }, files: pending.files.count,
                skipped: pending.skipped, replacement: input.replacement)
            self.confirmation = confirmation
            return .confirm(confirmation)
        }
    }

    /// Writes the planned replace (the sheet's Replace). Nil when nothing waits to be confirmed.
    func confirm() async -> LeoReplaceAllOutcome? {
        guard let pending else { return nil }
        self.pending = nil
        confirmation = nil
        defer { Task { await pending.access.close() } }
        if let reason = offlineReason {
            show([reason])
            return .refused(reason)
        }
        guard searchIsStill(pending.input) else {
            show([Self.searchChangedMessage])
            return .refused(Self.searchChangedMessage)
        }
        isBusy = true
        defer { isBusy = false }
        var applied = Applied()
        for file in pending.files {
            await apply(file, access: pending.access, into: &applied)
        }
        let skipped = Self.sorted(pending.skipped + applied.skipped)
        undoLog = applied.log.isEmpty ? nil : applied.log
        let report = LeoReplaceAllReport(
            replacements: applied.replacements, files: applied.files, skipped: skipped, canUndo: undoLog != nil)
        notice = LeoReplaceNotice(lines: [report.message] + report.skippedLines, canUndo: report.canUndo)
        return .done(report)
    }

    /// Stops planning (the notice's Cancel), or drops a planned replace that wasn't confirmed (the
    /// sheet's Cancel). Either way nothing is written.
    func cancel() {
        planningTask?.cancel()
        guard let pending else { return }
        self.pending = nil
        confirmation = nil
        Task { await pending.access.close() }
    }

    /// The search shows exactly `input`'s results, finished: what a plan on `input` replaces.
    private func searchIsStill(_ input: LeoProjectSearchInput) -> Bool {
        search.input == input && search.phase == .finished
    }

    private func searchInputWillChange(to input: LeoProjectSearchInput) {
        guard let planningInput, input != planningInput else { return }
        planningTask?.cancel()
    }

    /// Hides the notice; Undo Replace All is no longer offered.
    func dismissNotice() {
        notice = nil
        undoLog = nil
    }

    // MARK: Replace in This File

    /// The banner's Replace in This File: the planner on `tab`'s buffer, applied as one undoable
    /// edit (⌘Z takes it back), left unsaved. Works on partial results; not offline, not with an
    /// empty replacement.
    func replaceInFile(_ tab: LeoEditorPaneModel) async -> LeoReplaceAllOutcome {
        if let reason = offlineReason { return .refused(reason) }
        guard search.canReplaceInFile else { return .refused(LeoProjectSearchModel.emptyReplacementReason) }
        guard let document = tab.document else { return .refused("No file is open") }
        guard !document.isReadOnly else { return .refused("This file is read-only") }
        if let refusal = await refusalForReplacingIn(document.fileID) { return .refused(refusal) }
        guard tab.document === document else { return .refused("The file changed while its replacements were planned. Try again.") }
        let text = document.text
        switch await Self.plan(text: text, input: search.input, now: now) {
        case .failure(let refusal):
            return .refused(refusal.message)
        case .success(let edits) where edits.isEmpty:
            return .refused("Nothing to replace in this file")
        case .success(let edits):
            guard tab.document === document, Self.isUnchanged(document, since: text) else {
                return .refused("The file changed while its replacements were planned. Try again.")
            }
            document.buffer.replaceUndoably(edits, actionName: Self.replaceInFileActionName, tag: UUID())
            return .done(LeoReplaceAllReport(replacements: edits.count, files: 1, skipped: [], canUndo: false))
        }
    }

    /// Why Replace in This File may not touch `fileID`: it is not one of the search's results, or
    /// it fails workspace containment (a symlink, say). Nil when it may.
    private func refusalForReplacingIn(_ fileID: LeoEditorFileID) async -> String? {
        let target = Array(fileID.path.utf8)
        let result = search.files.first { result in
            // As the results open it (the opener), or normalized: either names the same file.
            let joined = (root as NSString).appendingPathComponent(result.path)
            let resolved = LeoWorkspaceContainment.resolve(result.path, in: root)
            return Array(joined.utf8) == target || resolved.map { Array($0.utf8) == target } == true
        }
        guard fileID.host == host, let result, !result.pathIsLossy, !search.isDeleted(result.path) else {
            return Self.notAResultMessage
        }
        let access: any LeoFileAccess
        do { access = try makeAccess(host) } catch { return Self.describe(error) }
        defer { Task { await access.close() } }
        do {
            switch try await LeoWorkspaceContainment(root: root, access: access).check(result.path) {
            case .contained: return nil
            case .outside: return Self.outsideWorkspaceMessage
            case .missing, .notAFile: return Self.notAResultMessage
            }
        } catch {
            return Self.describe(error)
        }
    }

    // MARK: Undo Replace All

    /// Restores what the last Replace All wrote, where nothing changed it since. Nil when there is
    /// nothing to undo, or while offline (the undo stays on offer). One shot: the log is gone
    /// afterwards, whatever was restored.
    func undoReplaceAll() async -> LeoReplaceUndoReport? {
        guard let log = undoLog, !isBusy else { return nil }
        if let reason = offlineReason {
            show([reason])
            return nil
        }
        undoLog = nil
        isBusy = true
        defer { isBusy = false }
        var restored = 0
        var missed: [LeoReplaceSkip] = []
        if !log.files.isEmpty {
            do {
                let access = try makeAccess(host)
                for file in log.files {
                    if let reason = await restore(file, access: access) {
                        missed.append(LeoReplaceSkip(path: file.path, reason: reason))
                    } else {
                        restored += 1
                    }
                }
                await access.close()
            } catch {
                missed += log.files.map { LeoReplaceSkip(path: $0.path, reason: .failed(Self.describe(error))) }
            }
        }
        for buffer in log.buffers {
            if let reason = undo(buffer) {
                missed.append(LeoReplaceSkip(path: buffer.path, reason: reason))
            } else {
                restored += 1
            }
        }
        let report = LeoReplaceUndoReport(restored: restored, notRestored: Self.sorted(missed))
        notice = LeoReplaceNotice(lines: report.lines, canUndo: false)
        return report
    }

    // MARK: Running from the UI

    /// Runs `work` as the coordinator's current task (the UI's buttons; the fixture waits on it).
    func run(_ work: @escaping @MainActor (LeoReplaceAllCoordinator) async -> Void) {
        let previous = task
        task = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            await work(self)
        }
    }

    /// Waits for the task `run` started (tests and the capture fixture).
    func settled() async {
        await task?.value
    }

    /// Shows `lines` (a refusal, say) without dropping an Undo Replace All still on offer.
    func show(_ lines: [String]) {
        notice = LeoReplaceNotice(lines: lines, canUndo: undoLog != nil)
    }

    // MARK: Planning

    private struct PlannedFile {
        enum Target {
            case buffer(LeoEditorDocument, planned: String)
            case disk(absolute: String, original: Data, version: LeoFileVersion)
        }

        let path: String
        let target: Target
        let edits: [LeoReplaceEdit]
        let newText: String

        /// Text this plan holds until it is confirmed: the rewrite, plus the original for a file
        /// on disk (a buffer's text is the document's own).
        var heldBytes: Int {
            switch target {
            case .buffer: newText.utf8.count
            case .disk(_, let original, _): newText.utf8.count + original.count
            }
        }
    }

    private struct Pending {
        let input: LeoProjectSearchInput
        let files: [PlannedFile]
        let skipped: [LeoReplaceSkip]
        let access: any LeoFileAccess
    }

    /// Why planning stopped the whole operation.
    private struct Refusal: Error {
        let message: String
    }

    /// Plans every result, `planningWidth` files at a time, publishing "Planning N of M files…".
    /// The first refusal, or cancellation, stops the rest. Files keep the results' order.
    private func plan(
        _ results: [LeoSearchFileResult], input: LeoProjectSearchInput, access: any LeoFileAccess
    ) async -> Result<Pending, Refusal> {
        let containment = LeoWorkspaceContainment(root: root, access: access)
        var plans = [FilePlan?](repeating: nil, count: results.count)
        showProgress(0, of: results.count)
        let refusal = await withTaskGroup(of: (Int, Result<FilePlan, Refusal>).self) { group -> Refusal? in
            var next = 0
            func start() {
                guard next < results.count else { return }
                let index = next
                next += 1
                group.addTask { [weak self] in
                    guard let self else { return (index, .failure(Refusal(message: Self.cancelledMessage))) }
                    return (index, await plan(results[index], input: input, access: access, containment: containment))
                }
            }
            for _ in 0..<Self.planningWidth { start() }
            var done = 0
            var heldBytes = 0
            while let (index, result) = await group.next() {
                if case .failure(let refusal) = result {
                    group.cancelAll()
                    return refusal
                }
                if case .success(.planned(let file)) = result {
                    heldBytes += file.heldBytes
                    guard heldBytes <= planTextBudget else {
                        group.cancelAll()
                        return Refusal(message: Self.tooMuchTextMessage)
                    }
                }
                plans[index] = try? result.get()
                done += 1
                showProgress(done, of: results.count)
                start()
            }
            return nil
        }
        if let refusal { return .failure(refusal) }
        if Task.isCancelled { return .failure(Refusal(message: Self.cancelledMessage)) }
        var files: [PlannedFile] = []
        var skipped: [LeoReplaceSkip] = []
        for (result, plan) in zip(results, plans) {
            switch plan {
            case .planned(let file)?: files.append(file)
            case .skipped(let reason)?: skipped.append(LeoReplaceSkip(path: result.path, reason: reason))
            case .nothing?, nil: break
            }
        }
        return .success(Pending(input: input, files: files, skipped: Self.sorted(skipped), access: access))
    }

    private func showProgress(_ done: Int, of total: Int) {
        notice = LeoReplaceNotice(
            lines: ["Planning \(done) of \(LeoReplaceText.count(total, "file"))…"], canUndo: false, isPlanning: true)
    }

    private enum FilePlan {
        case planned(PlannedFile)
        case skipped(LeoReplaceSkipReason)
        /// The planner found nothing to replace in the real content.
        case nothing
    }

    private func plan(
        _ result: LeoSearchFileResult, input: LeoProjectSearchInput, access: any LeoFileAccess, containment: LeoWorkspaceContainment
    ) async -> Result<FilePlan, Refusal> {
        if result.pathIsLossy { return .success(.skipped(.lossyPath)) }
        if search.isDeleted(result.path) { return .success(.skipped(.deleted)) }
        guard let absolute = LeoWorkspaceContainment.resolve(result.path, in: root) else { return .success(.skipped(.outsideWorkspace)) }
        let open = openDocument(at: absolute)
        do {
            switch try await containment.check(result.path) {
            case .contained: break
            case .outside: return .success(.skipped(.outsideWorkspace))
            // Deleted on disk, still open: its buffer is the file, at exactly this path.
            case .missing where open != nil: break
            case .missing: return .success(.skipped(.deleted))
            case .notAFile: return .success(.skipped(.notText))
            }
        } catch {
            return .success(.skipped(Self.skipReason(for: error)))
        }
        if let document = open {
            guard !document.isReadOnly else { return .success(.skipped(.readOnly)) }
            let text = document.text
            return await planned(result.path, text: text, input: input) { .buffer(document, planned: text) }
        }
        let contents: LeoFileContents
        do {
            contents = try await access.read(absolute, maxBytes: policy.editableLimit)
        } catch {
            return .success(.skipped(Self.skipReason(for: error)))
        }
        let content = policy.evaluate(contents.data)
        if let reason = content.readOnlyReason { return .success(.skipped(reason.isTooLarge ? .tooLarge : .notText)) }
        // Written back as `Data(text.utf8)`: only a file that round-trips exactly is touched.
        guard content.encoded() == contents.data else { return .success(.skipped(.notText)) }
        return await planned(result.path, text: content.text, input: input) {
            .disk(absolute: absolute, original: contents.data, version: contents.stat.version)
        }
    }

    /// The document open at exactly `absolute`. The store matches paths as `String`s, which
    /// treat `é` precomposed and decomposed as one; on a byte-exact remote those are two files,
    /// so a document whose path differs in its bytes is another file (a look-alike sibling or
    /// symlink) and is never planned on.
    private func openDocument(at absolute: String) -> LeoEditorDocument? {
        guard let document = store()?.document(for: LeoEditorFileID(host: host, path: absolute)),
              document.fileID.host == host, Array(document.fileID.path.utf8) == Array(absolute.utf8)
        else { return nil }
        return document
    }

    private func planned(
        _ path: String, text: String, input: LeoProjectSearchInput, target: () -> PlannedFile.Target
    ) async -> Result<FilePlan, Refusal> {
        switch await Self.plan(text: text, input: input, now: now) {
        case .failure(let refusal):
            return .failure(refusal)
        case .success(let edits) where edits.isEmpty:
            return .success(.nothing)
        case .success(let edits):
            guard let newText = LeoReplacePlanner.apply(edits, to: text) else {
                return .success(.skipped(.failed("Its replacements didn't fit the text")))
            }
            return .success(.planned(PlannedFile(path: path, target: target(), edits: edits, newText: newText)))
        }
    }

    /// The planner off the main actor, within the preview's budget (about 1 s per 5 MB).
    private static func plan(
        text: String, input: LeoProjectSearchInput, now: @escaping @Sendable () -> ContinuousClock.Instant
    ) async -> Result<[LeoReplaceEdit], Refusal> {
        let deadline = now() + LeoSearchResultOpener.planBudget(utf16Length: (text as NSString).length)
        switch await LeoSearchResultOpener.plan(text: text, input: input, deadline: deadline, now: now) {
        case .success(let edits): return .success(edits)
        case .failure(.patternDoesNotCompile): return .failure(Refusal(message: LeoProjectSearchModel.icuReplaceMessage))
        case .failure(.cancelled):
            logger.info("Replace stopped: planning was cancelled or ran past its budget")
            return .failure(Refusal(message: "Replace stopped: planning took too long, so nothing was changed"))
        }
    }

    // MARK: Writing

    private struct WrittenFile {
        let path: String
        let absolute: String
        let original: Data
        let written: LeoFileVersion
    }

    private struct EditedBuffer {
        let path: String
        weak var document: LeoEditorDocument?
        let tag: UUID
        let textAfter: String
    }

    private struct UndoLog {
        var files: [WrittenFile] = []
        var buffers: [EditedBuffer] = []
        var isEmpty: Bool { files.isEmpty && buffers.isEmpty }
    }

    private struct Applied {
        var replacements = 0
        var files = 0
        var skipped: [LeoReplaceSkip] = []
        var log = UndoLog()
    }

    private func apply(_ file: PlannedFile, access: any LeoFileAccess, into applied: inout Applied) async {
        let reason: LeoReplaceSkipReason?
        switch file.target {
        case .buffer(let document, let planned):
            reason = applyToBuffer(file, document: document, planned: planned, log: &applied.log)
        case .disk(let absolute, let original, let version):
            reason = await write(file, absolute: absolute, original: original, version: version, access: access, log: &applied.log)
        }
        if let reason {
            applied.skipped.append(LeoReplaceSkip(path: file.path, reason: reason))
        } else {
            applied.replacements += file.edits.count
            applied.files += 1
        }
    }

    private func applyToBuffer(
        _ file: PlannedFile, document: LeoEditorDocument, planned: String, log: inout UndoLog
    ) -> LeoReplaceSkipReason? {
        guard store()?.document(for: document.fileID) === document else { return .closed }
        guard !document.isReadOnly else { return .readOnly }
        guard Self.isUnchanged(document, since: planned) else { return .changed }
        let tag = UUID()
        document.buffer.replaceUndoably(file.edits, actionName: Self.replaceAllActionName, tag: tag)
        log.buffers.append(EditedBuffer(path: file.path, document: document, tag: tag, textAfter: document.text))
        return nil
    }

    private func write(
        _ file: PlannedFile, absolute: String, original: Data, version: LeoFileVersion, access: any LeoFileAccess, log: inout UndoLog
    ) async -> LeoReplaceSkipReason? {
        // Opened since planning: its buffer is the file now, and it wasn't planned on. Matched as
        // the store matches (a look-alike name counts too), so the write is skipped, never doubled.
        guard store()?.document(for: LeoEditorFileID(host: host, path: absolute)) == nil else { return .changed }
        do {
            let stat = try await access.write(Data(file.newText.utf8), to: absolute, expecting: version)
            log.files.append(WrittenFile(path: file.path, absolute: absolute, original: original, written: stat.version))
            return nil
        } catch {
            return Self.skipReason(for: error)
        }
    }

    // MARK: Undoing

    /// Writes `file` back if it is still exactly what Leo wrote. A file opened since is restored
    /// the same way: the editor's disk check reloads a clean buffer, or bannered a dirty one.
    private func restore(_ file: WrittenFile, access: any LeoFileAccess) async -> LeoReplaceSkipReason? {
        do {
            try await access.write(file.original, to: file.absolute, expecting: file.written)
            return nil
        } catch {
            return Self.skipReason(for: error)
        }
    }

    private func undo(_ buffer: EditedBuffer) -> LeoReplaceSkipReason? {
        guard let document = buffer.document, store()?.document(for: document.fileID) === document else { return .closed }
        guard !document.isEditLocked, !document.buffer.hasMarkedText,
              document.buffer.isUndoTop(buffer.tag, actionName: Self.replaceAllActionName, textAfter: buffer.textAfter)
        else { return .changed }
        document.buffer.undoManager.undo()
        return nil
    }

    // MARK: Helpers

    private var offlineReason: String? {
        if let reason = search.offlineReason { return reason }
        if case .offline(let reason) = search.problem { return reason }
        return nil
    }

    /// The buffer still holds exactly `text`, and nothing (a close, a composition) holds it.
    private static func isUnchanged(_ document: LeoEditorDocument, since text: String) -> Bool {
        !document.isEditLocked && !document.buffer.hasMarkedText && document.text == text
    }

    private static func skipReason(for error: any Error) -> LeoReplaceSkipReason {
        switch error as? LeoFileAccessError {
        case .conflict?: .changed
        case .notFound?: .deleted
        case .tooLarge?: .tooLarge
        case .isADirectory?, .notADirectory?: .notText
        default: .failed(describe(error))
        }
    }

    private static func describe(_ error: any Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private static func sorted(_ skips: [LeoReplaceSkip]) -> [LeoReplaceSkip] {
        skips.sorted { $0.path < $1.path }
    }
}
