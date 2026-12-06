import AppKit
import LeoKit

/// The Uncommitted scope's commit form (07): a summary, an optional description, the "Commits N
/// files and M hunks to <branch>" line, the agent-is-working note, the last git error and Commit.
final class LeoCommitFormView: NSView, NSTextFieldDelegate, NSTextViewDelegate {
    struct Content: Equatable {
        var summary: String
        var details: String
        var scopeLine: String
        var note: String?
        var error: String?
        /// Why Commit can't be pressed; nil when it can.
        var disabledReason: String?
        var isBusy: Bool
    }

    let summaryField = NSTextField()
    let descriptionView = NSTextView()
    let commitButton = NSButton(title: "Commit", target: nil, action: nil)
    private let descriptionScroll = NSScrollView()
    private let placeholder = NSTextField(labelWithString: "Description (optional)")
    private let scopeLabel = NSTextField(labelWithString: "")
    private let noteLabel = NSTextField(wrappingLabelWithString: "")
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    var onSummaryChange: (String) -> Void = { _ in }
    var onDetailsChange: (String) -> Void = { _ in }
    var onCommit: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) { nil }

    var scopeText: String { scopeLabel.stringValue }
    var noteText: String? { noteLabel.isHidden ? nil : noteLabel.stringValue }
    var errorText: String? { errorLabel.isHidden ? nil : errorLabel.stringValue }

    func show(_ content: Content) {
        if summaryField.stringValue != content.summary { summaryField.stringValue = content.summary }
        if descriptionView.string != content.details { descriptionView.string = content.details }
        placeholder.isHidden = !content.details.isEmpty
        scopeLabel.attributedStringValue = Self.scopeText(content.scopeLine)
        noteLabel.stringValue = content.note ?? ""
        noteLabel.isHidden = content.note == nil
        errorLabel.stringValue = content.error ?? ""
        errorLabel.isHidden = content.error == nil
        commitButton.isEnabled = content.disabledReason == nil && !content.isBusy
        commitButton.toolTip = content.disabledReason
        summaryField.isEnabled = !content.isBusy
        descriptionView.isEditable = !content.isBusy
    }

    /// The line with its branch in bold, as the mockup has it.
    private static func scopeText(_ line: String) -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let text = NSMutableAttributedString(string: line, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
        if let range = line.range(of: " to ", options: .backwards) {
            let target = NSRange(range.upperBound..<line.endIndex, in: line)
            text.addAttributes(
                [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold), .foregroundColor: NSColor.labelColor],
                range: target)
        }
        return text
    }

    // MARK: Editing

    func controlTextDidChange(_ notification: Notification) { onSummaryChange(summaryField.stringValue) }

    func textDidChange(_ notification: Notification) {
        placeholder.isHidden = !descriptionView.string.isEmpty
        onDetailsChange(descriptionView.string)
    }

    @objc private func commitClicked(_ sender: Any?) { onCommit() }

    private func build() {
        summaryField.placeholderString = "Summary"
        summaryField.delegate = self
        summaryField.font = .systemFont(ofSize: NSFont.systemFontSize)
        summaryField.lineBreakMode = .byTruncatingTail
        summaryField.cell?.usesSingleLineMode = true
        summaryField.setAccessibilityLabel("Commit summary")

        descriptionView.delegate = self
        descriptionView.font = .systemFont(ofSize: NSFont.systemFontSize)
        descriptionView.isRichText = false
        descriptionView.allowsUndo = true
        descriptionView.textContainerInset = NSSize(width: 4, height: 6)
        descriptionView.isVerticallyResizable = true
        descriptionView.autoresizingMask = [.width]
        descriptionView.setAccessibilityLabel("Commit description")
        descriptionScroll.documentView = descriptionView
        descriptionScroll.hasVerticalScroller = true
        descriptionScroll.autohidesScrollers = true
        descriptionScroll.borderType = .bezelBorder
        placeholder.textColor = .placeholderTextColor
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        descriptionScroll.addSubview(placeholder)

        noteLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        noteLabel.textColor = .systemOrange
        errorLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        errorLabel.textColor = .systemRed
        scopeLabel.lineBreakMode = .byTruncatingMiddle
        scopeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        commitButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        commitButton.imagePosition = .imageLeading
        commitButton.bezelStyle = .push
        commitButton.bezelColor = .controlAccentColor
        commitButton.keyEquivalent = ""
        commitButton.target = self
        commitButton.action = #selector(commitClicked(_:))

        let stack = NSStackView(views: [summaryField, descriptionScroll, noteLabel, errorLabel, scopeLabel, commitButton])
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            descriptionScroll.heightAnchor.constraint(equalToConstant: 64),
            placeholder.leadingAnchor.constraint(equalTo: descriptionScroll.leadingAnchor, constant: 9),
            placeholder.topAnchor.constraint(equalTo: descriptionScroll.topAnchor, constant: 7),
        ])
        setAccessibilityElement(false)
    }
}

/// The sheets light git asks and reports with.
@MainActor enum LeoChangesGitSheets {
    /// Discard's question as an alert: Discard is destructive and never the Return-key default.
    static func discardAlert(_ prompt: LeoChangesGitController.DiscardPrompt) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = prompt.title
        alert.informativeText = prompt.message
        alert.alertStyle = .warning
        alert.icon = NSImage(systemSymbolName: "arrow.uturn.backward.circle.fill", accessibilityDescription: nil)
        let discard = alert.addButton(withTitle: "Discard")
        discard.hasDestructiveAction = true
        discard.keyEquivalent = ""
        alert.addButton(withTitle: "Cancel")
        return alert
    }

    /// Shows a refused commit's output as a sheet on `window`; with no window there is nowhere to show it.
    static func presentCommitFailure(_ output: String, in window: NSWindow?) {
        guard let window else { return }
        commitFailureAlert(output).beginSheetModal(for: window)
    }

    /// Asks on `window` (as a sheet) and answers whether Discard was pressed.
    static func confirmDiscard(_ prompt: LeoChangesGitController.DiscardPrompt, in window: NSWindow?) async -> Bool {
        let alert = discardAlert(prompt)
        guard let window else { return alert.runModal() == .alertFirstButtonReturn }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0 == .alertFirstButtonReturn) }
        }
    }

    /// The hook-failure sheet: the last lines git and its hooks printed, scrollable and selectable.
    static func commitFailureAlert(_ output: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = "The commit didn\u{2019}t go through"
        alert.informativeText = "git commit (or one of its hooks) refused it. Your message is still in the form."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 220))
        text.string = output
        text.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        text.isEditable = false
        text.isSelectable = true
        text.textContainerInset = NSSize(width: 4, height: 4)
        text.autoresizingMask = [.width]
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 220))
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        alert.accessoryView = scroll
        text.scrollToEndOfDocument(nil)
        return alert
    }
}
