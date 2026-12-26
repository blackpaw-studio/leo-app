import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The hold against a plain table, where the test decides what happens between
/// one layout pass and the next: nothing here turns the main run loop unless
/// it says so.
@MainActor @Suite(.serialized)
struct LeoSidebarScrollHoldTimingTests {
    @Test(arguments: [CGFloat(0), 500])
    func scrollingAwayRightAfterTheListShrinksIsNotUndone(to destination: CGFloat) async throws {
        // The first ten rows are tall and about to shrink.
        let list = try await HeldTable.make(Array(repeating: 44, count: 10) + Array(repeating: 24, count: 90))
        defer { list.close() }
        await list.scroll(to: .greatestFiniteMagnitude)
        let end = list.offset

        for row in 0 ..< 10 { list.setHeight(24, of: row) }
        list.layout()
        try #require(list.offset < end, "AppKit clamped the shorter list")
        list.move(to: destination)
        list.layout()

        #expect(list.offset == destination)
    }

    @Test func viewsHandedOutAgainAfterALargeHoldAreNotReadAsMovedRows() async throws {
        let list = try await HeldTable.make(Array(repeating: 24, count: 200))
        defer { list.close() }
        await list.scroll(to: 1000)

        // A section of 80 rows appears above.
        let held = CGFloat(1000 + 80 * 24)
        list.insert(80, of: 24, at: 0)
        list.layout()
        try #require(list.offset == held, "the rows were held")
        // Another pass before the next record: the table gives the views of the
        // rows on screen to rows in a different order. Nothing moves.
        list.replaceShownRows()
        list.layout()

        #expect(list.offset == held)
    }

    /// A reload hands rows the views of other rows, with no scroll to tell it
    /// by.
    @Test func viewsHandedOutAgainByAReloadAreNotReadAsMovedRows() async throws {
        let list = try await HeldTable.make(Array(repeating: 24, count: 200))
        defer { list.close() }
        await list.scroll(to: 1000)

        list.reload(handingOutViewsFrom: 4)

        #expect(list.offset == 1000)
    }

    @Test(arguments: [
        // how far the tall row is cut off, and how far the list then scrolls
        (CGFloat(10), CGFloat(0)), // most of it shows: it is what stays
        (290, 80), // a sliver: the rows below it stay
    ])
    func aTallRowCutByTheTopEdgeIsHeldUnlessOnlyASliverShows(cut: CGFloat, scrolled: CGFloat) async throws {
        let list = try await HeldTable.make(Array(repeating: 24, count: 10) + [300] + Array(repeating: 24, count: 90))
        defer { list.close() }
        await list.scroll(to: list.top(of: 10) + cut)
        let offset = list.offset

        list.setHeight(380, of: 10)
        list.layout()

        #expect(list.offset == offset + scrolled)
    }

    /// A row in view grows with no change to any grid, so nothing but the
    /// table knows the popover's agent moved.
    @Test func aPopoverWhoseAgentsRowMovesIsPlacedAgainOrClosed() async throws {
        let presenter = HeldPopoverPresenter()
        let popover = LeoDispatchPopoverController(presenter: presenter, pointer: { .zero })
        popover.content = { _, _ in NSViewController() }
        let agent = LeoAgentID(host: .local, name: "agent")
        popover.slotsChanged([LeoDispatchGridSlot(agent: agent, sectionID: "s", style: .tiles)])
        let anchor = LeoDispatchPopoverAnchorView(controller: popover, agent: agent)
        anchor.frame = NSRect(x: 0, y: 0, width: 100, height: 20)
        let list = try await HeldTable.make(
            Array(repeating: 24, count: 100), behind: LeoDispatchPopoverAreaView(controller: popover), inRow: [30: anchor])
        defer { list.close() }
        await list.scroll(to: list.top(of: 20))
        try #require(popover.showForKeyboard(agent))
        let placed = try #require(presenter.placedBeside)

        list.setHeight(80, of: 25)
        list.layout()
        await list.turn()

        let now = anchor.convert(anchor.visibleRect.intersection(anchor.bounds), to: nil)
        try #require(now != placed, "the agent moved")
        #expect(popover.openAgent == nil || presenter.placedBeside == now)
    }
}

// MARK: - Harness

/// A table of rows of given heights with the hold behind it.
@MainActor private final class HeldTable: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private var heights: [CGFloat]
    private let table = NSTableView()
    private let scrollView = NSScrollView()
    private let window: NSWindow
    private let members: [Int: NSView]
    /// The row views a reload in progress gives each row.
    private var handedOut: [Int: NSTableRowView] = [:]

    var offset: CGFloat { scrollView.contentView.bounds.minY }
    var rowCount: Int { heights.count }

    /// `behind` sits behind the list as the hold does; `inRow` views are put
    /// in those rows.
    static func make(_ heights: [CGFloat], behind: NSView? = nil, inRow: [Int: NSView] = [:]) async throws -> HeldTable {
        let list = HeldTable(heights, behind: behind, inRow: inRow)
        list.layout()
        await list.turn()
        try #require(list.table.rowView(atRow: 0, makeIfNecessary: false) != nil, "the table draws")
        return list
    }

    private init(_ heights: [CGFloat], behind: NSView?, inRow: [Int: NSView]) {
        self.heights = heights
        members = inRow
        let frame = NSRect(x: 0, y: 0, width: 300, height: 600)
        window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        table.addTableColumn(NSTableColumn(identifier: .init("row")))
        table.headerView = nil
        table.style = .plain
        table.rowSizeStyle = .custom
        table.intercellSpacing = .zero
        table.dataSource = self
        table.delegate = self
        scrollView.frame = frame
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = table
        let hold = LeoSidebarScrollHoldView(frame: frame)
        let content = NSView(frame: frame)
        content.addSubview(hold)
        if let behind {
            behind.frame = frame
            content.addSubview(behind)
        }
        content.addSubview(scrollView)
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.orderFront(nil)
        table.reloadData()
    }

    func close() { window.close() }

    func numberOfRows(in tableView: NSTableView) -> Int { heights.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { heights[row] }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let view = NSView()
        if let member = members[row] { view.addSubview(member) }
        return view
    }

    /// Row views are reused, as the sidebar's are.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        guard handedOut.isEmpty else { return handedOut[row] ?? NSTableRowView() }
        let identifier = NSUserInterfaceItemIdentifier("row")
        if let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? NSTableRowView { return view }
        let view = NSTableRowView()
        view.identifier = identifier
        return view
    }

    func top(of row: Int) -> CGFloat { table.rect(ofRow: row).minY }

    func layout() {
        window.layoutIfNeeded()
        window.displayIfNeeded()
    }

    /// One turn of the main run loop, where the hold reads the rows anew.
    func turn() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    /// A scroll, with no turn after it.
    func move(to y: CGFloat) {
        let clip = scrollView.contentView
        let end = max(0, table.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: min(max(0, y), end)))
        scrollView.reflectScrolledClipView(clip)
    }

    /// A scroll that the hold has finished reading.
    func scroll(to y: CGFloat) async {
        move(to: y)
        layout()
        await turn()
    }

    func setHeight(_ height: CGFloat, of row: Int) {
        heights[row] = height
        withoutAnimation { table.noteHeightOfRows(withIndexesChanged: [row]) }
    }

    func insert(_ count: Int, of height: CGFloat, at row: Int) {
        heights.insert(contentsOf: Array(repeating: height, count: count), at: row)
        withoutAnimation { table.insertRows(at: IndexSet(integersIn: row ..< row + count), withAnimation: []) }
    }

    /// Removes the rows on screen and puts as many back in their place.
    func replaceShownRows() {
        let shown = table.rows(in: table.visibleRect)
        let rows = IndexSet(integersIn: shown.location ..< NSMaxRange(shown))
        withoutAnimation {
            table.beginUpdates()
            table.removeRows(at: rows, withAnimation: [])
            table.insertRows(at: rows, withAnimation: [])
            table.endUpdates()
        }
    }

    /// Reloads the list, giving each row on screen the view of the row
    /// `distance` below it, as a reload of the sidebar's list can.
    func reload(handingOutViewsFrom distance: Int) {
        let shown = table.rows(in: table.visibleRect)
        handedOut = Dictionary(uniqueKeysWithValues: (shown.location ..< NSMaxRange(shown)).compactMap { row in
            table.rowView(atRow: row + distance, makeIfNecessary: false).map { (row, $0) }
        })
        table.reloadData()
        layout()
        handedOut = [:]
    }

    private func withoutAnimation(_ change: () -> Void) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            change()
        }
    }
}
