import AppKit

/// A small floating notice over the diff: "Reverted · Undo", or "This hunk no
/// longer applies. Open in Editor", with a close button.
final class LeoDiffNoticeView: NSView {
    private let label = NSTextField(labelWithString: "")
    let actionButton = NSButton(title: "", target: nil, action: nil)
    private let closeButton = NSButton()
    var onAction: () -> Void = {}
    var onClose: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        label.lineBreakMode = .byTruncatingTail
        actionButton.bezelStyle = .accessoryBarAction
        actionButton.controlSize = .small
        actionButton.contentTintColor = .controlAccentColor
        actionButton.target = self
        actionButton.action = #selector(act)
        closeButton.bezelStyle = .accessoryBarAction
        closeButton.controlSize = .small
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
        closeButton.setAccessibilityLabel("Dismiss")
        closeButton.target = self
        closeButton.action = #selector(close)
        let stack = NSStackView(views: [label, actionButton, closeButton])
        stack.spacing = 6
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { nil }

    var text: String { label.stringValue }

    func show(_ notice: LeoHunkReverter.Notice) {
        label.stringValue = notice == .reverted ? "Reverted ·" : notice.text
        actionButton.title = notice.actionTitle
        setAccessibilityLabel("\(notice.text) \(notice.actionTitle)")
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    override var wantsUpdateLayer: Bool { true }

    @objc private func act() { onAction() }
    @objc private func close() { onClose() }
}
