import AppKit

/// "Reloaded · <agent> changed N lines" with Show Change and Undo Reload
/// (06a): a capsule over the top-trailing corner of the text while the
/// reload's notice is up.
final class LeoReloadNoticeView: NSView {
    static let height: CGFloat = 30
    /// Inset from the text area's top and trailing edges.
    static let inset: CGFloat = 8
    /// How hard the notice keeps inside the text area: never enough to
    /// widen a pane (split holding priorities are 250-260).
    static let fitPriority = NSLayoutConstraint.Priority(240)

    var onShowChange: (() -> Void)?
    var onUndoReload: (() -> Void)?

    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    let showChangeButton = NSButton(title: "Show Change", target: nil, action: nil)
    let undoButton = NSButton(title: "Undo Reload", target: nil, action: nil)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Self.height / 2
        layer?.borderWidth = 1
        icon.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
        icon.contentTintColor = .controlAccentColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(Self.fitPriority.rawValue - 40), for: .horizontal)
        for (button, action) in [(showChangeButton, #selector(showChange)), (undoButton, #selector(undoReload))] {
            button.target = self
            button.action = action
            button.bezelStyle = .push
            button.controlSize = .small
            button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        }
        let stack = NSStackView(views: [icon, label, showChangeButton, undoButton])
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 6)
        stack.setCustomSpacing(12, after: label)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Reload notice")
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    /// The text shown after "Reloaded ·"; empty while hidden.
    private(set) var summary = ""

    func update(_ notice: LeoReloadPresenter.Notice?) {
        guard let notice else {
            isHidden = true
            summary = ""
            return
        }
        summary = notice.text
        let size = NSFont.systemFontSize
        let text = NSMutableAttributedString(string: "Reloaded", attributes: [.font: NSFont.boldSystemFont(ofSize: size)])
        text.append(NSAttributedString(string: " · \(notice.text)", attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: NSColor.secondaryLabelColor]))
        label.attributedStringValue = text
        showChangeButton.isHidden = !notice.canShowChange
        undoButton.isHidden = !notice.canUndo
        setAccessibilityValue("Reloaded, \(notice.text)")
        isHidden = false
    }

    @objc private func showChange() { onShowChange?() }
    @objc private func undoReload() { onUndoReload?() }
}
