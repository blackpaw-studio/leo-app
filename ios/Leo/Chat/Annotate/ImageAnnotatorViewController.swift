import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit
import UIKitNavigation

/// The full-screen annotation editor: tools and finishing in bars above and
/// below the image, so nothing covers it.
///
/// It presents `.overFullScreen`, like the image viewer: the chat underneath
/// keeps counting as viewed.
final class ImageAnnotatorViewController: UIViewController, UITextFieldDelegate, UIGestureRecognizerDelegate {
    /// Where the editor goes when its state is gone.
    enum Exit { case toOrigin, toThread }

    private static let margin: CGFloat = 16
    private static let spacing: CGFloat = 10

    let canvas: ImageAnnotationCanvasView
    let closeButton = AnnotatorBarButton(symbol: "xmark", label: String(localized: "Close"), identifier: "chat.annotate.close")
    let undoButton = AnnotatorBarButton(symbol: "arrow.uturn.backward", label: String(localized: "Undo"), identifier: "chat.annotate.undo", style: .plain)
    let redoButton = AnnotatorBarButton(symbol: "arrow.uturn.forward", label: String(localized: "Redo"), identifier: "chat.annotate.redo", style: .plain)
    let clearButton = AnnotatorBarButton(title: String(localized: "Clear All"), identifier: "chat.annotate.clear")
    let toolBar = AnnotatorToolBar()
    let captionField = AnnotatorCaptionField()
    let sendButton = AnnotatorBarButton(title: String(localized: "Send"), identifier: "chat.annotate.send", style: .prominent)
    let addButton: AnnotatorBarButton
    let errorLabel = UILabel()
    /// Runs once the editor is off screen.
    var onDismissed: () -> Void = {}

    @UIBindable private var store: StoreOf<ImageAnnotator>
    /// nil while the editor is open; then where to go.
    private let exit: () -> Exit?
    private let loadImage: (URL) async -> CGImage?
    private let topBar = UIStackView()
    private let bottomBar = UIStackView()
    private let captionRow = UIStackView()
    private let errorRow = UIStackView()
    private let topSpacers = [UIView(), UIView()]
    private let spinner = UIActivityIndicatorView(style: .large)
    private let captionSpacer = UIView()
    private lazy var undoRedoGroup = AnnotatorButtonGroup([undoButton, redoButton])
    private lazy var captionDismissal = UITapGestureRecognizer(target: self, action: #selector(dismissCaption))
    private var isWide: Bool?
    private var isLeaving = false

    init(
        store: StoreOf<ImageAnnotator>, exit: @escaping () -> Exit? = { nil },
        loadImage: @escaping (URL) async -> CGImage? = { await ImageAnnotationSource.displayImage($0) }
    ) {
        self.store = store
        self.exit = exit
        self.loadImage = loadImage
        canvas = ImageAnnotationCanvasView(editing: store.editing)
        // A composer attachment has one way out, so it takes the filled style.
        addButton = AnnotatorBarButton(
            title: store.offersSend ? String(localized: "Add to Message") : String(localized: "Update"),
            identifier: "chat.annotate.add", style: store.offersSend ? .capsule : .prominent
        )
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
        // Over the full screen, the status bar otherwise follows what is underneath.
        modalPresentationCapturesStatusBarAppearance = true
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        // Room for large text, short of pushing the bars off a small phone.
        view.maximumContentSizeCategory = .extraExtraExtraLarge
        connectControls()
        buildLayout()
        captionDismissal.isEnabled = false
        captionDismissal.delegate = self
        view.addGestureRecognizer(captionDismissal)
        present(item: $store.scope(state: \.discardPrompt, action: \.discardPrompt)) {
            let alert = UIAlertController(store: $0)
            alert.overrideUserInterfaceStyle = .dark
            return alert
        }
        observe { [weak self] in self?.leaveIfClosed() }
        observe { [weak self] in self?.render() }
        loadSource()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Closed while the presentation was still running.
        leaveIfClosed()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        arrange(isWide: view.bounds.width >= AnnotatorStyle.wideLayoutWidth)
    }

    private func loadSource() {
        spinner.startAnimating()
        let url = store.source.url
        Task { [weak self, loadImage] in
            let image = await loadImage(url)
            guard let self else { return }
            spinner.stopAnimating()
            guard let image else {
                showError(String(localized: "This image can't be read."))
                return
            }
            canvas.setImage(image)
        }
    }

    // MARK: Layout

    private func buildLayout() {
        let symbol = UIImageView(image: UIImage(systemName: "exclamationmark.triangle", withConfiguration: UIImage.SymbolConfiguration(textStyle: .subheadline)))
        symbol.tintColor = .systemRed
        symbol.setContentHuggingPriority(.required, for: .horizontal)
        symbol.setContentCompressionResistancePriority(.required, for: .horizontal)
        errorLabel.font = .preferredFont(forTextStyle: .subheadline)
        errorLabel.adjustsFontForContentSizeCategory = true
        errorLabel.textColor = .white
        errorLabel.numberOfLines = 0
        errorLabel.accessibilityIdentifier = "chat.annotate.error"
        errorRow.addArrangedSubview(symbol)
        errorRow.addArrangedSubview(errorLabel)
        errorRow.spacing = 8
        errorRow.alignment = .firstBaseline
        errorRow.isHidden = true

        topBar.alignment = .center
        topBar.spacing = Self.spacing
        captionRow.spacing = Self.spacing
        bottomBar.axis = .vertical
        bottomBar.spacing = Self.spacing
        spinner.color = .white
        for subview in [canvas, spinner, topBar, bottomBar] as [UIView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        let safeArea = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: safeArea.topAnchor, constant: Self.spacing),
            topBar.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: Self.margin),
            topBar.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -Self.margin),
            canvas.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: Self.spacing),
            canvas.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -Self.spacing),
            spinner.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: canvas.centerYAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: safeArea.leadingAnchor, constant: Self.margin),
            bottomBar.trailingAnchor.constraint(equalTo: safeArea.trailingAnchor, constant: -Self.margin),
            bottomBar.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -Self.spacing)
        ])
    }

    /// Two rows of controls above and below on a phone; with room, one each:
    /// the tools move up beside Close, and Add to Message beside the caption.
    private func arrange(isWide: Bool) {
        guard isWide != self.isWide else { return }
        self.isWide = isWide
        let history = undoRedoGroup
        let top: [UIView] = isWide
            ? [closeButton, topSpacers[0], toolBar, topSpacers[1], history, clearButton]
            : [closeButton, topSpacers[0], history, clearButton]
        let caption: [UIView] = isWide
            ? (store.offersSend ? [addButton, captionField, sendButton] : [captionSpacer, addButton])
            : [captionField, sendButton]
        let bottom: [UIView] = isWide ? [errorRow, captionRow] : [errorRow, toolBar, captionRow, addButton]
        for stack in [topBar, captionRow, bottomBar] { stack.arrangedSubviews.forEach { $0.removeFromSuperview() } }
        top.forEach(topBar.addArrangedSubview)
        caption.forEach(captionRow.addArrangedSubview)
        bottom.forEach(bottomBar.addArrangedSubview)
        if isWide {
            // Over the image's middle, as far as the buttons beside it allow.
            let centered = toolBar.centerXAnchor.constraint(equalTo: view.centerXAnchor)
            centered.priority = .defaultHigh
            centered.isActive = true
        }
        render()
    }

    // MARK: Leaving

    /// The thread's state decides when the editor goes; it takes the image
    /// viewer under it along when the user is going back to the thread.
    private func leaveIfClosed() {
        guard let exit = self.exit(), !isLeaving, viewIfLoaded?.window != nil, !isBeingPresented else { return }
        isLeaving = true
        let viewer = presentingViewController as? ChatImageViewerController
        let host = exit == .toThread ? viewer?.presentingViewController ?? presentingViewController : presentingViewController
        host?.dismiss(animated: true) { [onDismissed] in onDismissed() }
    }

    // MARK: Controls

    private func connectControls() {
        canvas.onEdit = { [weak self] in self?.store.send(.edit($0)) }
        toolBar.onTool = { [weak self] in self?.store.send(.edit(.tool($0))) }
        toolBar.onColor = { [weak self] in self?.store.send(.edit(.color($0))) }
        closeButton.onTap = { [weak self] in self?.store.send(.cancelTapped) }
        undoButton.onTap = { [weak self] in self?.store.send(.edit(.undo)) }
        redoButton.onTap = { [weak self] in self?.store.send(.edit(.redo)) }
        clearButton.onTap = { [weak self] in self?.store.send(.edit(.clearAll)) }
        addButton.onTap = { [weak self] in self?.finish(.addTapped) }
        sendButton.onTap = { [weak self] in self?.finish(.sendTapped) }
        captionField.delegate = self
        captionField.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            store.send(.binding(.set(\.caption, captionField.text ?? "")))
        }, for: .editingChanged)
        for event in [UIControl.Event.editingDidBegin, .editingDidEnd] {
            captionField.addAction(UIAction { [weak self] _ in self?.render() }, for: event)
        }
    }

    @objc private func dismissCaption() { captionField.resignFirstResponder() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        canvas.frame.contains(touch.location(in: view))
    }

    private func finish(_ action: ImageAnnotator.Action) {
        canvas.textEntry?.finishComposing()
        store.send(action)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if store.canFinish { finish(.sendTapped) }
        return false
    }

    private func render() {
        let (editing, phase) = (store.editing, store.phase)
        let isEditable = !store.isBusy
        let isTypingMark = editing.textEntry != nil
        // A text mark takes the keyboard from the caption.
        if isTypingMark, captionField.isFirstResponder { captionField.resignFirstResponder() }
        let isTypingCaption = captionField.isEditing && !isTypingMark

        // While the caption has the keyboard, a tap on the image only puts it
        // away: the canvas is about to change size under the finger.
        canvas.render(editing, isEnabled: isEditable && !isTypingCaption)
        captionDismissal.isEnabled = isTypingCaption
        toolBar.render(tool: editing.tool, color: editing.textEntry?.color ?? editing.color, isTyping: isTypingMark)
        toolBar.isUserInteractionEnabled = isEditable
        // Always a way out: while busy it stops that and goes back to editing.
        closeButton.accessibilityLabel = isEditable ? String(localized: "Close") : String(localized: "Cancel")
        undoButton.isEnabled = isEditable && (editing.annotation.canUndo || isTypingMark)
        redoButton.isEnabled = isEditable && editing.annotation.canRedo
        clearButton.isEnabled = isEditable && editing.canFinish

        if captionField.text != store.caption { captionField.text = store.caption }
        captionField.isEnabled = isEditable
        var failed: ImageAnnotator.Finish?
        if case .failed(let finish, let reason) = phase {
            failed = finish
            showError(finish == .send ? String(localized: "Couldn't send. \(reason)") : reason)
        } else if canvas.imageView.image != nil {
            showError(nil)
        }
        let retry = String(localized: "Try Again")
        let add = store.offersSend ? String(localized: "Add to Message") : String(localized: "Update")
        addButton.render(title: failed == .add ? retry : add, isEnabled: store.canFinish, isRunning: phase == .exporting(.add))
        sendButton.render(
            title: failed == .send ? retry : String(localized: "Send"), isEnabled: store.canFinish,
            isRunning: phase == .exporting(.send) || phase == .sending
        )

        let isCompact = isWide != true
        toolBar.isHidden = isCompact && isTypingCaption
        captionRow.isHidden = isTypingMark || (isCompact && !store.offersSend)
        addButton.isHidden = isTypingMark || (isCompact && isTypingCaption)
        errorRow.isHidden = errorLabel.text == nil || isTypingMark
        sendButton.isHidden = !store.offersSend
        captionField.isHidden = !store.offersSend
    }

    private func showError(_ message: String?) {
        guard errorLabel.text != message else { return }
        errorLabel.text = message
        errorRow.isHidden = message == nil
        if let message { UIAccessibility.post(notification: .announcement, argument: message) }
    }
}
