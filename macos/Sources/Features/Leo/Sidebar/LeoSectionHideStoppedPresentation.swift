import LeoKit

/// How the section header's Hide Stopped item and the "N stopped" row read.
enum LeoSectionHideStoppedPresentation {
    struct Item: Equatable {
        let title: String
        let isChecked: Bool
        let isEnabled: Bool
        /// The tooltip; nil when the item needs none.
        let help: String?
    }

    static let title = "Hide Stopped"

    /// The checkmark item. A daemon without the field can't store it, so the
    /// item is disabled with the same hint the Style menu gives.
    static func menuItem(for section: LeoAgentSection) -> Item {
        let isEnabled = section.supportsHideStopped
        return Item(
            title: title, isChecked: section.hidesStopped, isEnabled: isEnabled,
            help: isEnabled ? nil : LeoSectionStylePresentation.updateHint
        )
    }

    /// What choosing the item sends: the opposite of what's stored.
    static func operation(toggling section: LeoAgentSection) -> LeoSectionOperation {
        .setHideStopped(id: section.id, !section.hidesStopped)
    }

    /// "3 stopped", or "Hide 3 stopped" while they are showing.
    static func rowTitle(_ row: LeoStoppedRow) -> String {
        row.isRevealed ? "Hide \(row.count) stopped" : "\(row.count) stopped"
    }

    static func accessibilityLabel(_ row: LeoStoppedRow) -> String {
        let agents = row.count == 1 ? "agent" : "agents"
        return row.isRevealed ? "Hide \(row.count) stopped \(agents)" : "Show \(row.count) stopped \(agents)"
    }
}
