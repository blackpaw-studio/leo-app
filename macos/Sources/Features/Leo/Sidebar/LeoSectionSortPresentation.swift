import LeoKit

/// How the Sort By menu and the section header's spoken value describe a
/// section's sort (spec 2026-12-02-section-sort).
enum LeoSectionSortPresentation {
    struct Item: Equatable {
        let sort: LeoSectionSort
        let title: String
        let isChecked: Bool
    }

    /// Every mode a person can choose, in menu order. A mode this build doesn't
    /// know shows as Manual, so that is the one checked.
    static func menuItems(current: LeoSectionSort) -> [Item] {
        LeoSectionSort.selectable.map { Item(sort: $0, title: title(of: $0), isChecked: $0 == current.effective) }
    }

    static func title(of sort: LeoSectionSort) -> String {
        switch sort.effective {
        case .name: "Name"
        case .activity: "Recent Activity"
        case .status: "Status"
        case .created: "Created"
        case .manual, .unknown: "Manual"
        }
    }

    /// "Expanded", or "Expanded, sorted by name" once the section has a sort.
    static func accessibilityValue(isCollapsed: Bool, sort: LeoSectionSort) -> String {
        let state = isCollapsed ? "Collapsed" : "Expanded"
        guard sort.effective != .manual else { return state }
        return "\(state), sorted by \(title(of: sort).lowercased())"
    }
}
