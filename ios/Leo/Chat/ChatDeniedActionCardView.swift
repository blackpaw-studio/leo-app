import LeoKit
import UIKit

/// The body of a card for an action auto mode blocked: why, and the full tool
/// input in a monospaced, selectable block. The input is exactly what Approve
/// permits, so it is never truncated: a long one scrolls inside its block.
final class ChatDeniedActionCardView: UIStackView {
    static let inputMaxHeight: CGFloat = 240
    private static let inputInset: CGFloat = 8

    private let header = UILabel()
    private let reason = UILabel()
    private let scroll = UIScrollView()
    /// The input as shown: read-only, selectable, no line limit.
    let inputTextView = UITextView()
    /// The block that scrolls; capped at `inputMaxHeight`.
    var inputScrollView: UIScrollView { scroll }

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        spacing = 6
        header.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
        header.textColor = .label
        header.numberOfLines = 0
        header.adjustsFontForContentSizeCategory = true
        header.accessibilityIdentifier = "chat.denied.header"
        reason.font = .preferredFont(forTextStyle: .footnote)
        reason.textColor = .secondaryLabel
        reason.numberOfLines = 0
        reason.adjustsFontForContentSizeCategory = true
        reason.accessibilityIdentifier = "chat.denied.reason"
        configureInput()
        [header, reason, scroll].forEach(addArrangedSubview)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ card: LeoDeniedActionCard) {
        header.text = LeoDeniedActionCard.header
        reason.text = card.reason
        reason.isHidden = card.reason == nil
        inputTextView.text = card.input
    }

    /// A non-scrolling text view inside a scroll view that hugs it up to the cap,
    /// so the cell sizes with Auto Layout and a long input scrolls.
    private func configureInput() {
        inputTextView.isEditable = false
        inputTextView.isSelectable = true
        inputTextView.isScrollEnabled = false
        inputTextView.backgroundColor = .clear
        inputTextView.textContainerInset = UIEdgeInsets(top: Self.inputInset, left: Self.inputInset, bottom: Self.inputInset, right: Self.inputInset)
        inputTextView.textContainer.lineFragmentPadding = 0
        inputTextView.textContainer.maximumNumberOfLines = 0
        inputTextView.textContainer.lineBreakMode = .byWordWrapping
        inputTextView.textColor = .label
        inputTextView.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 13, weight: .regular))
        inputTextView.adjustsFontForContentSizeCategory = true
        inputTextView.accessibilityIdentifier = "chat.denied.input"
        inputTextView.translatesAutoresizingMaskIntoConstraints = false
        // The text keeps its full height; only the scroller around it is capped.
        inputTextView.setContentCompressionResistancePriority(.required, for: .vertical)

        scroll.backgroundColor = .systemBackground
        scroll.layer.cornerRadius = 8
        scroll.layer.borderWidth = 1
        scroll.layer.borderColor = UIColor.separator.cgColor
        scroll.alwaysBounceVertical = false
        scroll.addSubview(inputTextView)
        let hug = scroll.heightAnchor.constraint(equalTo: inputTextView.heightAnchor)
        hug.priority = .defaultHigh
        NSLayoutConstraint.activate([
            inputTextView.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            inputTextView.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            inputTextView.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            inputTextView.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            inputTextView.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            scroll.heightAnchor.constraint(lessThanOrEqualToConstant: Self.inputMaxHeight),
            hug
        ])
    }
}
