import UIKit

/// What a selected mark offers, floating by it: Delete, and Edit for text.
final class ImageMarkMenuView: UIView {
    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}
    let editButton = UIButton(configuration: .plain())
    let deleteButton = UIButton(configuration: .plain())
    private let divider = UIView()

    var offersEdit = false {
        didSet {
            editButton.isHidden = !offersEdit
            divider.isHidden = !offersEdit
        }
    }

    init() {
        super.init(frame: .zero)
        backgroundColor = AnnotatorStyle.control
        layer.cornerRadius = AnnotatorStyle.controlSide / 2
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = AnnotatorStyle.border.cgColor
        configure(editButton, title: String(localized: "Edit"), identifier: "chat.annotate.editMark") { [weak self] in self?.onEdit() }
        configure(deleteButton, title: String(localized: "Delete"), identifier: "chat.annotate.deleteMark") { [weak self] in self?.onDelete() }
        divider.backgroundColor = AnnotatorStyle.border
        let row = UIStackView(arrangedSubviews: [editButton, divider, deleteButton])
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: AnnotatorStyle.controlSide),
            divider.widthAnchor.constraint(equalToConstant: 1)
        ])
        editButton.isHidden = true
        divider.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func configure(_ button: UIButton, title: String, identifier: String, action: @escaping () -> Void) {
        button.configuration?.title = title
        button.configuration?.baseForegroundColor = .white
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18)
        button.accessibilityIdentifier = identifier
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
    }
}
