import AppKit

/// What the Edit ▸ Find menu drives in a text view that has its own find bar
/// instead of `NSTextFinder`'s.
@MainActor
protocol LeoFindInterface: AnyObject {
    var isShown: Bool { get }
    func show()
    func findNext()
    func findPrevious()
    func useSelectionForFind()
    func hide()
}

/// The editor's find and replace bar (mockup 02): a query row with the
/// `.*` / `Aa` / `W` toggles, the match count, previous / next and Done, and
/// a replace row. It sits at the top of the content host, replaces the
/// system find bar (`usesFindBar` is off while it is there) and highlights
/// matches with the text view's overlay, so it never edits the text to show them.
@MainActor
final class LeoFindBar: NSView, LeoFindInterface, NSTextFieldDelegate {
    private(set) weak var textView: LeoEditorTextView?
    let queryField = NSTextField()
    let replaceField = NSTextField()
    let regexButton = LeoFindBar.toggle(".*", help: "Regular expression")
    let caseButton = LeoFindBar.toggle("Aa", help: "Match case")
    let wordButton = LeoFindBar.toggle("W", help: "Whole word")
    let countLabel = NSTextField(labelWithString: "")
    private let previousButton = NSButton()
    private let nextButton = NSButton()
    private let doneButton = NSButton(title: "Done", target: nil, action: nil)
    private let replaceButton = NSButton(title: "Replace", target: nil, action: nil)
    private let replaceAllButton = NSButton(title: "Replace All", target: nil, action: nil)

    private(set) var matches: [NSRange] = []
    /// What is painted: the matches, until the bar hides.
    private(set) var highlightedRanges: [NSRange] = []
    private var result = LeoEditorFindResult.empty
    private var currentIndex: Int?
    private var searchTask: Task<Void, Never>?
    /// The jump to the next match after a Replace (`settled()` waits for it).
    private var stepAfterReplace: Task<Void, Never>?
    private var cancelEditTracking: (() -> Void)?

    var isShown: Bool { !isHidden }

    var query: LeoFindQuery {
        LeoFindQuery(
            text: queryField.stringValue, isRegex: regexButton.state == .on,
            matchesCase: caseButton.state == .on, wholeWord: wordButton.state == .on
        )
    }

    init(textView: LeoEditorTextView) {
        self.textView = textView
        super.init(frame: .zero)
        isHidden = true
        build()
        cancelEditTracking = textView.editObserver?.observe { [weak self] _ in
            MainActor.assumeIsolated { if self?.isShown == true { self?.refresh() } }
        }
    }

    required init?(coder: NSCoder) { nil }

    deinit { cancelEditTracking?() }

    // MARK: - LeoFindInterface

    func show() {
        isHidden = false
        if let selection = textView.flatMap({ $0.selectedRange().length > 0 ? ($0.string as NSString).substring(with: $0.selectedRange()) : nil }),
           !selection.contains("\n") {
            queryField.stringValue = selection
        }
        window?.makeFirstResponder(queryField)
        queryField.currentEditor()?.selectAll(nil)
        refresh()
    }

    func hide() {
        let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: self) == true
        searchTask?.cancel()
        isHidden = true
        clearHighlights()
        matches = []
        if hadFocus, let textView { window?.makeFirstResponder(textView) }
    }

    func findNext() { step(forward: true) }
    func findPrevious() { step(forward: false) }

    func useSelectionForFind() {
        guard let textView, textView.selectedRange().length > 0 else { return }
        queryField.stringValue = (textView.string as NSString).substring(with: textView.selectedRange())
        refresh()
    }

    // MARK: - Searching

    /// The query or a toggle changed.
    @objc func queryChanged() { refresh() }

    /// Searches a snapshot of the text off the main actor; a newer query or
    /// edit cancels the search in flight.
    func refresh() {
        searchTask?.cancel()
        guard let textView else { return }
        let query = query
        let snapshot = textView.string
        searchTask = Task { [weak self] in
            let result = await LeoFindMatcher.searchOffMain(query, in: snapshot)
            guard !Task.isCancelled else { return }
            self?.apply(result)
        }
    }

    /// Waits for the search in flight (tests).
    func settled() async {
        await searchTask?.value
        await stepAfterReplace?.value
    }

    private func apply(_ result: LeoEditorFindResult) {
        self.result = result
        matches = result.ranges
        let selection = textView?.selectedRange()
        currentIndex = selection.flatMap { selection in matches.firstIndex(of: selection) }
        updateCount()
        paintHighlights()
    }

    private func step(forward: Bool) {
        guard let textView, !matches.isEmpty else { return NSSound.beep() }
        let selection = textView.selectedRange()
        let index: Int
        if let onMatch = matches.firstIndex(of: selection) {
            // On a match (maybe an empty one, which "from the caret" would find again).
            index = (onMatch + (forward ? 1 : matches.count - 1)) % matches.count
        } else if forward {
            let from = selection.length > 0 ? NSMaxRange(selection) : selection.location
            index = matches.firstIndex { $0.location >= from } ?? 0
        } else {
            index = matches.lastIndex { NSMaxRange($0) <= selection.location } ?? matches.count - 1
        }
        select(index)
    }

    private func select(_ index: Int) {
        guard let textView, matches.indices.contains(index) else { return }
        let range = matches[index]
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
        textView.showFindIndicator(for: range)
        currentIndex = index
        updateCount()
        paintHighlights()
        textView.assertTextKit2()
    }

    private func updateCount() {
        countLabel.stringValue = result.summary(current: currentIndex)
        if case .invalid(let message) = result {
            queryField.textColor = .systemRed
            countLabel.toolTip = message
        } else {
            queryField.textColor = .textColor
            countLabel.toolTip = nil
        }
    }

    // MARK: - Highlights

    private func paintHighlights() {
        guard let textView else { return }
        textView.findHighlights = LeoFindHighlights(ranges: matches, current: currentIndex)
        highlightedRanges = matches
    }

    private func clearHighlights() {
        textView?.findHighlights = LeoFindHighlights()
        highlightedRanges = []
    }

    // MARK: - Replacing

    @objc func replaceCurrent(_ sender: Any?) {
        guard let textView, let index = currentIndex ?? matches.firstIndex(of: textView.selectedRange()),
              matches.indices.contains(index),
              let replacement = LeoFindMatcher.replacement(
                  for: matches[index], of: textView.string, query: query, with: replaceField.stringValue
              ) else { return findNext() }
        textView.replace([matches[index]], with: [replacement])
        refresh()
        stepAfterReplace = Task { [weak self] in
            await self?.searchTask?.value
            self?.findNext()
        }
    }

    /// Every match, last to first, in one undo group (no cap: the count
    /// stops at 10,000, replacing doesn't).
    @objc func replaceAll(_ sender: Any?) {
        guard let textView else { return }
        let pairs = LeoFindMatcher.replacements(for: query, in: textView.string, with: replaceField.stringValue)
        guard !pairs.isEmpty else { return NSSound.beep() }
        textView.replace(pairs.map(\.range), with: pairs.map(\.replacement))
        refresh()
    }

    // MARK: - Field commands

    func control(_ control: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if control === replaceField {
                replaceCurrent(nil)
            } else if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                findPrevious()
            } else {
                findNext()
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            hide()
            return true
        default:
            return false
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        if notification.object as AnyObject === queryField { refresh() }
    }

    @objc private func previousPressed(_ sender: Any?) { findPrevious() }
    @objc private func nextPressed(_ sender: Any?) { findNext() }
    @objc private func donePressed(_ sender: Any?) { hide() }

    // MARK: - Layout

    private static func toggle(_ title: String, help: String) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.setButtonType(.pushOnPushOff)
        button.bezelStyle = .recessed
        button.font = .monospacedSystemFont(ofSize: 11, weight: .semibold)
        button.toolTip = help
        button.setAccessibilityLabel(help)
        return button
    }

    private func build() {
        let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        for (field, placeholder) in [(queryField, "Find"), (replaceField, "Replace")] {
            field.font = mono
            field.placeholderString = placeholder
            field.bezelStyle = .roundedBezel
            field.delegate = self
            field.setContentHuggingPriority(.init(1), for: .horizontal)
            field.setAccessibilityLabel(placeholder)
        }
        queryField.setAccessibilityIdentifier("leo.find.query")
        for button in [regexButton, caseButton, wordButton] {
            button.target = self
            button.action = #selector(queryChanged)
        }
        countLabel.font = .systemFont(ofSize: 11)
        countLabel.textColor = .secondaryLabelColor
        countLabel.alignment = .right
        countLabel.setContentHuggingPriority(.required, for: .horizontal)
        countLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 64).isActive = true
        for (button, symbol, label, action) in [
            (previousButton, "chevron.up", "Previous match", #selector(previousPressed)),
            (nextButton, "chevron.down", "Next match", #selector(nextPressed)),
        ] {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            button.bezelStyle = .texturedRounded
            button.target = self
            button.action = action
            button.setAccessibilityLabel(label)
        }
        doneButton.target = self
        doneButton.action = #selector(donePressed)
        replaceButton.target = self
        replaceButton.action = #selector(replaceCurrent)
        replaceAllButton.target = self
        replaceAllButton.action = #selector(replaceAll)
        for button in [doneButton, replaceButton, replaceAllButton] { button.bezelStyle = .texturedRounded }

        let queryRow = NSStackView(views: [queryField, regexButton, caseButton, wordButton, countLabel, previousButton, nextButton, doneButton])
        let replaceRow = NSStackView(views: [replaceField, replaceButton, replaceAllButton])
        for row in [queryRow, replaceRow] {
            row.orientation = .horizontal
            row.spacing = 6
            row.alignment = .centerY
        }
        let rows = NSStackView(views: [queryRow, replaceRow])
        rows.orientation = .vertical
        rows.spacing = 6
        rows.alignment = .width
        rows.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rows)
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            rows.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            rows.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            rows.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -7),
        ])
        setAccessibilityLabel("Find and replace")
    }

    override func draw(_ dirtyRect: NSRect) {
        // AppKit may pass a dirty rect larger than the view: fill only this bar.
        let area = dirtyRect.intersection(bounds)
        NSColor.windowBackgroundColor.setFill()
        area.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).intersection(area).fill()
    }
}
