import AppKit

/// One Quick Open result (03a): file icon, the name with the matched characters bold and
/// underlined, the folder dimmed under it, and a "Modified" tag. The selected row is the
/// accent colour, its text white, as in the mockup.
final class LeoQuickOpenRowView: NSTableCellView {
    static let height: CGFloat = 44
    static let modifiedText = "Modified"

    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let folderLabel = NSTextField(labelWithString: "")
    private let modifiedTag = NSTextField(labelWithString: LeoQuickOpenRowView.modifiedText)
    private var row: LeoQuickOpenController.Row?

    override init(frame: NSRect) {
        super.init(frame: frame)
        icon.image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        icon.imageScaling = .scaleProportionallyUpOrDown
        nameLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.lineBreakMode = .byTruncatingHead
        folderLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        modifiedTag.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        modifiedTag.alignment = .center
        modifiedTag.wantsLayer = true
        modifiedTag.layer?.cornerRadius = 5
        modifiedTag.setContentHuggingPriority(.required, for: .horizontal)
        modifiedTag.setContentCompressionResistancePriority(.required, for: .horizontal)

        let text = NSStackView(views: [nameLabel, folderLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        let stack = NSStackView(views: [icon, text, modifiedTag])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColors() }
    }

    func show(_ row: LeoQuickOpenController.Row) {
        self.row = row
        modifiedTag.isHidden = !row.isModified
        folderLabel.stringValue = row.folder
        folderLabel.isHidden = row.folder.isEmpty
        applyColors()
        setAccessibilityLabel([row.name, row.folder.isEmpty ? nil : "in \(row.folder)", row.isModified ? "modified" : nil]
            .compactMap { $0 }.joined(separator: ", "))
    }

    private var isEmphasized: Bool { backgroundStyle == .emphasized }

    private func applyColors() {
        guard let row else { return }
        let primary: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .labelColor
        let secondary: NSColor = isEmphasized ? primary.withAlphaComponent(0.75) : .secondaryLabelColor
        nameLabel.attributedStringValue = Self.name(row, color: primary)
        folderLabel.textColor = secondary
        icon.contentTintColor = secondary
        let accent: NSColor = isEmphasized ? .alternateSelectedControlTextColor : .systemOrange
        modifiedTag.textColor = accent
        modifiedTag.layer?.backgroundColor = accent.withAlphaComponent(isEmphasized ? 0.22 : 0.16).cgColor
    }

    /// The name with the query's matches bold and underlined (`indices` are UTF-16 offsets).
    static func name(_ row: LeoQuickOpenController.Row, color: NSColor) -> NSAttributedString {
        let size = NSFont.systemFontSize + 1
        let result = NSMutableAttributedString(
            string: row.name, attributes: [.font: NSFont.systemFont(ofSize: size), .foregroundColor: color])
        let length = (row.name as NSString).length
        for index in row.nameIndices where index < length {
            result.addAttributes(
                [.font: NSFont.systemFont(ofSize: size, weight: .bold), .underlineStyle: NSUnderlineStyle.single.rawValue],
                range: NSRange(location: index, length: 1))
        }
        return result
    }
}

/// The selection as a rounded accent bar inset from the list's edges.
final class LeoQuickOpenTableRowView: NSTableRowView {
    /// The field has focus, not the list, yet the selection is the accent colour (03a).
    override var isEmphasized: Bool {
        get { true }
        set {}
    }

    override func drawSelection(in dirtyRect: NSRect) {
        guard selectionHighlightStyle != .none else { return }
        NSColor.selectedContentBackgroundColor.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 6, dy: 1), xRadius: 8, yRadius: 8).fill()
    }
}
