import AppKit
import LeoKit

extension NSToolbarItem.Identifier {
    static let leoOffline = NSToolbarItem.Identifier("leo.toolbar.offline")
}

/// "Disconnected · hera unreachable · last seen 4 min ago": a capsule beside the title
/// that exists only while the row's machine is down (mockup 08a). `text` nil hides it.
@MainActor final class LeoOfflineToolbarItem: NSToolbarItem {
    private let field = NSTextField(labelWithString: "")
    private let container = NSView()

    /// What it reads; nil while the machine is connected (and the item is hidden).
    private(set) var text: String?

    init() {
        super.init(itemIdentifier: .leoOffline)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        field.lineBreakMode = .byTruncatingTail
        field.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            field.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            field.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        view = container
        field.setAccessibilityLabel("Machine connection")
        visibilityPriority = .high
        update(text: nil)
    }

    func update(text: String?) {
        self.text = text
        field.stringValue = text.map(LeoSFTPServerText.sanitized) ?? ""
        field.setAccessibilityValue(field.stringValue)
        if #available(macOS 15.0, *) { isHidden = text == nil }
    }
}
