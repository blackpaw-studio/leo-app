import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The window's dispatch popover, with a fake presenter, pointer and clock.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct LeoDispatchPopoverControllerTests {
    enum Trigger: CaseIterable, Sendable {
        case dismissal, press, agentGone, sectionChanged, styleChanged, anchorHidden
    }

    @Test func restingOnAnAgentOpensItsPopover() async throws {
        let harness = PopoverControllerHarness()
        harness.point(at: "a")
        #expect(harness.presenter.shown.isEmpty)

        try await harness.wait(LeoDispatchHover.rest)

        #expect(harness.presenter.shown == ["a"])
        #expect(harness.controller.openAgent == harness.id("a"))
    }

    @Test(arguments: Trigger.allCases) func everyTriggerClosesItAndLeavesNoSleep(_ trigger: Trigger) async throws {
        let harness = PopoverControllerHarness()
        try await harness.open("a")

        switch trigger {
        case .dismissal: harness.controller.dismiss()
        case .press: harness.controller.sidebarPressed()
        case .agentGone: harness.slots.removeAll { $0.agent == harness.id("a") }
        case .sectionChanged: harness.changeSlot("a", section: "other", style: .tiles)
        case .styleChanged: harness.changeSlot("a", section: "s1", style: .chips)
        case .anchorHidden: harness.anchor("a").isHidden = true
        }
        harness.controller.gridChanged()

        #expect(harness.controller.openAgent == nil)
        #expect(!harness.presenter.isOpen)
        try await harness.expectNoSleep()
    }

    @Test func dismissingWhileTheLeaveTimerRunsCancelsIt() async throws {
        let harness = PopoverControllerHarness()
        try await harness.open("a")
        harness.pointer = .zero
        harness.controller.pointerMoved()
        try await harness.sleeping(LeoDispatchHover.leave)

        harness.controller.dismiss()

        try await harness.expectNoSleep()
    }

    @Test func leavingItClosesItAfterTheLeaveTime() async throws {
        let harness = PopoverControllerHarness()
        try await harness.open("a")
        harness.pointer = .zero
        harness.controller.pointerMoved()
        #expect(harness.presenter.isOpen)

        try await harness.wait(LeoDispatchHover.leave)

        #expect(!harness.presenter.isOpen)
    }

    @Test func aReSortUnderAStillPointerNeverOpensTheAgentThatLeft() async throws {
        let harness = PopoverControllerHarness()
        harness.point(at: "a")
        try await harness.sleeping(LeoDispatchHover.rest)

        harness.swapAnchors()
        harness.controller.gridChanged()
        #expect(harness.presenter.shown.isEmpty, "b only just arrived under the pointer")
        try await harness.wait(LeoDispatchHover.rest)

        #expect(harness.presenter.shown == ["b"])
    }

    @Test func aReSortWhileOpenShowsTheSameAgentWhereItMoved() async throws {
        let harness = PopoverControllerHarness()
        try await harness.open("a")

        harness.swapAnchors()
        harness.controller.gridChanged()

        #expect(harness.presenter.shown == ["a", "a"])
        #expect(harness.controller.openAgent == harness.id("a"))
    }

    @Test func aNewViewForTheSameAgentIsShownBesideAgain() async throws {
        let harness = PopoverControllerHarness()
        try await harness.open("a")

        harness.replaceAnchor("a")
        harness.controller.gridChanged()

        #expect(harness.presenter.shown == ["a", "a"])
    }

    @Test func theKeyboardOpensMovesAndOpensADispatch() async throws {
        let harness = PopoverControllerHarness()
        try #require(harness.press(.right))
        #expect(harness.controller.openAgent == harness.id("a"))
        #expect(harness.controller.highlight == harness.dispatch("a1"))

        #expect(harness.press(.down))
        #expect(harness.press(.returnKey))

        #expect(harness.activated == [harness.dispatch("a2")])
        #expect(harness.controller.openAgent == nil)
        try await harness.expectNoSleep()
    }

    @Test func anEndedHighlightMovesOnWhileTheKeyboardHasThePopover() throws {
        let harness = PopoverControllerHarness()
        try #require(harness.press(.right))

        harness.rows = ["a2"]
        harness.controller.gridChanged()

        #expect(harness.controller.highlight == harness.dispatch("a2"))
    }

    @Test func thePointerEnteringHandsTheKeysBack() throws {
        let harness = PopoverControllerHarness()
        try #require(harness.press(.right))

        harness.pointer = CGPoint(x: FakePopoverPresenter.popoverFrame.midX, y: FakePopoverPresenter.popoverFrame.midY)
        harness.controller.pointerMoved()

        #expect(harness.controller.highlight == nil)
        #expect(!harness.press(.down))
    }

    @Test func movingTheSelectionClosesAKeyboardOpenedPopover() async throws {
        let harness = PopoverControllerHarness()
        try #require(harness.press(.right))

        harness.controller.selectionMoved()

        #expect(!harness.presenter.isOpen)
        try await harness.expectNoSleep()
    }

    @Test func movingTheSelectionLeavesAHoveredPopoverToThePointer() async throws {
        let harness = PopoverControllerHarness()
        try await harness.open("a")

        harness.controller.selectionMoved()

        #expect(harness.presenter.isOpen)
    }

    @Test func aKeyboardPopoverOpeningUnderAStillPointerKeepsTheKeys() throws {
        let harness = PopoverControllerHarness()
        let inside = CGPoint(x: FakePopoverPresenter.popoverFrame.midX, y: FakePopoverPresenter.popoverFrame.midY)
        harness.pointer = inside
        try #require(harness.press(.right))

        // Opening has the grid looked at again, which reads the pointer.
        harness.controller.gridChanged()
        harness.pointer = CGPoint(x: inside.x + LeoDispatchHover.slop / 2, y: inside.y)
        harness.controller.pointerMoved()

        #expect(harness.controller.highlight == harness.dispatch("a1"))
        #expect(harness.press(.down), "the arrows still move in the popover")

        harness.pointer = CGPoint(x: inside.x + LeoDispatchHover.slop * 3, y: inside.y)
        harness.controller.pointerMoved()

        #expect(harness.controller.highlight == nil, "a real move hands over to the pointer")
        #expect(!harness.press(.down))
    }

    @Test func withNoGridAgentsToShowThePointerIsNotEvenRead() async throws {
        let harness = PopoverControllerHarness()
        harness.slots = []
        let reads = harness.pointerReads

        harness.point(at: "a")

        #expect(harness.pointerReads == reads)
        #expect(harness.presenter.shown.isEmpty)
        try await harness.expectNoSleep()
    }

    @Test func aPopoverThatCannotShowLeavesNothingOpen() async throws {
        let harness = PopoverControllerHarness()
        harness.presenter.canShow = false
        harness.point(at: "a")

        try await harness.wait(LeoDispatchHover.rest)

        #expect(harness.controller.openAgent == nil)
        try await harness.expectNoSleep()
    }
}

@MainActor private final class FakePopoverPresenter: LeoDispatchPopoverPresenting {
    /// Right of both anchors.
    static let popoverFrame = CGRect(x: 2000, y: 0, width: 200, height: 200)

    var canShow = true
    private(set) var shown: [String] = []
    private(set) var isOpen = false

    var frame: CGRect? { isOpen ? Self.popoverFrame : nil }
    var window: NSWindow? { nil }

    func show(_ content: NSViewController, from anchor: NSView) -> Bool {
        guard canShow, let anchor = anchor as? LeoDispatchPopoverAnchorView else { return false }
        shown.append(anchor.agent.name)
        isOpen = true
        return true
    }

    func close() { isOpen = false }
}

/// Two grid agents side by side in a window that is never shown.
@MainActor private final class PopoverControllerHarness {
    let presenter = FakePopoverPresenter()
    let controller: LeoDispatchPopoverController
    var slots: [LeoDispatchGridSlot] = [] {
        didSet { controller.slotsChanged(slots) }
    }
    var pointerReads: Int { mouse.reads }
    /// What a popover can open, whoever's it is.
    var rows = ["a1", "a2"]
    private(set) var activated: [LeoDispatchRef] = []
    var pointer: CGPoint { get { mouse.point } set { mouse.point = newValue } }

    private final class Mouse {
        var point = CGPoint.zero
        var reads = 0
    }
    private final class Time { var now = ContinuousClock.now }

    private let mouse = Mouse()
    private let time = Time()
    private let clock = LeoFiringClock()
    private let window: NSWindow
    private var anchors: [String: LeoDispatchPopoverAnchorView] = [:]

    init() {
        let (mouse, time, clock, presenter) = (mouse, time, clock, presenter)
        controller = LeoDispatchPopoverController(
            presenter: presenter,
            pointer: {
                mouse.reads += 1
                return mouse.point
            },
            now: { time.now },
            sleep: { try await clock.sleep(Self.nanoseconds($0)) }, scheduler: .immediate)
        window = NSWindow(
            contentRect: NSRect(x: 100, y: 100, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        for (index, name) in ["a", "b"].enumerated() {
            let anchor = makeAnchor(name, x: CGFloat(index) * 60)
            anchors[name] = anchor
            slots.append(LeoDispatchGridSlot(agent: id(name), sectionID: "s1", style: .tiles))
        }
        // Property observers don't run in an initializer.
        controller.slotsChanged(slots)
        controller.content = { _, _ in NSViewController() }
        controller.openableRows = { [weak self] _ in (self?.rows ?? []).compactMap { self?.dispatch($0) } }
        controller.activate = { [weak self] ref in
            self?.activated.append(ref)
            return true
        }
    }

    func dispatch(_ id: String) -> LeoDispatchRef { LeoDispatchRef(host: .local, id: id) }

    /// A sidebar key with agent a selected.
    func press(_ key: LeoDispatchPopoverKeys.Key) -> Bool {
        controller.handle(key, selection: .agent(id("a")))
    }

    func id(_ name: String) -> LeoAgentRow.ID { LeoAgentRow.ID(host: .local, name: name) }

    func anchor(_ name: String) -> LeoDispatchPopoverAnchorView { anchors[name]! }

    private func makeAnchor(_ name: String, x: CGFloat) -> LeoDispatchPopoverAnchorView {
        let anchor = LeoDispatchPopoverAnchorView(controller: controller, agent: id(name))
        anchor.frame = NSRect(x: x, y: 40, width: 40, height: 40)
        window.contentView?.addSubview(anchor)
        return anchor
    }

    func swapAnchors() {
        let (a, b) = (anchor("a").frame, anchor("b").frame)
        anchor("a").frame = b
        anchor("b").frame = a
    }

    func replaceAnchor(_ name: String) {
        let old = anchor(name)
        anchors[name] = makeAnchor(name, x: old.frame.minX)
        old.removeFromSuperview()
    }

    func changeSlot(_ name: String, section: String, style: LeoSectionStyle) {
        slots = slots.map { $0.agent == id(name) ? LeoDispatchGridSlot(agent: $0.agent, sectionID: section, style: style) : $0 }
    }

    /// Moves the pointer to the middle of `name`'s anchor.
    func point(at name: String) {
        let frame = anchor(name).frameOnScreen!
        pointer = CGPoint(x: frame.midX, y: frame.midY)
        controller.pointerMoved()
    }

    func open(_ name: String) async throws {
        point(at: name)
        try await wait(LeoDispatchHover.rest)
        try #require(controller.openAgent == id(name))
    }

    /// Until a sleep of `duration` is waiting.
    func sleeping(_ duration: Duration) async throws {
        let (clock, length) = (clock, Self.nanoseconds(duration))
        try await until("no sleep of \(duration)") { !clock.pending(length).isEmpty }
    }

    /// Lets `duration` pass, and waits for the controller to act on it.
    func wait(_ duration: Duration) async throws {
        try await sleeping(duration)
        time.now += duration
        let before = (presenter.shown.count, presenter.isOpen)
        clock.fire(Self.nanoseconds(duration))
        try await until("the timer did nothing") { @MainActor in
            (self.presenter.shown.count, self.presenter.isOpen) != before || !self.presenter.canShow
        }
    }

    func expectNoSleep() async throws {
        let clock = clock
        let lengths = [LeoDispatchHover.rest, LeoDispatchHover.leave].map(Self.nanoseconds)
        try await until("a sleep was left pending") { lengths.allSatisfy { clock.pending($0).isEmpty } }
    }

    private nonisolated static func nanoseconds(_ duration: Duration) -> UInt64 {
        let parts = duration.components
        return UInt64(parts.seconds) * 1_000_000_000 + UInt64(parts.attoseconds / 1_000_000_000)
    }
}
