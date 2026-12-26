import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

// MARK: - Harness

@MainActor final class HeldPopoverPresenter: LeoDispatchPopoverPresenting {
    private(set) var isOpen = false
    /// Where the popover was last placed: its anchor, in window coordinates.
    private(set) var placedBeside: CGRect?
    private(set) weak var anchor: NSView?
    var frame: CGRect? { isOpen ? CGRect(x: 2000, y: 0, width: 200, height: 200) : nil }
    var window: NSWindow? { nil }

    func show(_ content: NSViewController, from anchor: NSView) -> Bool {
        isOpen = true
        self.anchor = anchor
        placedBeside = anchor.convert(anchor.visibleRect.intersection(anchor.bounds), to: nil)
        return true
    }

    func close() { isOpen = false }
}

/// 70 agents in a 300×600 window: a working one has two lines, any other one.
@MainActor final class ScrollHoldSidebar {
    struct State {
        var working: Set<Int> = []
        /// Agents with three running dispatches.
        var dispatching: Set<Int> = []
        /// Listed under Stopped, at the end of the list.
        var stopped: Set<Int> = []
        var removed: Set<Int> = []
    }

    struct ShownRow {
        let view: NSTableRowView
        let index: Int
        let screenY: CGFloat
    }

    private let window: NSWindow
    private let model: LeoSidebarModel
    private var generation = 1
    private static let agentCount = 70

    var table: NSTableView { Self.tables(in: window.contentView).first ?? NSTableView() }
    private var scrollView: NSScrollView { table.enclosingScrollView ?? NSScrollView() }
    var offset: CGFloat { scrollView.contentView.bounds.minY }

    static func make(
        state: State = State(), grids: Bool = false, popover: LeoDispatchPopoverController? = nil
    ) async throws -> ScrollHoldSidebar {
        let sidebar = ScrollHoldSidebar(state: state, grids: grids, popover: popover)
        for _ in 0 ..< 200 where (tables(in: sidebar.window.contentView).first?.numberOfRows ?? 0) < 10 {
            await sidebar.settle(turns: 1)
        }
        try #require(sidebar.table.numberOfRows >= 10, "the list fills")
        await sidebar.settle()
        return sidebar
    }

    private init(state: State, grids: Bool, popover: LeoDispatchPopoverController?) {
        model = LeoSidebarModel(snapshot: Self.snapshot(state, generation: 1))
        if grids {
            let styles: [String] = ["rows", "tiles", "compact", "chips", "focus", "rows"]
            model.layouts[.local] = LeoSectionLayout(rev: 1, sections: styles.enumerated().map { index, style in
                LeoAgentSection(
                    id: "s\(index)", name: "Section \(index)", density: style == "tiles" ? .tiles : .rows, styleRaw: style,
                    agents: (0 ..< 8).map { "agent-\(index * 10 + $0)" })
            })
        }
        let actions = LeoAgentActions(
            clients: FakeMachineClients(daemon: ScrollHoldDaemon()), cli: .recordingForTests(), model: model,
            processRunner: LeoRecordingTemplateRunner(), refresh: {}
        )
        window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 300, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LeoSidebarView(
            model: model, windowID: LeoWindowID(), actions: actions, terminals: LeoWindowTerminals(), dispatchPopover: popover
        ))
        window.orderFront(nil)
    }

    func close() { window.close() }

    func apply(_ state: State) {
        generation += 1
        model.receive(Self.snapshot(state, generation: generation), for: .local)
    }

    func filter(_ query: String) { model.query = query }

    /// A scroll: the clip view moves, as far as the list goes.
    func scroll(to y: CGFloat) {
        let clip = scrollView.contentView
        let maxY = max(0, table.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(0, y), maxY)))
        scrollView.reflectScrolledClipView(clip)
    }

    /// Scrolls there a screenful at a time, so every row passed is measured.
    func scrollDown(to y: CGFloat) async {
        var next = offset
        while next < y {
            next = min(next + 400, y)
            let before = offset
            scroll(to: next)
            await settle()
            if offset <= before { break }
        }
    }

    func settle(turns: Int = 6) async {
        for _ in 0 ..< turns {
            window.layoutIfNeeded()
            window.displayIfNeeded()
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
    }

    /// The rows wholly below the top edge and at least partly above the bottom.
    func wholeRows() -> [ShownRow] {
        let range = table.rows(in: table.visibleRect)
        return (range.location ..< NSMaxRange(range)).compactMap { index in
            guard let view = table.rowView(atRow: index, makeIfNecessary: false), view.frame.minY >= offset else { return nil }
            return ShownRow(view: view, index: index, screenY: view.frame.minY - offset)
        }
    }

    /// How far each of `rows` still in the list and on screen has moved. A
    /// scroll alone leaves a row its index; a view given another one has been
    /// recycled.
    func moves(of rows: [ShownRow], keepingIndex: Bool = false) -> [CGFloat] {
        rows.filter { keepingIndex ? table.row(for: $0.view) == $0.index : table.row(for: $0.view) >= 0 }
            .filter { $0.view.frame.minY < offset + scrollView.contentView.bounds.height }
            .map { $0.view.frame.minY - offset - $0.screenY }
    }

    /// The table row whose grid or agent row shows `name`, among those drawn
    /// while scrolling down to it.
    func row(showing name: String) -> Int? {
        for index in 0 ..< table.numberOfRows {
            guard let view = table.view(atColumn: 0, row: index, makeIfNecessary: true) else { continue }
            if Self.anchors(in: view).contains(where: { $0.agent.name == name }) { return index }
        }
        return nil
    }

    private static func anchors(in view: NSView) -> [LeoDispatchPopoverAnchorView] {
        (view as? LeoDispatchPopoverAnchorView).map { [$0] } ?? view.subviews.flatMap { anchors(in: $0) }
    }

    private static func tables(in view: NSView?) -> [NSTableView] {
        guard let view else { return [] }
        return (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap { tables(in: $0) }
    }

    private static func snapshot(_ state: State, generation: Int) -> LeoSidebarSnapshot {
        let rows = (0 ..< agentCount).filter { !state.removed.contains($0) }.map { index in
            LeoAgentRow(
                host: .local, name: "agent-\(index)", template: nil,
                status: index >= 62 || state.stopped.contains(index) ? .stopped : .running,
                activity: state.working.contains(index) ? .working : .idle, actionDetail: nil, attention: nil
            )
        }
        let children = Dictionary(uniqueKeysWithValues: state.dispatching.map { index in
            ("agent-\(index)", (1 ... 3).map { number in
                LeoDispatchNode(dispatch: LeoDispatch(id: "d\(index)-\(number)", name: "d\(number)", role: "plan", status: "running"), depth: 0)
            })
        })
        return LeoSidebarSnapshot(
            rows: rows, connectivity: .connected, generation: generation, dispatchChildren: children,
            features: LeoDaemonFeatures(["dispatch_tree"]), featuresHost: .local)
    }
}

private struct ScrollHoldDaemon: LeoDaemonClient {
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
