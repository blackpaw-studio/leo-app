import Foundation

/// Where the dispatch panel goes: beside its agent, on screen. Screen
/// coordinates, y up.
enum LeoDispatchPanelPlacement {
    /// Between the agent and the panel; the pointer crosses it on a heading.
    static let gap: CGFloat = 4

    static func frame(size: CGSize, beside anchor: CGRect, in screen: CGRect) -> CGRect {
        let right = anchor.maxX + gap
        let x = right + size.width <= screen.maxX ? right : anchor.minX - gap - size.width
        // Tops level, pushed up off the bottom edge; the top edge wins.
        let top = min(max(anchor.maxY, screen.minY + size.height), screen.maxY)
        return CGRect(origin: CGPoint(x: max(screen.minX, x), y: top - size.height), size: size)
    }
}
