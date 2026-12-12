import AppKit
import LeoKit

/// A navigator row: Viewed circle (a stage checkbox in Uncommitted), file icon, name over folder,
/// Open and Discard on the selected Uncommitted row, comment count, orange dot, +/− counts, status letter.
final class LeoChangesRowCell: NSTableCellView {
    static let height: CGFloat = 44

    var onToggleViewed: (String) -> Void = { _ in }
    var onToggleStage: (String) -> Void = { _ in }
    var onOpen: (String) -> Void = { _ in }
    var onDiscard: (String) -> Void = { _ in }
    private let stageBox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let openButton = NSButton()
    private let discardButton = NSButton()
    private(set) var path = ""
    private let viewedButton = NSButton()
    private let icon = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let folderLabel = NSTextField(labelWithString: "")
    private let commentIcon = NSImageView()
    private let commentLabel = NSTextField(labelWithString: "")
    private let comments = NSStackView()
    private let dot = LeoStatusDotView(color: .systemOrange, diameter: 6)
    private let addedLabel = NSTextField(labelWithString: "")
    private let removedLabel = NSTextField(labelWithString: "")
    private let letterLabel = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        build()
    }

    required init?(coder: NSCoder) { nil }

    /// The stage checkbox's state; nil where the row shows Viewed.
    var stageState: NSControl.StateValue? { stageBox.isHidden ? nil : stageBox.state }
    var offersDiscard: Bool { !discardButton.isHidden }
    var isDiscardEnabled: Bool { discardButton.isEnabled }
    var discardToolTip: String? { discardButton.toolTip }

    /// Where the orange dot and the added-count label sit, in the cell's coordinates (the dot is meant to sit beside the counts).
    var dotAndCountsFrames: (dot: NSRect, counts: NSRect) {
        layoutSubtreeIfNeeded()
        return (convert(dot.bounds, from: dot), convert(addedLabel.bounds, from: addedLabel))
    }

    func show(_ row: LeoChangesRowModel, isSelected: Bool = false, isBusy: Bool = false) {
        path = row.path
        nameLabel.stringValue = row.name
        nameLabel.toolTip = row.renamedFrom.map { "\($0) \u{2192} \(row.path)" } ?? row.path
        folderLabel.stringValue = row.renamedFrom.map { "\u{2190} \($0)" } ?? Self.abbreviated(row.folder)
        if let subtitle = row.stageSubtitle {
            folderLabel.stringValue = folderLabel.stringValue.isEmpty ? subtitle : "\(folderLabel.stringValue) \u{00B7} \(subtitle)"
        }
        folderLabel.isHidden = folderLabel.stringValue.isEmpty
        showStage(row, isSelected: isSelected, isBusy: isBusy)
        viewedButton.image = NSImage(
            systemSymbolName: row.isViewed ? "checkmark.circle.fill" : "circle",
            accessibilityDescription: row.isViewed ? "Viewed" : "Not viewed")
        viewedButton.contentTintColor = row.isViewed ? .systemGreen : .tertiaryLabelColor
        viewedButton.setAccessibilityLabel("Viewed")
        viewedButton.setAccessibilityValue(row.isViewed)
        comments.isHidden = row.commentCount == 0
        commentLabel.stringValue = "\(row.commentCount)"
        dot.isHidden = !row.hasUncommittedEdits
        dot.toolTip = "Has uncommitted edits"
        let counts = row.additions != nil
        addedLabel.stringValue = row.additions.map { "+\($0)" } ?? ""
        removedLabel.stringValue = row.deletions.map { "\u{2212}\($0)" } ?? ""
        addedLabel.isHidden = !counts
        removedLabel.isHidden = !counts
        // A count from the list can still move once the file is read.
        let alpha: CGFloat = row.areCountsProvisional ? 0.6 : 1
        addedLabel.alphaValue = alpha
        removedLabel.alphaValue = alpha
        letterLabel.stringValue = row.statusLetter
        letterLabel.textColor = Self.color(for: row.statusLetter)
        setAccessibilityLabel(Self.accessibilityText(row))
    }

    /// Uncommitted: the checkbox in Viewed's place, and Open and Discard on the selected row.
    private func showStage(_ row: LeoChangesRowModel, isSelected: Bool, isBusy: Bool) {
        let stage = row.stage
        stageBox.isHidden = stage == nil
        viewedButton.isHidden = stage != nil
        stageBox.state = LeoChangesNavigatorViewController.checkboxState(stage)
        let lossy = row.isUsableWithGit ? nil : LeoHunkActions.lossyPathReason
        stageBox.isEnabled = lossy == nil && !isBusy
        stageBox.toolTip = lossy ?? (stage == .staged ? "Unstage" : "Stage")
        stageBox.setAccessibilityLabel("Staged")
        let offers = stage != nil && isSelected
        openButton.isHidden = !offers
        discardButton.isHidden = !offers || !row.canDiscard
        let discardReason = LeoHunkActions.discardReason(isLossyPath: !row.isUsableWithGit, isBufferDirty: row.isBufferDirty)
        discardButton.isEnabled = discardReason == nil && !isBusy
        discardButton.toolTip = discardReason ?? "Discard changes\u{2026}"
    }

    private static func abbreviated(_ folder: String) -> String {
        let parts = folder.split(separator: "/")
        guard parts.count > 2 else { return folder }
        return "\(parts[0])/\u{2026}/\(parts[parts.count - 1])".replacingOccurrences(of: "//", with: "/")
    }

    private static func color(for letter: String) -> NSColor {
        switch letter {
        case "A": .systemGreen
        case "?": .systemGray
        case "D": .systemRed
        case "R", "C": .systemPurple
        default: .systemOrange
        }
    }

    private static func accessibilityText(_ row: LeoChangesRowModel) -> String {
        var parts = [row.name, row.folder, status(row.statusLetter)]
        if let added = row.additions, let removed = row.deletions { parts.append("\(added) added, \(removed) removed") }
        if row.hasUncommittedEdits { parts.append("uncommitted edits") }
        if row.commentCount > 0 { parts.append("\(row.commentCount) comments") }
        if row.isViewed { parts.append("viewed") }
        if let stage = row.stage { parts.append(stage == .staged ? "staged" : stage == .partly ? "partly staged" : "unstaged") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func status(_ letter: String) -> String {
        switch letter {
        case "A": "added"
        case "?": "untracked"
        case "D": "deleted"
        case "R": "renamed"
        case "C": "copied"
        default: "modified"
        }
    }

    @objc private func viewedClicked(_ sender: Any?) { onToggleViewed(path) }
    @objc private func stageClicked(_ sender: Any?) { onToggleStage(path) }
    @objc private func openClicked(_ sender: Any?) { onOpen(path) }
    @objc private func discardClicked(_ sender: Any?) { onDiscard(path) }

    private func buildStageControls() {
        stageBox.allowsMixedState = true
        stageBox.target = self
        stageBox.action = #selector(stageClicked(_:))
        stageBox.refusesFirstResponder = true
        stageBox.isHidden = true
        for (button, symbol, label, action) in [
            (openButton, "arrow.up.forward.square", "Open", #selector(openClicked(_:))),
            (discardButton, "arrow.uturn.backward", "Discard", #selector(discardClicked(_:))),
        ] {
            button.isBordered = false
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            button.imagePosition = .imageOnly
            button.symbolConfiguration = .init(pointSize: 12, weight: .regular)
            button.contentTintColor = .secondaryLabelColor
            button.refusesFirstResponder = true
            button.target = self
            button.action = action
            button.setAccessibilityLabel(label)
            button.isHidden = true
        }
        openButton.toolTip = "Open in Editor"
    }

    private func build() {
        viewedButton.isBordered = false
        viewedButton.target = self
        viewedButton.action = #selector(viewedClicked(_:))
        viewedButton.imagePosition = .imageOnly
        viewedButton.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        viewedButton.refusesFirstResponder = true
        icon.image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
        icon.contentTintColor = .systemOrange
        icon.setAccessibilityElement(false)
        nameLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1)
        folderLabel.textColor = .secondaryLabelColor
        folderLabel.lineBreakMode = .byTruncatingHead
        for label in [nameLabel, folderLabel] { label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        let names = NSStackView(views: [nameLabel, folderLabel])
        names.orientation = .vertical
        names.alignment = .leading
        names.spacing = 0

        commentIcon.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: nil)
        commentIcon.contentTintColor = .systemBlue
        commentIcon.symbolConfiguration = .init(pointSize: 10, weight: .regular)
        commentLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .medium)
        commentLabel.textColor = .systemBlue
        comments.setViews([commentIcon, commentLabel], in: .leading)
        comments.spacing = 2
        comments.isHidden = true
        dot.setAccessibilityElement(false)

        addedLabel.textColor = .systemGreen
        removedLabel.textColor = .systemRed
        for label in [addedLabel, removedLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .medium)
            label.alignment = .right
        }
        let counts = NSStackView(views: [addedLabel, removedLabel])
        counts.orientation = .vertical
        counts.alignment = .trailing
        counts.spacing = 0
        letterLabel.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        letterLabel.alignment = .center
        letterLabel.widthAnchor.constraint(equalToConstant: 12).isActive = true

        buildStageControls()
        // Two groups, so no view's stretch depends on a hugging tie: the leading group is pinned left, the trailing group
        // (buttons, comments, dot, counts, status letter) is pinned right, and only the names give way between them.
        let leading = NSStackView(views: [viewedButton, stageBox, icon, names])
        let trailing = NSStackView(views: [openButton, discardButton, comments, dot, counts, letterLabel])
        for group in [leading, trailing] {
            group.orientation = .horizontal
            group.alignment = .centerY
            group.spacing = 6
            group.translatesAutoresizingMaskIntoConstraints = false
            addSubview(group)
        }
        trailing.setCustomSpacing(4, after: comments)
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        trailing.setContentCompressionResistancePriority(.required, for: .horizontal)
        names.setContentHuggingPriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            leading.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            leading.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -6),
            leading.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing.centerYAnchor.constraint(equalTo: centerYAnchor),
            viewedButton.widthAnchor.constraint(equalToConstant: 18),
            icon.widthAnchor.constraint(equalToConstant: 14),
        ])
    }
}

/// The scope card: an icon, the scope's name over what it compares, and an up-down chevron.
final class LeoScopeCardView: NSView {
    var onClick: (NSView) -> Void = { _ in }
    private let icon = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let chevron = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        setAccessibilityElement(true)
        setAccessibilityRole(.popUpButton)
        setAccessibilityLabel("Scope")
        icon.image = NSImage(systemSymbolName: "plusminus", accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        subtitleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chevron.image = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)
        chevron.contentTintColor = .secondaryLabelColor
        chevron.symbolConfiguration = .init(pointSize: 10, weight: .regular)
        let text = NSStackView(views: [titleLabel, subtitleLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 0
        let row = NSStackView(views: [icon, text, chevron])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 7),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
            text.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
        ])
        text.setContentHuggingPriority(.defaultLow, for: .horizontal)
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor
    }

    func show(title: String, subtitle: String) {
        titleLabel.stringValue = title
        subtitleLabel.stringValue = subtitle
        subtitleLabel.isHidden = subtitle.isEmpty
        setAccessibilityValue(subtitle.isEmpty ? title : "\(title), \(subtitle)")
    }

    override func mouseDown(with event: NSEvent) { onClick(self) }

    override func accessibilityPerformPress() -> Bool {
        onClick(self)
        return true
    }
}
