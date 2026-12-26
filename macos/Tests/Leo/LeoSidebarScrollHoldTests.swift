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
        (0, 1583, 0, 1359, 0), // scrolled away after the clamp: stays there
        (500, 1583, -224, 1359, 276),
    ])
    func theOffsetHoldsTheRowsWithoutAddingOverscroll(
        current: CGFloat, recorded: CGFloat, shift: CGFloat, end: CGFloat, expected: CGFloat
    ) {
        #expect(LeoSidebarScrollHold.offset(current: current, recorded: recorded, shift: shift, limits: 0 ... end) == expected)
    }

    // MARK: The real list

    enum Change: CaseIterable {
        case rowsAboveGrow, rowsAboveShrink, dispatchesStartAbove, dispatchesEndAbove

        /// Agent 4's row is a sliver at the top edge; the list only re-measures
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
        sidebar.scroll(to: sidebar.table.rect(ofRow: 6).maxY - 8)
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
        // Every third row has a second line, which the list learns only on drawing it.
        let mixed = ScrollHoldSidebar.State(working: Set(stride(from: 0, to: 70, by: 3)))
        let sidebar = try await ScrollHoldSidebar.make(
            state: unmeasured == .changedBehind ? .init() : mixed, grids: unmeasured == .jumpOverGrids)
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

    enum Regroup: CaseIterable {
        /// A row above the view moves below it.
        case reorderedAbove
        /// The row at the top edge goes; the ones after it are what still show.
        case topRowRemoved
    }

    @Test(arguments: Regroup.allCases)
    func regroupingLeavesTheSurvivingRowsInPlace(_ regroup: Regroup) async throws {
        let sidebar = try await ScrollHoldSidebar.make()
        defer { sidebar.close() }
        await sidebar.scrollDown(to: 700)
        // Row 30 is agent-28, exactly at the top edge.
        sidebar.scroll(to: sidebar.table.rect(ofRow: 30).minY)
        await sidebar.settle()
        let shown = Array(sidebar.wholeRows().dropFirst())

        sidebar.apply(regroup == .reorderedAbove ? .init(stopped: [2]) : .init(removed: [28]))
        await sidebar.settle()

        let moves = sidebar.moves(of: shown)
        try #require(moves.count > 5, "rows stay on screen")
        #expect(moves.allSatisfy { abs($0) <= Self.tolerance }, "rows moved \(moves)")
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

    /// Rows in view growing above the popover's agent move it down; the
    /// popover goes with it or closes, never staying beside another.
    @Test func aPopoverWhoseAgentMovesIsPlacedAgainOrClosed() async throws {
        let presenter = HeldPopoverPresenter()
        let popover = LeoDispatchPopoverController(presenter: presenter, pointer: { .zero })
        let sidebar = try await ScrollHoldSidebar.make(state: .init(dispatching: [15]), grids: true, popover: popover)
        defer { sidebar.close() }
        let tiles = try #require(sidebar.row(showing: "agent-15"))
        await sidebar.scrollDown(to: sidebar.table.rect(ofRow: tiles).minY - 200)
        try #require(popover.showForKeyboard(LeoAgentID(host: .local, name: "agent-15")))
        let placed = try #require(presenter.placedBeside)

        // Agent 7, in view above the tiles, gains three dispatch rows.
        sidebar.apply(.init(dispatching: [7, 15]))
        await sidebar.settle()

        let anchor = try #require(presenter.anchor)
        let now = anchor.convert(anchor.visibleRect.intersection(anchor.bounds), to: nil)
        try #require(abs(now.minY - placed.minY) > Self.tolerance, "the agent moved")
        #expect(popover.openAgent == nil || presenter.placedBeside == now)
    }
}
