import AppKit
import LeoKit

/// The resolve view's text around its panes (06c): the header ("Resolve
/// <file> · …"), the changed-again row, the three pane headings, and the
/// footer's hint. The view controller owns the buttons and places them.
@MainActor
final class LeoMergeChrome {
    struct State: Equatable {
        var fileName: String
        /// "N changes merged automatically · M conflicts left"; nil while merging.
        var summary: String?
        var conflictPosition: (number: Int, total: Int)?
        /// "<agent> changed the file again"; nil while the merge is current.
        var changedAgain: String?
        /// What went wrong with the last Save Merge.
        var note: String?

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.fileName == rhs.fileName && lhs.summary == rhs.summary && lhs.changedAgain == rhs.changedAgain && lhs.note == rhs.note
                && lhs.conflictPosition?.number == rhs.conflictPosition?.number && lhs.conflictPosition?.total == rhs.conflictPosition?.total
        }
    }

    static let rowHeight: CGFloat = 30
    static let headingHeight: CGFloat = 26
    /// In a narrow tab the chrome gives way before it pushes the tab wider:
    /// all of it below the tab's own hold on its width (`defaultLow`), so it
    /// never wins against the split. Details go first, then names, then counts.
    static let givesWayFirst = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultLow.rawValue - 3)
    static let givesWaySecond = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultLow.rawValue - 2)
    static let givesWayLast = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultLow.rawValue - 1)

    let header = LeoMergeBand(tint: .systemOrange)
    let headerLabel = NSTextField(labelWithString: "")
    let changedAgainRow = LeoMergeBand(tint: .systemYellow)
    let changedAgainLabel = NSTextField(labelWithString: "")
    let agentHeading = LeoMergeHeading(symbol: "sparkle", title: "Agent\u{2019}s version")
    let yoursHeading = LeoMergeHeading(symbol: "person", title: "Your version")
    let resultHeading = LeoMergeHeading(symbol: "arrow.triangle.merge", title: "Result")
    let conflictLabel = NSTextField(labelWithString: "")
    let previousButton = LeoMergeChrome.navigationButton("chevron.up", label: "Previous Conflict")
    let nextButton = LeoMergeChrome.navigationButton("chevron.down", label: "Next Conflict")
    let hintLabel = NSTextField(labelWithString: LeoMergeViewController.hint)
    private var state: State?

    init() {
        // One line, cut at the end: a narrow tab never wraps it out of its band.
        headerLabel.maximumNumberOfLines = 1
        headerLabel.cell?.wraps = false
        headerLabel.lineBreakMode = .byTruncatingTail
        headerLabel.setContentCompressionResistancePriority(Self.givesWayFirst, for: .horizontal)
        changedAgainLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        changedAgainLabel.setContentCompressionResistancePriority(Self.givesWayFirst, for: .horizontal)
        conflictLabel.textColor = .secondaryLabelColor
        conflictLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        conflictLabel.lineBreakMode = .byTruncatingTail
        conflictLabel.setContentCompressionResistancePriority(Self.givesWayLast, for: .horizontal)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.setContentCompressionResistancePriority(Self.givesWayFirst, for: .horizontal)
        resultHeading.subtitle = "editable \u{00B7} what Merge saves"
        yoursHeading.subtitle = "unsaved edits"
        changedAgainRow.isHidden = true
    }

    func update(_ state: State) {
        guard state != self.state else { return }
        self.state = state
        let truncating = NSMutableParagraphStyle()
        truncating.lineBreakMode = .byTruncatingTail
        let header = NSMutableAttributedString(
            string: "Resolve \(LeoSFTPServerText.sanitized(state.fileName))",
            attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold), .foregroundColor: NSColor.labelColor,
                .paragraphStyle: truncating,
            ])
        if let summary = state.summary {
            header.append(NSAttributedString(
                string: " \u{00B7} \(summary)",
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: truncating,
                ]))
        }
        headerLabel.attributedStringValue = header
        changedAgainRow.isHidden = state.changedAgain == nil
        changedAgainLabel.stringValue = state.changedAgain ?? ""
        let position = state.conflictPosition
        conflictLabel.stringValue = position.map { "Conflict \($0.number) of \($0.total)" } ?? (state.summary == nil ? "" : "No conflicts")
        previousButton.isEnabled = (position?.total ?? 0) > 1
        nextButton.isEnabled = previousButton.isEnabled
        hintLabel.stringValue = state.note ?? LeoMergeViewController.hint
        hintLabel.textColor = state.note == nil ? .secondaryLabelColor : .systemRed
    }

    private static func navigationButton(_ symbol: String, label: String) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage(), target: nil, action: nil)
        button.bezelStyle = .accessoryBarAction
        button.setAccessibilityLabel(label)
        button.toolTip = label
        return button
    }
}

/// A pane's heading: an icon, the pane's name, and a quieter detail.
@MainActor
final class LeoMergeHeading: NSStackView {
    private let titleLabel: NSTextField
    private let subtitleLabel = NSTextField(labelWithString: "")

    var subtitle: String {
        get { subtitleLabel.stringValue }
        set { subtitleLabel.stringValue = newValue }
    }

    init(symbol: String, title: String) {
        titleLabel = NSTextField(labelWithString: title)
        super.init(frame: .zero)
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .secondaryLabelColor
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(LeoMergeChrome.givesWaySecond, for: .horizontal)
        subtitleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.setContentCompressionResistancePriority(LeoMergeChrome.givesWayFirst, for: .horizontal)
        // Icon, name and detail sit together at the leading edge; the spacer takes the rest.
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        for view in [icon, titleLabel, subtitleLabel, spacer] { addArrangedSubview(view) }
        orientation = .horizontal
        distribution = .fill
        alignment = .centerY
        spacing = 6
        edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 8)
        setHuggingPriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { nil }

    /// Views after the detail, at the trailing end (the Result's conflict navigation).
    func addTrailing(_ views: [NSView]) {
        views.forEach(addArrangedSubview)
    }
}

/// A row tinted with a colour (the header's amber, the changed-again yellow).
final class LeoMergeBand: NSView {
    let tint: NSColor
    private(set) var flashCount = 0

    private let flashView = LeoBannerFlashView()

    /// A blocked ⌘S (the merge is what blocks it): the banner's own pulse.
    func flash() {
        flashCount += 1
        flashView.pulse()
    }

    init(tint: NSColor) {
        self.tint = tint
        super.init(frame: .zero)
        flashView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(flashView)
        NSLayoutConstraint.activate([
            flashView.leadingAnchor.constraint(equalTo: leadingAnchor),
            flashView.trailingAnchor.constraint(equalTo: trailingAnchor),
            flashView.topAnchor.constraint(equalTo: topAnchor),
            flashView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        tint.withAlphaComponent(0.16).setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
