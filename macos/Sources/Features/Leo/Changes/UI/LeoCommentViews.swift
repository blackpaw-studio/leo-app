import AppKit
import LeoKit

/// The text field of a comment box: ⌘↩ adds, Esc cancels.
final class LeoCommentTextView: NSTextView {
    var onSubmit: () -> Void = {}
    var onCancel: () -> Void = {}

    private static let returnKeyCodes: Set<UInt16> = [36, 76]

    private func isCommandReturn(_ event: NSEvent) -> Bool {
        Self.returnKeyCodes.contains(event.keyCode) && event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command)
    }

    override func keyDown(with event: NSEvent) {
        if isCommandReturn(event) { return onSubmit() }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, isCommandReturn(event) else { return super.performKeyEquivalent(with: event) }
        onSubmit()
        return true
    }

    override func cancelOperation(_ sender: Any?) { onCancel() }
}

/// A filled call to action: accent fill, white title, room around it. (A bezel colour only shows
/// on a default button, which Return owns.)
final class LeoProminentButton: NSButton {
    private static let padding = NSSize(width: 14, height: 6)

    func style(title: String) {
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 7
        layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        attributedTitle = NSAttributedString(
            string: title, attributes: [.foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 12, weight: .medium)])
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + 2 * Self.padding.width, height: size.height + 2 * Self.padding.height)
    }

    /// The fill follows the appearance (an accent colour is resolved per appearance).
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor.controlAccentColor.cgColor }
    }
}

/// The open comment box (05a): "Comment on line 36 · to leo-app", the text, Cancel and Add to Review ⌘↩.
final class LeoCommentBoxView: NSView {
    static let height: CGFloat = 168

    let textView = LeoCommentTextView()
    let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    let addButton = LeoProminentButton(title: "Add to Review", target: nil, action: nil)
    private let titleLabel = NSTextField(labelWithString: "")
    private let targetLabel = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let badge = LeoCommentAvatarView()

    /// The text changed (typing).
    var onChange: (String) -> Void = { _ in }
    var onCancel: () -> Void = {}
    var onSubmit: () -> Void = {}

    private(set) var composerID: UUID?

    init() {
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { nil }

    var text: String { textView.string }

    /// Shows `composer`; the text is only replaced when it differs, so typing keeps its caret.
    func configure(_ composer: LeoCommentComposer, agent: String) {
        composerID = composer.id
        let rewording = composer.kind != .new
        titleLabel.stringValue = (rewording ? "Edit comment on line " : "Comment on line ") + "\(composer.line)"
            + (composer.isOutdated ? " (outdated)" : "")
        targetLabel.stringValue = "to \(agent)"
        addButton.style(title: (rewording ? "Save" : "Add to Review") + "  \u{2318}\u{21A9}")
        addButton.setAccessibilityLabel(rewording ? "Save" : "Add to Review")
        addButton.toolTip = "\(rewording ? "Save" : "Add to Review") (\u{2318}\u{21A9})"
        if textView.string != composer.text { textView.string = composer.text }
        setAccessibilityLabel(titleLabel.stringValue + ", to \(agent)")
    }

    func focus() { window?.makeFirstResponder(textView) }

    private func build() {
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 1.5
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = NSColor.controlAccentColor.cgColor
        setAccessibilityElement(true)
        setAccessibilityRole(.group)

        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        targetLabel.font = .systemFont(ofSize: 11)
        targetLabel.textColor = .secondaryLabelColor

        textView.isRichText = false
        textView.font = .systemFont(ofSize: 13)
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.delegate = self
        textView.setAccessibilityLabel("Comment text")
        textView.onSubmit = { [weak self] in self?.onSubmit() }
        textView.onCancel = { [weak self] in self?.onCancel() }
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 6
        scroll.layer?.borderWidth = 1
        scroll.layer?.borderColor = NSColor.separatorColor.cgColor

        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .small
        cancelButton.target = self
        cancelButton.action = #selector(cancel)
        addButton.controlSize = .small
        addButton.style(title: "Add to Review  \u{2318}\u{21A9}")
        addButton.target = self
        addButton.action = #selector(add)

        let header = NSStackView(views: [badge, titleLabel, NSView(), targetLabel])
        header.spacing = 8
        let buttons = NSStackView(views: [NSView(), cancelButton, addButton])
        buttons.spacing = 8
        let column = NSStackView(views: [header, scroll, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 8
        column.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -24),
            scroll.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -24),
            buttons.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -24),
        ])
    }

    @objc private func cancel() { onCancel() }
    @objc private func add() { onSubmit() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = NSColor.controlAccentColor.cgColor
            scroll.layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}

extension LeoCommentBoxView: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) { onChange(textView.string) }
}

/// A pending comment (05a): "You · PENDING", Edit · Delete, the words.
final class LeoCommentCardView: NSView {
    static let chromeHeight: CGFloat = 54
    static let bodyFont = NSFont.systemFont(ofSize: 13)

    /// The card's height for a body in a card `width` wide: the words, wrapped, under the header.
    static func height(for body: String, width: CGFloat) -> CGFloat {
        let text = (body as NSString).boundingRect(
            with: NSSize(width: max(width - 24, 60), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: bodyFont])
        return ceil(text.height) + chromeHeight
    }

    private let nameLabel = NSTextField(labelWithString: "You")
    private let chip = NSTextField(labelWithString: "PENDING")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    let editButton = NSButton(title: "Edit", target: nil, action: nil)
    let deleteButton = NSButton(title: "Delete", target: nil, action: nil)
    private let badge = LeoCommentAvatarView()
    private(set) var commentID: UUID?

    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}

    init() {
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ comment: LeoReviewComment, isOutdated: Bool) {
        commentID = comment.id
        bodyLabel.stringValue = comment.body
        chip.stringValue = isOutdated ? "OUTDATED" : "PENDING"
        chip.textColor = isOutdated ? .systemRed : .systemOrange
        let place = "line \(comment.line)\(isOutdated ? ", outdated" : "")"
        setAccessibilityLabel("Pending comment on \(place): \(comment.body)")
        editButton.setAccessibilityLabel("Edit comment on \(place)")
        deleteButton.setAccessibilityLabel("Delete comment on \(place)")
        // An outdated comment says where it was: its line is no longer shown.
        nameLabel.stringValue = isOutdated ? "You · L\(comment.line) (\(comment.side.rawValue), outdated)" : "You"
    }

    private func build() {
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.12).cgColor
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        nameLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        chip.font = .systemFont(ofSize: 10, weight: .bold)
        chip.textColor = .systemOrange
        bodyLabel.font = Self.bodyFont
        bodyLabel.isSelectable = true
        for (button, action) in [(editButton, #selector(edit)), (deleteButton, #selector(delete))] {
            button.isBordered = false
            button.font = .systemFont(ofSize: 11)
            button.contentTintColor = .secondaryLabelColor
            button.target = self
            button.action = action
        }
        let dot = NSTextField(labelWithString: "·")
        dot.textColor = .secondaryLabelColor
        let header = NSStackView(views: [badge, nameLabel, chip, NSView(), editButton, dot, deleteButton])
        header.spacing = 6
        let column = NSStackView(views: [header, bodyLabel])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        column.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            header.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -24),
            bodyLabel.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -24),
        ])
    }

    @objc private func edit() { onEdit() }
    @objc private func delete() { onDelete() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.12).cgColor
        }
    }
}

/// The reviewer's initials in a disc.
final class LeoCommentAvatarView: NSView {
    private let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = NSColor.systemIndigo.cgColor
        label.font = .systemFont(ofSize: 8, weight: .bold)
        label.textColor = .white
        label.stringValue = Self.initials(NSFullUserName())
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 18),
            heightAnchor.constraint(equalToConstant: 18),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    /// The fill follows the appearance (a system colour is resolved per appearance).
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = NSColor.systemIndigo.cgColor }
    }

    static func initials(_ name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        return letters.isEmpty ? "Y" : letters
    }
}
