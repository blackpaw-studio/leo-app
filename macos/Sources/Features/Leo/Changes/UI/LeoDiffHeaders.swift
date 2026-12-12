import AppKit
import LeoKit

/// A hunk's header across both sides of the diff: `@@` ranges, the enclosing
/// symbol, the origin or stage chip, and the action slot (Revert, Stage,
/// Unstage and Comment, as `LeoHunkActions` decides). It sits in the header
/// gap both sides open.
final class LeoDiffHunkHeaderView: NSView {
    private let rangesLabel = NSTextField(labelWithString: "")
    private let symbolLabel = NSTextField(labelWithString: "")
    private var gitSymbol = ""
    private let chip = LeoDiffChipView()
    /// The hunk's actions, right-aligned.
    let actions = NSStackView()
    private let commentButton: NSButton
    /// Scroll gestures over the header scroll the diff under it.
    weak var scrollTarget: NSScrollView?
    var onComment: () -> Void = {}
    /// Revert, Stage or Unstage was pressed.
    var onAction: (LeoHunkAction) -> Void = { _ in }
    /// The write actions shown, in order, before Comment.
    private(set) var actionButtons: [(action: LeoHunkAction, button: NSButton)] = []

    init(hunk: LeoHunk) {
        commentButton = NSButton(title: "Comment", image: NSImage(systemSymbolName: "text.bubble", accessibilityDescription: nil) ?? NSImage(), target: nil, action: nil)
        super.init(frame: .zero)
        wantsLayer = true
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        rangesLabel.font = font
        rangesLabel.textColor = .secondaryLabelColor
        rangesLabel.stringValue = Self.ranges(of: hunk)
        symbolLabel.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        // Git's guess is often the wrong declaration: it shows only once the grammar has said it has no answer.
        gitSymbol = hunk.symbol.trimmingCharacters(in: .whitespaces)
        symbolLabel.lineBreakMode = .byTruncatingTail
        symbolLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chip.isHidden = true
        commentButton.bezelStyle = .accessoryBarAction
        commentButton.imagePosition = .imageLeading
        commentButton.controlSize = .small
        commentButton.target = self
        commentButton.action = #selector(comment)
        actions.orientation = .horizontal
        actions.spacing = 6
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

    /// The grammar has no answer for this file: git's funcname guess is the best there is.
    func useGitSymbol() { setSymbol(gitSymbol) }

    func setOrigin(_ chip: LeoDiffOrigins.Chip?) {
        self.chip.isHidden = chip == nil
        if let chip { self.chip.show(chip) }
        updateAccessibilityLabel()
    }

    private func updateAccessibilityLabel() {
        setAccessibilityLabel([rangesLabel.stringValue, symbolLabel.stringValue, originText ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    @objc private func comment() { onComment() }

    /// Shows `items`' write actions before Comment; a disabled one says why in its tooltip.
    /// While `isBusy` (a git action is running) none can be pressed.
    func setActions(_ items: [LeoHunkActionItem], isBusy: Bool) {
        let writes = items.filter { $0.action != .comment }
        if writes.map(\.action) != actionButtons.map(\.action) {
            actionButtons.forEach { $0.button.removeFromSuperview() }
            actionButtons = writes.map { item in
                let button = Self.button(for: item.action)
                button.target = self
                button.action = #selector(actionPressed(_:))
                return (item.action, button)
            }
            for (index, entry) in actionButtons.enumerated() { actions.insertArrangedSubview(entry.button, at: index) }
        }
        for (item, entry) in zip(writes, actionButtons) {
            entry.button.isEnabled = item.isEnabled && !isBusy
            entry.button.toolTip = item.disabledReason
        }
    }

    /// An action's enabled state and tooltip, for tests and accessibility.
    func actionState(_ action: LeoHunkAction) -> (isEnabled: Bool, reason: String?)? {
        actionButtons.first { $0.action == action }.map { ($0.button.isEnabled, $0.button.toolTip) }
    }

    @objc private func actionPressed(_ sender: NSButton) {
        guard let entry = actionButtons.first(where: { $0.button === sender }) else { return }
        onAction(entry.action)
    }

    private static func button(for action: LeoHunkAction) -> NSButton {
        let (title, symbol) = switch action {
        case .revert: ("Revert", "arrow.uturn.backward")
        case .stage: ("Stage", "plus.circle")
        case .unstage: ("Unstage", "minus.circle")
        case .comment: ("Comment", "text.bubble")
        }
        let button = NSButton(title: title, image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage(), target: nil, action: nil)
        button.bezelStyle = .accessoryBarAction
        button.imagePosition = .imageLeading
        button.controlSize = .small
        return button
    }

    override func draw(_ dirtyRect: NSRect) {
        // A quiet band over the text's own background: light needs far less ink than dark to read as one.
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
        NSColor.labelColor.withAlphaComponent(isDark ? 0.07 : 0.03).setFill()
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

    private var shown: LeoDiffOrigins.Chip?

    func show(_ chip: LeoDiffOrigins.Chip) {
        shown = chip
        label.stringValue = chip.text
        applyColors()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    /// The chip's colours for the current appearance: a tinted chip's text is darkened in light mode,
    /// where the system tints are too pale to read on their own wash.
    private func applyColors() {
        guard let chip = shown else { return }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let tint: NSColor? = switch chip {
        case .uncommitted, .partlyStaged: .systemOrange
        case .staged: .systemGreen
        case .committed, .unstaged: nil
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            label.textColor = tint.map { isDark ? $0 : ($0.blended(withFraction: 0.45, of: .black) ?? $0) } ?? .secondaryLabelColor
            layer?.backgroundColor = (tint?.withAlphaComponent(isDark ? 0.15 : 0.2) ?? NSColor.labelColor.withAlphaComponent(0.07)).cgColor
        }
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

/// What the header's file controls show: where the shown file sits among the changed files and
/// whether the file list column is open on them.
struct LeoDiffFileNavigationState: Equatable {
    var hasPrevious = false
    var hasNext = false
    /// There is at least one changed file: with none, every file control is disabled.
    var hasFiles = false
    var isFileListShown = false
    /// The diff is hosted by Changes; elsewhere the file controls are hidden and the path is a label.
    var isAvailable = false
}

/// The file's header: its path (a button opening the changed-file picker) and counts, the unsaved
/// chip, the view switch, file and hunk navigation, Viewed and Open in Editor.
final class LeoDiffFileHeaderView: NSView {
    static let height: CGFloat = 36

    /// The path, with a small chevron: pressing it asks for the changed-file picker.
    let pathButton = NSButton()
    private let countsLabel = NSTextField(labelWithString: "")
    private let editedChip = NSTextField(labelWithString: "Edited by you · unsaved")
    /// Why the last git action didn't happen ("Can't stage this hunk on its own").
    private let noticeLabel = NSTextField(labelWithString: "")
    let modeControl = NSSegmentedControl(labels: ["Side by Side", "Inline"], trackingMode: .selectOne, target: nil, action: nil)
    /// Previous and next changed file, in the navigator's order.
    let previousFileButton = NSButton()
    let nextFileButton = NSButton()
    /// Shows or hides the file list column in Changes mode.
    let fileListButton = LeoLitToggleButton()
    /// Previous and next change (hunk) in this file.
    let previousButton = NSButton()
    let nextButton = NSButton()
    private let fileGroupDivider = NSBox()
    let viewedButton = NSButton(checkboxWithTitle: "Viewed", target: nil, action: nil)
    let openButton = NSButton()
    var onPrevious: () -> Void = {}
    var onNext: () -> Void = {}
    var onPreviousFile: () -> Void = {}
    var onNextFile: () -> Void = {}
    var onToggleFileList: () -> Void = {}
    /// The path was pressed; the view is what the picker anchors to.
    var onPickFile: (NSView) -> Void = { _ in }
    private var fileNavigation = LeoDiffFileNavigationState()
    /// Under this width the mode switch and Open in Editor drop their words, so the path keeps room.
    static let compactWidth: CGFloat = 760
    private var isCompact = false
    var onViewed: () -> Void = {}
    var onOpen: () -> Void = {}
    /// The segment picked: 0 Side by Side, 1 Inline.
    var onMode: (Int) -> Void = { _ in }

    override init(frame: NSRect) {
        super.init(frame: frame)
        configurePathButton()
        countsLabel.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        editedChip.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        editedChip.textColor = .controlAccentColor
        editedChip.isHidden = true
        modeControl.selectedSegment = 0
        modeControl.segmentDistribution = .fit
        modeControl.controlSize = .small
        modeControl.setImage(NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: nil), forSegment: 0)
        modeControl.setImage(NSImage(systemSymbolName: "rectangle.grid.1x2", accessibilityDescription: nil), forSegment: 1)
        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        configure(previousButton, symbol: "chevron.up", label: "Previous Change", action: #selector(previous))
        configure(nextButton, symbol: "chevron.down", label: "Next Change", action: #selector(next))
        configure(previousFileButton, symbol: "arrow.up.doc", label: "Previous File", action: #selector(previousFile))
        configure(nextFileButton, symbol: "arrow.down.doc", label: "Next File", action: #selector(nextFile))
        configure(fileListButton, symbol: "sidebar.left", label: "Show File List", action: #selector(toggleFileList))
        // .toggle keeps the on/off state without the system's own on bezel: macOS 26 fills that with the accent,
        // which swallows an accent-coloured symbol. LeoLitToggleButton draws the on state instead.
        fileListButton.setButtonType(.toggle)
        fileGroupDivider.boxType = .separator
        configure(openButton, symbol: "arrow.up.forward.square", label: "Open in Editor", action: #selector(open))
        openButton.title = "Open in Editor"
        openButton.imagePosition = .imageLeading
        viewedButton.target = self
        viewedButton.action = #selector(viewed)
        viewedButton.controlSize = .small
        noticeLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        noticeLabel.textColor = .systemRed
        noticeLabel.lineBreakMode = .byTruncatingTail
        noticeLabel.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        noticeLabel.isHidden = true
        let leading = NSStackView(views: [fileListButton, pathButton, countsLabel, editedChip, noticeLabel])
        leading.spacing = 8
        // The file buttons read as their own group, apart from the hunk chevrons.
        let trailing = NSStackView(views: [
            modeControl, previousFileButton, nextFileButton, fileGroupDivider, previousButton, nextButton, viewedButton, openButton,
        ])
        trailing.spacing = 8
        trailing.setCustomSpacing(12, after: nextFileButton)
        trailing.setCustomSpacing(12, after: fileGroupDivider)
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
            fileGroupDivider.widthAnchor.constraint(equalToConstant: 1),
            fileGroupDivider.heightAnchor.constraint(equalToConstant: 14),
        ])
        setFileNavigation(fileNavigation)
    }

    override func layout() {
        super.layout()
        let compact = bounds.width < Self.compactWidth
        guard compact != isCompact else { return }
        isCompact = compact
        applyDensity()
    }

    private func applyDensity() {
        openButton.imagePosition = isCompact ? .imageOnly : .imageLeading
        for (segment, title) in ["Side by Side", "Inline"].enumerated() {
            modeControl.setLabel(isCompact ? "" : title, forSegment: segment)
            modeControl.setToolTip(title, forSegment: segment)
        }
    }

    private static func fileListImage(isLit: Bool) -> NSImage? {
        let image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Show File List")
        guard isLit else { return image }
        return image?.withSymbolConfiguration(.init(paletteColors: [.controlAccentColor]))
    }

    private func configurePathButton() {
        pathButton.isBordered = false
        pathButton.imagePosition = .imageTrailing
        pathButton.alignment = .left
        pathButton.lineBreakMode = .byTruncatingHead
        pathButton.contentTintColor = .secondaryLabelColor
        pathButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        pathButton.target = self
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

    /// The path as shown: "old → new" for a rename, the new name in bold.
    var titleText: String { pathButton.attributedTitle.string }

    func show(path: String, oldPath: String? = nil, additions: Int?, deletions: Int?) {
        let directory = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        let text = NSMutableAttributedString()
        if let oldPath, oldPath != path {
            text.append(NSAttributedString(string: oldPath + " \u{2192} ", attributes: [
                .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            ]))
        }
        if !directory.isEmpty {
            text.append(NSAttributedString(string: directory + "/", attributes: [
                .foregroundColor: NSColor.secondaryLabelColor, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            ]))
        }
        text.append(NSAttributedString(string: name, attributes: [
            .foregroundColor: NSColor.labelColor, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold),
        ]))
        text.addAttribute(
            .paragraphStyle, value: Self.pathParagraphStyle, range: NSRange(location: 0, length: text.length))
        pathButton.attributedTitle = text
        // VoiceOver reads the path; "Changed Files" is only the hint, and only where the path opens the picker.
        pathButton.setAccessibilityLabel(text.string)
        let counts = NSMutableAttributedString()
        if let additions { counts.append(NSAttributedString(string: "+\(additions) ", attributes: [.foregroundColor: NSColor.systemGreen])) }
        if let deletions { counts.append(NSAttributedString(string: "−\(deletions)", attributes: [.foregroundColor: NSColor.systemRed])) }
        countsLabel.attributedStringValue = counts
    }

    private static let pathParagraphStyle: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingHead
        style.alignment = .left
        return style
    }()

    /// Where the shown file sits among the changed files; with none of them to move through the
    /// controls are disabled, and outside Changes they are hidden.
    func setFileNavigation(_ state: LeoDiffFileNavigationState) {
        fileNavigation = state
        let live = state.isAvailable && state.hasFiles
        for view in [previousFileButton, nextFileButton, fileListButton, fileGroupDivider] as [NSView] { view.isHidden = !state.isAvailable }
        previousFileButton.isEnabled = live && state.hasPrevious
        nextFileButton.isEnabled = live && state.hasNext
        fileListButton.isEnabled = live
        fileListButton.state = state.isFileListShown ? .on : .off
        // On is unmistakable, as the toolbar's toggles are: an accent-coloured symbol (their pre-macOS-26 look) on an accent-tinted bezel.
        fileListButton.isLit = state.isFileListShown
        fileListButton.contentTintColor = state.isFileListShown ? .controlAccentColor : nil
        fileListButton.image = Self.fileListImage(isLit: state.isFileListShown)
        fileListButton.toolTip = state.isFileListShown ? "Hide File List" : "Show File List"
        // Outside Changes the path is a plain label: not dimmed, and pressing it does nothing (`pickFile`).
        pathButton.isEnabled = live || !state.isAvailable
        pathButton.action = state.isAvailable ? #selector(pickFile) : nil
        pathButton.refusesFirstResponder = !state.isAvailable
        pathButton.setAccessibilityRole(state.isAvailable ? .button : .staticText)
        pathButton.setAccessibilityHelp(state.isAvailable ? "Changed Files" : nil)
        pathButton.toolTip = state.isAvailable ? "Changed Files" : nil
        pathButton.image = state.isAvailable
            ? NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 8, weight: .bold))
            : nil
    }

    func setMode(_ segment: Int) { modeControl.selectedSegment = segment }
    func setEdited(_ edited: Bool) { editedChip.isHidden = !edited }

    /// The last git action's refusal or error; nil hides it.
    func setNotice(_ notice: String?) {
        noticeLabel.stringValue = notice ?? ""
        noticeLabel.toolTip = notice
        noticeLabel.isHidden = notice == nil
    }

    var noticeText: String? { noticeLabel.isHidden ? nil : noticeLabel.stringValue }

    var isEditedShown: Bool { !editedChip.isHidden }
    func setViewed(_ viewed: Bool) { viewedButton.state = viewed ? .on : .off }

    @objc private func previous() { onPrevious() }
    @objc private func next() { onNext() }
    @objc private func previousFile() { onPreviousFile() }
    @objc private func nextFile() { onNextFile() }
    @objc private func toggleFileList() { onToggleFileList() }
    @objc private func pickFile() {
        guard fileNavigation.isAvailable else { return }
        onPickFile(pathButton)
    }
    @objc private func viewed() { onViewed() }
    @objc private func open() { onOpen() }
    @objc private func modeChanged() { onMode(modeControl.selectedSegment) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}

/// A toggle button whose on state shows in its bezel as well as its symbol: an accent tint behind the
/// bezel, which the plain accessory-bar bezel does not draw for itself.
final class LeoLitToggleButton: NSButton {
    var isLit = false {
        didSet {
            guard isLit != oldValue else { return }
            updateTint()
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateTint()
    }

    private func updateTint() {
        wantsLayer = true
        layer?.cornerRadius = 5
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = isLit ? NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor : nil
        }
    }
}
