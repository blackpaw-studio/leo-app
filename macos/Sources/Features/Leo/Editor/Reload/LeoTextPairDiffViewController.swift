import AppKit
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
    }

    static let headerHeight: CGFloat = 30

    let content: Content
    var onClose: (() -> Void)?
    let closeButton = NSButton(title: "Close", target: nil, action: nil)
    private(set) lazy var inline = LeoInlineDiffViewController(
        host: LeoInlineDiffViewController.Host(expandRegion: { [weak self] in self?.expand($0) }, makeOrigins: { _ in nil }),
        headerHeight: Self.headerHeight
    )
    private let titleLabel = NSTextField(labelWithString: "")
    private let tooLargeLabel = NSTextField(labelWithString: "This change is too large to show.")
    /// The versions, parsed for their colours.
    private let oldBuffer: LeoEditorBuffer
    private let newBuffer: LeoEditorBuffer
    /// Nil past the diff cap.
    private let hunks: [LeoHunk]?
    private var expanded: Set<Int> = []
    private var shownSize: NSSize?

    var titleText: String { titleLabel.stringValue }

    init(content: Content) {
        self.content = content
        oldBuffer = LeoEditorBuffer(text: content.oldText, language: content.language, fileExtension: content.fileExtension)
        newBuffer = LeoEditorBuffer(text: content.newText, language: content.language, fileExtension: content.fileExtension)
        hunks = if case .hunks(let hunks)? = try? LeoHunkBuilder.hunks(old: content.oldText, new: content.newText) { hunks } else { nil }
        super.init(nibName: nil, bundle: nil)
        for buffer in [oldBuffer, newBuffer] { buffer.highlighting.reload(language: content.language, fileExtension: content.fileExtension) }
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
        tooLargeLabel.textColor = .secondaryLabelColor
        tooLargeLabel.isHidden = hunks != nil
        addChild(inline)
        let body = hunks == nil ? tooLargeLabel : inline.view
        for view in [header, separator, body] {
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
        ])
        if hunks == nil {
            NSLayoutConstraint.activate([
                body.centerXAnchor.constraint(equalTo: root.centerXAnchor),
                body.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 24),
            ])
        } else {
            NSLayoutConstraint.activate([
                body.topAnchor.constraint(equalTo: separator.bottomAnchor),
                body.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                body.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                body.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            ])
        }
        view = root
    }

    /// The inline diff is drawn for the size it has (as the diff view does).
    override func viewDidLayout() {
        super.viewDidLayout()
        guard view.bounds.size != shownSize else { return }
        shownSize = view.bounds.size
        showDiff()
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }

    @objc private func close() {
        onClose?()
    }

    private func expand(_ region: Int) {
        guard expanded.insert(region).inserted else { return }
        showDiff()
    }

    private func showDiff() {
        guard let hunks else { return }
        let font = newBuffer.theme.font
        let options = LeoSideBySideLayout.Options(
            lineHeight: ceil(font.ascender - font.descender + font.leading), headerHeight: Self.headerHeight, expanded: expanded
        )
        inline.show(LeoInlineDiffViewController.Input(
            path: content.title, hunks: hunks, oldText: content.oldText, newText: content.newText, options: options,
            oldBuffer: oldBuffer, newBuffer: newBuffer
        ))
    }
}

/// A view that fills itself with the text background (the pair view covers
/// the editor's text).
private final class LeoOpaqueView: NSView {
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        dirtyRect.fill()
    }
}
