import LeoFeatures
import LeoKit
import UIKit

/// A Chips grid cell and a Focus helper: a capsule with the agent's status
/// symbol and one-line name. Stopped agents are dimmed.
final class AgentChipCell: UICollectionViewCell {
    static let height: CGFloat = 44
    private static let dimmedAlpha: CGFloat = 0.5

    private let symbolView = UIImageView()
    private let nameLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        symbolView.setContentHuggingPriority(.required, for: .horizontal)
        symbolView.setContentCompressionResistancePriority(.required, for: .horizontal)
        nameLabel.font = .preferredFont(forTextStyle: .subheadline)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.lineBreakMode = .byTruncatingTail
        let stack = UIStackView(arrangedSubviews: [symbolView, nameLabel])
        stack.spacing = 8
        stack.alignment = .center
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -14),
            contentView.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.height),
        ])
        configurationUpdateHandler = { cell, state in
            var background = UIBackgroundConfiguration.listGroupedCell().updated(for: state)
            background.cornerRadius = Self.height / 2
            cell.backgroundConfiguration = background
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(agent: Agent) {
        let style = agent.rowStyle
        switch style.leading {
        case .status(let symbol, let tint):
            symbolView.image = UIImage(systemName: symbol)
            symbolView.tintColor = tint
        case .tile(_, let statusTint):
            symbolView.image = UIImage(systemName: "circle.fill")
            symbolView.tintColor = statusTint
        }
        symbolView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline)
        nameLabel.text = agent.displayName
        nameLabel.textColor = .label
        contentView.alpha = agent.isStopped ? Self.dimmedAlpha : 1

        isAccessibilityElement = true
        accessibilityIdentifier = "agent.\(agent.name)"
        accessibilityLabel = agent.displayName
        accessibilityValue = [agent.badge.label, style.bar?.displayName].compactMap { $0 }.joined(separator: ", ")
        accessibilityTraits = .button
    }
}
