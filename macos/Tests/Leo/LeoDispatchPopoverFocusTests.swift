import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

extension LeoAppEventQueueTests {
/// Real dispatch rows in the real popover, clicked while another view has the
/// keyboard: a click in the popover must not make it key or move the window's
/// first responder, so typing carries on in the terminal. Clicks and keys go
/// through the app's event queue, as the window server would deliver them.
@MainActor @Suite(.serialized, .requiresActiveHost, .timeLimit(.minutes(1)))
struct LeoDispatchPopoverFocusTests {
    @Test func clickingARowLeavesTheKeyboardWhereItWas() async throws {
        let harness = try await PopoverFocusHarness()
        defer { harness.close() }

        let row = try harness.label(of: "d1")
        try await harness.click(NSPoint(x: row.midX, y: row.midY))

        #expect(harness.opened == ["d1"], "the row's click fired \(harness.opened.count) times")
        try await harness.expectKeyboardUnmoved()
    }

    @Test func clickingADisclosureLeavesTheKeyboardWhereItWas() async throws {
        let harness = try await PopoverFocusHarness()
        defer { harness.close() }

        // The disclosure button sits right after the row's label.
        let row = try harness.label(of: "d1")
        try await harness.click(NSPoint(x: row.maxX + 14, y: row.midY))

        try await harness.settle { harness.isFolded }
        #expect(harness.isFolded, "one click folds the nested dispatch")
        #expect(harness.opened.isEmpty)
        try await harness.expectKeyboardUnmoved()
    }

    @Test func clickingTheScrollAreaLeavesTheKeyboardWhereItWas() async throws {
        let harness = try await PopoverFocusHarness()
        defer { harness.close() }

        // Left of the nested row's indent: scroll area, no control.
        let row = try harness.label(of: "d2")
        try await harness.click(NSPoint(x: row.minX - 6, y: row.midY))

        #expect(harness.opened.isEmpty)
        try await harness.expectKeyboardUnmoved()
    }
}
}

/// The window's stand-in for a terminal: it holds the keyboard and records it.
private final class KeyRecordingView: NSView {
    private(set) var typed = ""
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { typed += event.characters ?? "" }
}

@MainActor private final class PopoverFocusHarness {
    private static let size = NSSize(width: 280, height: 120)

    let window: NSWindow
    private let model: LeoSidebarModel
    private let agent: LeoAgentRow
    private let recorder = KeyRecordingView(frame: NSRect(x: 100, y: 0, width: 300, height: 300))
    private let presenter = LeoDispatchPanelPresenter()
    private var mouseUps = 0
    private var monitor: Any?
    private(set) var opened: [String] = []

    var isFolded: Bool { model.disclosedDispatchRows(for: agent).first?.isCollapsed == true }

    init() async throws {
        agent = LeoAgentRow(host: .local, name: "a", template: nil, status: .running, activity: .idle, actionDetail: nil)
        let nodes = (1 ... 12).map { index in
            let dispatch = LeoDispatch(id: "d\(index)", name: "run \(index)", status: "running", callerAgent: "a", attachable: true)
            return LeoDispatchNode(dispatch: dispatch, depth: index == 2 ? 1 : 0)
        }
        let model = LeoSidebarModel(snapshot: LeoSidebarSnapshot(
            rows: [agent], connectivity: .connected, generation: 1, dispatchChildren: ["a": nodes],
            features: LeoDaemonFeatures(["dispatch_tree", "dispatch_attach"])
        ))
        self.model = model

        window = NSWindow(
            contentRect: NSRect(x: 160, y: 160, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 10, y: 130, width: 40, height: 40))
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        content.addSubview(recorder)
        content.addSubview(anchor)
        window.contentView = content
        model.dispatchAttachRequested = { _, _, _ in }

        LeoTestHostActivation.requestForeground()
        window.makeKeyAndOrderFront(nil)
        try await settle { self.window.isKeyWindow }
        try #require(window.isKeyWindow, "\(LeoTestHostActivation.focusDiagnostic())")
        try #require(window.makeFirstResponder(recorder))

        let agent = agent
        let rows = ScrollView {
            VStack(spacing: 0) {
                ForEach(model.disclosedDispatchRows(for: agent)) { item in
                    LeoDispatchItemRow(
                        item: item, row: agent, model: model, windowID: LeoWindowID(), baseIndent: 0,
                        opened: { [weak self] in self?.opened.append(item.id) }
                    )
                }
            }
            .padding(.horizontal, 10)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        let hosting = NSHostingController(rootView: rows)
        let shown = presenter.show(hosting, from: anchor)
        try #require(
            shown,
            "popover not shown: fitting \(hosting.view.fittingSize) frame \(hosting.view.frame) anchor \(anchor.visibleRect) window visible \(window.isVisible)"
        )
        try await settle { (try? self.label(of: "d2")) != nil && self.isPanelPlaced }
        try #require(isPanelPlaced, "the window server never placed the panel")

        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            if let self, event.window === presenter.window { mouseUps += 1 }
            return event
        }
    }

    /// The window server places a new window asynchronously, and a click posted
    /// before it has is delivered at the wrong point.
    private var isPanelPlaced: Bool {
        guard let window = presenter.window, let primary = NSScreen.screens.first,
              let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window.windowNumber))
                as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds)
        else { return false }
        return rect.origin == CGPoint(x: window.frame.minX, y: primary.frame.maxY - window.frame.maxY)
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        presenter.close()
        window.close()
    }

    /// The label area of `id`'s row, in the popover window's coordinates.
    func label(of id: String) throws -> NSRect {
        let catchers = Self.views(LeoRowClickCatcherView.self, in: presenter.window?.contentView)
            .filter { $0.identity == AnyHashable(id) && !$0.bounds.isEmpty }
            .map { $0.convert($0.bounds, to: nil) }
        // Two catchers a row: the label, and the trailing status after it.
        try #require(catchers.count == 2, "\(catchers.count) click areas for \(id)")
        return catchers.min { $0.minX < $1.minX }!
    }

    func click(_ point: NSPoint) async throws {
        let popover = try #require(presenter.window)
        let expectedUps = mouseUps + 1
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: popover.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            NSApp.postEvent(event, atStart: false)
        }
        try await settle { self.mouseUps >= expectedUps }
        try #require(mouseUps >= expectedUps, "the posted click was never dispatched")
    }

    /// The window is still key, its first responder is unchanged, and a key
    /// sent to whatever is key reaches it.
    func expectKeyboardUnmoved() async throws {
        #expect(NSApp.keyWindow === window, "the popover took key \(LeoTestHostActivation.focusDiagnostic())")
        #expect(presenter.window?.isKeyWindow != true)
        #expect(window.firstResponder === recorder)
        let before = recorder.typed
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: NSApp.keyWindow?.windowNumber ?? 0, context: nil, characters: "k", charactersIgnoringModifiers: "k",
            isARepeat: false, keyCode: UInt16(kVK_ANSI_K)))
        NSApp.postEvent(event, atStart: false)
        try await settle { self.recorder.typed != before }
        #expect(recorder.typed == before + "k", "the key never reached the focused view")
    }

    func settle(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }

    private static func views<View: NSView>(_ type: View.Type, in view: NSView?) -> [View] {
        guard let view else { return [] }
        return (view as? View).map { [$0] } ?? view.subviews.flatMap { views(type, in: $0) }
    }
}
