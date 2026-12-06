import AppKit
import LeoKit

/// A hunk's header across both sides of the diff: `@@` ranges, the enclosing
/// symbol, the origin chip, and the action slot (Comment until the hunk
/// actions step fills the rest). It sits in the header gap both sides open.
final class LeoDiffHunkHeaderView: NSView {
    private let rangesLabel = NSTextField(labelWithString: "")
    private let symbolLabel = NSTextField(labelWithString: "")
    private let chip = LeoDiffChipView()
    /// The hunk's actions, right-aligned.
    let actions = NSStackView()
    private let commentButton: NSButton
    let revertButton = NSButton()
    /// Scroll gestures over the header scroll the diff under it.
    weak var scrollTarget: NSScrollView?
    var onComment: () -> Void = {}
    var onRevert: () -> Void = {}

    init(hunk: LeoHunk) {
        commentButton = NSButton(title: "Comment", image: NSImage(systemSymbolName: "text.bubble", accessibilityDescription: nil) ?? NSImage(), target: nil, action: nil)
        super.init(frame: .zero)
        wantsLayer = true
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        rangesLabel.font = font
        rangesLabel.textColor = .secondaryLabelColor
        rangesLabel.stringValue = Self.ranges(of: hunk)
        symbolLabel.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        symbolLabel.stringValue = hunk.symbol.trimmingCharacters(in: .whitespaces)
        symbolLabel.lineBreakMode = .byTruncatingTail
        symbolLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chip.isHidden = true
        commentButton.bezelStyle = .accessoryBarAction
        commentButton.imagePosition = .imageLeading
        commentButton.controlSize = .small
        commentButton.target = self
        commentButton.action = #selector(comment)
        revertButton.title = "Revert"
        revertButton.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: nil)
        revertButton.bezelStyle = .accessoryBarAction
        revertButton.imagePosition = .imageLeading
        revertButton.controlSize = .small
        revertButton.target = self
        revertButton.action = #selector(revert)
        revertButton.isHidden = true
        actions.orientation = .horizontal
        actions.spacing = 6
        actions.addArrangedSubview(revertButton)
        actions.addArrangedSubview(commentButton)
        let leading = NSStackView(views: [rangesLabel, symbolLabel, chip])
        leading.spacing = 10
        leading.alignment = .centerY
        for view in [leading, actions] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            leading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            leading.centerYAnchor.constraint(equalTo: centerYAnchor),
            actions.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            actions.centerYAnchor.constraint(equalTo: centerYAnchor),
            leading.trailingAnchor.constraint(lessThanOrEqualTo: actions.leadingAnchor, constant: -12),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        updateAccessibilityLabel()
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// `@@ -3,9 +3,10 @@`, as git prints it.
    static func ranges(of hunk: LeoHunk) -> String {
        "@@ -\(hunk.oldStart),\(hunk.oldCount) +\(hunk.newStart),\(hunk.newCount) @@"
    }

    /// The enclosing symbol shown.
    var symbolText: String { symbolLabel.stringValue }

    /// The origin chip's text; nil while it isn't known.
    var originText: String? { chip.isHidden ? nil : chip.text }

    /// Names the declaration the hunk is in (from the grammar, over git's guess).
    func setSymbol(_ symbol: String) {
        guard symbolLabel.stringValue != symbol else { return }
        symbolLabel.stringValue = symbol
        updateAccessibilityLabel()
    }

    func setOrigin(_ chip: LeoDiffOrigins.Chip?) {
        self.chip.isHidden = chip == nil
        if let chip { self.chip.show(chip) }
        updateAccessibilityLabel()
    }

    private func updateAccessibilityLabel() {
        setAccessibilityLabel([rangesLabel.stringValue, symbolLabel.stringValue, originText ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// Shows, greys (with why) or hides Revert.
    func setRevert(_ availability: LeoHunkRevertAvailability) {
        switch availability {
        case .hidden:
            revertButton.isHidden = true
        case .disabled(let reason):
            revertButton.isHidden = false
            revertButton.isEnabled = false
            revertButton.toolTip = reason
            revertButton.setAccessibilityHelp(reason)
        case .enabled:
            revertButton.isHidden = false
            revertButton.isEnabled = true
            revertButton.toolTip = "Revert this hunk in the working file"
            revertButton.setAccessibilityHelp(nil)
        }
    }

    @objc private func comment() { onComment() }
    @objc private func revert() { onRevert() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.blended(withFraction: 0.5, of: .quaternaryLabelColor)?.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
    }

    override func scrollWheel(with event: NSEvent) {
        if let scrollTarget { scrollTarget.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }
}

/// A small rounded label: Committed · sha in grey, Uncommitted in orange.
final class LeoDiffChipView: NSView {
    private let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 4
        label.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .medium)
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
        ])
    }

    required init?(coder: NSCoder) { nil }

    var text: String { label.stringValue }

    func show(_ chip: LeoDiffOrigins.Chip) {
        label.stringValue = chip.text
        let isUncommitted = chip == .uncommitted
        label.textColor = isUncommitted ? .systemOrange : .secondaryLabelColor
        layer?.backgroundColor = (isUncommitted ? NSColor.systemOrange.withAlphaComponent(0.15) : NSColor.quaternaryLabelColor).cgColor
    }
}

/// Holds the hunk headers over both sides; a click anywhere else passes
/// through to the text below.
final class LeoDiffHeaderLayer: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

/// The file's header: its path and counts, the unsaved chip, the view
/// switch, hunk navigation, Viewed and Open in Editor.
final class LeoDiffFileHeaderView: NSView {
    static let height: CGFloat = 36

    private let pathLabel = NSTextField(labelWithString: "")
    private let countsLabel = NSTextField(labelWithString: "")
    private let editedChip = NSTextField(labelWithString: "Edited by you · unsaved")
    let modeControl = NSSegmentedControl(labels: ["Side by Side", "Inline"], trackingMode: .selectOne, target: nil, action: nil)
    let previousButton = NSButton()
    let nextButton = NSButton()
    let viewedButton = NSButton(checkboxWithTitle: "Viewed", target: nil, action: nil)
    let openButton = NSButton()
    var onPrevious: () -> Void = {}
    var onNext: () -> Void = {}
    var onViewed: () -> Void = {}
    var onOpen: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        pathLabel.lineBreakMode = .byTruncatingHead
        pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        countsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        editedChip.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        editedChip.textColor = .controlAccentColor
        editedChip.isHidden = true
        modeControl.selectedSegment = 0
        modeControl.controlSize = .small
        modeControl.setImage(NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil), forSegment: 0)
        modeControl.setImage(NSImage(systemSymbolName: "rectangle.grid.1x2", accessibilityDescription: nil), forSegment: 1)
        // The inline view arrives with its own step.
        modeControl.setEnabled(false, forSegment: 1)
        configure(previousButton, symbol: "chevron.up", label: "Previous Hunk", action: #selector(previous))
        configure(nextButton, symbol: "chevron.down", label: "Next Hunk", action: #selector(next))
        configure(openButton, symbol: "arrow.up.forward.square", label: "Open in Editor", action: #selector(open))
        openButton.title = "Open in Editor"
        openButton.imagePosition = .imageLeading
        viewedButton.target = self
        viewedButton.action = #selector(viewed)
        viewedButton.controlSize = .small
        let leading = NSStackView(views: [pathLabel, countsLabel, editedChip])
        leading.spacing = 8
        let trailing = NSStackView(views: [modeControl, previousButton, nextButton, viewedButton, openButton])
        trailing.spacing = 8
        for view in [leading, trailing] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            leading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            leading.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            trailing.centerYAnchor.constraint(equalTo: centerYAnchor),
            leading.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -12),
        ])
    }

    required init?(coder: NSCoder) { nil }

    private func configure(_ button: NSButton, symbol: String, label: String, action: Selector) {
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .small
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.target = self
        button.action = action
    }

    func show(path: String, additions: Int?, deletions: Int?) {
        let directory = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        let text = NSMutableAttributedString()
        if !directory.isEmpty {
            text.append(NSAttributedString(string: directory + "/", attributes: [
                .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            ]))
        }
        text.append(NSAttributedString(string: name, attributes: [
            .foregroundColor: NSColor.labelColor, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold),
        ]))
        pathLabel.attributedStringValue = text
        let counts = NSMutableAttributedString()
        if let additions { counts.append(NSAttributedString(string: "+\(additions) ", attributes: [.foregroundColor: NSColor.systemGreen])) }
        if let deletions { counts.append(NSAttributedString(string: "−\(deletions)", attributes: [.foregroundColor: NSColor.systemRed])) }
        countsLabel.attributedStringValue = counts
    }

    func setEdited(_ edited: Bool) { editedChip.isHidden = !edited }
    var isEditedShown: Bool { !editedChip.isHidden }
    func setViewed(_ viewed: Bool) { viewedButton.state = viewed ? .on : .off }

    @objc private func previous() { onPrevious() }
    @objc private func next() { onNext() }
    @objc private func viewed() { onViewed() }
    @objc private func open() { onOpen() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
