import LeoFeatures
import LeoKit
import UIKit

/// An Agents grid tile: the row's emoji tile (initials with no emoji; the
/// agent color as an outline; the status dot) over a one-line name, since iOS
/// has no tooltip. Stopped agents are dimmed.
final class AgentTileCell: UICollectionViewCell {
    static let width: CGFloat = 76
    private static let dimmedAlpha: CGFloat = 0.5

    private let imageView = UIImageView()
    private let nameLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .center
        imageView.setContentHuggingPriority(.required, for: .vertical)
        nameLabel.font = .preferredFont(forTextStyle: .caption1)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textAlignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.numberOfLines = 1
        let stack = UIStackView(arrangedSubviews: [imageView, nameLabel])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 2
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: contentView.bottomAnchor, constant: -6),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -2),
        ])
        var selected = UIBackgroundConfiguration.clear()
        selected.cornerRadius = 14
        selected.backgroundColor = .tertiarySystemFill
        configurationUpdateHandler = { cell, state in
            cell.backgroundConfiguration = state.isSelected || state.isHighlighted ? selected : .clear()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(agent: Agent) {
        let style = agent.rowStyle
        let glyph = agent.appearance?.emoji ?? agent.initials
        let tint = agent.badge.tint
        imageView.image = AgentRowTile.image(emoji: glyph, statusTint: tint, accent: style.bar?.uiColor)
        nameLabel.text = agent.displayName
        nameLabel.textColor = .label
        let dim = agent.isStopped ? Self.dimmedAlpha : 1
        imageView.alpha = dim
        nameLabel.alpha = dim

        isAccessibilityElement = true
        accessibilityIdentifier = "agent.\(agent.name)"
        accessibilityLabel = agent.displayName
        accessibilityValue = [agent.badge.label, style.bar?.displayName].compactMap { $0 }.joined(separator: ", ")
        accessibilityTraits = .button
    }
}

/// A header cell that stacks the daemon's line (name and status) over a
/// section's name, so a daemon's first block can carry both.
final class AgentListHeaderCell: UICollectionViewListCell {
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        // A list cell outside a list section would otherwise fill with the list cell's own background.
        backgroundConfiguration = .clear()
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ header: AgentsListSection.Header) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if header.showsDaemon { stack.addArrangedSubview(UIListContentView(configuration: Self.daemonLine(header))) }
        if let heading = header.heading { stack.addArrangedSubview(UIListContentView(configuration: Self.headingLine(heading, afterDaemon: header.showsDaemon))) }
    }

    private static func daemonLine(_ header: AgentsListSection.Header) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.prominentInsetGroupedHeader()
        content.text = header.daemon.name
        content.secondaryText = header.connection.label
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .footnote)
        content.secondaryTextProperties.color = header.connection.isConnected ? .secondaryLabel : header.connection.tint
        content.prefersSideBySideTextAndSecondaryText = true
        content.image = UIImage(systemName: "circle.fill")
        content.imageProperties.tintColor = header.connection.tint
        content.imageProperties.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 9)
        content.imageToTextPadding = 6
        return content
    }

    private static func headingLine(_ heading: AgentsListSection.Heading, afterDaemon: Bool) -> UIListContentConfiguration {
        var content = UIListContentConfiguration.groupedHeader()
        content.text = switch heading {
        case .section(let name): name
        case .other: String(localized: "Other")
        }
        content.textProperties.font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        content.textProperties.color = .secondaryLabel
        if afterDaemon { content.directionalLayoutMargins.top = 4 }
        return content
    }
}
