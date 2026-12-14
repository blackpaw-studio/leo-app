import SwiftUI

/// The toast column: order, motion and hover reporting. Styling is in
/// `LeoToastView`.
struct LeoToastStackView: View {
    static let width: CGFloat = 320
    static let spacing: CGFloat = 8

    @ObservedObject var center: LeoToastCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: Self.spacing) {
            ForEach(center.visible) { toast in
                LeoToastView(
                    toast: toast,
                    onActivate: { center.activate(toast.id) },
                    onDismiss: { center.dismiss(id: toast.id) },
                    onHover: { center.setHovering(id: toast.id, $0) }
                )
                .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
            if center.overflowCount > 0 {
                LeoToastOverflowView(count: center.overflowCount, onActivate: center.activateOverflow)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.85), value: center.visible.map(\.id))
        .animation(.easeInOut(duration: 0.15), value: center.overflowCount)
        .padding(.leading, 8)
        .padding(.bottom, 12)
    }
}
