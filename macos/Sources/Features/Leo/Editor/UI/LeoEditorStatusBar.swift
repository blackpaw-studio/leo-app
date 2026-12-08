import AppKit
import LeoKit

/// The strip at the bottom of an editor pane: branch and machine on the left, then the caret,
/// indentation, encoding, line endings and language (engine spec, "Status bar"). Text
/// documents only; a preview hides it.
final class LeoEditorStatusBar: NSView {
    static let height: CGFloat = 22

    private let stack = NSStackView()
    private(set) var segmentTexts: [String] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.orientation = .horizontal
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(separator)
        addSubview(stack)
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: separator.bottomAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Editor status")
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    /// Shows `status`; nil hides the bar.
    func update(_ status: LeoEditorStatus?) {
        guard let status else {
            isHidden = true
            segmentTexts = []
            return
        }
        isHidden = false
        let texts = status.segments
        guard texts != segmentTexts else { return }
        segmentTexts = texts
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        // Where the file is on the left; what the caret is in on the right.
        let leftCount = (status.branch == nil ? 0 : 1) + 1 + (status.warning == nil ? 0 : 1)
        for (index, text) in texts.enumerated() {
            if index == leftCount { stack.addArrangedSubview(Self.spacer()) }
            stack.addArrangedSubview(text == status.warning?.text ? Self.warningItem(text) : Self.label(text, isPosition: text.hasPrefix("Ln ")))
        }
        setAccessibilityValue(texts.joined(separator: ", "))
    }

    private static func label(_ text: String, isPosition: Bool) -> NSTextField {
        let label = NSTextField(labelWithString: LeoSFTPServerText.sanitized(text))
        label.font = isPosition
            ? .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            : .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    /// A warning: its icon and text in amber, as in the mockup.
    private static func warningItem(_ text: String) -> NSView {
        let icon = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize: NSFont.smallSystemFontSize, weight: .regular)
        icon.contentTintColor = .systemOrange
        let label = label(text, isPosition: false)
        label.textColor = .systemOrange
        let item = NSStackView(views: [icon, label])
        item.orientation = .horizontal
        item.spacing = 4
        item.setAccessibilityLabel(text)
        return item
    }

    private static func spacer() -> NSView {
        let view = NSView()
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        view.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        return view
    }
}
