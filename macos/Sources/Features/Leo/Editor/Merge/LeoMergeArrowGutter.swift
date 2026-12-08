import AppKit
import LeoKit

/// The strip between the agent's version and yours (06c): beside each chunk
/// either side changed, an arrow toward the side the Result takes it from.
/// A conflict has both, ← (take the agent's) and → (take yours), and the
/// chosen one is filled; an automatic merge's arrow only says which side.
@MainActor
final class LeoMergeArrowGutter: NSView {
    static let width: CGFloat = 56

    /// What one chunk shows.
    enum Mark: Equatable {
        /// Merged with no input, from `side` (nil: the same change on both).
        case merged(LeoMergeSession.Side?)
        /// A conflict, and the side chosen for it, if one was.
        case conflict(LeoMergeResult.ConflictID, chosen: LeoMergeSession.Side?)
    }

    /// An arrow was clicked: take `side` for the conflict.
    var onChoose: ((LeoMergeResult.ConflictID, LeoMergeSession.Side) -> Void)?
    /// Above this (the headings' row) no arrow shows.
    var contentTop: CGFloat = 0
    private var arrows: [Int: [LeoMergeArrowButton]] = [:]
    private var marks: [Int: Mark] = [:]

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()
    }

    /// The chunks' marks, by chunk index: arrows are made or reused for them.
    func show(_ marks: [Int: Mark]) {
        for chunk in Set(arrows.keys).subtracting(marks.keys) {
            arrows.removeValue(forKey: chunk)?.forEach { $0.removeFromSuperview() }
        }
        for (chunk, mark) in marks where self.marks[chunk] != mark || arrows[chunk] == nil {
            // A choice only fills another arrow: the buttons stay (VoiceOver keeps its place).
            if case .conflict(let id, let chosen) = mark, case .conflict(id, _)? = self.marks[chunk], let buttons = arrows[chunk] {
                for button in buttons { button.isFilled = button.side == chosen }
                continue
            }
            arrows[chunk]?.forEach { $0.removeFromSuperview() }
            arrows[chunk] = makeArrows(mark)
            arrows[chunk]?.forEach(addSubview)
        }
        self.marks = marks
    }

    /// Puts each chunk's arrows at its first row's top (`tops`, in this
    /// view's coordinates); a chunk without one (off screen) hides them.
    func place(tops: [Int: CGFloat], rowHeight: CGFloat) {
        for (chunk, buttons) in arrows {
            guard let top = tops[chunk], top >= contentTop - rowHeight / 2, top + rowHeight / 2 <= bounds.height else {
                buttons.forEach { $0.isHidden = true }
                continue
            }
            let size = LeoMergeArrowButton.size(rowHeight: rowHeight)
            let spacing: CGFloat = 4
            let total = CGFloat(buttons.count) * size.width + CGFloat(buttons.count - 1) * spacing
            var x = ((bounds.width - total) / 2).rounded()
            for button in buttons {
                button.frame = NSRect(x: x, y: (top + (rowHeight - size.height) / 2).rounded(), width: size.width, height: size.height)
                button.isHidden = false
                x += size.width + spacing
            }
        }
    }

    /// The conflict's arrow that takes `side`.
    func arrow(for id: LeoMergeResult.ConflictID, taking side: LeoMergeSession.Side) -> LeoMergeArrowButton? {
        arrows.values.joined().first { $0.conflict == id && $0.side == side }
    }

    private func makeArrows(_ mark: Mark) -> [LeoMergeArrowButton] {
        switch mark {
        case .merged(let side):
            let arrow = LeoMergeArrowButton(side: side, conflict: nil, isFilled: false)
            arrow.setAccessibilityLabel(side.map { $0 == .mine ? "Yours, merged automatically" : "Agent\u{2019}s, merged automatically" }
                ?? "Same change on both sides, merged automatically")
            return [arrow]
        case .conflict(let id, let chosen):
            return [LeoMergeSession.Side.theirs, .mine].map { side in
                let arrow = LeoMergeArrowButton(side: side, conflict: id, isFilled: chosen == side)
                arrow.target = self
                arrow.action = #selector(arrowClicked(_:))
                let name = side == .theirs ? "Take the agent\u{2019}s side" : "Take your side"
                arrow.setAccessibilityLabel("\(name) for conflict \(id.index + 1)")
                return arrow
            }
        }
    }

    @objc private func arrowClicked(_ sender: LeoMergeArrowButton) {
        guard let id = sender.conflict, let side = sender.side else { return }
        onChoose?(id, side)
    }
}

/// One arrow: ← takes the agent's side, → yours, ↔ both. Filled in the
/// side's colour once chosen; an automatic merge's is a grey, inert tag.
@MainActor
final class LeoMergeArrowButton: NSButton {
    let side: LeoMergeSession.Side?
    let conflict: LeoMergeResult.ConflictID?
    var isFilled: Bool {
        didSet {
            guard isFilled != oldValue else { return }
            applyStyle()
        }
    }

    static func size(rowHeight: CGFloat) -> NSSize {
        NSSize(width: 22, height: max(min(rowHeight, 18), 14))
    }

    init(side: LeoMergeSession.Side?, conflict: LeoMergeResult.ConflictID?, isFilled: Bool) {
        self.side = side
        self.conflict = conflict
        self.isFilled = isFilled
        super.init(frame: .zero)
        isBordered = false
        title = ""
        imagePosition = .imageOnly
        isEnabled = conflict != nil
        let symbol = switch side {
        case .theirs?: "arrow.left"
        case .mine?: "arrow.right"
        case nil: "arrow.left.arrow.right"
        }
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .bold))
        applyStyle()
    }

    private func applyStyle() {
        contentTintColor = isFilled ? .white : (conflict == nil ? .secondaryLabelColor : .labelColor)
        setAccessibilityValue(conflict == nil ? nil : (isFilled ? "chosen" : "not chosen"))
        needsDisplay = true
    }

    required init?(coder: NSCoder) { nil }

    /// The colour a side's lines and its filled arrow are drawn in.
    static func color(_ side: LeoMergeSession.Side?) -> NSColor {
        switch side {
        case .theirs?: .systemPurple
        case .mine?: .systemBlue
        case nil: .systemGray
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        if isFilled {
            Self.color(side).setFill()
            shape.fill()
        } else if conflict == nil {
            NSColor.quaternaryLabelColor.setFill()
            shape.fill()
        } else {
            NSColor.secondaryLabelColor.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
        super.draw(dirtyRect)
    }
}
