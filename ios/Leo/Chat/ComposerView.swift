import ComposableArchitecture
import LeoFeatures
import UIKit
import UIKitNavigation
import UniformTypeIdentifiers

/// The thread's input bar: an attach menu (camera, photo library, Files),
/// a growing text view, and a send button that becomes a hold-to-record
/// mic when there is nothing to send. Dragging off the mic cancels.
final class ComposerView: UIView, UITextViewDelegate {
    enum Source { case camera, files, photos }

    /// The mic/send touch target: the 44pt HIG minimum, with the 36pt look kept by insets.
    private static let actionSide: CGFloat = 44
    private static let maximumTextHeight: CGFloat = 140
    private static let chipHeight: CGFloat = 34

    private let store: StoreOf<Composer>
    private let pick: (Source) -> Void
    private let pasteAttachments: ([NSItemProvider]) -> Void
    private let editAnnotated: (ChatFile.ID) -> Void
    private lazy var textView = PasteAwareTextView { [weak self] in self?.pasteAttachments($0) }
    private let placeholder = UILabel()
    private let attachButton = UIButton(type: .system)
    private let actionButton = UIButton(type: .system)
    private var holdStart = CGPoint.zero
    private let hintLabel = UILabel()
    private let chips = UIStackView()
    private let chipScroller = UIScrollView()
    private let recordingLabel = UILabel()
    private var textHeight: NSLayoutConstraint!
    private var chipRowHeight: NSLayoutConstraint!
    private var recordingTimer: Timer?
    private var showsMic = true

    init(
        store: StoreOf<Composer>,
        pick: @escaping (Source) -> Void,
        pasteAttachments: @escaping ([NSItemProvider]) -> Void,
        editAnnotated: @escaping (ChatFile.ID) -> Void = { _ in }
    ) {
        self.store = store
        self.editAnnotated = editAnnotated
        self.pick = pick
        self.pasteAttachments = pasteAttachments
        super.init(frame: .zero)
        backgroundColor = .systemBackground
        build()
        observe { [weak self] in self?.render() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func build() {
        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .secondarySystemBackground
        textView.layer.cornerRadius = 18
        textView.layer.cornerCurve = .continuous
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        textView.isScrollEnabled = false
        textView.delegate = self
        textView.accessibilityIdentifier = "chat.composer.text"
        placeholder.text = String(localized: "Message")
        placeholder.textColor = .placeholderText
        placeholder.font = textView.font
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        textView.addSubview(placeholder)

        attachButton.setImage(UIImage(systemName: "plus.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28)), for: .normal)
        attachButton.accessibilityLabel = String(localized: "Attach")
        attachButton.showsMenuAsPrimaryAction = true
        attachButton.menu = UIMenu(children: [
            UIAction(title: String(localized: "Camera"), image: UIImage(systemName: "camera")) { [weak self] _ in self?.pick(.camera) },
            UIAction(title: String(localized: "Photo Library"), image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in self?.pick(.photos) },
            UIAction(title: String(localized: "Files"), image: UIImage(systemName: "folder")) { [weak self] _ in self?.pick(.files) },
        ])

        var actionConfiguration = UIButton.Configuration.plain()
        actionConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 0, trailing: 0)
        actionButton.configuration = actionConfiguration
        actionButton.addAction(UIAction { [weak self] _ in self?.actionTapped() }, for: .primaryActionTriggered)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
        hold.minimumPressDuration = 0.15
        actionButton.addGestureRecognizer(hold)

        hintLabel.font = .preferredFont(forTextStyle: .footnote)
        hintLabel.textColor = .secondaryLabel
        hintLabel.numberOfLines = 0
        recordingLabel.font = .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .body).pointSize, weight: .medium)
        recordingLabel.textColor = .systemRed
        recordingLabel.isHidden = true

        chips.axis = .horizontal
        chips.spacing = 8
        chips.alignment = .center
        chips.translatesAutoresizingMaskIntoConstraints = false
        chipScroller.showsHorizontalScrollIndicator = false
        chipScroller.addSubview(chips)

        let field = UIStackView(arrangedSubviews: [textView, recordingLabel])
        field.axis = .vertical
        let row = UIStackView(arrangedSubviews: [attachButton, field, actionButton])
        row.alignment = .bottom
        row.spacing = 8
        // The 44pt button's inset (8) stands in for the gap, so the field keeps its width.
        row.setCustomSpacing(0, after: field)
        let column = UIStackView(arrangedSubviews: [hintLabel, chipScroller, row])
        column.axis = .vertical
        column.spacing = 6
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)

        textHeight = textView.heightAnchor.constraint(equalToConstant: 36)
        chipRowHeight = chipScroller.heightAnchor.constraint(equalToConstant: Self.chipHeight)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            column.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
            textHeight,
            placeholder.leadingAnchor.constraint(equalTo: textView.leadingAnchor, constant: 15),
            placeholder.topAnchor.constraint(equalTo: textView.topAnchor, constant: 8),
            attachButton.widthAnchor.constraint(equalToConstant: 36),
            attachButton.heightAnchor.constraint(equalToConstant: 36),
            actionButton.widthAnchor.constraint(equalToConstant: Self.actionSide),
            actionButton.heightAnchor.constraint(equalToConstant: Self.actionSide),
            chipRowHeight,
            chips.topAnchor.constraint(equalTo: chipScroller.contentLayoutGuide.topAnchor),
            chips.bottomAnchor.constraint(equalTo: chipScroller.contentLayoutGuide.bottomAnchor),
            chips.leadingAnchor.constraint(equalTo: chipScroller.contentLayoutGuide.leadingAnchor),
            chips.trailingAnchor.constraint(equalTo: chipScroller.contentLayoutGuide.trailingAnchor),
            chips.heightAnchor.constraint(equalTo: chipScroller.frameLayoutGuide.heightAnchor),
        ])
    }

    private func render() {
        if textView.text != store.text { textView.text = store.text; resizeText() }
        placeholder.isHidden = !store.text.isEmpty
        showsMic = store.outgoing == nil
        let symbol = store.isRecording ? "mic.circle.fill" : (showsMic ? "mic.circle" : "arrow.up.circle.fill")
        actionButton.configuration?.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 28))
        actionButton.tintColor = store.isRecording ? .systemRed : .tintColor
        actionButton.isEnabled = !store.isSending
        actionButton.accessibilityLabel = showsMic ? String(localized: "Hold to record a voice note") : String(localized: "Send")
        actionButton.accessibilityIdentifier = showsMic ? "chat.composer.mic" : "chat.composer.send"
        attachButton.isEnabled = !store.isSending && !store.isRecording

        hintLabel.text = switch store.hint {
        case .failed(let reason): reason
        case .holdToRecord: String(localized: "Hold the mic to record a voice note.")
        case .microphoneDenied: String(localized: "Leo can't use the microphone. Allow it in Settings.")
        case nil: nil
        }
        hintLabel.isHidden = hintLabel.text == nil

        let attachments = store.attachments
        chipScroller.isHidden = attachments.isEmpty
        chipRowHeight.constant = attachments.contains { $0.annotated != nil } ? AnnotatedChipView.height : Self.chipHeight
        chips.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for file in attachments {
            if file.annotated != nil {
                chips.addArrangedSubview(annotatedChip(file))
                continue
            }
            var configuration = UIButton.Configuration.gray()
            configuration.title = file.filename
            configuration.image = UIImage(systemName: "xmark.circle.fill")
            configuration.imagePlacement = .trailing
            configuration.imagePadding = 4
            configuration.cornerStyle = .capsule
            configuration.buttonSize = .small
            configuration.titleLineBreakMode = .byTruncatingMiddle
            let chip = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                self?.store.send(.removeAttachmentTapped(file.id))
            })
            chip.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
            chip.heightAnchor.constraint(equalToConstant: Self.chipHeight).isActive = true
            chip.accessibilityLabel = String(localized: "Remove \(file.filename)")
            chips.addArrangedSubview(chip)
        }

        if case .recording(_, let startedAt) = store.recording {
            textView.isHidden = true
            recordingLabel.isHidden = false
            startTimer(from: startedAt)
        } else {
            textView.isHidden = false
            recordingLabel.isHidden = true
            recordingTimer?.invalidate()
            recordingTimer = nil
        }
    }

    private func annotatedChip(_ file: ChatFile) -> UIView {
        let chip = AnnotatedChipView(
            file: file, scale: traitCollection.displayScale,
            edit: { [weak self] in self?.editAnnotated(file.id) },
            remove: { [weak self] in self?.store.send(.removeAttachmentTapped(file.id)) }
        )
        // The upload in flight owns the file.
        chip.editButton.isEnabled = !store.isSending
        return chip
    }

    private func startTimer(from start: Date) {
        guard recordingTimer == nil else { return }
        recordingStart = start
        updateRecordingLabel()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRecordingLabel() }
        }
    }

    private var recordingStart = Date()

    private func updateRecordingLabel() {
        let elapsed = Date().timeIntervalSince(recordingStart)
        recordingLabel.text = String(localized: "● \(ChatPresentation.duration(elapsed)) — slide left to cancel")
    }

    private func actionTapped() {
        if showsMic {
            store.send(.micTapped)
        } else {
            store.send(.sendButtonTapped)
        }
    }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        guard showsMic || store.isRecording else { return }
        switch recognizer.state {
        case .began:
            holdStart = recognizer.location(in: self)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            store.send(.recordButtonPressed)
        case .changed:
            if RecordingGesture.shouldCancel(start: holdStart, current: recognizer.location(in: self)) {
                recognizer.state = .cancelled
            }
        case .ended:
            store.send(.recordButtonReleased)
        case .cancelled, .failed:
            store.send(.recordButtonCancelled)
        default:
            break
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        store.send(.binding(.set(\.text, textView.text)))
        resizeText()
    }

    private func resizeText() {
        let fitting = textView.sizeThatFits(CGSize(width: textView.bounds.width, height: .greatestFiniteMagnitude)).height
        textView.isScrollEnabled = fitting > Self.maximumTextHeight
        textHeight.constant = min(max(fitting, 36), Self.maximumTextHeight)
    }

    func focus() { textView.becomeFirstResponder() }
}

/// A text view that also pastes images and copied files as attachments.
/// Text on the pasteboard always wins, so a web-page copy (text plus an
/// image) pastes as text; only an image-only or file-only paste attaches.
final class PasteAwareTextView: UITextView {
    private let pasteAttachments: ([NSItemProvider]) -> Void

    init(pasteAttachments: @escaping ([NSItemProvider]) -> Void) {
        self.pasteAttachments = pasteAttachments
        super.init(frame: .zero, textContainer: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Whether the pasteboard may hold something to attach, judged without reading
    /// it (reading prompts for permission). Text always pastes as text, and so
    /// does a copied web link; a file copied in Files carries its own content
    /// type, or a file URL.
    private var pasteboardMayHoldAttachment: Bool {
        let board = UIPasteboard.general
        guard !board.hasStrings, board.numberOfItems > 0 else { return false }
        return !board.hasURLs || board.contains(pasteboardTypes: [UTType.fileURL.identifier])
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), pasteboardMayHoldAttachment { return true }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        // Rich text or a link with no plain string carries no attachment: paste it as text.
        guard pasteboardMayHoldAttachment else { return super.paste(sender) }
        let providers = UIPasteboard.general.itemProviders
        guard providers.contains(where: { AttachmentPickerDelegate.attachmentType(of: $0) != nil }) else {
            return super.paste(sender)
        }
        pasteAttachments(providers)
    }
}
