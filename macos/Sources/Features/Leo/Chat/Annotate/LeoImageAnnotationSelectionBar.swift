import AppKit

/// Delete, and Edit for text, beside the selected mark.
final class LeoImageAnnotationSelectionBar: NSView {
    private static let gap: CGFloat = 6
    private static let cornerRadius: CGFloat = 7

    var onEdit: () -> Void = {}
    var onDelete: () -> Void = {}
    var offersEdit = false {
        didSet {
            guard offersEdit != oldValue else { return }
            editButton.isHidden = !offersEdit
            divider.isHidden = !offersEdit
            size = fittingSize
        }
    }
    /// Measured only when the buttons change, since this is placed during layout.
    private(set) var size = CGSize.zero

    private let editButton = NSButton(title: "Edit", target: nil, action: nil)
    private let deleteButton = NSButton(title: "Delete", target: nil, action: nil)
    private let divider = NSBox()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        shadow = NSShadow()
        editButton.isHidden = true
        divider.isHidden = true
        divider.boxType = .separator
        deleteButton.image = NSImage(systemSymbolName: "delete.backward", accessibilityDescription: nil)
        deleteButton.imagePosition = .imageTrailing
        for (button, action) in [(editButton, #selector(editPressed)), (deleteButton, #selector(deletePressed))] {
            button.isBordered = false
            button.refusesFirstResponder = true
            button.target = self
            button.action = action
        }
        let stack = NSStackView(views: [editButton, divider, deleteButton])
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 14),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        size = fittingSize
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.cornerRadius = Self.cornerRadius
        layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 0.5
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.25
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -1)
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    /// A click between the buttons isn't a click on the image.
    override func mouseDown(with event: NSEvent) {}

    /// Under the outline, or over it when there is no room, and inside `bounds`.
    static func frame(size: CGSize, beside outline: CGRect, in bounds: CGRect) -> CGRect {
        let below = outline.maxY + gap
        let fitsBelow = below + size.height + gap <= bounds.maxY
        let y = fitsBelow ? below : max(outline.minY - gap - size.height, bounds.minY + gap)
        let rightmost = max(bounds.maxX - gap - size.width, bounds.minX)
        let x = min(max(outline.maxX - size.width, bounds.minX + gap), rightmost)
        return CGRect(origin: CGPoint(x: x, y: y), size: size).integral
    }

    @objc private func editPressed() { onEdit() }
    @objc private func deletePressed() { onDelete() }
}
