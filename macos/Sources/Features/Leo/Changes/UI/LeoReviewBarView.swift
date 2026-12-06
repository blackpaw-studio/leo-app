import AppKit

/// The floating review bar (05a), over the bottom of the diff: "N comments + M draft", the overall
/// note, Discard and Send Review. Its states (sent, queued, offline, too long) come from
/// `LeoReviewBarModel`; this only draws them.
final class LeoReviewBarView: NSVisualEffectView, NSTextFieldDelegate {
    let summaryLabel = NSTextField(labelWithString: "")
    let draftLabel = NSTextField(labelWithString: "")
    let noteField = NSTextField()
    let discardButton = NSButton(title: "Discard", target: nil, action: nil)
    let sendButton = LeoProminentButton(title: "Send Review", target: nil, action: nil)
    let cancelQueueButton = NSButton(title: "Cancel", target: nil, action: nil)
    let dismissButton = NSButton()
    let statusLabel = NSTextField(labelWithString: "")
    private let statusRow = NSStackView()
    private let icon = NSImageView()

    var onNote: (String) -> Void = { _ in }
    var onDiscard: () -> Void = {}
    var onSend: () -> Void = {}
    var onCancelQueue: () -> Void = {}
    var onDismissStatus: () -> Void = {}

    init() {
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { nil }

    /// Draws `bar`; `note` is the saved overall note, and `agent` names who it is for. A box that is
    /// open owns ⌘↩ (it adds), so Send takes the key only while none is.
    func apply(_ bar: LeoReviewBarModel, note: String, agent: String, hasOpenBox: Bool) {
        isHidden = !bar.isVisible
        summaryLabel.stringValue = bar.summary
        draftLabel.stringValue = bar.draftSuffix ?? ""
        draftLabel.isHidden = bar.draftSuffix == nil
        noteField.placeholderString = "Overall note\u{2026}"
        noteField.toolTip = "Overall note for \(agent)"
        syncNote(note)
        // The shortcut is shown while Send owns it; a box that is open has it.
        sendButton.style(title: bar.sendTitle + (hasOpenBox ? "" : "  \u{2318}\u{21A9}"))
        sendButton.isEnabled = bar.isSendEnabled
        sendButton.keyEquivalent = hasOpenBox ? "" : "\r"
        sendButton.keyEquivalentModifierMask = hasOpenBox ? [] : [.command]
        discardButton.isEnabled = bar.canDiscard
        cancelQueueButton.isHidden = !bar.showsCancelQueue
        statusLabel.stringValue = bar.statusLine ?? ""
        dismissButton.isHidden = !bar.isStatusDismissable
        statusRow.isHidden = bar.statusLine == nil
        setAccessibilityLabel("Review: \(bar.summary)\(bar.draftSuffix.map { ", " + $0 } ?? "")")
        sendButton.setAccessibilityLabel(bar.sendTitle)
    }

    /// The field follows the saved note. Typing saves each keystroke, so the field already matches it;
    /// a difference means the note changed from outside (Send or Discard cleared it, or another
    /// window did): editing ends and the text is replaced, so the next keystroke can't save old words back.
    private func syncNote(_ note: String) {
        guard noteField.stringValue != note else { return }
        if noteField.currentEditor() != nil { noteField.abortEditing() }
        noteField.stringValue = note
    }

    private func build() {
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 22
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.masksToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)

        icon.image = NSImage(systemSymbolName: "bubble.left", accessibilityDescription: nil)
        icon.contentTintColor = .controlAccentColor
        summaryLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        draftLabel.font = .systemFont(ofSize: 12)
        draftLabel.textColor = .secondaryLabelColor
        noteField.bezelStyle = .roundedBezel
        noteField.controlSize = .regular
        noteField.delegate = self
        noteField.setAccessibilityLabel("Overall note")
        noteField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        noteField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        discardButton.bezelStyle = .rounded
        discardButton.target = self
        discardButton.action = #selector(discard)
        sendButton.style(title: "Send Review")
        sendButton.target = self
        sendButton.action = #selector(send)
        cancelQueueButton.bezelStyle = .rounded
        cancelQueueButton.target = self
        cancelQueueButton.action = #selector(cancelQueue)
        cancelQueueButton.setAccessibilityLabel("Cancel the queued review")

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        dismissButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")
        dismissButton.isBordered = false
        dismissButton.imageScaling = .scaleProportionallyDown
        dismissButton.target = self
        dismissButton.action = #selector(dismissStatus)
        statusRow.setViews([statusLabel, dismissButton, cancelQueueButton], in: .leading)
        statusRow.spacing = 6
        statusRow.isHidden = true

        let main = NSStackView(views: [icon, summaryLabel, draftLabel, noteField, discardButton, sendButton])
        main.spacing = 10
        main.alignment = .centerY
        let column = NSStackView(views: [statusRow, main])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        column.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 10)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            main.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -26),
            noteField.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
        ])
        isHidden = true
    }

    func controlTextDidChange(_ notification: Notification) { onNote(noteField.stringValue) }

    @objc private func discard() { onDiscard() }
    @objc private func send() { onSend() }
    @objc private func cancelQueue() { onCancelQueue() }
    @objc private func dismissStatus() { onDismissStatus() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.borderColor = NSColor.separatorColor.cgColor }
    }
}
