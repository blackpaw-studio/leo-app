import UIKit

/// The dim row that ends a section hiding its stopped agents: "N stopped"
/// reveals them, "Hide N stopped" puts them away again.
final class StoppedAgentsCell: UICollectionViewListCell {
    func configure(count: Int, isRevealed: Bool) {
        var content = UIListContentConfiguration.cell()
        content.text = isRevealed ? String(localized: "Hide \(count) stopped") : String(localized: "\(count) stopped")
        content.textProperties.font = .preferredFont(forTextStyle: .footnote)
        content.textProperties.color = .secondaryLabel
        contentConfiguration = content
        backgroundConfiguration = .clear()
        accessibilityLabel = isRevealed
            ? String(localized: "Hide \(count) stopped agents")
            : String(localized: "Show \(count) stopped agents")
        accessibilityTraits = .button
        accessibilityIdentifier = "agents.stopped"
    }
}
