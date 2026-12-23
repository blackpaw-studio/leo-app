import Foundation

/// When the grid's dispatch popover opens and closes, by pointer and by
/// keyboard: every timing rule, and no view work. Fed pointer positions and
/// the time, like `LeoSidebarDragGesture`; the controller sleeps until
/// `deadline` and then ticks.
struct LeoDispatchHover: Equatable {
    static let rest: Duration = .milliseconds(450)
    static let leave: Duration = .milliseconds(300)
    /// How far the pointer may drift and still be resting.
    static let slop: CGFloat = 4
    /// Moves shorter than this say nothing about where the pointer heads.
    static let minHeading: CGFloat = 2

    /// What the pointer is over. `agent` covers only agents with dispatches.
    enum Region: Equatable {
        case agent(LeoAgentRow.ID), popover, elsewhere
    }

    enum Input: Equatable {
        /// The pointer moved; `popover` is the open popover's frame.
        case pointer(Region, CGPoint, popover: CGRect?)
        /// The deadline may have passed, with the pointer where it now is.
        case tick(Region, CGPoint)
        /// Esc, a press, a drag, a scroll and the like.
        case dismiss
        /// Opened by keyboard or VoiceOver, with the pointer where it now is.
        case show(LeoAgentRow.ID, at: CGPoint)
        /// The agent can no longer be shown.
        case lost
    }

    enum Effect: Equatable {
        case open(LeoAgentRow.ID, byKeyboard: Bool)
        case close
    }

    enum State: Equatable {
        /// `muted` was dismissed under the pointer, and stays shut until the
        /// pointer leaves it.
        case idle(muted: LeoAgentRow.ID?)
        case resting(LeoAgentRow.ID, origin: CGPoint, deadline: ContinuousClock.Instant)
        case open(LeoAgentRow.ID, byKeyboard: Bool)
        /// The pointer left; `reference` is where its heading is measured from.
        case closing(LeoAgentRow.ID, reference: CGPoint, deadline: ContinuousClock.Instant)
    }

    private(set) var state: State = .idle(muted: nil)
    /// What the pointer was over when last seen, and where.
    private var region: Region = .elsewhere
    private var point = CGPoint.zero
    /// Where the pointer was when a popover or a wait was closed. Nothing
    /// starts until it moves, so a row that scrolls or re-sorts under a still
    /// pointer stays shut.
    private var heldAt: CGPoint?
    /// Where the pointer was when the keyboard opened the popover. It takes
    /// over by moving from there, not by the popover appearing under it.
    private var keyboardOpenedAt = CGPoint.zero

    var deadline: ContinuousClock.Instant? {
        switch state {
        case .resting(_, _, let deadline), .closing(_, _, let deadline): deadline
        case .idle, .open: nil
        }
    }

    /// The agent whose popover is on screen.
    var openAgent: LeoAgentRow.ID? {
        switch state {
        case .open(let id, _), .closing(let id, _, _): id
        case .idle, .resting: nil
        }
    }

    /// The agent a wait is running for.
    var restingAgent: LeoAgentRow.ID? {
        if case .resting(let id, _, _) = state { id } else { nil }
    }

    /// Open, and the keyboard is what opened it.
    var isKeyboardOpen: Bool {
        if case .open(_, true) = state { true } else { false }
    }

    /// Whether a press would have something to cancel or close.
    var isArmed: Bool { restingAgent != nil || openAgent != nil }

    mutating func handle(_ input: Input, at now: ContinuousClock.Instant) -> Effect? {
        switch input {
        case .pointer(let region, let point, let popover):
            (self.region, self.point) = (region, point)
            move(to: region, point, popover: popover, at: now)
            return nil
        case .tick(let region, let point):
            (self.region, self.point) = (region, point)
            return tick(region, point, at: now)
        case .dismiss:
            return dismiss()
        case .show(let id, let point):
            (self.point, keyboardOpenedAt) = (point, point)
            state = .open(id, byKeyboard: true)
            return .open(id, byKeyboard: true)
        case .lost:
            defer { state = .idle(muted: nil) }
            guard openAgent != nil else { return nil }
            heldAt = point
            return .close
        }
    }

    private mutating func move(to region: Region, _ point: CGPoint, popover: CGRect?, at now: ContinuousClock.Instant) {
        switch state {
        case .idle(let muted):
            if let heldAt, distance(heldAt, point) <= Self.slop { return }
            heldAt = nil
            guard case .agent(let id) = region else { return state = .idle(muted: nil) }
            if id != muted { rest(on: id, at: point, now) }
        case .resting(let id, let origin, _):
            guard case .agent(let over) = region else { return state = .idle(muted: nil) }
            if over != id || distance(origin, point) > Self.slop { rest(on: over, at: point, now) }
        case .open(let id, let byKeyboard):
            if byKeyboard {
                if region == .popover, distance(keyboardOpenedAt, point) > Self.slop { state = .open(id, byKeyboard: false) }
            } else if region != .popover, region != .agent(id) {
                state = .closing(id, reference: point, deadline: now + Self.leave)
            }
        case .closing(let id, let reference, let deadline):
            if region == .popover || region == .agent(id) {
                state = .open(id, byKeyboard: false)
            } else if let popover, distance(reference, point) >= Self.minHeading {
                let isHeading = LeoDispatchHoverGeometry.isHeading(from: reference, to: point, toward: popover)
                state = .closing(id, reference: point, deadline: isHeading ? now + Self.leave : deadline)
            }
        }
    }

    private mutating func tick(_ region: Region, _ point: CGPoint, at now: ContinuousClock.Instant) -> Effect? {
        guard let deadline, now >= deadline else { return nil }
        switch state {
        case .resting(let id, _, _):
            guard region == .agent(id) else {
                move(to: region, point, popover: nil, at: now)
                return nil
            }
            state = .open(id, byKeyboard: false)
            return .open(id, byKeyboard: false)
        case .closing(let id, _, _):
            if region == .popover || region == .agent(id) {
                state = .open(id, byKeyboard: false)
                return nil
            }
            state = .idle(muted: nil)
            move(to: region, point, popover: nil, at: now)
            return .close
        case .idle, .open:
            return nil
        }
    }

    private mutating func dismiss() -> Effect? {
        switch state {
        case .idle:
            return nil
        case .resting(let id, _, _):
            (state, heldAt) = (.idle(muted: muted(id)), point)
            return nil
        case .open(let id, _), .closing(let id, _, _):
            (state, heldAt) = (.idle(muted: muted(id)), point)
            return .close
        }
    }

    /// Only a pointer still on the agent could reopen it by twitching.
    private func muted(_ id: LeoAgentRow.ID) -> LeoAgentRow.ID? { region == .agent(id) ? id : nil }

    private mutating func rest(on id: LeoAgentRow.ID, at point: CGPoint, _ now: ContinuousClock.Instant) {
        state = .resting(id, origin: point, deadline: now + Self.rest)
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}
