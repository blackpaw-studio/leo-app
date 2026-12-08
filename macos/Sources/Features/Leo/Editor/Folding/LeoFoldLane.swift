import AppKit
import LeoKit

/// One chevron of the fold lane: the fold whose header is `line` (0-based).
/// `rect` is its hit area in the gutter's coordinates, the lane's full width
/// by the header's first text line, so the glyph sits on the header's row.
struct LeoFoldChevron: Equatable {
    let line: Int
    let rect: NSRect
    let isFolded: Bool
    let range: LeoFoldRange

    /// What VoiceOver says: "Fold lines 17–25" / "Unfold lines 17–25" (1-based).
    var accessibilityLabel: String {
        "\(isFolded ? "Unfold" : "Fold") lines \(range.startLine + 1)–\(range.endLine + 1)"
    }
}

/// The gutter's fold lane (engine M2, plan step 5, orchestrator decision 5):
/// a chevron on the header row of every fold in view, dimmed while the block
/// is open (⌄) and accent-coloured while it is folded (›). It draws from the
/// controller's ranges for the rows in view only, never the whole text.
@MainActor
final class LeoFoldLane: LeoGutterLane {
    static let laneWidth: CGFloat = 16
    static let glyphSize: CGFloat = 10
    /// An open block's chevron: there, but quieter than the accent of a folded one.
    static let dimmed = NSColor.secondaryLabelColor.withAlphaComponent(0.6)

    /// The view's fold controller, which may be installed after the gutter.
    private let controller: @MainActor () -> LeoFoldController?

    init(controller: @escaping @MainActor () -> LeoFoldController?) {
        self.controller = controller
    }

    var width: CGFloat { Self.laneWidth }

    /// The chevrons for the fold headers among `rows`.
    func chevrons(for rows: [LeoGutterRow], originX: CGFloat) -> [LeoFoldChevron] {
        guard let model = controller()?.model else { return [] }
        return rows.compactMap { row in
            guard let range = model.range(startingAt: row.line) else { return nil }
            return LeoFoldChevron(
                line: row.line,
                rect: NSRect(x: originX, y: row.minY, width: Self.laneWidth, height: row.firstLineHeight),
                isFolded: model.isFolded(startLine: row.line),
                range: range
            )
        }
    }

    /// Opens a folded block, folds an open one.
    func toggle(_ chevron: LeoFoldChevron) {
        controller()?.toggle(startLine: chevron.line)
    }

    func draw(_ rows: [LeoGutterRow], originX: CGFloat) {
        for chevron in chevrons(for: rows, originX: originX) {
            let color: NSColor = chevron.isFolded ? .controlAccentColor : Self.dimmed
            guard let image = Self.symbol(chevron.isFolded ? "chevron.right" : "chevron.down", color: color) else { continue }
            let size = Self.glyphSize
            let target = NSRect(x: chevron.rect.midX - size / 2, y: chevron.rect.midY - size / 2, width: size, height: size)
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    private static func symbol(_ name: String, color: NSColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: glyphSize, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
    }
}

/// A chevron to VoiceOver: a button in the gutter whose press toggles its fold.
@MainActor
final class LeoFoldChevronElement: NSAccessibilityElement {
    private let chevron: LeoFoldChevron
    private let lane: LeoFoldLane

    init(chevron: LeoFoldChevron, lane: LeoFoldLane, parent: NSView) {
        self.chevron = chevron
        self.lane = lane
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(chevron.accessibilityLabel)
        setAccessibilityParent(parent)
        setAccessibilityFrameInParentSpace(chevron.rect)
    }

    override func accessibilityPerformPress() -> Bool {
        lane.toggle(chevron)
        return true
    }
}
