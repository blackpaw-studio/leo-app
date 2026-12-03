import LeoKit

/// How the section header's Style menu describes a section's style (spec
/// 2026-12-02-section-styles). The three newer styles need a daemon that
/// stores `style`; on an older one their items are disabled with a hint.
enum LeoSectionStylePresentation {
    /// What an item's tooltip says when the daemon can't take its style.
    static let updateHint = "Update leo on this machine"

    struct Item: Equatable {
        let style: LeoSectionStyle
        let title: String
        let isChecked: Bool
        let isEnabled: Bool
        /// The tooltip; nil when the item needs none.
        let help: String?
    }

    /// Every style a person can choose, in menu order. A style this build
    /// doesn't know displays as its density, so that one is checked.
    static func menuItems(current: LeoSectionStyle, supportsStyle: Bool) -> [Item] {
        let shown = current.isKnown ? current : current.fallbackDensity.style
        return LeoSectionStyle.selectable.map { style in
            let isEnabled = supportsStyle || !style.needsDaemonSupport
            return Item(
                style: style, title: title(of: style), isChecked: style == shown, isEnabled: isEnabled,
                help: isEnabled ? nil : updateHint
            )
        }
    }

    /// What choosing `item` sends: nothing for the checked item, so a click on
    /// it neither bumps the layout's `rev` nor overwrites an unknown style
    /// (shown as its checked density fallback) with that fallback.
    static func operation(choosing item: Item, in sectionID: String) -> LeoSectionOperation? {
        item.isChecked ? nil : .setStyle(id: sectionID, item.style)
    }

    static func title(of style: LeoSectionStyle) -> String {
        switch style {
        case .rows, .unknown: "Rows"
        case .compact: "Compact"
        case .tiles: "Tiles"
        case .chips: "Chips"
        case .focus: "Focus"
        }
    }
}

private extension LeoSectionStyle {
    var isKnown: Bool {
        if case .unknown = self { return false }
        return true
    }
}
