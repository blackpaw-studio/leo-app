import AppKit
import LeoKit

/// One row of the Search navigator's list: a file's header, or one of its matching lines.
enum LeoSearchNavigatorRow: Hashable {
    case file(path: String)
    case match(path: String, index: Int)

    var path: String {
        switch self {
        case .file(let path), .match(let path, _): path
        }
    }
}

/// What a file's header row says (mockup 04: name, dimmed folder, count).
struct LeoSearchFileHeader: Equatable {
    let name: String
    /// "" for a file at the workspace's top.
    let folder: String
    let count: Int
    /// The file was gone when a result of it was opened: struck through, skipped by Replace.
    let isDeleted: Bool

    init(name: String, folder: String, count: Int, isDeleted: Bool) {
        self.name = name
        self.folder = folder
        self.count = count
        self.isDeleted = isDeleted
    }

    init(_ file: LeoSearchFileResult, isDeleted: Bool) {
        let path = file.path as NSString
        self.init(
            name: path.lastPathComponent, folder: path.deletingLastPathComponent, count: file.matches.count,
            isDeleted: isDeleted)
    }
}

/// A file's header: disclosure chevron, icon, bold name, the folder dimmed (shortened in the
/// middle), and the match count trailing.
final class LeoSearchFileRowView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("LeoSearchFileRow")

    private let chevron = NSImageView()
    private let icon = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let folder = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        chevron.symbolConfiguration = .init(pointSize: 9, weight: .semibold)
        chevron.contentTintColor = .tertiaryLabelColor
        icon.image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 11, weight: .regular)
        icon.contentTintColor = .systemOrange
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        LeoSearchRowText.makeSingleLine(name)
        name.setContentCompressionResistancePriority(.init(2), for: .horizontal)
        folder.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        folder.textColor = .tertiaryLabelColor
        LeoSearchRowText.makeSingleLine(folder)
        folder.lineBreakMode = .byTruncatingMiddle
        folder.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        folder.setContentHuggingPriority(.init(1), for: .horizontal)
        count.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        count.textColor = .secondaryLabelColor
        for view in [chevron, icon, count] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        }
        let stack = NSStackView(views: [chevron, icon, name, folder, count])
        stack.orientation = .horizontal
        stack.spacing = 5
        stack.setCustomSpacing(10, after: folder)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            chevron.widthAnchor.constraint(equalToConstant: 10),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ header: LeoSearchFileHeader, isCollapsed: Bool) {
        chevron.image = NSImage(systemSymbolName: isCollapsed ? "chevron.right" : "chevron.down", accessibilityDescription: nil)
        let attributes: [NSAttributedString.Key: Any] = header.isDeleted
            ? [.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: NSColor.secondaryLabelColor]
            : [.foregroundColor: NSColor.labelColor]
        name.attributedStringValue = LeoSearchRowText.truncatingTail(NSAttributedString(
            string: LeoSFTPServerText.sanitized(header.name),
            attributes: attributes.merging([.font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)]) { $1 }))
        folder.stringValue = LeoSFTPServerText.sanitized(header.folder)
        count.stringValue = header.count.formatted()
        let state = isCollapsed ? "collapsed" : "expanded"
        setAccessibilityLabel("\(header.name), \(header.folder), \(header.count) results, \(state)\(header.isDeleted ? ", deleted" : "")")
    }
}

/// A matching line: its number, then the line around the match with the match struck and its
/// replacement after it while Replace has text.
final class LeoSearchMatchRowView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("LeoSearchMatchRow")
    static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)

    private let number = NSTextField(labelWithString: "")
    private let text = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        identifier = Self.identifier
        number.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        number.textColor = .tertiaryLabelColor
        number.alignment = .right
        LeoSearchRowText.makeSingleLine(text)
        text.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        for view in [number, text] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            number.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            number.widthAnchor.constraint(equalToConstant: 30),
            number.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.leadingAnchor.constraint(equalTo: number.trailingAnchor, constant: 8),
            text.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ match: LeoSearchMatch, replacements: [String]?) {
        shown = (match, replacements)
        render()
    }

    /// The text cuts its lead to the row's width: render again when that changes.
    override func layout() {
        super.layout()
        if columns != shownColumns { render() }
    }

    private var shown: (match: LeoSearchMatch, replacements: [String]?)?
    private var shownColumns: Int?
    /// The characters the text can show: the row less the line number and margins.
    private var columns: Int { LeoSearchResultText.columns(fitting: bounds.width - Self.textInset) }
    private static let textInset: CGFloat = 22 + 30 + 8 + 6

    private func render() {
        guard let shown else { return }
        shownColumns = columns
        number.stringValue = "\(shown.match.line)"
        text.attributedStringValue = LeoSearchRowText.truncatingTail(
            LeoSearchResultText.attributed(shown.match, replacements: shown.replacements, columns: shownColumns))
        setAccessibilityLabel("Line \(shown.match.line): \(text.stringValue)")
    }
}

/// One-line row text: never wraps, cut at the tail.
enum LeoSearchRowText {
    static func makeSingleLine(_ field: NSTextField) {
        field.lineBreakMode = .byTruncatingTail
        field.maximumNumberOfLines = 1
        field.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.truncatesLastVisibleLine = true
    }

    /// An attributed string's own paragraph style wins over its field's line break mode.
    static func truncatingTail(_ text: NSAttributedString) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let copy = NSMutableAttributedString(attributedString: text)
        copy.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: copy.length))
        return copy
    }
}
