import AppKit
import LeoKit

/// The Search navigator's fields (mockup 04): the query with `.*`, `Aa` and `W`; the replacement
/// with Preserve case (`AB`); the include and exclude globs. Typing writes straight into the
/// row's `LeoProjectSearchModel`, which debounces and runs the search. A rejected pattern shows
/// its message under the query, a rejected glob under its own field.
final class LeoSearchFieldsView: NSView, NSTextFieldDelegate {
    enum Field: CaseIterable {
        case query, replace, include, exclude
    }

    enum Toggle: CaseIterable {
        case regex, matchCase, wholeWord, preserveCase

        var title: String {
            switch self {
            case .regex: ".*"
            case .matchCase: "Aa"
            case .wholeWord: "W"
            case .preserveCase: "AB"
            }
        }

        var label: String {
            switch self {
            case .regex: "Use Regular Expression"
            case .matchCase: "Match Case"
            case .wholeWord: "Match Whole Word"
            case .preserveCase: "Preserve Case"
            }
        }

        var keyPath: WritableKeyPath<LeoProjectSearchInput, Bool> {
            switch self {
            case .regex: \.isRegex
            case .matchCase: \.matchCase
            case .wholeWord: \.wholeWord
            case .preserveCase: \.preserveCase
            }
        }
    }

    /// The search the fields edit.
    weak var search: LeoProjectSearchModel?

    private var fields: [Field: NSTextField] = [:]
    private var errors: [Field: NSTextField] = [:]
    private var toggles: [Toggle: NSButton] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) { nil }

    /// The control for `field` (focus, tests).
    func textField(_ field: Field) -> NSTextField? { fields[field] }

    // MARK: Showing the model

    /// Puts `input` into the controls, leaving alone a field whose text already says it (so the
    /// caret of the field being typed into stays put).
    func show(_ input: LeoProjectSearchInput) {
        let texts: [Field: String] = [
            .query: input.pattern, .replace: input.replacement, .include: input.includeText, .exclude: input.excludeText,
        ]
        for (field, text) in texts where fields[field]?.stringValue != text { fields[field]?.stringValue = text }
        for toggle in Toggle.allCases { toggles[toggle]?.state = input[keyPath: toggle.keyPath] ? .on : .off }
    }

    /// Shows `problem` at the field it is about; nil clears every message.
    func show(problem: LeoProjectSearchProblem?) {
        var messages: [Field: String] = [:]
        switch problem {
        case .invalidPattern(let message): messages[.query] = message
        // A glob the engine named without saying which field: under Include, where globs start.
        case .invalidGlob(let field, let message): messages[field == .exclude ? .exclude : .include] = message
        default: break
        }
        for (field, label) in errors {
            label.stringValue = messages[field] ?? ""
            label.isHidden = messages[field] == nil
        }
    }

    /// The message under `field`, if one shows.
    func errorText(for field: Field) -> String? {
        guard let label = errors[field], !label.isHidden else { return nil }
        return label.stringValue
    }

    // MARK: Editing

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField,
              let which = fields.first(where: { $0.value === field })?.key else { return }
        set(which, field.stringValue)
    }

    /// Return in any field searches now, without the debounce.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(insertNewline(_:)) else { return false }
        search?.submit()
        return true
    }

    func set(_ field: Field, _ text: String) {
        guard let search else { return }
        switch field {
        case .query: search.input.pattern = text
        case .replace: search.input.replacement = text
        case .include: search.input.includeText = text
        case .exclude: search.input.excludeText = text
        }
    }

    func setToggle(_ toggle: Toggle, _ isOn: Bool) {
        search?.input[keyPath: toggle.keyPath] = isOn
        toggles[toggle]?.state = isOn ? .on : .off
    }

    @objc private func toggled(_ sender: NSButton) {
        guard let toggle = toggles.first(where: { $0.value === sender })?.key else { return }
        setToggle(toggle, sender.state == .on)
    }

    // MARK: Building

    private func build() {
        let query = makeRow(.query, placeholder: "Search", symbol: "magnifyingglass", toggles: [.regex, .matchCase, .wholeWord])
        let replace = makeRow(.replace, placeholder: "Replace", symbol: "arrow.left.arrow.right", toggles: [.preserveCase])
        let include = makeRow(.include, placeholder: "Include, e.g. src/**", symbol: "folder", toggles: [])
        let exclude = makeRow(.exclude, placeholder: "Exclude", symbol: nil, toggles: [])
        let globs = NSStackView(views: [include, exclude])
        globs.orientation = .horizontal
        globs.distribution = .fillEqually
        globs.spacing = 6
        let rows: [NSView] = [query, errorLabel(.query), replace, globs, errorLabel(.include), errorLabel(.exclude)]
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// A rounded field with a leading symbol and its toggles inside, trailing.
    private func makeRow(_ field: Field, placeholder: String, symbol: String?, toggles rowToggles: [Toggle]) -> NSView {
        let text = NSTextField()
        text.placeholderString = placeholder
        text.isBordered = false
        text.drawsBackground = false
        text.focusRingType = .none
        text.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.lineBreakMode = .byTruncatingTail
        text.cell?.usesSingleLineMode = true
        text.cell?.isScrollable = true
        text.delegate = self
        text.setAccessibilityLabel(field == .query ? "Search" : placeholder)
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        text.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        fields[field] = text
        var views: [NSView] = []
        if let symbol {
            let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
            icon.contentTintColor = .secondaryLabelColor
            icon.symbolConfiguration = .init(pointSize: 11, weight: .regular)
            icon.setContentHuggingPriority(.required, for: .horizontal)
            views.append(icon)
        }
        views.append(text)
        for toggle in rowToggles { views.append(makeToggle(toggle)) }
        let row = LeoSearchFieldBox(views: views)
        return row
    }

    private func makeToggle(_ toggle: Toggle) -> NSButton {
        let button = NSButton(title: toggle.title, target: self, action: #selector(toggled(_:)))
        button.setButtonType(.pushOnPushOff)
        button.bezelStyle = .accessoryBarAction
        button.controlSize = .small
        button.font = .monospacedSystemFont(ofSize: 10, weight: .semibold)
        button.toolTip = toggle.label
        button.setAccessibilityLabel(toggle.label)
        button.setContentHuggingPriority(.required, for: .horizontal)
        toggles[toggle] = button
        return button
    }

    private func errorLabel(_ field: Field) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .systemRed
        label.isHidden = true
        label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        errors[field] = label
        return label
    }
}

/// A field's rounded box: a quiet fill and hairline, as the mockup's fields.
private final class LeoSearchFieldBox: NSView {
    init(views: [NSView]) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.borderWidth = 1
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = 5
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 7, bottom: 3, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: 26),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.textBackgroundColor.withAlphaComponent(0.5).cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}
