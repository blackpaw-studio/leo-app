import AppKit
import Combine
import LeoKit

/// Changes tab content that holds something to let go of (the diff's document)
/// when its row releases.
@MainActor
protocol LeoChangesTabContent: AnyObject {
    func close() async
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
    }

    let diff: LeoDiffViewController
    /// The file the diff was last asked to show; nil while the summary shows.
    private(set) var shownPath: String?
    private let model: LeoChangesModel
    private let summary: LeoChangesPlaceholderViewController
    private var loaded: LoadKey?
    private var loadTask: Task<Void, Never>?
    private var subscription: AnyCancellable?
    private var isClosed = false

    init(dependencies: LeoDiffViewDependencies) {
        model = dependencies.model
        diff = LeoDiffViewController(dependencies: dependencies)
        summary = LeoChangesPlaceholderViewController(model: dependencies.model)
        super.init(nibName: nil, bundle: nil)
        addChild(diff)
        addChild(summary)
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
                child.topAnchor.constraint(equalTo: root.topAnchor),
                child.bottomAnchor.constraint(equalTo: root.bottomAnchor),
                child.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                child.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            ])
        }
        view = root
        updateVisibility()
    }

    /// Waits for the load in flight and what the diff works out after it.
    func settle() async {
        await loadTask?.value
        await diff.settle()
    }

    func close() async {
        isClosed = true
        subscription = nil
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
        let key = LoadKey(file: path.flatMap { path in model.files.first { $0.path == path } }, scope: model.effectiveScope)
        if path == shownPath {
            // Once a file shows, the diff follows its refreshes itself.
            guard let path, diff.content == nil, key != loaded else { return }
            load(path, key: key)
            return
        }
        shownPath = path
        updateVisibility()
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
