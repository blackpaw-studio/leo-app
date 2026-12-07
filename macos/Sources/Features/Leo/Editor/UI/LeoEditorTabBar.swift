import AppKit

/// The editor pane's tab strip (B-273): one button per open file, under the
/// pane's header, shown once the pane has two or more tabs. Each tab shows
/// its file's name (sanitized, as the header shows it), a dot while it has
/// unsaved edits, and a close button on hover or while selected. It
/// scrolls sideways when the tabs don't fit. Inside the pane, not a window
/// tab bar (P6).
final class LeoEditorTabBar: NSView {
    struct Item: Equatable {
        let title: String
        let toolTip: String
        let isDirty: Bool
        let isSelected: Bool
        /// The leading item standing for the agent's browser, drawn with a globe.
        var isBrowser = false
        /// A leading item standing for a plugin view, drawn with the view's own symbol.
        var pluginSymbol: String?
        /// The pinned Changes tab: always first, and it has no close button.
        var isChanges = false
        /// A count after the title (Changes' file count).
        var badge: String?
        /// The file is in conflict with the disk, or was deleted.
        var hasWarning = false

        /// A leading item that isn't a file: Changes, the browser, or a plugin view.
        var isPinned: Bool { isChanges || isBrowser || pluginSymbol != nil }
        var canClose: Bool { !isChanges }
        var closeLabel: String { isBrowser ? "Close Browser" : pluginSymbol != nil ? "Close View" : "Close Tab" }
    }

    /// The editor's own strip, or the subordinate one under it for an agent
    /// browser's pages: smaller, with a rounded highlight instead of a filled
    /// tab, like Safari's tab bar under its toolbar.
    enum Style {
        case editor
        case pages

        var height: CGFloat { self == .editor ? 26 : 24 }
        var fontSize: CGFloat { self == .editor ? NSFont.smallSystemFontSize : NSFont.smallSystemFontSize - 1 }
        var showsBorder: Bool { self == .editor }
    }

    static let height = Style.editor.height
    let style: Style

    var onSelect: (Int) -> Void = { _ in }
    var onClose: (Int) -> Void = { _ in }
    /// The pane the item at an index docks with, and where it is now
    /// (B-439); nil, or nil for an index, gives the tabs no dock menu.
    var dockState: ((Int) -> (pane: LeoDockPane, edge: LeoDockEdge)?)?
    /// A tab's menu moved its pane.
    var onDock: (LeoDockPane, LeoDockEdge) -> Void = { _, _ in }
    /// A tab's drag started or ended (B-440): the bar is the drag source, so
    /// the session outlives the strip's button refreshes.
    var onDragBegin: (LeoDockPane) -> Void = { _ in }
    var onDragEnd: () -> Void = {}

    private let scrollView = NSScrollView()
    private let stack = NSStackView()
    private(set) var items: [Item] = []

    init(style: Style = .editor, accessibilityLabel: String = "Editor tabs") {
        self.style = style
        super.init(frame: .zero)
        build()
        setAccessibilityLabel(accessibilityLabel)
    }

    required init?(coder: NSCoder) { nil }

    var buttons: [LeoEditorTabButton] { stack.arrangedSubviews.compactMap { $0 as? LeoEditorTabButton } }

    func update(_ items: [Item]) {
        guard items != self.items else { return }
        self.items = items
        let buttons = buttons
        for (index, item) in items.enumerated() {
            let button = buttons.indices.contains(index) ? buttons[index] : addButton()
            button.index = index
            button.item = item
        }
        buttons.dropFirst(items.count).forEach { $0.removeFromSuperview() }
        if let selected = items.firstIndex(where: \.isSelected), self.buttons.indices.contains(selected) {
            let button = self.buttons[selected]
            layoutSubtreeIfNeeded()
            button.scrollToVisible(button.bounds)
        }
    }

    private func addButton() -> LeoEditorTabButton {
        let button = LeoEditorTabButton(style: style)
        button.onSelect = { [weak self, weak button] in
            guard let self, let button else { return }
            onSelect(button.index)
        }
        button.onClose = { [weak self, weak button] in
            guard let self, let button else { return }
            onClose(button.index)
        }
        button.onDrag = { [weak self, weak button] event in
            guard let self, let button else { return }
            beginDrag(from: button, event: event)
        }
        button.onMenu = { [weak self, weak button] in
            guard let self, let button else { return nil }
            return dockMenu(forItemAt: button.index)
        }
        stack.addArrangedSubview(button)
        return button
    }

    // MARK: - Dock menu (B-439)

    /// A choice in a tab's dock menu.
    private struct DockChoice {
        let pane: LeoDockPane
        let edge: LeoDockEdge
    }

    /// The tab's right-click menu: Dock Right and Dock Below for its pane,
    /// its edge now checked.
    func dockMenu(forItemAt index: Int) -> NSMenu? {
        guard let state = dockState?(index) else { return nil }
        let menu = NSMenu(title: state.pane.title)
        for (edge, title) in [(LeoDockEdge.right, "Dock Right"), (.below, "Dock Below")] {
            let item = NSMenuItem(title: title, action: #selector(dock(_:)), keyEquivalent: "")
            item.target = self
            item.state = edge == state.edge ? .on : .off
            item.representedObject = DockChoice(pane: state.pane, edge: edge)
            menu.addItem(item)
        }
        return menu
    }

    @objc private func dock(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? DockChoice else { return }
        onDock(choice.pane, choice.edge)
    }

    // MARK: - Dock drag (B-440)

    /// The pane dragging the tab at `index` carries; nil gives a tab that
    /// can't be dragged.
    func dragPane(forItemAt index: Int) -> LeoDockPane? {
        dockState?(index)?.pane
    }

    private func beginDrag(from button: LeoEditorTabButton, event: NSEvent) {
        guard let pane = dragPane(forItemAt: button.index) else { return }
        let item = NSDraggingItem(pasteboardWriter: LeoDockPaneDrag.item(for: pane))
        item.setDraggingFrame(convert(button.bounds, from: button), contents: button.dragImage())
        onDragBegin(pane)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        // A drop outside the zone, or Escape, slides the tab back.
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    private func build() {
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.tabGroup)

        stack.orientation = .horizontal
        stack.spacing = style == .pages ? 2 : 0
        stack.edgeInsets = NSEdgeInsets(top: 0, left: style == .pages ? 6 : 0, bottom: 0, right: 0)
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = false

        let document = LeoFlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        scrollView.documentView = document
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.verticalScrollElasticity = .none
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        let border = NSBox()
        border.boxType = .separator
        border.isHidden = !style.showsBorder
        border.translatesAutoresizingMaskIntoConstraints = false
        addSubview(border)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: style.height),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: border.topAnchor),
            border.leadingAnchor.constraint(equalTo: leadingAnchor),
            border.trailingAnchor.constraint(equalTo: trailingAnchor),
            border.bottomAnchor.constraint(equalTo: bottomAnchor),
            document.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            document.bottomAnchor.constraint(equalTo: scrollView.contentView.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            document.widthAnchor.constraint(greaterThanOrEqualTo: scrollView.contentView.widthAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
    }
}

extension LeoEditorTabBar: NSDraggingSource {
    /// Tabs move panes inside the app only; nothing leaves it.
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onDragEnd()
    }
}

/// One tab in the strip: a click selects it, its button closes it, and
/// dragging it past a small threshold hands the drag to the strip.
final class LeoEditorTabButton: NSView {
    static let maximumWidth: CGFloat = 180

    var index = 0
    var onSelect: () -> Void = {}
    var onClose: () -> Void = {}
    /// The tab's right-click (and Control-click) menu.
    var onMenu: () -> NSMenu? = { nil }
    /// The press moved past `LeoDockPaneDrag.dragThreshold`: the event to drag with.
    var onDrag: (NSEvent) -> Void = { _ in }
    private var pressOrigin: NSPoint?
    var item = LeoEditorTabBar.Item(title: "", toolTip: "", isDirty: false, isSelected: false) {
        didSet { refresh() }
    }

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let badgeLabel = NSTextField(labelWithString: "")
    let closeButton = NSButton()
    let warningIcon = NSImageView()
    private var isHovered = false {
        didSet { refresh() }
    }

    private let style: LeoEditorTabBar.Style

    init(style: LeoEditorTabBar.Style = .editor) {
        self.style = style
        super.init(frame: .zero)
        build()
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        switch style {
        case .editor:
            layer?.backgroundColor = item.isSelected ? NSColor.textBackgroundColor.cgColor : NSColor.clear.cgColor
        case .pages:
            layer?.cornerRadius = 5
            layer?.backgroundColor = item.isSelected ? NSColor.labelColor.withAlphaComponent(0.1).cgColor : NSColor.clear.cgColor
        }
    }

    override func mouseDown(with event: NSEvent) {
        pressOrigin = event.locationInWindow
        onSelect()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let origin = pressOrigin,
              hypot(event.locationInWindow.x - origin.x, event.locationInWindow.y - origin.y) >= LeoDockPaneDrag.dragThreshold else { return }
        // One drag per press.
        pressOrigin = nil
        onDrag(event)
    }

    override func mouseUp(with event: NSEvent) {
        pressOrigin = nil
    }

    /// The tab as it looks now, for the drag.
    func dragImage() -> NSImage {
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            image.addRepresentation(rep)
        }
        return image
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        onMenu()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func accessibilityPerformPress() -> Bool {
        onSelect()
        return true
    }

    private func refresh() {
        titleLabel.stringValue = item.title
        titleLabel.textColor = item.isSelected ? .labelColor : .secondaryLabelColor
        toolTip = item.toolTip
        iconView.isHidden = !item.isPinned
        warningIcon.isHidden = !item.hasWarning
        badgeLabel.stringValue = item.badge ?? ""
        badgeLabel.isHidden = item.badge == nil
        closeButton.isHidden = !item.canClose
        if item.isChanges {
            iconView.image = NSImage(systemSymbolName: "plusminus", accessibilityDescription: nil)
        } else if let symbol = item.pluginSymbol {
            iconView.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        } else {
            iconView.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        }
        closeButton.toolTip = item.closeLabel
        // A dot while edited, the close button on hover or while selected.
        let showsDot = item.isDirty && !isHovered
        closeButton.image = NSImage(
            systemSymbolName: showsDot ? "circle.fill" : "xmark",
            accessibilityDescription: showsDot ? "Edited — Close Tab" : item.closeLabel
        )
        closeButton.symbolConfiguration = .init(pointSize: showsDot ? 7 : NSFont.smallSystemFontSize - 1, weight: .semibold)
        closeButton.alphaValue = item.isSelected || isHovered || item.isDirty ? 1 : 0
        let named = item.badge.map { "\(item.title) \($0)" } ?? item.title
        let state = [item.isDirty ? "edited" : nil, item.hasWarning ? "needs attention" : nil].compactMap { $0 }
        setAccessibilityLabel(state.isEmpty ? named : "\(named), \(state.joined(separator: ", "))")
        setAccessibilityValue(item.isSelected)
        needsDisplay = true
    }

    private func build() {
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)

        iconView.image = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)
        iconView.symbolConfiguration = .init(pointSize: NSFont.smallSystemFontSize - 1, weight: .regular)
        iconView.contentTintColor = .secondaryLabelColor
        iconView.isHidden = true
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        iconView.setAccessibilityElement(false)

        titleLabel.font = .systemFont(ofSize: style.fontSize)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setAccessibilityElement(false)
        badgeLabel.font = .systemFont(ofSize: style.fontSize - 1, weight: .medium)
        badgeLabel.textColor = .secondaryLabelColor
        badgeLabel.isHidden = true
        badgeLabel.setContentHuggingPriority(.required, for: .horizontal)
        badgeLabel.setAccessibilityElement(false)

        closeButton.isBordered = false
        closeButton.bezelStyle = .accessoryBarAction
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.toolTip = "Close Tab"
        closeButton.target = self
        closeButton.action = #selector(close(_:))
        closeButton.refusesFirstResponder = true
        closeButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        warningIcon.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: nil)
        warningIcon.symbolConfiguration = .init(pointSize: NSFont.smallSystemFontSize - 1, weight: .regular)
        warningIcon.contentTintColor = .systemYellow
        warningIcon.isHidden = true
        warningIcon.setContentHuggingPriority(.required, for: .horizontal)
        warningIcon.setAccessibilityElement(false)

        let stack = NSStackView(views: [iconView, warningIcon, titleLabel, badgeLabel, closeButton])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: style.height - (style == .pages ? 5 : 1)),
            widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumWidth),
            closeButton.widthAnchor.constraint(equalToConstant: 16),
        ])
        refresh()
    }

    @objc private func close(_ sender: Any?) {
        onClose()
    }
}

/// A document view laid out top-down.
private final class LeoFlippedView: NSView {
    override var isFlipped: Bool { true }
}
