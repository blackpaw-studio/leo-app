import AppKit
import LeoKit

/// The row under the tab strip: the file's breadcrumb, then the symbols around the caret. The
/// last segment opens the outline popover (engine spec, "Jump bar").
final class LeoJumpBarView: NSView {
    static let height: CGFloat = 22

    /// The outline button was pressed; anchored on `sender` unless the find bar is showing.
    var onOpenOutline: (NSView) -> Void = { _ in }
    private let stack = NSStackView()
    private(set) var segmentTexts: [String] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        addSubview(separator)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: separator.topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
        setAccessibilityElement(false)
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    /// Shows `segments`; nil (a preview) hides the bar. `hasOutline` says the file has symbols
    /// to list, so the last segment, or a "Symbols" button when none surround the caret, opens them.
    func update(_ segments: [LeoJumpBar.Segment]?, hasOutline: Bool) {
        guard let segments else {
            isHidden = true
            segmentTexts = []
            return
        }
        isHidden = false
        let texts = segments.map(\.text) + (hasOutline && !segments.contains { $0.kind == .symbol } ? ["Symbols"] : [])
        guard texts != segmentTexts else { return }
        segmentTexts = texts
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let symbolStart = segments.firstIndex { $0.kind == .symbol }
        for (index, segment) in segments.enumerated() {
            if index > 0 { stack.addArrangedSubview(Self.chevron()) }
            let isLastSymbol = hasOutline && segment.kind == .symbol && index == segments.count - 1
            stack.addArrangedSubview(isLastSymbol ? outlineButton(segment.text) : Self.label(segment))
        }
        if hasOutline, symbolStart == nil {
            stack.addArrangedSubview(Self.chevron())
            stack.addArrangedSubview(outlineButton("Symbols"))
        }
        // The breadcrumb gives way before the symbols do.
        stack.arrangedSubviews.forEach { $0.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        setAccessibilityLabel("Jump bar: " + texts.joined(separator: ", "))
    }

    private func outlineButton(_ title: String) -> NSButton {
        let button = NSButton(title: title, target: self, action: #selector(openOutline(_:)))
        button.isBordered = false
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        button.contentTintColor = .labelColor
        button.toolTip = "Show the file's symbols"
        button.setAccessibilityLabel("Outline: \(title)")
        return button
    }

    @objc private func openOutline(_ sender: NSButton) {
        onOpenOutline(sender)
    }

    private static func label(_ segment: LeoJumpBar.Segment) -> NSTextField {
        let label = NSTextField(labelWithString: segment.text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: segment.kind == .file ? .medium : .regular)
        label.textColor = segment.kind == .file ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        return label
    }

    private static func chevron() -> NSImageView {
        let view = NSImageView(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) ?? NSImage())
        view.symbolConfiguration = .init(pointSize: 8, weight: .semibold)
        view.contentTintColor = .tertiaryLabelColor
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }
}
