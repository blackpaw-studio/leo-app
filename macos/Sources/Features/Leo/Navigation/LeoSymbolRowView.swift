import AppKit
import LeoKit

/// One symbol (03b): the kind's badge, the declaration with the query's matches bold and
/// underlined, the enclosing type under it, and the line on the right. Go to Symbol uses the
/// two-line layout; the jump bar's outline popover shares the view in one line.
final class LeoSymbolRowView: NSTableCellView {
    enum Layout { case twoLine, oneLine }

    static let twoLineHeight: CGFloat = 44
    static let oneLineHeight: CGFloat = 24
    static let badgeSize: CGFloat = 20

    private let layout: Layout
    private let badge = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(labelWithString: "")
    private let containerLabel = NSTextField(labelWithString: "")
    private let lineLabel = NSTextField(labelWithString: "")
    private var item: LeoSymbolFilter.Item?

    init(layout: Layout) {
        self.layout = layout
        super.init(frame: .zero)
        badge.alignment = .center
        badge.font = .systemFont(ofSize: 11, weight: .bold)
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 5
        badge.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        containerLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        containerLabel.lineBreakMode = .byTruncatingTail
        lineLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        lineLabel.setContentHuggingPriority(.required, for: .horizontal)
        lineLabel.setContentCompressionResistancePriority(.required, for: .horizontal)

        let text = NSStackView(views: layout == .twoLine ? [titleLabel, containerLabel] : [titleLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let stack = NSStackView(views: [badge, text, spacer, lineLabel])
        stack.alignment = .centerY
        stack.spacing = layout == .twoLine ? 10 : 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let inset: CGFloat = layout == .twoLine ? 12 : 8
        NSLayoutConstraint.activate([
            badge.widthAnchor.constraint(equalToConstant: Self.badgeSize),
            badge.heightAnchor.constraint(equalToConstant: Self.badgeSize),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    /// The text shown, for tests and accessibility.
    private(set) var shownTitle = ""
    private(set) var shownBadge = ""

    func show(_ item: LeoSymbolFilter.Item) {
        self.item = item
        let kind = LeoSymbolKind.from(captureKind: item.entry.kind)
        // Names come from files on a host: no control characters reach a label.
        shownTitle = LeoSFTPServerText.sanitized(item.title)
        badge.stringValue = kind.badge
        shownBadge = kind.badge
        containerLabel.stringValue = item.entry.container.map(LeoSFTPServerText.sanitized) ?? ""
        containerLabel.isHidden = item.entry.container == nil
        lineLabel.stringValue = layout == .twoLine ? "line \(item.entry.line + 1)" : String(item.entry.line + 1)
        applyColors()
        setAccessibilityLabel("\(item.entry.name), \(item.entry.kind), line \(item.entry.line + 1)")
    }

    private var isEmphasized: Bool { backgroundStyle == .emphasized }

    private func applyColors() {
        guard let item else { return }
        let primary: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .labelColor
        let secondary: NSColor = isEmphasized ? primary.withAlphaComponent(0.75) : .secondaryLabelColor
        titleLabel.attributedStringValue = Self.title(shownTitle, matching: item.nameIndices, color: primary)
        containerLabel.textColor = secondary
        lineLabel.textColor = isEmphasized ? primary.withAlphaComponent(0.8) : .tertiaryLabelColor
        let accent = Self.badgeColor(for: LeoSymbolKind.from(captureKind: item.entry.kind))
        badge.textColor = isEmphasized ? .white : accent
        badge.layer?.backgroundColor = (isEmphasized ? NSColor.white.withAlphaComponent(0.25) : accent.withAlphaComponent(0.18)).cgColor
    }

    /// `title` with the characters at `indices` (UTF-16 offsets) bold and underlined.
    static func title(_ title: String, matching indices: [Int], color: NSColor) -> NSAttributedString {
        let size = NSFont.systemFontSize + 1
        let result = NSMutableAttributedString(
            string: title, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
        let length = (title as NSString).length
        for index in indices where index < length {
            result.addAttributes(
                [.font: NSFont.systemFont(ofSize: size, weight: .bold), .underlineStyle: NSUnderlineStyle.single.rawValue],
                range: NSRange(location: index, length: 1))
        }
        return result
    }

    private static func badgeColor(for kind: LeoSymbolKind) -> NSColor {
        switch kind {
        case .classType, .structType, .enumType, .protocolType, .extensionType, .typeAlias, .module: .systemPurple
        case .method, .function: .systemBlue
        case .property: .systemGreen
        case .constant: .systemOrange
        case .other: .systemGray
        }
    }
}

/// A group's title in a symbol list ("Methods"), small and dim like the files section label.
final class LeoSymbolHeaderView: NSTableCellView {
    static let height: CGFloat = 26
    private let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        label.textColor = .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ title: String) {
        label.stringValue = title
        setAccessibilityLabel(title)
    }
}
