import AppKit
import Combine
import LeoKit

/// The pinned Changes tab's content: the row pane's strip on top, then whatever view the row's
/// `makeChangesContent` gives (the side-by-side diff of the navigator's file).
final class LeoChangesPaneViewController: NSViewController {
    let model: LeoChangesModel
    let content: NSViewController
    private let headerTopInset: LeoToolbarInset?
    private var topSpacer: NSView?
    private var insetSubscription: AnyCancellable?
    private let offlineBanner = LeoChangesOfflineBannerView()
    private var bannerSubscription: AnyCancellable?

    /// Binds right away: a collapsed split item's view isn't loaded until it is shown.
    init(model: LeoChangesModel, content: NSViewController, headerTopInset: LeoToolbarInset? = nil) {
        self.model = model
        self.content = content
        self.headerTopInset = headerTopInset
        super.init(nibName: nil, bundle: nil)
        addChild(content)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = LeoChangesPaneRootView()
        root.orientation = .vertical
        root.spacing = 0
        root.alignment = .width
        root.setAccessibilityLabel("Changes")
        offlineBanner.onRetry = { [model] in Task { await model.refresh(.manual) } }
        root.addArrangedSubview(offlineBanner)
        offlineBanner.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        offlineBanner.show(model.offlineBanner)
        // A published value arrives before the model stores it: the hop reads the stored state.
        bannerSubscription = model.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.offlineBanner.show(self?.model.offlineBanner) }
        let body = content.view
        body.setContentHuggingPriority(.defaultLow, for: .vertical)
        body.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        root.addArrangedSubview(body)
        body.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        if let headerTopInset {
            // Clears the window controls when the titlebar is hidden, as the editor's header does.
            let spacer = NSView()
            spacer.setAccessibilityElement(false)
            root.insertArrangedSubview(spacer, at: 0)
            spacer.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
            let height = spacer.heightAnchor.constraint(equalToConstant: headerTopInset.headerTop)
            height.isActive = true
            insetSubscription = headerTopInset.$height.sink { [weak height] toolbarHeight in
                height?.constant = LeoToolbarInset.headerTop(forHeight: toolbarHeight)
            }
            topSpacer = spacer
        }
        view = root
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: LeoEditorPaneViewController.minimumWidth).isActive = true
    }

    /// The offline strip's words while it shows (08b); nil while the machine is reachable.
    var offlineBannerText: String? {
        _ = view
        return offlineBanner.isHidden ? nil : offlineBanner.text
    }

    /// Retry Now, pressed.
    func retryOffline() { offlineBanner.retryButton.performClick(nil) }

    /// Puts the row pane's tab strip at the top of the pane.
    func install(tabBar: NSView) {
        guard let stack = view as? NSStackView, tabBar.superview !== stack else { return }
        tabBar.removeFromSuperview()
        stack.insertArrangedSubview(tabBar, at: topSpacer == nil ? 0 : 1)
        tabBar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
    }
}

private final class LeoChangesPaneRootView: NSStackView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = NSColor.textBackgroundColor.cgColor }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
    }
}

/// What the Changes tab shows with no file to diff (no changes, or a pane made on its own): the
/// file selected in the navigator, or the count of changed files. Plain on purpose.
final class LeoChangesPlaceholderViewController: NSViewController {
    private let model: LeoChangesModel
    private let label = NSTextField(wrappingLabelWithString: "")
    private var subscription: AnyCancellable?

    init(model: LeoChangesModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        subscription = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.refresh() }
    }

    required init?(coder: NSCoder) { nil }

    /// The text shown now.
    var text: String {
        if let path = model.selectedPath, let file = model.files.first(where: { $0.path == path }) {
            return "\(path)\n\(file.diff.hunks.count) \(file.diff.hunks.count == 1 ? "hunk" : "hunks")"
        }
        let count = model.files.count
        return count == 0 ? "No changes" : "\(count) \(count == 1 ? "file" : "files") changed. Select one in the navigator."
    }

    override func loadView() {
        label.font = .systemFont(ofSize: NSFont.systemFontSize)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -24),
        ])
        view = root
        refresh()
    }

    private func refresh() {
        guard isViewLoaded else { return }
        label.stringValue = text
    }
}
