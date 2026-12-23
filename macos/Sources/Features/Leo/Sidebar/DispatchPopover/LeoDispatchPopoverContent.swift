import SwiftUI
import LeoKit

enum LeoDispatchPopoverMetrics {
    static let width: CGFloat = 262
    static let padding: CGFloat = 10
    static let rowInset: CGFloat = 6
    static let highlightRadius: CGFloat = 6
    /// What the header and the popover's chrome take of the window's height.
    static let chromeHeight: CGFloat = 110

    /// The rows' height: all of them, or what a window `windowHeight` tall
    /// has room for.
    static func listHeight(rows: Int, windowHeight: CGFloat) -> CGFloat {
        let room = max(windowHeight - chromeHeight, LeoDispatchRowMetrics.pitch)
        return min(CGFloat(rows) * LeoDispatchRowMetrics.pitch, room)
    }
}

/// An agent's dispatches beside its tile, chip or card: what its tooltip said,
/// how many are running, and the same rows as the Rows style. Live: it follows
/// the model and the window's selection.
struct LeoDispatchPopoverContent: View {
    let agent: LeoAgentRow.ID
    @ObservedObject var model: LeoSidebarModel
    @ObservedObject var terminals: LeoWindowTerminals
    @ObservedObject var controller: LeoDispatchPopoverController
    let windowID: LeoWindowID
    let windowHeight: CGFloat

    var body: some View {
        if let row = model.rows.first(where: { $0.id == agent }) {
            VStack(alignment: .leading, spacing: 6) {
                header(row)
                Divider()
                list(row)
            }
            .padding(LeoDispatchPopoverMetrics.padding)
            .frame(width: LeoDispatchPopoverMetrics.width)
            // A hosting controller's new size isn't announced, so say so.
            .background(GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size.height) { _ in controller.contentResized() }
            })
        }
    }

    private func header(_ row: LeoAgentRow) -> some View {
        let detail = LeoAgentRowPresentation(row: row, error: model.rowErrors[row.id]).detail.text
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.displayName).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                Text(model.dispatchCount(for: row).summary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            if !detail.isEmpty {
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            }
        }
        .padding(.horizontal, LeoDispatchPopoverMetrics.rowInset)
    }

    private func list(_ row: LeoAgentRow) -> some View {
        let items = model.disclosedDispatchRows(for: row)
        let highlighted = highlighted
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: LeoDispatchRowMetrics.pitch - LeoDispatchRowMetrics.rowHeight) {
                    ForEach(items) { item in
                        itemRow(item, under: row, isHighlighted: highlighted == LeoDispatchRef(host: row.host, id: item.id))
                    }
                }
            }
            .frame(height: LeoDispatchPopoverMetrics.listHeight(rows: items.count, windowHeight: windowHeight))
            .onChange(of: controller.highlight) { ref in
                if let ref { proxy.scrollTo(ref.id) }
            }
        }
    }

    /// The keyboard's row if there is one, else the dispatch open in this window.
    private var highlighted: LeoDispatchRef? {
        if let highlight = controller.highlight { return highlight }
        guard case .dispatch(let ref)? = LeoSidebarSelection.current(model: model, terminals: terminals) else { return nil }
        return ref
    }

    private func itemRow(_ item: LeoDispatchRowItem, under row: LeoAgentRow, isHighlighted: Bool) -> some View {
        LeoDispatchItemRow(
            item: item, row: row, model: model, windowID: windowID, isHighlighted: isHighlighted, baseIndent: 0,
            opened: { controller.dismiss() }
        )
        .modifier(HighlightedInk(isHighlighted: isHighlighted))
        .padding(.horizontal, LeoDispatchPopoverMetrics.rowInset)
        .background {
            if isHighlighted {
                RoundedRectangle(cornerRadius: LeoDispatchPopoverMetrics.highlightRadius, style: .continuous)
                    .fill(Color.accentColor)
            }
        }
        .id(item.id)
    }
}

/// White text over the accent fill. A `List` does this for its selected row;
/// the popover draws its own highlight, so it says so itself.
private struct HighlightedInk: ViewModifier {
    let isHighlighted: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.environment(\.backgroundProminence, isHighlighted ? .increased : .standard)
        } else {
            content.foregroundStyle(isHighlighted ? Color.white : Color.primary)
        }
    }
}
