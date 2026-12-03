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
    private let badgeContainer = UIView()
    private var badgeView: BadgeView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        symbolView.setContentHuggingPriority(.required, for: .horizontal)
        symbolView.setContentCompressionResistancePriority(.required, for: .horizontal)
        nameLabel.font = .preferredFont(forTextStyle: .subheadline)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.lineBreakMode = .byTruncatingTail
        let stack = UIStackView(arrangedSubviews: [symbolView, nameLabel, badgeContainer])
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

    func configure(agent: Agent, now: Date = Date()) {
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
        badgeView?.removeFromSuperview()
        badgeView = nil
        badgeContainer.isHidden = !agent.priority.needsAttention
        if agent.priority.needsAttention {
            let view = BadgeView(text: agent.badge.label, tint: agent.badge.tint)
            view.translatesAutoresizingMaskIntoConstraints = false
            badgeContainer.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: badgeContainer.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: badgeContainer.trailingAnchor),
                view.topAnchor.constraint(equalTo: badgeContainer.topAnchor),
                view.bottomAnchor.constraint(equalTo: badgeContainer.bottomAnchor),
            ])
            badgeView = view
        }
        contentView.alpha = agent.isStopped ? Self.dimmedAlpha : 1

        isAccessibilityElement = true
        accessibilityIdentifier = "agent.\(agent.name)"
        accessibilityLabel = agent.displayName
        accessibilityValue = [agent.badge.label, style.bar?.displayName, agent.progress(now: now)?.spokenValue].compactMap { $0 }.joined(separator: ", ")
        accessibilityTraits = .button
    }
}
