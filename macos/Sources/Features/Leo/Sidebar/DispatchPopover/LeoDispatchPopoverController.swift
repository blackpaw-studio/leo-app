import AppKit
import SwiftUI

/// A window's one dispatch popover: feeds `LeoDispatchHover` the pointer, the
/// time and every reason to close, and shows what it decides. Keyed by agent,
/// because grid views are reused for other agents.
@MainActor final class LeoDispatchPopoverController: ObservableObject, LeoSidebarPressObserver {
    /// The agent whose dispatches are on screen.
    @Published private(set) var openAgent: LeoAgentRow.ID?
    /// The row the keyboard is on.
    @Published private(set) var highlight: LeoDispatchRef?

    /// The agents with a popover to show, in display order; kept by the sidebar.
    private(set) var slots: [LeoDispatchGridSlot] = []
    /// The popover's content for an agent in a window this tall; wired by the sidebar.
    var content: (LeoAgentRow.ID, CGFloat) -> NSViewController? = { _, _ in nil }

    /// The rows of an agent's popover that can be opened, in order; wired by the sidebar.
    var openableRows: (LeoAgentRow.ID) -> [LeoDispatchRef] = { _ in [] }
    /// Opens a dispatch as a click on its row would; wired by the sidebar.
    var activate: (LeoDispatchRef) -> Bool = { _ in false }
    /// `openableRows` as last read, to move on from an ended highlight.
    private var rows: [LeoDispatchRef] = []

    private let presenter: any LeoDispatchPopoverPresenting
    private let pointer: () -> CGPoint
    private let now: () -> ContinuousClock.Instant
    private let sleep: @Sendable (Duration) async throws -> Void
    private let scheduler: LeoRevealScheduler

    private var hover = LeoDispatchHover()
    private var timer: Task<Void, Never>?
    private var timerDeadline: ContinuousClock.Instant?
    private let anchors = NSHashTable<LeoDispatchPopoverAnchorView>.weakObjects()
    private lazy var signals = LeoDispatchPopoverSignals(
        pressed: { [weak self] in self?.dismiss() }, escaped: { [weak self] in self?.dismiss() },
        moved: { [weak self] in self?.pointerMoved() })
    /// What the popover was last shown beside, to notice it moving.
    private var shown: (slot: LeoDispatchGridSlot, anchor: ObjectIdentifier, frame: CGRect)?
    private var isMoveCheckScheduled = false

    init(
        presenter: (any LeoDispatchPopoverPresenting)? = nil,
        pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation },
        now: @escaping () -> ContinuousClock.Instant = { .now },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        scheduler: LeoRevealScheduler = .nextTurn
    ) {
        self.presenter = presenter ?? LeoDispatchPanelPresenter()
        self.pointer = pointer
        self.now = now
        self.sleep = sleep
        self.scheduler = scheduler
    }

    // MARK: Anchors

    func register(_ anchor: LeoDispatchPopoverAnchorView) { anchors.add(anchor) }

    func unregister(_ anchor: LeoDispatchPopoverAnchorView) { anchors.remove(anchor) }

    /// `id`'s view in the grid and its visible part on screen; nil while none shows.
    private func anchor(for id: LeoAgentRow.ID) -> (view: LeoDispatchPopoverAnchorView, frame: CGRect)? {
        for view in anchors.allObjects where view.agent == id {
            if let frame = view.frameOnScreen { return (view, frame) }
        }
        return nil
    }

    // MARK: Input

    func slotsChanged(_ new: [LeoDispatchGridSlot]) {
        slots = new
        gridChanged()
    }

    func pointerMoved() {
        // With nothing to show, open or waiting, there is nothing to look for.
        guard !slots.isEmpty || hover.isArmed else { return }
        let point = pointer()
        send(.pointer(region(at: point), point, popover: presenter.frame))
    }

    func dismiss() { send(.dismiss) }

    func sidebarPressed() { dismiss() }

    func contentResized() { presenter.contentResized() }

    /// The sidebar's selection moved on (⌘1–9, ⌃Tab, a focus report). A popover
    /// the keyboard opened has no pointer to close it, and no keys once the
    /// terminal has them; a hovered one stays with the pointer.
    func selectionMoved() {
        if hover.isKeyboardOpen { dismiss() }
    }

    /// The grid re-sorted or changed. Looked at a turn later, once SwiftUI has
    /// moved the views.
    func gridChanged() {
        scheduler.schedule { [weak self] in self?.reconcile() }
    }

    /// The list moved rows without any change to the grids: if the open
    /// popover's agent moved with them, it is placed again or closed.
    func rowsMoved() {
        // Once a turn: the table reports each row it moves.
        guard openAgent != nil, !isMoveCheckScheduled else { return }
        isMoveCheckScheduled = true
        scheduler.schedule { [weak self] in
            self?.isMoveCheckScheduled = false
            self?.reconcile()
        }
    }

    // MARK: Keyboard

    /// Opens `id`'s popover for the keyboard (→, VoiceOver), its first
    /// dispatch highlighted. False when there is none to show.
    @discardableResult func showForKeyboard(_ id: LeoAgentRow.ID) -> Bool {
        guard slots.contains(where: { $0.agent == id }) else { return false }
        send(.show(id, at: pointer()))
        guard openAgent == id else { return false }
        rows = openableRows(id)
        highlight = rows.first
        if let window = presenter.window { NSAccessibility.post(element: window, notification: .layoutChanged) }
        return true
    }

    /// Whether the popover took `key`; `selection` is what the sidebar draws selected.
    func handle(_ key: LeoDispatchPopoverKeys.Key, selection: LeoSidebarItemID?) -> Bool {
        var openable: LeoAgentRow.ID?
        if case .agent(let id)? = selection, slots.contains(where: { $0.agent == id }) { openable = id }
        let outcome = LeoDispatchPopoverKeys.outcome(
            for: key, openable: openable, isKeyboardOpen: hover.isKeyboardOpen, highlight: highlight, rows: rows)
        switch outcome {
        case .passThrough: return false
        case .stay: break
        case .open(let id): return showForKeyboard(id)
        case .highlight(let ref): highlight = ref
        case .activate(let ref): if activate(ref) { dismiss() }
        case .close: dismiss()
        }
        return true
    }

    private func reconcile() {
        if let open = openAgent {
            guard let slot = slots.first(where: { $0.agent == open }), let shown,
                  slot.sectionID == shown.slot.sectionID, slot.style == shown.slot.style,
                  let anchor = anchor(for: open) else { return send(.lost) }
            if ObjectIdentifier(anchor.view) != shown.anchor || anchor.frame != shown.frame, !present(open) {
                return send(.lost)
            }
        } else if let resting = hover.restingAgent, !slots.contains(where: { $0.agent == resting }) {
            send(.lost)
        }
        if hover.isKeyboardOpen, let open = openAgent {
            let new = openableRows(open)
            highlight = LeoDispatchPopoverKeys.highlight(highlight, from: rows, to: new)
            rows = new
        }
        if hover.state != .idle(muted: nil) { pointerMoved() }
    }

    private func region(at point: CGPoint) -> LeoDispatchHover.Region {
        let visible = slots.compactMap { slot in anchor(for: slot.agent).map { (id: slot.agent, frame: $0.frame) } }
        return LeoDispatchHoverGeometry.region(at: point, popover: presenter.frame, anchors: visible)
    }

    private func tick() {
        let point = pointer()
        send(.tick(region(at: point), point))
    }

    // MARK: Effects

    private func send(_ input: LeoDispatchHover.Input) {
        switch hover.handle(input, at: now()) {
        case .open(let id, _):
            guard present(id) else { return send(.lost) }
        case .close:
            close()
        case nil:
            break
        }
        // The pointer entering a keyboard-opened popover takes it over.
        if highlight != nil, !hover.isKeyboardOpen { highlight = nil }
        schedule()
        signals.listen(
            toPresses: hover.isArmed, sidebar: openAgent.flatMap { anchor(for: $0)?.view.window },
            popover: openAgent == nil ? nil : presenter.window)
    }

    private func present(_ id: LeoAgentRow.ID) -> Bool {
        guard let slot = slots.first(where: { $0.agent == id }), let anchor = anchor(for: id),
              let window = anchor.view.window, window.attachedSheet == nil,
              let controller = content(id, window.contentView?.bounds.height ?? window.frame.height),
              presenter.show(controller, from: anchor.view) else { return false }
        shown = (slot, ObjectIdentifier(anchor.view), anchor.frame)
        openAgent = id
        return true
    }

    private func close() {
        presenter.close()
        shown = nil
        openAgent = nil
        highlight = nil
    }

    /// One sleep, to the machine's deadline.
    private func schedule() {
        let deadline = hover.deadline
        guard deadline != timerDeadline else { return }
        timer?.cancel()
        timerDeadline = deadline
        guard let deadline else { return timer = nil }
        let remaining = deadline - now()
        let sleep = sleep
        timer = Task { [weak self] in
            do { try await sleep(remaining) } catch { return }
            guard !Task.isCancelled, let self else { return }
            timerDeadline = nil
            tick()
        }
    }
}
