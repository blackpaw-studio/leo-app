import SwiftUI

/// The dim "N stopped" line that ends a section hiding its stopped agents.
/// Clicking reveals them; while they show it reads "Hide N stopped".
struct LeoStoppedRowView: View {
    let row: LeoStoppedRow
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Text(LeoSectionHideStoppedPresentation.rowTitle(row))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LeoSectionHideStoppedPresentation.accessibilityLabel(row))
        .accessibilityAddTraits(.isButton)
    }
}
