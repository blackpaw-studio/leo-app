import AppKit

/// A collapsed run of unchanged lines, as one row across both sides (05a):
/// a chevron and "Show N unchanged lines" over the two placeholder rows.
/// Clicking it, or pressing it in VoiceOver, expands the run on both sides.
final class LeoDiffRegionRowView: NSView {
    static let leadingPadding: CGFloat = 14
    static let spacing: CGFloat = 8
    static let symbolSize: CGFloat = 11

    let regionID: Int
    var onExpand: () -> Void = {}
    /// Where a scroll over the row goes (it sits over both sides).
    weak var scrollTarget: NSScrollView?

    init(regionID: Int, label: String) {
        self.regionID = regionID
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)

        let configuration = NSImage.SymbolConfiguration(pointSize: Self.symbolSize, weight: .medium)
        let chevron = NSImageView(image: NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) ?? NSImage())
        chevron.contentTintColor = .secondaryLabelColor
        let text = NSTextField(labelWithString: label)
        text.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        text.textColor = .secondaryLabelColor
        for view in [chevron, text] as [NSView] {
            view.setAccessibilityElement(false)
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            chevron.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.leadingPadding),
            chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: Self.spacing),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        // The hunk header's quiet band (05a): light needs far less ink than dark to read as one.
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSColor.labelColor.withAlphaComponent(isDark ? 0.07 : 0.03).setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 0.5).fill()
        NSRect(x: 0, y: bounds.height - 0.5, width: bounds.width, height: 0.5).fill()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onExpand()
    }

    override func scrollWheel(with event: NSEvent) {
        if let scrollTarget { scrollTarget.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }

    override func accessibilityPerformPress() -> Bool {
        onExpand()
        return true
    }
}
