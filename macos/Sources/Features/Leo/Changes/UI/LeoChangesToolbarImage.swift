import AppKit

/// The toolbar's Changes button face: the symbol, "Changes", then +added −removed in green and red.
/// Drawn at display time, so it follows the appearance; its description is the same words.
enum LeoChangesToolbarImage {
    static func make(info: LeoToolbarToolState.ChangesInfo) -> NSImage {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let symbol = NSImage(systemSymbolName: "plusminus", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))?
            .withSymbolConfiguration(.init(paletteColors: [.secondaryLabelColor]))
        let text = NSMutableAttributedString(string: "Changes", attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let totals = info.totals
        if totals.additions > 0 || totals.deletions > 0 {
            text.append(NSAttributedString(string: "  +\(totals.additions)", attributes: [.font: font, .foregroundColor: NSColor.systemGreen]))
            text.append(NSAttributedString(string: " \u{2212}\(totals.deletions)", attributes: [.font: font, .foregroundColor: NSColor.systemRed]))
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
