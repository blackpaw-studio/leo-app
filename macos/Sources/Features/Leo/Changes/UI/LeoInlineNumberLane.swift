import AppKit
import LeoKit

/// One column of the inline diff's number gutter: each line's number in one
/// version (old or new), blank where the line isn't in it.
@MainActor
final class LeoInlineNumberLane: LeoGutterLane {
    enum Column { case old, new }

    static let minimumDigits = 2
    static let horizontalPadding: CGFloat = 8

    let column: Column
    /// The 1-based number shown for a 0-based line of the synthesized text.
    var number: (Int) -> Int? = { _ in nil }
    /// The largest number to fit.
    var maximum = 1
    private let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)

    init(column: Column) {
        self.column = column
    }

    var width: CGFloat {
        let digits = max(Self.minimumDigits, String(maximum).count)
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: font]).width
        return ceil(digitWidth * CGFloat(digits)) + 2 * Self.horizontalPadding
    }

    func draw(_ rows: [LeoGutterRow], originX: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]
        let laneWidth = width
        for row in rows {
            guard let number = number(row.line) else { continue }
            let text = String(number) as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(
                at: NSPoint(x: originX + laneWidth - Self.horizontalPadding - size.width, y: row.minY + (row.firstLineHeight - size.height) / 2),
                withAttributes: attributes)
        }
    }
}
