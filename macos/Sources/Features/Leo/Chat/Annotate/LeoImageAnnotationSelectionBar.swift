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

    /// Under the outline, over it, or at its right or left: the first with
    /// room inside `bounds` that covers none of `others`, sliding along that
    /// side if it has to. When every side covers one, under it, or over it
    /// when there is no room below.
    static func frame(size: CGSize, beside outline: CGRect, in bounds: CGRect, avoiding others: [CGRect]) -> CGRect {
        let room = bounds.insetBy(dx: gap, dy: gap)
        let x = min(max(outline.maxX - size.width, room.minX), max(room.maxX - size.width, bounds.minX))
        let y = min(max(outline.midY - size.height / 2, room.minY), max(room.maxY - size.height, bounds.minY))
        let xs = stops(from: x, length: size.width, along: outline.minX...outline.maxX, past: others.map { $0.minX...$0.maxX })
        let ys = stops(from: y, length: size.height, along: outline.minY...outline.maxY, past: others.map { $0.minY...$0.maxY })
        let below = outline.maxY + gap, above = outline.minY - gap - size.height
        let right = outline.maxX + gap, left = outline.minX - gap - size.width
        let origins = [below, above].flatMap { y in xs.map { CGPoint(x: $0, y: y) } }
            + [right, left].flatMap { x in ys.map { CGPoint(x: x, y: $0) } }
        let clear = origins.map { CGRect(origin: $0, size: size) }
            .first { frame in room.contains(frame) && !others.contains(where: frame.intersects) }
        let fallback = CGRect(x: x, y: below + size.height <= room.maxY ? below : max(above, room.minY), width: size.width, height: size.height)
        return (clear ?? fallback).integral
    }

    /// Where the bar can go along one side: its usual place, then just past
    /// either end of each mark, nearest first, while still beside the outline.
    private static func stops(
        from usual: CGFloat, length: CGFloat, along side: ClosedRange<CGFloat>, past others: [ClosedRange<CGFloat>]
    ) -> [CGFloat] {
        let past = others.flatMap { [$0.upperBound.rounded(.up), ($0.lowerBound - length).rounded(.down)] }
            .filter { $0 < side.upperBound && $0 + length > side.lowerBound }
        return [usual] + past.sorted { abs($0 - usual) < abs($1 - usual) }
    }

    @objc private func editPressed() { onEdit() }
    @objc private func deletePressed() { onDelete() }
}
