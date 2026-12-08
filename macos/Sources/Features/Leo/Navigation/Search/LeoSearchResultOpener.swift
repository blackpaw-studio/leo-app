import Combine
import Foundation
import LeoKit
import OSLog

/// Opens a Search navigator result in the row's editor (spec 04): the file at the match, then,
/// while Replace has text, the replace preview on that tab: the planner's matches struck and the
/// banner "Previewing N replacements in this file" (plan decisions 5 and 6).
///
/// The planner runs on the buffer, off the main actor, within `planBudget` (about 1 s per 5 MB);
/// a plan that is cancelled or runs out of time shows no preview, never "0 replacements".
/// Preview requests go only to the tab that was opened, after its open returned, and the
/// previous tab's preview ends (`endPreview(restoringScroll: false)`) before the next reveal.
@MainActor final class LeoSearchResultOpener {
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")
    /// How long planning may take per 5 MB of text, and at least.
    static let planBudgetPer5MB: Duration = .seconds(1)
    private static let budgetUnit = 5_000_000

    /// The tab whose text shows the preview (it may have nothing struck: Replace is empty).
    private(set) weak var previewed: LeoEditorPaneModel?
    /// The document `previewed` showed when the preview began: the preview is about that file,
    /// so it ends when the tab loads another.
    private weak var previewedDocument: LeoEditorDocument?
    /// Called with a tab just before its preview requests start (tests watch them).
    var willPreview: (@MainActor (LeoEditorPaneModel) -> Void)?
    /// Replace in This File (step 10 writes); the banner's button is off until it is set.
    var onReplaceInFile: (@MainActor (LeoEditorPaneModel) -> Void)? {
        didSet { refreshCanReplace() }
    }
    /// An open that failed for a reason other than the file being gone.
    var onError: @MainActor (any Error) -> Void = { error in
        LeoSearchResultOpener.logger.error("Opening a search result failed: \(error.localizedDescription, privacy: .public)")
    }

    private let search: LeoProjectSearchModel
    private let host: LeoHostID
    private let root: String
    private let tabs: @MainActor () -> LeoEditorTabs?
    private let now: @Sendable () -> ContinuousClock.Instant
    private var planTask: Task<Void, Never>?
    /// Bumped by every `open`: an open whose file arrives after a newer one began previews nothing.
    private var openGeneration = 0
    private var replaceSubscription: AnyCancellable?
    private var inputSubscription: AnyCancellable?

    /// `tabs` is the editor group results open in (the row's focused one); `now` times the
    /// planning budget.
    init(
        search: LeoProjectSearchModel, host: LeoHostID, root: String, tabs: @escaping @MainActor () -> LeoEditorTabs?,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) {
        self.search = search
        self.host = host
        self.root = root
        self.tabs = tabs
        self.now = now
        // `$input` sends the new value before the property takes it: plan from the value sent.
        inputSubscription = search.$input.dropFirst().removeDuplicates().sink { [weak self] input in
            guard let self, let tab = previewed else { return }
            planTask?.cancel()
            planTask = Task { [weak self] in
                guard let self else { return }
                await plan(on: tab, input: input)
            }
        }
    }

    static func planBudget(utf16Length: Int) -> Duration {
        planBudgetPer5MB * max(1.0, Double(utf16Length) / Double(budgetUnit))
    }

    /// Opens `path` (relative to the workspace) at `match`, then previews the replacement there.
    /// A file that is gone is struck through in the results instead.
    func open(path: String, match: LeoSearchMatch) async {
        guard let tabs = tabs() else { return }
        openGeneration += 1
        let generation = openGeneration
        endPreview()
        let fileID = LeoEditorFileID(host: host, path: (root as NSString).appendingPathComponent(path))
        do {
            // A newer open makes this one unwanted: its file lands in no tab, takes no selection.
            let outcome = try await tabs.open(
                fileID, line: match.line, column: match.ranges.first.map { $0.lowerBound + 1 },
                isStillWanted: { [weak self] in self?.openGeneration == generation })
            guard outcome != .cancelled else { return }
        } catch LeoFileAccessError.notFound {
            search.markDeleted(path)
            return
        } catch {
            onError(error)
            return
        }
        // A newer open began while this one read its file (⌘G held, a slow remote): it previews.
        guard generation == openGeneration, let tab = tabs.tab(for: fileID) else { return }
        if let old = previewed, old !== tab { endPreview() }
        previewed = tab
        previewedDocument = tab.document
        willPreview?(tab)
        replaceSubscription = tab.replaceInFileRequests.sink { [weak self, weak tab] in
            guard let self, let tab, search.canReplaceInFile else { return }
            onReplaceInFile?(tab)
        }
        planTask?.cancel()
        let input = search.input
        let task = Task { [weak self] in
                guard let self else { return }
                await plan(on: tab, input: input)
            }
        planTask = task
        await task.value
    }

    /// Waits for the preview being planned (tests and the capture fixture).
    func settled() async {
        await planTask?.value
    }

    /// Takes the preview off the tab that has it: no band, no strikes, no banner.
    func endPreview() {
        planTask?.cancel()
        planTask = nil
        replaceSubscription = nil
        guard let tab = previewed else { return }
        previewed = nil
        tab.endPreview(restoringScroll: false)
        clear(tab)
    }

    // MARK: Planning

    private func plan(on tab: LeoEditorPaneModel, input: LeoProjectSearchInput) async {
        guard previewed === tab else { return }
        // The tab loaded another file since the result opened: end the preview rather than plan it.
        guard tab.document === previewedDocument else { return endPreview() }
        guard !input.replacement.isEmpty, !input.pattern.isEmpty, let document = tab.document, !document.isReadOnly else {
            return clear(tab)
        }
        let text = document.text
        let deadline = now() + Self.planBudget(utf16Length: (text as NSString).length)
        let result = await Self.plan(text: text, input: input, deadline: deadline, now: now)
        // The tab moved on (another result, an edit, a newer query): this plan is not its text's.
        guard !Task.isCancelled, previewed === tab, tab.document === document, document.text == text else { return }
        switch result {
        case .success(let edits) where !edits.isEmpty:
            tab.strikePreview(edits.map { NSRange($0.range) })
            tab.showReplacePreview(LeoReplacePreview(count: edits.count, canReplace: canReplaceInFile))
        case .success, .failure(.patternDoesNotCompile):
            clear(tab)
        case .failure(.cancelled):
            Self.logger.info("Replace preview skipped: planning ran past its budget")
            clear(tab)
        }
    }

    /// The planner on its own task, stopped by cancellation of the caller or the deadline.
    nonisolated static func plan(
        text: String, input: LeoProjectSearchInput, deadline: ContinuousClock.Instant,
        now: @escaping @Sendable () -> ContinuousClock.Instant
    ) async -> Result<[LeoReplaceEdit], LeoReplaceError> {
        let work = Task.detached(priority: .userInitiated) {
            LeoReplacePlanner.plan(
                text: text, query: input.query, replacement: input.replacement, preserveCase: input.preserveCase,
                shouldStop: { Task.isCancelled || now() >= deadline })
        }
        return await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
    }

    private func clear(_ tab: LeoEditorPaneModel) {
        tab.strikePreview([])
        tab.showReplacePreview(nil)
    }

    private func refreshCanReplace() {
        guard let tab = previewed, var preview = tab.replacePreview else { return }
        preview.canReplace = canReplaceInFile
        tab.showReplacePreview(preview)
    }

    private var canReplaceInFile: Bool { onReplaceInFile != nil && search.canReplaceInFile }
}
