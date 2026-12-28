import LeoFeatures
import LeoKit
import UIKit

/// An annotated image waiting in the composer. The body reopens it in the
/// editor; only the × removes it.
final class AnnotatedChipView: UIView {
    static let height: CGFloat = 56
    private static let maximumWidth: CGFloat = 260
    private static let thumbnailSide: CGFloat = 44
    private static let inset: CGFloat = 6

    let editButton = UIButton(type: .custom)
    let removeButton = UIButton(configuration: .plain())

    init(file: ChatFile, scale: CGFloat, edit: @escaping () -> Void, remove: @escaping () -> Void) {
        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        clipsToBounds = true

        let thumbnail = UIImageView()
        // The whole image: a crop could leave out what was marked.
        thumbnail.contentMode = .scaleAspectFit
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = 8
        thumbnail.layer.cornerCurve = .continuous
        thumbnail.backgroundColor = .tertiarySystemFill
        Self.load(file.url, scale: scale, into: thumbnail)

        let name = UILabel()
        name.text = file.filename
        name.font = .preferredFont(forTextStyle: .footnote)
        name.lineBreakMode = .byTruncatingMiddle
        let hint = UILabel()
        hint.text = String(localized: "Tap to edit")
        hint.font = .preferredFont(forTextStyle: .caption2)
        hint.textColor = .secondaryLabel
        let labels = UIStackView(arrangedSubviews: [name, hint])
        labels.axis = .vertical
        // The chip's height is fixed, so its text stops growing where it stops fitting.
        maximumContentSizeCategory = .extraExtraLarge

        let content = UIStackView(arrangedSubviews: [thumbnail, labels])
        content.alignment = .center
        content.spacing = 8
        content.isUserInteractionEnabled = false
        editButton.accessibilityLabel = String(localized: "Edit \(file.filename)")
        editButton.accessibilityIdentifier = "chat.composer.annotated.edit"
        editButton.addAction(UIAction { _ in edit() }, for: .primaryActionTriggered)
        removeButton.configuration?.image = UIImage(systemName: "xmark.circle.fill")
        removeButton.configuration?.baseForegroundColor = .secondaryLabel
        removeButton.configuration?.contentInsets = .zero
        removeButton.accessibilityLabel = String(localized: "Remove \(file.filename)")
        removeButton.accessibilityIdentifier = "chat.composer.annotated.remove"
        removeButton.addAction(UIAction { _ in remove() }, for: .primaryActionTriggered)

        for view in [editButton, content, removeButton] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumWidth),
            editButton.topAnchor.constraint(equalTo: topAnchor),
            editButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            editButton.leadingAnchor.constraint(equalTo: leadingAnchor),
            editButton.trailingAnchor.constraint(equalTo: removeButton.leadingAnchor),
            thumbnail.widthAnchor.constraint(equalToConstant: Self.thumbnailSide),
            thumbnail.heightAnchor.constraint(equalToConstant: Self.thumbnailSide),
            content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            content.centerYAnchor.constraint(equalTo: centerYAnchor),
            content.trailingAnchor.constraint(equalTo: removeButton.leadingAnchor),
            removeButton.topAnchor.constraint(equalTo: topAnchor),
            removeButton.bottomAnchor.constraint(equalTo: bottomAnchor),
            removeButton.trailingAnchor.constraint(equalTo: trailingAnchor),
            removeButton.widthAnchor.constraint(equalToConstant: 44)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The composer rebuilds its chips as it renders, so an image decoded once
    /// has to come back on the first frame.
    private static func load(_ url: URL, scale: CGFloat, into view: UIImageView) {
        let loader = LeoChatThumbnailLoader.shared
        if let cached = loader.cached(for: url, scale: scale) {
            view.image = UIImage(cgImage: cached.image)
            return
        }
        Task { [weak view] in
            guard let thumbnail = await loader.thumbnail(for: url, scale: scale) else { return }
            view?.image = UIImage(cgImage: thumbnail.image)
        }
    }
}
