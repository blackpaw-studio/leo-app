import AppKit
import Combine
import LeoKit

/// Changes tab content that holds something to let go of (the diff's document)
/// when its row releases.
@MainActor
protocol LeoChangesTabContent: AnyObject {
    func close() async
}

/// How the diff host reads and flips the file list column (the Files browser in Changes mode).
struct LeoChangesFileListControl {
    /// Whether the column is open on Changes; emits the new value as it changes.
    var isShown: AnyPublisher<Bool, Never>
    var toggle: @MainActor () -> Void

    /// No column to control: the button reads off and does nothing.
    static var none: LeoChangesFileListControl {
        LeoChangesFileListControl(isShown: Just(false).eraseToAnyPublisher(), toggle: {})
    }
}

/// The pinned Changes tab's content (05a): the diff of the file selected in the
/// navigator. The first file is selected while none is; with no file to show,
/// the summary says why.
final class LeoChangesDiffHostViewController: NSViewController, LeoChangesTabContent {
    /// What a load was given. A diff left showing why it can't show its file
    /// ("Loading…", another scope's failure) loads again once that moves on.
    private struct LoadKey: Equatable {
        var file: LeoChangedFile?
        var scope: LeoDiffScope
        /// Two worktrees give the same files: a move still loads again.
        var root: String?
    }

    let diff: LeoDiffViewController
    /// The file the diff was last asked to show; nil while the summary shows.
    private(set) var shownPath: String?
    private let model: LeoChangesModel
    private let summary: LeoChangesPlaceholderViewController
    private var loaded: LoadKey?
    private var loadTask: Task<Void, Never>?
    private var subscription: AnyCancellable?
    private var barSubscription: AnyCancellable?
    private var fileListSubscription: AnyCancellable?
    /// The changed-file picker over the header's path, while it is open.
    private(set) var filePickerPopover: NSPopover?
    private var isFileListShown = false
    private var isClosed = false
    /// The floating review bar over the bottom of the diff (05a).
    let reviewBar = LeoReviewBarView()
    /// Over the diff in the turn scope only.
    let turnBar = LeoTurnBarView()
    private let turnPresenter: LeoTurnUndoPresenter
    /// The content sits under the turn bar while it shows, else at the top.
    private var topWithoutBar: [NSLayoutConstraint] = []
    private var topUnderBar: [NSLayoutConstraint] = []

    init(
        dependencies: LeoDiffViewDependencies, fileList: LeoChangesFileListControl = .none,
        turnPresenter: LeoTurnUndoPresenter = .sheets
    ) {
        self.turnPresenter = turnPresenter
        model = dependencies.model
        diff = LeoDiffViewController(dependencies: dependencies)
        summary = LeoChangesPlaceholderViewController(model: dependencies.model)
        super.init(nibName: nil, bundle: nil)
        addChild(diff)
        addChild(summary)
        wireFileControls(fileList)
        // A published value arrives before the model stores it; the hop reads the stored state.
        subscription = model.$selectedPath.combineLatest(model.$changeSet)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = NSView()
        for child in [diff.view, summary.view] {
            child.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(child)
            NSLayoutConstraint.activate([
                child.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                child.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                child.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
        }
        reviewBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(reviewBar)
        let preferredWidth = reviewBar.widthAnchor.constraint(equalToConstant: Self.reviewBarWidth)
        preferredWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            reviewBar.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            reviewBar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            reviewBar.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 16),
            preferredWidth,
        ])
        wireReviewBar()
        addTurnBar(to: root)
        view = root
        updateVisibility()
        updateReviewBar()
        updateTurnBar()
    }

    private func addTurnBar(to root: NSView) {
        turnBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(turnBar)
        NSLayoutConstraint.activate([
            turnBar.topAnchor.constraint(equalTo: root.topAnchor),
            turnBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            turnBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])
        let content = [diff.view, summary.view]
        topWithoutBar = content.map { $0.topAnchor.constraint(equalTo: root.topAnchor) }
        topUnderBar = content.map { $0.topAnchor.constraint(equalTo: turnBar.bottomAnchor) }
        turnBar.onUndo = { [weak self] seq in Task { await self?.undoTurn(seq) } }
        turnBar.onRedo = { [weak self] seq in Task { await self?.redoTurn(seq) } }
    }

    private func updateTurnBar() {
        guard isViewLoaded else { return }
        let state = LeoTurnBarState.of(model)
        turnBar.isHidden = state == nil
        if let state { turnBar.apply(state) }
        NSLayoutConstraint.deactivate(state == nil ? topUnderBar : topWithoutBar)
        NSLayoutConstraint.activate(state == nil ? topWithoutBar : topUnderBar)
    }

    private func undoTurn(_ seq: Int) async {
        let outcome = await model.turnUndo.undo(seq) { [weak self] prompt in
            await self?.turnPresenter.confirm(prompt, self?.view.window) ?? false
        }
        await report(outcome, of: seq, isRedo: false)
    }

    private func redoTurn(_ seq: Int) async {
        await report(await model.turnUndo.redo(seq), of: seq, isRedo: true)
    }

    private func report(_ outcome: LeoTurnChangeOutcome, of seq: Int, isRedo: Bool) async {
        guard !isClosed, let notice = LeoTurnChangeNotice.of(outcome, isRedo: isRedo) else { return }
        if await turnPresenter.report(notice, view.window) { await redoTurn(seq) }
    }

    private static let reviewBarWidth: CGFloat = 720

    /// The header's file controls act on the one selection the navigator shares, and read the column's state.
    private func wireFileControls(_ fileList: LeoChangesFileListControl) {
        let header = diff.fileHeader
        header.onPreviousFile = { [model] in model.selectPreviousFile() }
        header.onNextFile = { [model] in model.selectNextFile() }
        header.onToggleFileList = fileList.toggle
        header.onPickFile = { [weak self] anchor in self?.showFilePicker(from: anchor) }
        // A published value arrives before it is stored: the hop reads the stored state.
        fileListSubscription = fileList.isShown.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] shown in
            self?.isFileListShown = shown
            self?.updateFileNavigation()
        }
        updateFileNavigation()
    }

    /// The popover listing every changed file, below `anchor` (the header's path).
    func showFilePicker(from anchor: NSView) {
        filePickerPopover?.close()
        let picker = LeoChangedFilePickerViewController(model: model)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = picker
        picker.onClose = { [weak popover] in popover?.close() }
        filePickerPopover = popover
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    private func updateFileNavigation() {
        let navigation = model.fileNavigation
        diff.fileHeader.setFileNavigation(LeoDiffFileNavigationState(
            hasPrevious: navigation.previous != nil, hasNext: navigation.next != nil, hasFiles: !navigation.isEmpty,
            isFileListShown: isFileListShown, isAvailable: true))
    }

    private func wireReviewBar() {
        reviewBar.onNote = { [model] in model.setNote($0) }
        reviewBar.onSend = { [model] in Task { await model.sendReview() } }
        reviewBar.onCancelQueue = { [model] in model.cancelQueue() }
        reviewBar.onDismissStatus = { [model] in model.dismissSendNotice() }
        reviewBar.onDiscard = { [weak self, model] in
            Task { await model.discardReview { await self?.confirmDiscard($0) ?? false } }
        }
        // A published value arrives before the model stores it: the hop reads the stored state.
        barSubscription = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.updateReviewBar()
            self?.updateFileNavigation()
            self?.updateTurnBar()
        }
    }

    private func updateReviewBar() {
        guard isViewLoaded else { return }
        reviewBar.apply(model.reviewBar, note: model.draft.note, agent: model.session.agent, hasOpenBox: hasOpenBoxInShownFile)
    }

    /// Whether the file shown has a comment box open: only then does the box own ⌘↩ (a draft left in
    /// another file does not).
    private var hasOpenBoxInShownFile: Bool {
        guard let shownPath else { return false }
        return model.composers.contains { $0.path == shownPath }
    }

    /// "Discard N comments?" as a sheet; the comments stay until it is answered.
    private func confirmDiscard(_ prompt: String) async -> Bool {
        let alert = NSAlert()
        alert.messageText = prompt
        alert.informativeText = "This clears every comment, draft and the overall note. You can't undo this."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Discard").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard let window = view.window else { return alert.runModal() == .alertFirstButtonReturn }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0 == .alertFirstButtonReturn) }
        }
    }

    /// Waits for the load in flight and what the diff works out after it.
    func settle() async {
        await loadTask?.value
        await diff.settle()
    }

    func close() async {
        isClosed = true
        subscription = nil
        barSubscription = nil
        fileListSubscription = nil
        filePickerPopover?.close()
        loadTask?.cancel()
        await diff.close()
    }

    private func sync() {
        guard !isClosed else { return }
        if model.selectedPath == nil, let first = model.files.first?.path {
            model.selectedPath = first  // comes back here through the subscription
            return
        }
        let path = model.selectedPath
        let key = LoadKey(file: path.flatMap { path in model.files.first { $0.path == path } }, scope: model.effectiveScope, root: model.pathRoot)
        if path == shownPath {
            // Once a file shows, the diff follows its refreshes itself.
            guard let path, diff.content == nil, key != loaded else { return }
            load(path, key: key)
            return
        }
        shownPath = path
        updateVisibility()
        updateReviewBar()
        if let path { load(path, key: key) }
    }

    private func load(_ path: String, key: LoadKey) {
        loaded = key
        loadTask = Task { [weak self, diff] in
            guard self?.isClosed == false else { return }
            await diff.load(path: path)
        }
    }

    private func updateVisibility() {
        guard isViewLoaded else { return }
        diff.view.isHidden = shownPath == nil
        summary.view.isHidden = shownPath != nil
    }
}
