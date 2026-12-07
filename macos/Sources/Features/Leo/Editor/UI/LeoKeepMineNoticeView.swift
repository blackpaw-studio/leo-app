import AppKit

/// "Kept your version" with Show Agent's Version: a capsule over the text's
/// top-trailing corner after Keep Mine saved yours over the agent's. It
/// stays until the next edit (or reload), and steps aside while the
/// agent's version is open.
final class LeoKeepMineNoticeView: NSView {
    var onShowAgentsVersion: (() -> Void)?
    let showButton = NSButton(title: "Show Agent\u{2019}s Version", target: nil, action: nil)

    /// Keep Mine's notice is up for the document shown.
    var isOffered = false {
        didSet { sync() }
    }

    /// Hidden for the moment (the agent's version is showing over it).
    var isSuppressed = false {
        didSet { sync() }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = LeoReloadNoticeView.height / 2
        layer?.borderWidth = 1
        let icon = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .controlAccentColor
        let label = NSTextField(labelWithString: "Kept your version")
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(LeoReloadNoticeView.fitPriority.rawValue - 40), for: .horizontal)
        showButton.target = self
        showButton.action = #selector(showAgentsVersion)
        showButton.bezelStyle = .push
        showButton.controlSize = .small
        showButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        let stack = NSStackView(views: [icon, label, showButton])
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
            heightAnchor.constraint(equalToConstant: LeoReloadNoticeView.height),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Kept your version")
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    private func sync() {
        isHidden = !isOffered || isSuppressed
    }

    @objc private func showAgentsVersion() { onShowAgentsVersion?() }
}
