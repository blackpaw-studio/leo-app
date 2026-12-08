import AppKit
import Combine
import LeoKit

/// The Quick Open panel (03a): the query field with the workspace's title, the ranked files, and
/// the key hints. It shows `LeoQuickOpenController` and sends it the keys.
final class LeoQuickOpenView: NSVisualEffectView, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let width: CGFloat = 640
    static let visibleRows = 7

    let controller: LeoQuickOpenController
    let field = NSTextField()
    /// The latest key- or click-started action, for tests to wait on.
    private(set) var pendingAction: Task<Void, Never>?
    /// The field lost focus to another view: the panel has nothing left to take keys.
    var onFocusLost: () -> Void = {}
    private let titleTag = NSTextField(labelWithString: "")
    private let cachedTag = NSTextField(labelWithString: "cached")
    private let sectionLabel = NSTextField(labelWithString: "Files")
    private let table = LeoQuickOpenTableView()
    private let scrollView = NSScrollView()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private var listHeight: NSLayoutConstraint?
    private var subscriptions: Set<AnyCancellable> = []
    private var isSyncingSelection = false

    init(controller: LeoQuickOpenController) {
        self.controller = controller
        super.init(frame: .zero)
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
        setAccessibilityRole(.group)
        setAccessibilityLabel("Quick Open")
        build()
        controller.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.sync() }
            .store(in: &subscriptions)
        sync()
    }

    required init?(coder: NSCoder) { nil }

    override func updateLayer() {
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    /// The row the list highlights, -1 for none.
    var highlightedRow: Int { table.selectedRow }

    // MARK: - Layout

    private func build() {
        // The blur alone lets the terminal and the editor header show through the list.
        let backing = LeoQuickOpenBackingView()
        backing.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backing)
        NSLayoutConstraint.activate([
            backing.topAnchor.constraint(equalTo: topAnchor),
            backing.bottomAnchor.constraint(equalTo: bottomAnchor),
            backing.leadingAnchor.constraint(equalTo: leadingAnchor),
            backing.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        let icon = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .secondaryLabelColor
        icon.symbolConfiguration = .init(pointSize: 17, weight: .regular)

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 22, weight: .light)
        field.placeholderString = "Go to file"
        field.cell?.usesSingleLineMode = true
        field.delegate = self
        field.setAccessibilityLabel("Quick Open")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)

        titleTag.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        titleTag.textColor = .secondaryLabelColor
        titleTag.lineBreakMode = .byTruncatingMiddle
        titleTag.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cachedTag.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        cachedTag.textColor = .systemOrange
        let tagStack = NSStackView(views: [titleTag, cachedTag])
        tagStack.spacing = 6
        tagStack.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
        tagStack.wantsLayer = true
        tagStack.layer?.cornerRadius = 7
        tagStack.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        tagStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let header = NSStackView(views: [icon, field, tagStack])
        header.spacing = 10
        header.alignment = .centerY
        header.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)

        sectionLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        sectionLabel.textColor = .secondaryLabelColor

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = LeoQuickOpenRowView.height
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.style = .plain
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.setAccessibilityLabel("Files")
        scrollView.documentView = table
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        messageLabel.alignment = .center
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let sectionRow = Self.padded(sectionLabel, top: 8, bottom: 4)
        let statusRow = Self.padded(statusLabel, top: 4, bottom: 4)
        let stack = NSStackView(views: [header, Self.separator(), sectionRow, scrollView, statusRow, Self.separator(), makeFooter()])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .width
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        addSubview(messageLabel)
        let height = scrollView.heightAnchor.constraint(equalToConstant: LeoQuickOpenRowView.height * 3)
        listHeight = height
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            height,
            messageLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            messageLabel.widthAnchor.constraint(lessThanOrEqualTo: scrollView.widthAnchor, constant: -32),
        ])
    }

    private static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }

    private static func padded(_ label: NSTextField, top: CGFloat, bottom: CGFloat) -> NSView {
        let stack = NSStackView(views: [label])
        stack.edgeInsets = NSEdgeInsets(top: top, left: 16, bottom: bottom, right: 16)
        return stack
    }

    /// ↩ Open · ⌥↩ Open to the Side · ⌘↩ Reveal in Files, and the `:line` and `@symbol` modes.
    private func makeFooter() -> NSView {
        let hints = [("↩", "Open"), ("⌥↩", "Open to the Side"), ("⌘↩", "Reveal in Files")].map(Self.hint)
        let modes = [(":", "line"), ("@", "symbol")].map(Self.hint)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let footer = NSStackView(views: hints + [spacer] + modes)
        footer.spacing = 14
        footer.edgeInsets = NSEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        return footer
    }

    private static func hint(key: String, label: String) -> NSView {
        let keyLabel = NSTextField(labelWithString: key)
        keyLabel.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .regular)
        keyLabel.textColor = .secondaryLabelColor
        let text = NSTextField(labelWithString: label)
        text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        text.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [keyLabel, text])
        stack.spacing = 5
        return stack
    }

    // MARK: - Showing the model

    private func sync() {
        titleTag.stringValue = controller.title
        cachedTag.isHidden = !controller.isCached
        if field.stringValue != controller.query, field.currentEditor() == nil { field.stringValue = controller.query }
        // `reloadData` re-selects row 0 (the list allows no empty selection) and says so: that
        // notification is the view's own doing, not the user's, and must not reach the model.
        isSyncingSelection = true
        table.reloadData()
        isSyncingSelection = false
        syncSelection()
        let shown = min(controller.rows.count, Self.visibleRows)
        listHeight?.constant = LeoQuickOpenRowView.height * CGFloat(max(shown, 2))
        scrollView.isHidden = controller.rows.isEmpty
        sectionLabel.isHidden = controller.rows.isEmpty
        messageLabel.stringValue = emptyMessage
        messageLabel.isHidden = !controller.rows.isEmpty
        statusLabel.stringValue = controller.notice ?? controller.truncationNote ?? ""
        statusLabel.textColor = controller.notice == nil ? .secondaryLabelColor : .systemOrange
        statusLabel.isHidden = statusLabel.stringValue.isEmpty
    }

    private var emptyMessage: String {
        switch LeoQuickOpenQuery.parse(controller.query) {
        case .line(let line): "Go to line \(line) in the current file"
        case .symbols: "Go to Symbol isn’t available yet"
        case .files:
            if controller.isLoading { "Listing files…" } else if controller.query.isEmpty { "No files" } else { "No matching files" }
        }
    }

    private func syncSelection() {
        guard controller.rows.indices.contains(controller.selectedIndex), table.selectedRow != controller.selectedIndex else { return }
        isSyncingSelection = true
        table.selectRowIndexes([controller.selectedIndex], byExtendingSelection: false)
        table.scrollRowToVisible(controller.selectedIndex)
        isSyncingSelection = false
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int { controller.rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("row")
        let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? LeoQuickOpenRowView ?? {
            let made = LeoQuickOpenRowView(frame: .zero)
            made.identifier = identifier
            return made
        }()
        cell.show(controller.rows[row])
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        LeoQuickOpenTableRowView()
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isSyncingSelection, table.selectedRow >= 0, controller.selectedIndex != table.selectedRow else { return }
        controller.selectedIndex = table.selectedRow
    }

    @objc private func rowClicked() {
        guard table.clickedRow >= 0 else { return }
        controller.selectedIndex = table.clickedRow
        run(Self.target(for: NSApp.currentEvent?.modifierFlags ?? []))
    }

    // MARK: - Keys

    private static func target(for flags: NSEvent.ModifierFlags) -> LeoQuickOpenController.Target {
        if flags.contains(.command) { return .reveal }
        if flags.contains(.option) { return .side }
        return .editor
    }

    func controlTextDidChange(_ notification: Notification) {
        controller.setQuery(field.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)): controller.moveSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)): controller.moveSelection(by: -1)
        case #selector(NSResponder.insertNewline(_:)): run(.editor)
        // ⌥↩ is this command in a field editor.
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)): run(.side)
        case #selector(NSResponder.cancelOperation(_:)): controller.onCancel()
        default: return false
        }
        return true
    }

    /// The field's text editor lost the focus to another view (or went away): ends the panel's say.
    /// Re-focusing the field itself ends one edit to start the next, so the verdict waits one turn
    /// for the new first responder.
    func controlTextDidEndEditing(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard let window else { return onFocusLost() }
            let responder = window.firstResponder
            let editor = field.currentEditor()
            let stillFocused = responder === field || (editor != nil && responder === editor)
            if !stillFocused { onFocusLost() }
        }
    }

    /// ⌘↩ never reaches the field's commands, so the panel takes it from the window's key
    /// equivalents. Only while the field has the focus: ⌘↩ is Ghostty's full screen otherwise.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let returnKeys: Set<UInt16> = [36, 76]
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard returnKeys.contains(event.keyCode), flags.contains(.command) || flags.contains(.option),
              let editor = field.currentEditor(), window?.firstResponder === editor
        else { return super.performKeyEquivalent(with: event) }
        run(Self.target(for: flags))
        return true
    }

    private func run(_ target: LeoQuickOpenController.Target) {
        pendingAction = Task { [controller] in await controller.accept(target) }
    }
}

/// An opaque-leaning layer under the panel's content, in the window background colour.
private final class LeoQuickOpenBackingView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.94).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        needsDisplay = true
    }
}

/// The list never takes the focus: a click on a row acts, and the field keeps the keys.
private final class LeoQuickOpenTableView: NSTableView {
    override var acceptsFirstResponder: Bool { false }
}
