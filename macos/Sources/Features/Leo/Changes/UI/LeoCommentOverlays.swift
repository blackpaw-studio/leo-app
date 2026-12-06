import AppKit
import LeoKit

/// The views of one file's comments in one diff view: boxes and cards over their gaps, and the
/// outdated ones stacked in a strip above the diff. The diff views own where things go; this owns
/// what they are made of and keeps one view per comment across refreshes (typing keeps its caret).
@MainActor
final class LeoCommentOverlays {
    struct Actions {
        var setText: (UUID, String) -> Void
        var cancel: (UUID) -> Void
        var submit: (UUID) -> Void
        var edit: (UUID) -> Void
        var delete: (UUID) -> Void
    }

    /// Room kept above and below a box in its gap.
    static let gapMargin: CGFloat = 6
    /// Room kept at each side of a box, inside its half.
    static let sideMargin: CGFloat = 12

    private let parent: NSView
    private let strip: NSStackView
    private let agent: () -> String
    private let actions: Actions
    private var views: [UUID: NSView] = [:]
    private var placedIDs: Set<UUID> = []

    init(parent: NSView, strip: NSStackView, agent: @escaping () -> String, actions: Actions) {
        self.parent = parent
        self.strip = strip
        self.agent = agent
        self.actions = actions
    }

    /// The height a gap needs for `item`'s view in a half `width` wide.
    static func gapHeight(for item: LeoCommentItem, width: CGFloat) -> CGFloat {
        let box: CGFloat
        switch item.content {
        case .composer: box = LeoCommentBoxView.height
        case .card(let comment): box = LeoCommentCardView.height(for: comment.body, width: width - 2 * sideMargin)
        }
        return box + 2 * gapMargin
    }

    /// Where a box goes in its gap: inside the half it is on, past the gutter, with its margins.
    /// Nil when no room is left (the half is scrolled away or too narrow).
    static func boxFrame(gap: NSRect, container: NSRect) -> NSRect? {
        let left = max(gap.minX, container.minX) + sideMargin
        let width = container.maxX - sideMargin - left
        let height = gap.height - 2 * gapMargin
        guard width >= 80, height > 0 else { return nil }
        return NSRect(x: left, y: gap.minY + gapMargin, width: width, height: height)
    }

    /// The view for `id`, if it is shown (for tests and accessibility).
    func view(for id: UUID) -> NSView? { views[id] }

    var shownIDs: Set<UUID> { Set(views.keys) }

    /// The box that has the caret, if one does.
    var focusedBoxID: UUID? {
        views.first { _, view in
            guard let box = view as? LeoCommentBoxView, let responder = box.window?.firstResponder as? NSView else { return false }
            return responder.isDescendant(of: box)
        }?.key
    }

    /// Makes the views match `items`: new ones are made, gone ones removed, kept ones brought up to date.
    /// `focusing` is the box the reviewer just opened: it takes the caret (a box that merely appears,
    /// restored from a draft or opened in another window, does not).
    func update(_ items: LeoCommentItems, focusing: UUID? = nil) {
        let all = items.placed + items.outdated
        let ids = Set(all.map(\.id))
        for (id, view) in views where !ids.contains(id) {
            view.removeFromSuperview()
            views[id] = nil
        }
        placedIDs = Set(items.placed.map(\.id))
        for item in all {
            // A box that was added is the same comment as the card that takes its place: a new view.
            if let existing = views[item.id], !Self.isView(existing, for: item) {
                existing.removeFromSuperview()
                views[item.id] = nil
            }
            let view = views[item.id] ?? makeView(for: item)
            if views[item.id] == nil { views[item.id] = view }
            configure(view, for: item)
            let isPlaced = placedIDs.contains(item.id)
            // Placed views are framed over their gaps; outdated ones stack in the strip.
            if isPlaced, view.superview !== parent {
                view.removeFromSuperview()
                view.translatesAutoresizingMaskIntoConstraints = true
                view.isHidden = true
                parent.addSubview(view)
            } else if !isPlaced, view.superview !== strip {
                view.removeFromSuperview()
                view.translatesAutoresizingMaskIntoConstraints = false
                view.isHidden = false
                strip.addArrangedSubview(view)
                view.widthAnchor.constraint(equalTo: strip.widthAnchor, constant: -2 * Self.sideMargin).isActive = true
                if view is LeoCommentBoxView { view.heightAnchor.constraint(equalToConstant: LeoCommentBoxView.height).isActive = true }
            }
        }
        strip.edgeInsets = NSEdgeInsets(top: items.outdated.isEmpty ? 0 : 6, left: 0, bottom: items.outdated.isEmpty ? 0 : 6, right: 0)
        strip.isHidden = items.outdated.isEmpty
        if let focusing, let box = views[focusing] as? LeoCommentBoxView {
            // Once it is in a window.
            DispatchQueue.main.async { [weak box] in box?.focus() }
        }
    }

    /// Frames each placed view where `frame` says (nil: its gap is out of view), within `bounds`.
    func position(frame: (UUID) -> NSRect?) {
        for id in placedIDs {
            guard let view = views[id] else { continue }
            guard let target = frame(id) else {
                view.isHidden = true
                continue
            }
            if view.frame != target { view.frame = target }
            view.isHidden = false
        }
    }

    func removeAll() {
        views.values.forEach { $0.removeFromSuperview() }
        views = [:]
        placedIDs = []
        strip.isHidden = true
    }

    // MARK: Views

    private static func isView(_ view: NSView, for item: LeoCommentItem) -> Bool {
        switch item.content {
        case .composer: view is LeoCommentBoxView
        case .card: view is LeoCommentCardView
        }
    }

    private func makeView(for item: LeoCommentItem) -> NSView {
        switch item.content {
        case .composer: return LeoCommentBoxView()
        case .card: return LeoCommentCardView()
        }
    }

    private func configure(_ view: NSView, for item: LeoCommentItem) {
        switch item.content {
        case .composer(let composer):
            guard let box = view as? LeoCommentBoxView else { return }
            box.configure(composer, agent: agent())
            let id = composer.id
            box.onChange = { [actions] in actions.setText(id, $0) }
            box.onCancel = { [actions] in actions.cancel(id) }
            box.onSubmit = { [actions] in actions.submit(id) }
        case .card(let comment):
            guard let card = view as? LeoCommentCardView else { return }
            card.configure(comment, isOutdated: item.isOutdated)
            let id = comment.id
            card.onEdit = { [actions] in actions.edit(id) }
            card.onDelete = { [actions] in actions.delete(id) }
        }
    }
}
