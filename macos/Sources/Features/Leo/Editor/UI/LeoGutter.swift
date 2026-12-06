import AppKit
import LeoKit

/// One display row of the gutter: a layout fragment (a whole logical line,
/// however many visual lines it wraps to), so a wrapped line is numbered once
/// and a hidden or folded line has no row at all.
struct LeoGutterRow: Equatable {
    /// 0-based line of the text the row starts at.
    let line: Int
    let minY: CGFloat
    /// The whole fragment's height; bars span all of it.
    let height: CGFloat
    /// The first visual line's height; the number sits on it.
    let firstLineHeight: CGFloat

    func shifted(by dy: CGFloat) -> LeoGutterRow {
        LeoGutterRow(line: line, minY: minY + dy, height: height, firstLineHeight: firstLineHeight)
    }
}

/// Supplies the rows in view. The M1 source enumerates TextKit 2 layout
/// fragments; the projection (folding) work replaces it with one that
/// enumerates display rows, without touching the lanes.
@MainActor
protocol LeoGutterRowSource: AnyObject {
    /// The rows intersecting `rect`, in the text view's coordinates.
    func rows(in rect: NSRect) -> [LeoGutterRow]
}

/// A column of the gutter drawn from the rows in view: line numbers, change
/// bars, (later) fold chevrons.
@MainActor
protocol LeoGutterLane: AnyObject {
    var width: CGFloat { get }
    /// Draws into the gutter's current context, at `originX` from its left.
    func draw(_ rows: [LeoGutterRow], originX: CGFloat)
}

/// Line numbers, right-aligned, in the editor's font a little smaller.
@MainActor
final class LeoLineNumberLane: LeoGutterLane {
    static let minimumDigits = 2
    static let horizontalPadding: CGFloat = 8

    private let font: NSFont
    private let color: NSColor
    /// The largest line number to fit, i.e. the document's line count.
    var lineCount = 1

    init(font: NSFont, color: NSColor = .tertiaryLabelColor) {
        self.font = NSFont.monospacedDigitSystemFont(ofSize: font.pointSize * 0.9, weight: .regular)
        self.color = color
    }

    var digits: Int { max(Self.minimumDigits, String(lineCount).count) }

    var width: CGFloat {
        let digitWidth = ("0" as NSString).size(withAttributes: [.font: font]).width
        return ceil(digitWidth * CGFloat(digits)) + 2 * Self.horizontalPadding
    }

    func draw(_ rows: [LeoGutterRow], originX: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let laneWidth = width
        for row in rows {
            let text = String(row.line + 1) as NSString
            let size = text.size(withAttributes: attributes)
            let point = NSPoint(
                x: originX + laneWidth - Self.horizontalPadding - size.width,
                y: row.minY + (row.firstLineHeight - size.height) / 2
            )
            text.draw(at: point, withAttributes: attributes)
        }
    }
}

/// Change bars: a bar over each added or modified line, a notch where lines
/// were deleted. Draws whatever `[LeoLineChange]` it is given.
@MainActor
final class LeoChangeBarLane: LeoGutterLane {
    static let barWidth: CGFloat = 3
    static let laneWidth: CGFloat = 8
    static let notchHeight: CGFloat = 8

    var changes: [LeoLineChange] = []

    var width: CGFloat { Self.laneWidth }

    /// The rect and kind of each bar for the rows in view (lines the change
    /// covers; a deletion's notch sits between two lines).
    func bars(for rows: [LeoGutterRow], originX: CGFloat = 0) -> [(rect: NSRect, kind: Kind)] {
        var result: [(NSRect, Kind)] = []
        let x = originX + (Self.laneWidth - Self.barWidth) / 2
        for change in changes {
            switch change {
            case .added(let lines):
                result += rows.filter { lines.contains($0.line) }.map { (NSRect(x: x, y: $0.minY, width: Self.barWidth, height: $0.height), .added) }
            case .modified(let lines):
                result += rows.filter { lines.contains($0.line) }.map { (NSRect(x: x, y: $0.minY, width: Self.barWidth, height: $0.height), .modified) }
            case .deleted(let after):
                // Between line `after` and the next: at the next row's top (the
                // first row's when it was above line 1), or at the last
                // line's bottom when the deletion was at the end.
                let seam: CGFloat?
                if let next = rows.first(where: { $0.line == after + 1 }) {
                    seam = next.minY
                } else {
                    seam = rows.first(where: { $0.line == after }).map { $0.minY + $0.height }
                }
                if let seam {
                    result.append((NSRect(x: x, y: seam - Self.notchHeight / 2, width: Self.barWidth + 2, height: Self.notchHeight), .deleted))
                }
            }
        }
        return result
    }

    enum Kind { case added, modified, deleted }

    func draw(_ rows: [LeoGutterRow], originX: CGFloat) {
        for (rect, kind) in bars(for: rows, originX: originX) {
            Self.color(for: kind).setFill()
            switch kind {
            case .deleted:
                let path = NSBezierPath()
                path.move(to: NSPoint(x: rect.minX, y: rect.minY))
                path.line(to: NSPoint(x: rect.maxX, y: rect.midY))
                path.line(to: NSPoint(x: rect.minX, y: rect.maxY))
                path.close()
                path.fill()
            default:
                NSBezierPath(roundedRect: rect, xRadius: 1, yRadius: 1).fill()
            }
        }
    }

    static func color(for kind: Kind) -> NSColor {
        switch kind {
        case .added: .systemGreen
        case .modified: .systemBlue
        case .deleted: .systemRed
        }
    }
}
