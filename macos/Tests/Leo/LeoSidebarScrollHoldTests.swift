import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// What the sidebar list shows moves only when it is scrolled, whatever
/// happens to the rows above it. Turns of the main run loop are counted,
/// never waited on.
@MainActor @Suite(.serialized)
struct LeoSidebarScrollHoldTests {
    /// A point of rounding in AppKit's own layout.
    private static let tolerance: CGFloat = 1
    private static let step: CGFloat = 37

    // MARK: How far to scroll

    @Test(arguments: [
        ([CGFloat](), CGFloat(0)),
        ([15, 15, 15], 15), // rows above grew
        ([-15, -15, -15], -15), // rows above shrank
        ([0, 15, 15, 15], 0), // a row in view grew: what is above it stays
        ([-200, 0, 0, 0], 0), // the top row re-sorted away
        ([-200, -200, -200, -24, -24, -24], -24), // and took its dispatch rows
        ([15], 15),
    ])
    func theShiftIsWhatTheRowsThatStayedShare(moves: [CGFloat], shift: CGFloat) {
        #expect(LeoSidebarScrollHold.shift(rowMoves: moves) == shift)
    }

    @Test(arguments: [
        // current, recorded, shift, the end of the list, expected
        (CGFloat(400), CGFloat(400), CGFloat(15), CGFloat(1000), CGFloat(415)),
        (985, 1000, -15, 985, 985), // AppKit already clamped a shorter list
        (1000, 1000, 15, 1000, 1000), // never past the end
        (10, 10, -30, 1000, 0), // nor past the start
        (1020, 1000, 0, 1000, 1020), // an overscroll in progress stays
    ])
    func theOffsetHoldsTheRowsWithoutAddingOverscroll(
        current: CGFloat, recorded: CGFloat, shift: CGFloat, end: CGFloat, expected: CGFloat
    ) {
        #expect(LeoSidebarScrollHold.offset(current: current, recorded: recorded, shift: shift, limits: 0 ... end) == expected)
    }

    // MARK: The real list

    enum Change: CaseIterable {
        case rowsAboveGrow, rowsAboveShrink, dispatchesStartAbove, dispatchesEndAbove

        /// Agent 4's row is cut off by the top edge; the list only re-measures
        /// rows it is drawing.
        var before: ScrollHoldSidebar.State {
            switch self {
            case .rowsAboveGrow, .dispatchesStartAbove: .init()
            case .rowsAboveShrink: .init(working: [2, 3, 4])
            case .dispatchesEndAbove: .init(dispatching: [1])
            }
        }

        var after: ScrollHoldSidebar.State {
            switch self {
            case .rowsAboveGrow: .init(working: [2, 3, 4])
            case .dispatchesStartAbove: .init(dispatching: [1])
            case .rowsAboveShrink, .dispatchesEndAbove: .init()
            }
        }
    }

    @Test(arguments: Change.allCases)
    func aChangeAboveMidScrollLeavesWhatShowsInPlace(_ change: Change) async throws {
        let sidebar = try await ScrollHoldSidebar.make(state: change.before)
        defer { sidebar.close() }
        await sidebar.scrollDown(to: 700)
        // Row 6: the machine's header, the Running title, then agent-0.
        sidebar.scroll(to: sidebar.table.rect(ofRow: 6).minY + 8)
        await sidebar.settle()
        let shown = sidebar.wholeRows()
        let height = sidebar.table.frame.height

        sidebar.apply(change.after)
        await sidebar.settle()

        try #require(sidebar.table.frame.height != height, "the change resized the list")
        let moves = sidebar.moves(of: shown)
        try #require(moves.count > 5, "rows stay on screen")
        #expect(moves.allSatisfy { abs($0) <= Self.tolerance }, "rows moved \(moves)")
    }

    enum Unmeasured: CaseIterable {
        /// A jump to the end passes rows the list only guessed the height of.
        case jumpToTheEnd, jumpOverGrids
        /// Rows scrolled past change height, which the list learns on the way back.
        case changedBehind
    }

    @Test(arguments: Unmeasured.allCases)
    func scrollingUpOverUnmeasuredRowsMovesThemByTheScrollAlone(_ unmeasured: Unmeasured) async throws {
        let sidebar = try await ScrollHoldSidebar.make(grids: unmeasured == .jumpOverGrids)
        defer { sidebar.close() }
        if unmeasured == .changedBehind {
            await sidebar.scrollDown(to: .greatestFiniteMagnitude)
            sidebar.apply(.init(working: Set(0 ..< 20)))
        } else {
            sidebar.scroll(to: .greatestFiniteMagnitude)
        }
        await sidebar.settle()

        var steps = 0
        // Stops short of the start, where the last step is cut to what is left.
        while sidebar.offset > Self.step, steps < 300 {
            steps += 1
            let shown = sidebar.wholeRows()
            sidebar.scroll(to: sidebar.offset - Self.step)
            await sidebar.settle(turns: 2)
            let moves = sidebar.moves(of: shown, keepingIndex: true)
            try #require(
                moves.allSatisfy { abs($0 - Self.step) <= Self.tolerance },
                "step \(steps): rows moved \(moves)"
            )
        }
        #expect(steps > 20, "the list is long enough to scroll")
    }

    /// A new filter is a new list: it is not scrolled to keep an old row
    /// where it was.
    @Test func typingAFilterDoesNotScrollToTheOldRows() async throws {
        let sidebar = try await ScrollHoldSidebar.make(state: .init(dispatching: Set(0 ..< 70)))
        defer { sidebar.close() }
        await sidebar.scrollDown(to: 700)

        sidebar.filter("1")
        await sidebar.settle()

        #expect(sidebar.offset == 700)
    }

    @Test func atTheTopTheListStaysAtTheTop() async throws {
        let sidebar = try await ScrollHoldSidebar.make()
        defer { sidebar.close() }

        sidebar.apply(.init(working: [0, 1, 2], dispatching: [1]))
        await sidebar.settle()

        #expect(sidebar.offset == 0)
    }

    /// At the end a shorter list is clamped by AppKit itself, which must not
    /// be corrected for twice.
    @Test func atTheEndRowsGoingAndComingAboveLeaveWhatShowsInPlace() async throws {
        let sidebar = try await ScrollHoldSidebar.make(state: .init(dispatching: [1]))
        defer { sidebar.close() }
        await sidebar.scrollDown(to: .greatestFiniteMagnitude)

        for state in [ScrollHoldSidebar.State(), .init(dispatching: [1])] {
            let shown = sidebar.wholeRows()
            let height = sidebar.table.frame.height
            sidebar.apply(state)
            await sidebar.settle()
            try #require(sidebar.table.frame.height != height, "the change resized the list")
            let moves = sidebar.moves(of: shown)
            #expect(moves.allSatisfy { abs($0) <= Self.tolerance }, "rows moved \(moves)")
        }
    }

    /// Holding the rows is not a scroll, so it does not close the popover
    /// beside one of them.
    @Test func holdingTheRowsKeepsTheDispatchPopoverOpen() async throws {
        let presenter = HeldPopoverPresenter()
        let popover = LeoDispatchPopoverController(presenter: presenter, pointer: { .zero })
        // Section 0 lists agents 0-7 as rows; section 1 is tiles with agent-15.
        let sidebar = try await ScrollHoldSidebar.make(state: .init(dispatching: [15]), grids: true, popover: popover)
        defer { sidebar.close() }
        let tiles = try #require(sidebar.row(showing: "agent-15"))
        await sidebar.scrollDown(to: sidebar.table.rect(ofRow: tiles).minY - 40)
        try #require(popover.showForKeyboard(LeoAgentID(host: .local, name: "agent-15")))
        let shown = sidebar.wholeRows()
        let offset = sidebar.offset

        // Dispatch rows appear under agent-1, above the view.
        sidebar.apply(.init(dispatching: [1, 15]))
        await sidebar.settle()

        try #require(sidebar.offset > offset, "the rows were held")
        #expect(sidebar.moves(of: shown).allSatisfy { abs($0) <= Self.tolerance })
        #expect(popover.openAgent?.name == "agent-15")
    }
}

// MARK: - Harness

@MainActor private final class HeldPopoverPresenter: LeoDispatchPopoverPresenting {
    private(set) var isOpen = false
    var frame: CGRect? { isOpen ? CGRect(x: 2000, y: 0, width: 200, height: 200) : nil }
    var window: NSWindow? { nil }

    func show(_ content: NSViewController, from anchor: NSView) -> Bool {
        isOpen = true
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
        let rows = (0 ..< agentCount).map { index in
            LeoAgentRow(
                host: .local, name: "agent-\(index)", template: nil, status: index >= 62 ? .stopped : .running,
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
