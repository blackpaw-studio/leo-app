import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

extension LeoAppEventQueueTests {
/// The presses the controller hears about from the sidebar itself: the drag
/// and right-click monitors consume their events, so they tell it directly.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct LeoDispatchPopoverSignalTests {
    @Test(arguments: ["", "chips", "focus"]) func pressingAGridAgentClosesThePopover(style: String) async throws {
        let harness = try await PopoverSignalHarness(style: style)
        defer { harness.close() }
        try await harness.open()

        try harness.send(.leftMouseDown)
        defer { try? harness.send(.leftMouseUp) }

        #expect(harness.controller.openAgent == nil)
        #expect(!harness.presenter.isOpen)
    }

    @Test func aRightClickClosesThePopoverBeforeTheMenuOpens() async throws {
        let harness = try await PopoverSignalHarness(style: "")
        defer { harness.close() }
        try await harness.open()
        var events: [String] = []
        for menu in harness.menus {
            let willOpen = menu.willOpen
            menu.willOpen = {
                events.append("willOpen")
                willOpen()
            }
            // A real menu would block the test until dismissed.
            menu.popUp = { _, _, _ in events.append("popUp") }
        }

        try harness.send(.rightMouseDown)

        #expect(events == ["willOpen", "popUp"])
        #expect(!harness.presenter.isOpen)
    }
}
}

@MainActor private final class SignalPopoverPresenter: LeoDispatchPopoverPresenting {
    private(set) var isOpen = false
    var frame: CGRect? { nil }
    var window: NSWindow? { nil }

    func show(_ content: NSViewController, from anchor: NSView) -> Bool {
        isOpen = true
        return true
    }

    func close() { isOpen = false }
}

/// The real sidebar with one grid section, its agent holding a dispatch.
@MainActor private final class PopoverSignalHarness {
    private final class Mouse { var point = CGPoint.zero }
    private final class Time { var now = ContinuousClock.now }

    let presenter = SignalPopoverPresenter()
    let controller: LeoDispatchPopoverController
    private let mouse = Mouse()
    private let time = Time()
    private let clock = LeoFiringClock()
    private let window: NSWindow
    private let model: LeoSidebarModel

    var menus: [LeoSecondaryClickMenuView] { Self.views(LeoSecondaryClickMenuView.self, in: window.contentView) }

    init(style: String) async throws {
        let (mouse, time, clock, presenter) = (mouse, time, clock, presenter)
        controller = LeoDispatchPopoverController(
            presenter: presenter, pointer: { mouse.point }, now: { time.now },
            sleep: { _ in try await clock.sleep(1) }, scheduler: .immediate)
        let row = LeoAgentRow(host: .local, name: "a", template: nil, status: .running, activity: .idle, actionDetail: nil)
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "s1", name: "Grid", density: .tiles, styleRaw: style, agents: ["a"]),
        ])
        let dispatch = LeoDispatch(id: "d1", status: "running", callerAgent: "a", attachable: true)
        model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(
                rows: [row], connectivity: .connected, generation: 1,
                dispatchChildren: ["a": [LeoDispatchNode(dispatch: dispatch, depth: 0)]],
                features: LeoDaemonFeatures(["dispatch_tree", "dispatch_attach"])),
            preferencesStore: LeoInMemorySidebarPreferencesStore(.init(sectionsMigratedHosts: [.local])))
        model.receiveSectionLayout(layout, for: .local)
        let actions = LeoAgentActions(
            clients: FakeMachineClients(daemon: SignalDaemon()), cli: .recordingForTests(), model: model,
            processRunner: LeoRecordingTemplateRunner(), refresh: {})
        window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: 320, height: 480), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LeoSidebarView(
            model: model, windowID: LeoWindowID(), actions: actions, terminals: LeoWindowTerminals(), dispatchPopover: controller))
        window.orderFront(nil)
        try await until("the grid never laid out") { @MainActor in self.anchor != nil && !self.menus.isEmpty }
    }

    func close() {
        controller.dismiss()
        window.close()
    }

    private var anchor: LeoDispatchPopoverAnchorView? {
        Self.views(LeoDispatchPopoverAnchorView.self, in: window.contentView).first { $0.frameOnScreen != nil }
    }

    private var center: NSPoint {
        let anchor = anchor!
        return anchor.convert(NSPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: nil)
    }

    func open() async throws {
        mouse.point = window.convertPoint(toScreen: center)
        controller.pointerMoved()
        let clock = clock
        try await until("no rest") { !clock.pending(1).isEmpty }
        time.now += LeoDispatchHover.rest
        clock.fire(1)
        try await until("never opened") { @MainActor in self.presenter.isOpen }
    }

    /// Through `NSApp.sendEvent`, so local event monitors see it.
    func send(_ type: NSEvent.EventType) throws {
        NSApp.sendEvent(try #require(NSEvent.mouseEvent(
            with: type, location: center, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
    }

    private static func views<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
        guard let view else { return [] }
        return (view as? View).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
    }
}

private struct SignalDaemon: LeoDaemonClient {
    func listAgents() async throws -> [LeoAgent] { [] }
    func spawn(_ request: LeoSpawnRequest) async throws -> LeoAgent { throw LeoDaemonError.transport("unused") }
    func start(_ name: String) async throws { throw LeoDaemonError.transport("unused") }
    func stop(_ name: String, wakeOnMessage: Bool?) async throws { throw LeoDaemonError.transport("unused") }
    func restart(_ name: String) async throws -> LeoAgent { throw LeoDaemonError.transport("unused") }
    func reset(_ name: String) async throws { throw LeoDaemonError.transport("unused") }
    func setTemplate(_ name: String, template: String) async throws { throw LeoDaemonError.transport("unused") }
    func rename(_ name: String, newName: String) async throws -> LeoAgent { throw LeoDaemonError.transport("unused") }
    func delete(_ name: String, force: Bool?, deleteBranch: Bool?) async throws { throw LeoDaemonError.transport("unused") }
    func deletePlan(_ name: String) async throws -> LeoDeletePlan { throw LeoDaemonError.transport("unused") }
    func logs(_ name: String, lines: Int?) async throws -> String { throw LeoDaemonError.transport("unused") }
}
