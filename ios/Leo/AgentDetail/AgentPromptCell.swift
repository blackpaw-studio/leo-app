import UIKit

/// The agent detail's one-line prompt box: a text field and a Send button;
/// Return sends too (B-496). Multi-line editing is out of scope.
final class AgentPromptCell: UICollectionViewCell, UITextFieldDelegate {
    private let field = UITextField()
    private let sendButton = UIButton(configuration: .plain())
    private var onChange: (String) -> Void = { _ in }
    private var onSend: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.borderStyle = .none
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.returnKeyType = .send
        field.enablesReturnKeyAutomatically = true
        field.autocorrectionType = .default
        field.delegate = self
        field.accessibilityIdentifier = "agent.prompt.field"
        field.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            onChange(field.text ?? "")
        }, for: .editingChanged)

        sendButton.configuration = Self.sendConfiguration(isSending: false)
        sendButton.accessibilityLabel = String(localized: "Send")
        sendButton.accessibilityIdentifier = "agent.prompt.send"
        sendButton.addAction(UIAction { [weak self] _ in self?.onSend() }, for: .primaryActionTriggered)
        sendButton.setContentHuggingPriority(.required, for: .horizontal)

        let stack = UIStackView(arrangedSubviews: [field, sendButton])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.layoutMarginsGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.layoutMarginsGuide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.layoutMarginsGuide.trailingAnchor),
            sendButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        var background = UIBackgroundConfiguration.listGroupedCell()
        background.backgroundColor = .secondarySystemGroupedBackground
        backgroundConfiguration = background
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The text is only replaced when it differs from the draft, so a refresh
    /// mid-typing neither moves the cursor nor disturbs composition.
    func configure(
        draft: String, agentName: String, isEnabled: Bool, canSend: Bool, isSending: Bool,
        onChange: @escaping (String) -> Void, onSend: @escaping () -> Void
    ) {
        self.onChange = onChange
        self.onSend = onSend
        field.placeholder = String(localized: "Message \(agentName)")
        if field.text != draft { field.text = draft }
        field.isEnabled = isEnabled && !isSending
        sendButton.configuration = Self.sendConfiguration(isSending: isSending)
        sendButton.isEnabled = canSend
    }

    private static func sendConfiguration(isSending: Bool) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "arrow.up.circle.fill")
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 28)
        configuration.showsActivityIndicator = isSending
        return configuration
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if sendButton.isEnabled { onSend() }
        return false
    }
}
