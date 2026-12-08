import AppKit

/// What the navigator column shows. Outline joins later (spec 4); the switcher takes a list.
enum LeoNavigatorMode: Equatable, Sendable {
    case files
    case changes
    /// Project search (mockup 04).
    case search

    var symbol: String {
        switch self {
        case .files: "folder"
        case .changes: "plusminus"
        case .search: "magnifyingglass"
        }
    }

    var title: String {
        switch self {
        case .files: "Files"
        case .changes: "Changes"
        case .search: "Search"
        }
    }
}

/// A mode's icon button; a count sits on its upper right corner.
private final class LeoNavigatorModeButton: NSButton {
    private let badge = NSTextField(labelWithString: "")

    init(mode: LeoNavigatorMode, target: AnyObject, action: Selector) {
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: mode.symbol, accessibilityDescription: mode.title)
        self.target = target
        self.action = action
        setButtonType(.pushOnPushOff)
        bezelStyle = .toolbar
        toolTip = mode.title
        setAccessibilityLabel(mode.title)
        badge.font = .systemFont(ofSize: 9, weight: .semibold)
        badge.textColor = .secondaryLabelColor
        badge.isHidden = true
        badge.setAccessibilityElement(false)
        badge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badge)
        NSLayoutConstraint.activate([
            badge.topAnchor.constraint(equalTo: topAnchor, constant: -1),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 1),
            widthAnchor.constraint(equalToConstant: 32),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func setCount(_ count: Int) {
        badge.stringValue = count > 0 ? "\(count)" : ""
        badge.isHidden = count == 0
        setAccessibilityValue(count > 0 ? "\(count) files" : nil)
    }
}

/// The icon row above the navigator: one button per mode, the Changes one carrying the file count.
final class LeoNavigatorModeSwitcher: NSView {
    private(set) var modes: [LeoNavigatorMode] = [.files]
    private(set) var selectedMode: LeoNavigatorMode = .files
    /// The Changes icon's number, read whenever the switcher updates and by tests.
    var badgeCountProvider: () -> Int = { 0 }
    var badgeCount: Int { badgeCountProvider() }
    var onSelect: (LeoNavigatorMode) -> Void = { _ in }

    private let stack = NSStackView()
    private var buttons: [LeoNavigatorMode: LeoNavigatorModeButton] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Navigator")
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 34),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    /// Shows `modes` (hidden while there is only Files) with `selected` lit.
    func update(modes: [LeoNavigatorMode], selected: LeoNavigatorMode) {
        if modes != self.modes {
            self.modes = modes
            buttons.values.forEach { $0.removeFromSuperview() }
            buttons = [:]
            for mode in modes {
                let button = LeoNavigatorModeButton(mode: mode, target: self, action: #selector(clicked(_:)))
                button.tag = modes.firstIndex(of: mode) ?? 0
                stack.addArrangedSubview(button)
                buttons[mode] = button
            }
        }
        selectedMode = selected
        for (mode, button) in buttons { button.state = mode == selected ? .on : .off }
        isHidden = modes.count < 2
        updateBadge()
    }

    func updateBadge() {
        buttons[.changes]?.setCount(badgeCount)
    }

    @objc private func clicked(_ sender: NSButton) {
        guard modes.indices.contains(sender.tag) else { return }
        onSelect(modes[sender.tag])
    }
}
