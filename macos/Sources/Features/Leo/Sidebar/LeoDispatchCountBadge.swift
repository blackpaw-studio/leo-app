import SwiftUI
import LeoKit

/// On a grid tile, chip or card: how many of the agent's dispatches are
/// running (blue), or how many are still listed when none is (gray). A label,
/// not a control: a click on it is a click on the agent, and the popover and
/// the accessibility value carry the words.
struct LeoDispatchCountBadge: View {
    static let height: CGFloat = 16
    private static let tintOpacity = 0.18

    let count: LeoDispatchCount?

    var body: some View {
        switch count?.badge {
        case .running(let number): capsule(number, ink: .blue, fill: .blue)
        case .listed(let number): capsule(number, ink: .secondary, fill: .gray)
        case nil: EmptyView()
        }
    }

    private func capsule(_ number: Int, ink: Color, fill: Color) -> some View {
        Text("\(number)")
            .font(.system(size: 10, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(ink)
            .padding(.horizontal, 4.5)
            .frame(minWidth: Self.height, minHeight: Self.height)
            .background(Capsule().fill(fill.opacity(Self.tintOpacity)))
            // Opaque behind the tint: on a tile it overlaps the tile's edge.
            .background(Capsule().fill(Color(nsColor: .windowBackgroundColor)))
            .fixedSize()
            .accessibilityHidden(true)
    }
}
