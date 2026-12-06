import AppKit

/// The toolbar's Changes button face: the symbol, "Changes", then +added −removed in green and red.
/// Drawn at display time, so it follows the appearance; its description is the same words.
enum LeoChangesToolbarImage {
    /// `isOn`: the button sits on the solid accent capsule, where green and red can't be read: the face is white.
    static func make(info: LeoToolbarToolState.ChangesInfo, isOn: Bool = false) -> NSImage {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let ink = NSColor.white
        // Before macOS 26 a lit button has no solid capsule (its symbol is tinted instead).
        let isOnCapsule = isOn && ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0))
        let plain: (NSColor) -> NSColor = { isOnCapsule ? ink : $0 }
        let symbol = NSImage(systemSymbolName: "plusminus", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))?
            .withSymbolConfiguration(.init(paletteColors: [plain(.secondaryLabelColor)]))
        let text = NSMutableAttributedString(string: "Changes", attributes: [.font: font, .foregroundColor: plain(.labelColor)])
        let totals = info.totals
        if totals.additions > 0 || totals.deletions > 0 {
            text.append(NSAttributedString(string: "  +\(totals.additions)", attributes: [.font: font, .foregroundColor: plain(.systemGreen)]))
            text.append(NSAttributedString(string: " \u{2212}\(totals.deletions)", attributes: [.font: font, .foregroundColor: plain(.systemRed)]))
        }
        let iconSide: CGFloat = 16
        let gap: CGFloat = 5
        let textSize = text.size()
        let size = NSSize(width: ceil(iconSide + gap + textSize.width), height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            symbol?.draw(
                in: NSRect(x: 0, y: (rect.height - iconSide) / 2, width: iconSide, height: iconSide), from: .zero, operation: .sourceOver,
                fraction: 1)
            text.draw(at: NSPoint(x: iconSide + gap, y: (rect.height - textSize.height) / 2))
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = info.label
        return image
    }
}
