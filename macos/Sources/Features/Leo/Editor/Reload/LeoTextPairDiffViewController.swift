import AppKit
import Combine
import LeoKit

/// A read-only inline diff of two texts inside the tab, with Close (plan
/// decision 9): Show Change (a reload's before → after) and Show Agent's
/// Version (the agent's text → yours). A thin adapter over `LeoHunkBuilder`,
/// `LeoInlineDiffDocument` and `LeoInlineDiffViewController`.
@MainActor
final class LeoTextPairDiffViewController: NSViewController {
    struct Content: Equatable {
        let title: String
        let oldText: String
        let newText: String
        let language: LeoEditorLanguage
        let fileExtension: String?
        /// Already known to be past the diff cap: shown as too large
        /// without diffing the texts again.
        var isTooLarge = false
    }

    enum State: Equatable {
        /// The diff is being worked out, off the main actor.
        case loading
        /// Past the diff cap: no inline diff.
        case tooLarge
        case shown
    }

    /// Works out old → new's hunks off the main actor: nil past the cap.
    typealias HunkBuilder = @Sendable (String, String) async -> [LeoHunk]?

    static let headerHeight: CGFloat = 30
    static let loadingText = "Loading change\u{2026}"
    static let tooLargeText = "This change is too large to show."

    /// `LeoHunkBuilder`'s hunks for old → new; nil past its cap or when cancelled.
    nonisolated static func defaultHunks(_ old: String, _ new: String) -> [LeoHunk]? {
        if case .hunks(let hunks)? = try? LeoHunkBuilder.hunks(old: old, new: new) { hunks } else { nil }
    }

    /// `defaultHunks` on a detached task, cancelled with the caller (the
    /// view going away stops a long diff).
    static let detachedHunks: HunkBuilder = { old, new in
        let task = Task.detached(priority: .userInitiated) { defaultHunks(old, new) }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    let content: Content
    var onClose: (() -> Void)?
    let closeButton = NSButton(title: "Close", target: nil, action: nil)
    private(set) lazy var inline = LeoInlineDiffViewController(
        host: LeoInlineDiffViewController.Host(expandRegion: { [weak self] in self?.expand($0) }, makeOrigins: { _ in nil }),
        headerHeight: Self.headerHeight
    )
    private(set) var state: State
    private let titleLabel = NSTextField(labelWithString: "")
    /// Loading, or too large.
    private let messageLabel = NSTextField(labelWithString: "")
    private let buildHunks: HunkBuilder
    /// The hunks and the versions, parsed for their colours, once loaded.
    private var loaded: (hunks: [LeoHunk], old: LeoEditorBuffer, new: LeoEditorBuffer)?
    /// Cancels the diff when the view goes away first.
    private var loading: AnyCancellable?
    private var expanded: Set<Int> = []
    private var shownSize: NSSize?

    var titleText: String { titleLabel.stringValue }
    var messageText: String { messageLabel.stringValue }

    init(content: Content, buildHunks: @escaping HunkBuilder = detachedHunks) {
        self.content = content
        self.buildHunks = buildHunks
        state = content.isTooLarge ? .tooLarge : .loading
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        let root = LeoOpaqueView()
        root.setAccessibilityLabel(content.title)
        titleLabel.stringValue = LeoSFTPServerText.sanitized(content.title)
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        closeButton.target = self
        closeButton.action = #selector(close)
        closeButton.bezelStyle = .push
        closeButton.controlSize = .small
        closeButton.keyEquivalent = "\u{1b}"
        let header = NSStackView(views: [titleLabel, closeButton])
        header.orientation = .horizontal
        header.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 8)
        let separator = NSBox()
        separator.boxType = .separator
        messageLabel.textColor = .secondaryLabelColor
        addChild(inline)
        let body = inline.view
        for view in [header, separator, body, messageLabel] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor),
            header.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            separator.topAnchor.constraint(equalTo: header.bottomAnchor),
            separator.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.topAnchor.constraint(equalTo: separator.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            messageLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            messageLabel.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 24),
        ])
        view = root
        render()
        if state == .loading { load() }
    }

    /// The inline diff is drawn for the size it has (as the diff view does).
    override func viewDidLayout() {
        super.viewDidLayout()
        guard loaded != nil, view.bounds.size != shownSize else { return }
        shownSize = view.bounds.size
        showDiff()
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }

    @objc private func close() {
        onClose?()
    }

    // MARK: - Loading

    private func load() {
        let content = content
        let build = buildHunks
        let task = Task { [weak self] in
            let hunks = await build(content.oldText, content.newText)
            guard !Task.isCancelled else { return }
            self?.finish(hunks)
        }
        loading = AnyCancellable { task.cancel() }
    }

    private func finish(_ hunks: [LeoHunk]?) {
        loading = nil
        if let hunks {
            let buffers = [content.oldText, content.newText].map { text in
                let buffer = LeoEditorBuffer(text: text, language: content.language, fileExtension: content.fileExtension)
                buffer.highlighting.reload(language: content.language, fileExtension: content.fileExtension)
                return buffer
            }
            loaded = (hunks, buffers[0], buffers[1])
        }
        state = hunks == nil ? .tooLarge : .shown
        render()
        shownSize = nil
        view.needsLayout = true
    }

    private func render() {
        messageLabel.stringValue = state == .loading ? Self.loadingText : Self.tooLargeText
        messageLabel.isHidden = state == .shown
        inline.view.isHidden = state != .shown
    }

    // MARK: - Diff

    private func expand(_ region: Int) {
        guard expanded.insert(region).inserted else { return }
        showDiff()
    }

    private func showDiff() {
        guard let loaded else { return }
        let font = loaded.new.theme.font
        let options = LeoSideBySideLayout.Options(
            lineHeight: ceil(font.ascender - font.descender + font.leading), headerHeight: Self.headerHeight, expanded: expanded
        )
        inline.show(LeoInlineDiffViewController.Input(
            path: content.title, hunks: loaded.hunks, oldText: content.oldText, newText: content.newText, options: options,
            oldBuffer: loaded.old, newBuffer: loaded.new
        ))
    }
}

/// A view that fills itself with the text background (the pair view covers
/// the editor's text, and the merge view covers the tab).
final class LeoOpaqueView: NSView {
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        // An unclipped view can get a dirty rect past its bounds: filled
        // whole, it paints over the views around it (the tab's header).
        dirtyRect.intersection(bounds).fill()
    }
}
