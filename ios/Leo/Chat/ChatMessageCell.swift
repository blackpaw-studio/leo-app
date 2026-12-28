import LeoFeatures
import LeoKit
import UIKit

/// One chat message: a bubble (the agent's on the leading side, yours on
/// the trailing side), a full-width card for task output, or a centered
/// line for system notes. Carries attachments, an open prompt's answer
/// controls and, on task cards, a reply button. An `ask` that
/// follows up the agent's post sits tight under it.
final class ChatMessageCell: UICollectionViewCell, UIContextMenuInteractionDelegate {
    enum Event {
        /// An option tapped in an open prompt.
        case choice(String)
        /// The prompt's free text changed.
        case text(String)
        case submit
        /// "Reply instead" on a button prompt: focuses the composer.
        case replyInstead
        /// An option of a questions card tapped.
        case questionChoice(questionID: String, value: String)
        /// A questions card's "Other…" text changed.
        case questionText(questionID: String, String)
        case questionsSubmit
        /// "Answer in terminal" on a questions card.
        case questionsDismiss
        /// Annotate, from an image's long-press menu.
        case annotate(LeoChatAttachment)
        case openAttachment(LeoChatAttachment)
        case playVoice(LeoChatAttachment)
        case reply
    }

    struct Model {
        let message: LeoChatMessage
        let isAnswering: Bool
        let draft: LeoChatAskDraft
        /// A questions card's draft and refused-answer reason; nil on other messages.
        let questionsDraft: LeoChatQuestionsDraft?
        let questionsError: String?
        let position: LeoChatTranscript.GroupPosition
        /// The gap above this cell, from `LeoChatTranscript.spacing`.
        let topSpacing: CGFloat
        let files: [String: ChatThread.AttachmentFile]
        let playingAttachmentID: String?
    }

    private let bubble = ChatBubbleView()
    private let stack = UIStackView()
    private let header = UILabel()
    private let body = ChatMessageBodyView()
    private let deniedCard = ChatDeniedActionCardView()
    private let footer = UILabel()
    /// A failed send's "Not delivered": under the bubble, not in it, so the
    /// red reads against the page rather than the accent fill.
    private let failureFooter = UILabel()
    /// Kept across reconfigures (see `ChatAskControls`).
    private let askControls = ChatAskControls()
    private let questionsCard = ChatQuestionsCard()
    private var keptViews: [UIView] { [askControls, questionsCard] }
    private var top: NSLayoutConstraint!
    private var leading: NSLayoutConstraint!
    private var trailing: NSLayoutConstraint!
    private var centered: NSLayoutConstraint!
    private var bubbleBottom: NSLayoutConstraint!
    /// Caps an agent's bubble at 82% of the row; a questions card takes the full width.
    private var bubbleWidthCap: NSLayoutConstraint!
    private var failureConstraints: [NSLayoutConstraint] = []
    private var onEvent: (Event) -> Void = { _ in }

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubble.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(bubble)
        stack.axis = .vertical
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        bubble.addSubview(stack)
        for label in [header, footer] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }
        header.font = .preferredFont(forTextStyle: .caption1).withWeight(.semibold)
        header.textColor = .secondaryLabel
        footer.font = .preferredFont(forTextStyle: .caption2)
        footer.textColor = .secondaryLabel
        leading = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12)
        trailing = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12)
        centered = bubble.centerXAnchor.constraint(equalTo: contentView.centerXAnchor)
        failureFooter.translatesAutoresizingMaskIntoConstraints = false
        failureFooter.numberOfLines = 0
        failureFooter.textAlignment = .right
        failureFooter.adjustsFontForContentSizeCategory = true
        failureFooter.isHidden = true
        contentView.addSubview(failureFooter)
        top = bubble.topAnchor.constraint(equalTo: contentView.topAnchor)
        bubbleBottom = bubble.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        failureConstraints = [
            failureFooter.topAnchor.constraint(equalTo: bubble.bottomAnchor, constant: Self.failureGap),
            failureFooter.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            failureFooter.trailingAnchor.constraint(equalTo: bubble.trailingAnchor),
            failureFooter.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 12)
        ]
        bubbleWidthCap = bubble.widthAnchor.constraint(lessThanOrEqualTo: contentView.widthAnchor, multiplier: 0.82)
        NSLayoutConstraint.activate([
            top,
            bubbleBottom,
            bubbleWidthCap,
            bubble.leadingAnchor.constraint(greaterThanOrEqualTo: contentView.leadingAnchor, constant: 12),
            bubble.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: bubble.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: bubble.bottomAnchor, constant: -9),
            stack.leadingAnchor.constraint(equalTo: bubble.leadingAnchor, constant: 13),
            stack.trailingAnchor.constraint(equalTo: bubble.trailingAnchor, constant: -13)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ model: Model, onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        askControls.onEvent = onEvent
        questionsCard.onEvent = onEvent
        let message = model.message
        layout(for: message, position: model.position)
        top.constant = model.topSpacing
        accessibilityIdentifier = "chat.message.\(message.id)"
        let views = contentViews(model)
        showFailureFooter(Self.failureFooterText(for: model))
        // Everything is rebuilt but the ask controls and questions card,
        // which stay in place so a focused text field keeps the keyboard.
        let kept = keptViews
        stack.arrangedSubviews.filter { view in !kept.contains { $0 === view } }.forEach { $0.removeFromSuperview() }
        guard let split = views.firstIndex(where: { view in kept.contains { $0 === view } }) else {
            kept.forEach { $0.removeFromSuperview() }
            views.forEach(stack.addArrangedSubview)
            return
        }
        kept.filter { $0 !== views[split] }.forEach { $0.removeFromSuperview() }
        if views[split].superview !== stack { stack.addArrangedSubview(views[split]) }
        for (index, view) in views[..<split].enumerated() { stack.insertArrangedSubview(view, at: index) }
        views[(split + 1)...].forEach(stack.addArrangedSubview)
    }

    /// The bubble's contents, top to bottom.
    private func contentViews(_ model: Model) -> [UIView] {
        let message = model.message
        var views: [UIView] = []
        if message.kind == .task {
            header.text = "\(message.task ?? String(localized: "Task")) · \(ChatPresentation.time(message.ts))"
            views.append(header)
        } else if let denied = LeoDeniedActionCard(message: message) {
            // The card shows the exact tool input, so the message text (which repeats it) is left out.
            deniedCard.configure(denied)
            views.append(deniedCard)
        } else if message.kind == .permission {
            header.text = String(localized: "Permission request")
            views.append(header)
        }

        let text = message.displayText
        if !text.isEmpty, !message.isDeniedAction {
            let isMine = Self.isMine(message)
            body.show(text, isMine: isMine, isSystem: message.kind == .system)
            views.append(body)
        }

        views += message.attachments.map { view(for: $0, model: model) }
        views += promptViews(model)
        if message.kind == .task { views.append(linkButton(String(localized: "Reply")) { $0(.reply) }) }

        // The time closes a group; a delivery problem shows wherever it happens.
        let endsGroup = model.position == .single || model.position == .last
        let hasProblem = message.isFailed || message.isPending
        let state = endsGroup || hasProblem ? ChatPresentation.stateLine(message) : nil
        if message.kind != .system, message.kind != .task, endsGroup || hasProblem, !Self.failsOutsideBubble(message) {
            footer.text = [endsGroup ? message.senderCaption : nil, endsGroup ? ChatPresentation.time(message.ts) : nil, state]
                .compactMap { $0 }.joined(separator: " · ")
            footer.textColor = Self.isMine(message) ? Self.onTintSecondary : .secondaryLabel
            footer.textAlignment = message.direction == .inbound ? .right : .left
            views.append(footer)
        }
        return views
    }

    /// Your own failed send reports under the bubble, in red; white-on-accent
    /// inside it would look just like "Delivered".
    private static func failsOutsideBubble(_ message: LeoChatMessage) -> Bool {
        message.isFailed && isMine(message)
    }

    private static func failureFooterText(for model: Model) -> NSAttributedString? {
        guard failsOutsideBubble(model.message) else { return nil }
        let font = UIFont.preferredFont(forTextStyle: .caption2)
        let text = NSMutableAttributedString()
        let icon = NSTextAttachment(image: UIImage(systemName: "exclamationmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(font: font))?.withTintColor(.systemRed, renderingMode: .alwaysOriginal) ?? UIImage())
        text.append(NSAttributedString(attachment: icon))
        let endsGroup = model.position == .single || model.position == .last
        let line = [String(localized: "Not delivered"), endsGroup ? ChatPresentation.time(model.message.ts) : nil].compactMap { $0 }.joined(separator: " · ")
        text.append(NSAttributedString(string: " \(line)"))
        text.addAttributes([.font: font, .foregroundColor: UIColor.systemRed], range: NSRange(location: 1, length: text.length - 1))
        return text
    }

    private func showFailureFooter(_ text: NSAttributedString?) {
        failureFooter.attributedText = text
        failureFooter.isHidden = text == nil
        bubbleBottom.isActive = text == nil
        if text == nil {
            NSLayoutConstraint.deactivate(failureConstraints)
        } else {
            NSLayoutConstraint.activate(failureConstraints)
        }
    }

    private static let failureGap: CGFloat = 3

    /// The ask's text field while it is being edited, in `view`'s coordinates.
    func focusedTextFrame(in view: UIView) -> CGRect? {
        if askControls.superview != nil, let frame = askControls.focusedTextFrame(in: view) { return frame }
        return questionsCard.superview == nil ? nil : questionsCard.focusedTextFrame(in: view)
    }

    /// Your own bubbles are filled with the accent, so their contents are white.
    private static let onTint = UIColor.white
    private static let onTintSecondary = UIColor.white.withAlphaComponent(0.8)
    private static let chipBackground = UIColor.white.withAlphaComponent(0.2)
    private static let taskCardRadius: CGFloat = 18

    /// Decoded chat thumbnails, cached by file and display scale.
    private static let thumbnails = LeoChatThumbnailLoader.shared

    private static func isMine(_ message: LeoChatMessage) -> Bool {
        message.direction == .inbound && message.kind != .system && message.kind != .task
    }

    private func layout(for message: LeoChatMessage, position: LeoChatTranscript.GroupPosition) {
        NSLayoutConstraint.deactivate([leading, trailing, centered])
        bubble.fillsWithTint = false
        // A questions card needs the room: the whole row, not 82% of it.
        let isWide = message.input?.kind == .questions && message.direction == .outbound
        bubbleWidthCap.isActive = !isWide
        switch (message.kind, message.direction) {
        case (.system, _):
            bubble.style = .plain
            centered.isActive = true
        case (.task, _):
            bubble.style = .card(radius: Self.taskCardRadius)
            bubble.fillColor = .secondarySystemGroupedBackground
            NSLayoutConstraint.activate([leading, trailing])
        case (_, .inbound):
            bubble.style = .bubble(.trailing, position)
            bubble.fillsWithTint = true
            trailing.isActive = true
        case (_, .outbound):
            bubble.style = .bubble(.leading, position)
            bubble.fillColor = .secondarySystemBackground
            leading.isActive = true
            trailing.isActive = isWide
        }
    }

    /// An open prompt's controls; a closed one's outcome.
    private func promptViews(_ model: Model) -> [UIView] {
        let message = model.message
        guard let input = message.answerInput else { return [] }
        if input.kind == .questions, let state = message.questionsCard {
            questionsCard.configure(ChatQuestionsCard.Model(
                message: message, questions: input.questions,
                draft: model.questionsDraft ?? LeoChatQuestionsDraft(questions: input.questions),
                state: state, error: model.questionsError, isAnswering: model.isAnswering
            ))
            return [questionsCard]
        }
        if message.isOpen {
            askControls.configure(ChatAskControls.Model(message: message, input: input, draft: model.draft, isAnswering: model.isAnswering))
            return [askControls]
        }
        let status = UILabel()
        status.font = .preferredFont(forTextStyle: .footnote).withWeight(.semibold)
        status.textColor = .secondaryLabel
        status.numberOfLines = 0
        status.text = LeoChatClosedLabel.text(for: message)
        return status.text == nil ? [] : [status]
    }

    private func view(for attachment: LeoChatAttachment, model: Model) -> UIView {
        guard attachment.available else {
            let label = UILabel()
            label.font = .preferredFont(forTextStyle: .footnote)
            label.textColor = Self.isMine(model.message) ? Self.onTintSecondary : .secondaryLabel
            label.text = String(localized: "\(attachment.filename) (no longer stored)")
            return label
        }
        let file = model.files[attachment.id]
        if attachment.isImage {
            // Sized from the file's own pixels, not the thumbnail, so a tall image isn't judged by a squeezed one.
            if case .loaded(let url) = file, let pixels = LeoChatImageLayout.pixelSize(ofImageAt: url) {
                // A cell not yet in a window can report 0; the window's screen is the better source, and the loader sanitizes the rest.
                let scale = window?.screen.scale ?? traitCollection.displayScale
                let imageView = UIImageView()
                if let thumbnail = Self.thumbnails.cached(for: url, scale: scale) {
                    imageView.image = UIImage(cgImage: thumbnail.image, scale: scale, orientation: .up)
                } else {
                    // Decoded off the main thread; the frame is already sized from the file's header, so nothing shifts.
                    imageView.backgroundColor = .tertiarySystemFill
                    Task { [weak imageView] in
                        guard let thumbnail = await Self.thumbnails.thumbnail(for: url, scale: scale) else { return }
                        imageView?.image = UIImage(cgImage: thumbnail.image, scale: scale, orientation: .up)
                    }
                }
                imageView.contentMode = .scaleAspectFill
                imageView.layer.cornerRadius = 12
                imageView.clipsToBounds = true
                imageView.isUserInteractionEnabled = true
                // A cropped frame (see LeoChatImageLayout) of fixed height. It is at least readable wide but
                // fills the bubble, so a caption beside it keeps room; never pinned, so a narrow cell still fits.
                let frame = LeoChatImageLayout.frameSize(for: pixels)
                imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                imageView.setContentHuggingPriority(.defaultLow, for: .horizontal)
                imageView.widthAnchor.constraint(greaterThanOrEqualToConstant: frame.width).withPriority(.defaultHigh + 1).isActive = true
                imageView.widthAnchor.constraint(equalToConstant: frame.width).withPriority(.defaultHigh - 1).isActive = true
                imageView.heightAnchor.constraint(equalToConstant: frame.height).isActive = true
                imageView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(imageTapped(_:))))
                imageView.accessibilityLabel = attachment.filename
                imageView.accessibilityIdentifier = "chat.image.\(attachment.id)"
                imageView.accessibilityTraits = [.image, .button]
                imageView.isAccessibilityElement = true
                tappedAttachments[ObjectIdentifier(imageView)] = attachment
                if AnnotatableFiles.shared.contains(url) {
                    imageView.addInteraction(UIContextMenuInteraction(delegate: self))
                    imageView.accessibilityCustomActions = [annotateAccessibilityAction(attachment)]
                }
                return imageView
            }
        }
        if attachment.isAudio {
            let isPlaying = model.playingAttachmentID == attachment.id
            var configuration = chipConfiguration(model.message, base: .tinted())
            configuration.image = UIImage(systemName: isPlaying ? "pause.fill" : "play.fill")
            configuration.title = isPlaying ? String(localized: "Playing") : String(localized: "Voice note")
            configuration.imagePadding = 8
            configuration.cornerStyle = .capsule
            configuration.showsActivityIndicator = file == .loading
            return UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onEvent(.playVoice(attachment)) })
        }
        var configuration = chipConfiguration(model.message, base: .gray())
        configuration.image = UIImage(systemName: attachment.isImage ? "photo" : "doc")
        configuration.title = attachment.filename
        configuration.subtitle = ByteCountFormatter.string(fromByteCount: Int64(attachment.bytes), countStyle: .file)
        configuration.imagePadding = 8
        configuration.showsActivityIndicator = file == .loading
        configuration.titleLineBreakMode = .byTruncatingMiddle
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in self?.onEvent(.openAttachment(attachment)) })
        button.contentHorizontalAlignment = .leading
        button.accessibilityIdentifier = "chat.file.\(attachment.id)"
        return button
    }

    /// `base` in an agent's bubble; white on a translucent white in yours.
    private func chipConfiguration(_ message: LeoChatMessage, base: UIButton.Configuration) -> UIButton.Configuration {
        guard Self.isMine(message) else { return base }
        var configuration = UIButton.Configuration.plain()
        configuration.baseForegroundColor = Self.onTint
        configuration.background.backgroundColor = Self.chipBackground
        return configuration
    }

    private var tappedAttachments: [ObjectIdentifier: LeoChatAttachment] = [:]

    @objc private func imageTapped(_ recognizer: UITapGestureRecognizer) {
        guard let view = recognizer.view, let attachment = tappedAttachments[ObjectIdentifier(view)] else { return }
        onEvent(.openAttachment(attachment))
    }

    private func annotateAccessibilityAction(_ attachment: LeoChatAttachment) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: String(localized: "Annotate")) { [weak self] _ in
            self?.onEvent(.annotate(attachment))
            return true
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let view = interaction.view, let attachment = tappedAttachments[ObjectIdentifier(view)] else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            let annotate = UIAction(title: String(localized: "Annotate"), image: UIImage(systemName: "pencil.tip.crop.circle")) { _ in
                self?.onEvent(.annotate(attachment))
            }
            annotate.accessibilityIdentifier = "chat.image.annotate"
            return UIMenu(children: [annotate])
        })
    }

    private func linkButton(_ title: String, _ event: @escaping ((Event) -> Void) -> Void) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.contentInsets = .zero
        configuration.buttonSize = .small
        let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            event(onEvent)
        })
        button.contentHorizontalAlignment = .leading
        return button
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        tappedAttachments = [:]
        onEvent = { _ in }
    }
}

private extension NSLayoutConstraint {
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
