import Combine

/// Where Back or Forward would go, as its button names it.
struct LeoHistoryDestination: Equatable {
    let item: LeoSidebarItemID
    let title: String
}

/// What the Back and Forward controls show; nil is a dimmed one.
struct LeoHistoryButtons: Equatable {
    var back: LeoHistoryDestination?
    var forward: LeoHistoryDestination?
}

/// One window's Back / Forward: records what the window shows, from the
/// "show" paths only -- never from the selection, which arrow keys and focus
/// reports move too. Owned by the window's `LeoWindowSession`.
@MainActor final class LeoWindowHistory: ObservableObject {
    /// A row stepped onto and left sooner than this is passed over.
    private static let passOver = Duration.seconds(1)

    /// Published only when it differs, so a refresh with no news redraws nothing.
    @Published private(set) var buttons = LeoHistoryButtons()
    /// What an entry is called; nil while it can't be shown.
    var title: (LeoSidebarItemID) -> String? = { _ in nil }

    private let window: LeoWindowID
    private let now: () -> ContinuousClock.Instant
    private var history = LeoNavigationHistory()
    /// What the window shows now; nil for the start screen, or once it's gone.
    private var shown: LeoSidebarItemID?
    /// When the current entry was stepped onto, while it may still be passed over.
    private var steppedAt: ContinuousClock.Instant?

    init(window: LeoWindowID, now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.window = window
        self.now = now
    }

    /// The window now shows `item` (nil: the start screen).
    func didShow(_ item: LeoSidebarItemID?, cause: LeoShowCause) {
        let previous = shown
        shown = item
        switch cause {
        case .automatic:
            steppedAt = nil
        case .history(let origin, let direction):
            move(direction, to: item, askedBy: origin)
        case .user, .rowStep:
            if let item { visit(item, after: previous, isStep: cause == .rowStep) }
        }
        refresh()
    }

    /// Entries that no longer exist go.
    func prune(where isGone: (LeoSidebarItemID) -> Bool) {
        history = history.pruned(where: isGone)
        if let shown, isGone(shown) { self.shown = nil }
        if history.current == nil { steppedAt = nil }
        refresh()
    }

    /// `old` carries on as `new` (a terminal row whose shell changed).
    func replace(_ old: LeoSidebarItemID, with new: LeoSidebarItemID) {
        history = history.replacing(old, with: new)
        if shown == old { shown = new }
        refresh()
    }

    /// Re-reads what can be shown, and what it is called.
    func refresh() {
        let updated = LeoHistoryButtons(back: destination(.back), forward: destination(.forward))
        if updated != buttons { buttons = updated }
    }

    /// Only the window that asked moves: another brought forward to show
    /// the target keeps its place.
    private func move(_ direction: LeoNavigationHistory.Direction, to item: LeoSidebarItemID?, askedBy origin: LeoWindowID) {
        guard origin == window, let item else { return }
        steppedAt = nil
        switch direction {
        case .back: history = history.goingBack(to: item)
        case .forward: history = history.goingForward(to: item)
        }
    }

    private func visit(_ item: LeoSidebarItemID, after previous: LeoSidebarItemID?, isStep: Bool) {
        guard item != previous else {
            // A click on the row stepped onto settles it.
            if !isStep { steppedAt = nil }
            return
        }
        // The starting row, or one that took over, was never added: keep it,
        // so Back returns to what was just on screen.
        if let previous, previous != history.current {
            history = history.visiting(previous)
            steppedAt = nil
        }
        let passingOver = steppedAt.map { now() - $0 < Self.passOver } ?? false
        let isReturn = passingOver && history.back.last == item
        history = history.visiting(item, passingOverCurrent: passingOver)
        steppedAt = isStep && !isReturn ? now() : nil
    }

    /// The nearest entry that way which can be shown and isn't already.
    private func destination(_ direction: LeoNavigationHistory.Direction) -> LeoHistoryDestination? {
        guard let item = history.nearest(direction, where: { $0 != shown && title($0) != nil }),
              let title = title(item) else { return nil }
        return LeoHistoryDestination(item: item, title: title)
    }
}
