import LeoKit
import UIKit

/// A capsule button of the editor's bars.
final class AnnotatorBarButton: UIButton {
    enum Style {
        case capsule
        /// The one filled button.
        case prominent
        /// Inside a group that draws the capsule.
        case plain
    }

    private static let disabledAlpha: CGFloat = 0.5
    private static let titleInset: CGFloat = 18
    /// A lone spinner makes the button as tall as it is wide; this keeps it
    /// from growing past the bar.
    private static let spinnerInset: CGFloat = 12

    var onTap: () -> Void = {}

    init(symbol: String? = nil, title: String? = nil, label: String? = nil, identifier: String, style: Style = .capsule) {
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.plain()
        configuration.image = symbol.map { UIImage(systemName: $0) } ?? nil
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .body, scale: .medium).applying(UIImage.SymbolConfiguration(weight: .semibold))
        configuration.title = title
        configuration.titleLineBreakMode = .byTruncatingTail
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFont.preferredFont(forTextStyle: .body).withWeight(.semibold)
            // The system also grays a disabled title, which on black leaves nothing to read.
            // A plain `foregroundColor` sets SwiftUI's attribute, which a button ignores.
            outgoing.uiKit.foregroundColor = .white
            return outgoing
        }
        configuration.imageColorTransformer = UIConfigurationColorTransformer { _ in .white }
        configuration.baseForegroundColor = .white
        let inset = title == nil ? 0 : Self.titleInset
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset)
        configuration.cornerStyle = .capsule
        switch style {
        case .capsule:
            configuration.background.backgroundColor = AnnotatorStyle.control
            configuration.background.strokeColor = AnnotatorStyle.border
            configuration.background.strokeWidth = 1
        case .prominent: configuration.background.backgroundColor = .systemBlue
        case .plain: break
        }
        self.configuration = configuration
        configurationUpdateHandler = { $0.alpha = $0.isEnabled || $0.configuration?.showsActivityIndicator == true ? 1 : Self.disabledAlpha }
        accessibilityLabel = label
        accessibilityIdentifier = identifier
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addAction(UIAction { [weak self] _ in self?.onTap() }, for: .primaryActionTriggered)
        heightAnchor.constraint(greaterThanOrEqualToConstant: AnnotatorStyle.controlSide).isActive = true
        widthAnchor.constraint(greaterThanOrEqualToConstant: AnnotatorStyle.controlSide).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// While running, a spinner stands in for the title and taps do nothing.
    func render(title: String, isEnabled: Bool, isRunning: Bool) {
        configuration?.showsActivityIndicator = isRunning
        configuration?.title = isRunning ? nil : title
        let inset = isRunning ? Self.spinnerInset : Self.titleInset
        configuration?.contentInsets.leading = inset
        configuration?.contentInsets.trailing = inset
        accessibilityLabel = title
        self.isEnabled = isEnabled
    }
}

/// Buttons sharing one capsule.
final class AnnotatorButtonGroup: UIStackView {
    init(_ buttons: [UIView], inset: CGFloat = 0) {
        super.init(frame: .zero)
        buttons.forEach(addArrangedSubview)
        alignment = .center
        isLayoutMarginsRelativeArrangement = true
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: inset, leading: inset, bottom: inset, trailing: inset)
        backgroundColor = AnnotatorStyle.control
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = AnnotatorStyle.border.cgColor
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}

/// The caption that goes out with Send. Return sends.
final class AnnotatorCaptionField: UITextField {
    private static let inset: CGFloat = 18

    init() {
        super.init(frame: .zero)
        font = .preferredFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        textColor = .white
        attributedPlaceholder = NSAttributedString(
            string: String(localized: "Caption (optional)"), attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.55)]
        )
        backgroundColor = AnnotatorStyle.control
        layer.borderWidth = 1
        layer.borderColor = AnnotatorStyle.border.cgColor
        returnKeyType = .send
        accessibilityLabel = String(localized: "Caption")
        accessibilityIdentifier = "chat.annotate.caption"
        setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        heightAnchor.constraint(greaterThanOrEqualToConstant: AnnotatorStyle.controlSide).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.insetBy(dx: Self.inset, dy: 0) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { textRect(forBounds: bounds) }
}

/// The five tools and the color dot, which swaps them for the six colors.
/// While a text mark is typed only the colors apply, so they stay.
final class AnnotatorToolBar: UIView {
    var onTool: (ImageAnnotationTool) -> Void = { _ in }
    var onColor: (ImageAnnotationColor) -> Void = { _ in }

    let toolButtons: [ImageAnnotationTool: UIButton]
    let colorButtons: [ImageAnnotationColor: AnnotatorColorButton]
    let paletteButton = AnnotatorColorButton()

    private static let inset: CGFloat = 4
    private let tools: AnnotatorButtonGroup
    private let palette: AnnotatorButtonGroup
    private var isPaletteOpen = false
    private var isTyping = false

    init() {
        toolButtons = Dictionary(uniqueKeysWithValues: ImageAnnotationTool.allCases.map { ($0, Self.makeToolButton($0)) })
        colorButtons = Dictionary(uniqueKeysWithValues: ImageAnnotationColor.allCases.map { ($0, AnnotatorColorButton()) })
        let divider = UIView()
        divider.backgroundColor = AnnotatorStyle.border
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1), divider.heightAnchor.constraint(equalToConstant: 24)
        ])
        tools = AnnotatorButtonGroup(ImageAnnotationTool.allCases.compactMap { [toolButtons] in toolButtons[$0] } + [divider, paletteButton], inset: Self.inset)
        tools.setCustomSpacing(Self.inset, after: divider)
        palette = AnnotatorButtonGroup(ImageAnnotationColor.allCases.compactMap { [colorButtons] in colorButtons[$0] }, inset: Self.inset)
        super.init(frame: .zero)
        let row = UIStackView(arrangedSubviews: [tools, palette])
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor)
        ])
        for (tool, button) in toolButtons {
            button.addAction(UIAction { [weak self] _ in self?.onTool(tool) }, for: .primaryActionTriggered)
        }
        for (color, button) in colorButtons {
            button.show(color)
            button.accessibilityLabel = color.name
            button.accessibilityIdentifier = "chat.annotate.color.\(color)"
            button.addAction(UIAction { [weak self] _ in
                self?.isPaletteOpen = false
                self?.onColor(color)
                self?.syncVisibility()
            }, for: .primaryActionTriggered)
        }
        paletteButton.accessibilityLabel = String(localized: "Color")
        paletteButton.accessibilityIdentifier = "chat.annotate.palette"
        paletteButton.addAction(UIAction { [weak self] _ in
            self?.isPaletteOpen = true
            self?.syncVisibility()
        }, for: .primaryActionTriggered)
        syncVisibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func render(tool: ImageAnnotationTool, color: ImageAnnotationColor, isTyping: Bool) {
        for (candidate, button) in toolButtons { button.isSelected = candidate == tool }
        for (candidate, button) in colorButtons { button.isSelected = candidate == color }
        paletteButton.show(color)
        paletteButton.accessibilityValue = color.name
        self.isTyping = isTyping
        syncVisibility()
    }

    private func syncVisibility() {
        let showsPalette = isPaletteOpen || isTyping
        tools.isHidden = showsPalette
        palette.isHidden = !showsPalette
    }

    private static func makeToolButton(_ tool: ImageAnnotationTool) -> UIButton {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: tool.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium))
        configuration.contentInsets = .zero
        configuration.cornerStyle = .capsule
        let button = UIButton(configuration: configuration)
        button.configurationUpdateHandler = { button in
            button.configuration?.baseForegroundColor = button.isSelected ? .black : .white
            button.configuration?.background.backgroundColor = button.isSelected ? .white : .clear
        }
        button.accessibilityLabel = tool.name
        button.accessibilityIdentifier = "chat.annotate.tool.\(tool)"
        AnnotatorStyle.pinControlSize(button)
        return button
    }
}

/// A round swatch in a full-size touch target; ringed when selected.
final class AnnotatorColorButton: UIButton {
    private static let swatchSide: CGFloat = 28
    private static let ringSide: CGFloat = 36
    private let swatch = UIView()
    private let ring = UIView()

    override var isSelected: Bool {
        didSet { ring.isHidden = !isSelected }
    }

    init() {
        super.init(frame: .zero)
        for (view, side) in [(ring, Self.ringSide), (swatch, Self.swatchSide)] {
            view.isUserInteractionEnabled = false
            view.layer.cornerRadius = side / 2
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.widthAnchor.constraint(equalToConstant: side), view.heightAnchor.constraint(equalToConstant: side),
                view.centerXAnchor.constraint(equalTo: centerXAnchor), view.centerYAnchor.constraint(equalTo: centerYAnchor)
            ])
        }
        ring.layer.borderWidth = 2.5
        ring.layer.borderColor = UIColor.white.cgColor
        ring.isHidden = true
        // Black would vanish into the bar without an edge.
        swatch.layer.borderWidth = 1
        swatch.layer.borderColor = UIColor(white: 1, alpha: 0.6).cgColor
        AnnotatorStyle.pinControlSize(self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ color: ImageAnnotationColor) { swatch.backgroundColor = UIColor(cgColor: color.cgColor) }
}
