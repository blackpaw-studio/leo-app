import AppKit
import SwiftUI

/// Keeps what the sidebar list shows where it is when rows above it change
/// height or number: the table keeps its scroll offset, so an agent above
/// starting work (its row gains a line), a dispatch row appearing, or a row
/// measured for the first time (the list guesses one line until then) moved
/// everything below it under the reader.
enum LeoSidebarScrollHold {
    /// The key of the new offset (`CGPoint`) in `leoSidebarWillHoldScroll`.
    static let originKey = "origin"

    /// How far to scroll after rows moved in the list, given how far each row
    /// that was on screen (and still is a row) moved, top first. That is the
    /// top row's own move, or a move two or more rows share if it is smaller:
    /// a row that re-sorted carries its dispatch rows with it, and the rows
    /// that stayed say what really shifted.
    static func shift(rowMoves: [CGFloat]) -> CGFloat {
        guard let top = rowMoves.first else { return 0 }
        // Grouped to the half point, AppKit's own pixel at 2x.
        let shared = Dictionary(grouping: rowMoves) { ($0 * 2).rounded() }.values
            .filter { $0.count > 1 }
            .compactMap(\.first)
            .sorted { $0 < $1 }
        return ([top] + shared).min { abs($0) < abs($1) } ?? 0
    }

    /// The offset that holds the rows in place. `recorded` is the offset they
    /// were last seen at; when the list got too short for it, AppKit has
    /// already clamped `current`, so the move is measured from `recorded`.
    /// An overscroll in progress is left alone, and none is added.
    static func offset(current: CGFloat, recorded: CGFloat, shift: CGFloat, limits: ClosedRange<CGFloat>) -> CGFloat {
        let tolerance: CGFloat = 0.5
        let isClamped = recorded > limits.upperBound + tolerance && current <= limits.upperBound + tolerance
        let base = isClamped ? recorded : current
        return min(max(base + shift, min(limits.lowerBound, current)), max(limits.upperBound, current))
    }
}

extension Notification.Name {
    /// Posted with the list's clip view just before the offset is changed to
    /// hold its rows in place, which is not a scroll the user sees.
    static let leoSidebarWillHoldScroll = Notification.Name("leoSidebarWillHoldScroll")
}

extension View {
    /// Holds this list's visible rows in place (`LeoSidebarScrollHold`),
    /// except across a change of `listing`: what the user asked the list to
    /// show, so a new filter is not held to the old rows.
    func leoHoldsScrollPosition(listing: @escaping () -> String) -> some View {
        background(LeoSidebarScrollHoldBackdrop(listing: listing).accessibilityHidden(true))
    }
}

private struct LeoSidebarScrollHoldBackdrop: NSViewRepresentable {
    let listing: () -> String

    func makeNSView(context: Context) -> LeoSidebarScrollHoldView { LeoSidebarScrollHoldView() }

    func updateNSView(_ view: LeoSidebarScrollHoldView, context: Context) {
        view.listing = listing
    }
}

/// The view behind the sidebar list that watches its table's rows. It takes
/// no part in hit testing.
///
/// The rows on screen are noted at every scroll. Their frame changes arrive
/// while the table lays out, so the offset is corrected before anything is
/// drawn.
final class LeoSidebarScrollHoldView: NSView {
    private struct Held {
        weak var view: NSTableRowView?
        let index: Int
        /// The row's top in the table, not on screen.
        let top: CGFloat
        /// Cut off by the top edge.
        let isClipped: Bool
    }

    private struct Record {
        let rows: [Held]
        let offset: CGFloat
        let documentHeight: CGFloat
        let rowCount: Int
        let listing: String
    }

    var listing: () -> String = { "" }

    private weak var scrollView: NSScrollView?
    private var record: Record?
    private var isHolding = false
    private var isRecordScheduled = false

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { scheduleRecord() }
    }

    /// The list's table can arrive after this view lays out, so each layout
    /// looks again.
    override func layout() {
        super.layout()
        if scrollView?.window == nil { scheduleRecord() }
    }

    private var table: NSTableView? { scrollView?.documentView as? NSTableView }

    private func attachIfNeeded() {
        if scrollView?.window != nil, table != nil { return }
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        record = nil
        scrollView = LeoTerminalsViewport.tableScrollView(behind: self)
        guard let clip = scrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: clip)
    }

    private func scheduleRecord() {
        guard !isRecordScheduled else { return }
        isRecordScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.isRecordScheduled = false
                self?.takeRecord()
            }
        }
    }

    /// Notes the rows on screen and watches them move.
    private func takeRecord() {
        attachIfNeeded()
        guard let scrollView, let table else { return }
        let offset = scrollView.contentView.bounds.minY
        let visible = table.rows(in: table.visibleRect)
        let rows = (visible.location ..< NSMaxRange(visible)).compactMap { index -> Held? in
            guard let view = table.rowView(atRow: index, makeIfNecessary: false) else { return nil }
            return Held(view: view, index: index, top: view.frame.minY, isClipped: view.frame.minY < offset - 0.5)
        }
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSView.frameDidChangeNotification, object: nil)
        for view in rows.compactMap(\.view) + [table as NSView] {
            view.postsFrameChangedNotifications = true
            center.addObserver(self, selector: #selector(rowsMoved), name: NSView.frameDidChangeNotification, object: view)
        }
        record = Record(
            rows: rows, offset: offset, documentHeight: table.frame.height, rowCount: table.numberOfRows, listing: listing())
    }

    /// A change of offset with the list as tall as before is a scroll; with a
    /// new height it may be AppKit clamping under a change still being made.
    @objc private func scrolled() {
        guard !isHolding else { return }
        guard table?.frame.height == record?.documentHeight else { return rowsMoved() }
        takeRecord()
        // Rows the scroll brought in are only there once the table has laid out.
        scheduleRecord()
    }

    @objc private func rowsMoved() {
        holdRows()
        scheduleRecord()
    }

    private func holdRows() {
        guard !isHolding, let scrollView, let table, let record else { return }
        let clip = scrollView.contentView
        let top = -scrollView.contentInsets.top
        // At the top the list stays at the top, and shows what arrives there.
        guard record.offset > top + 0.5, record.listing == listing() else { return }
        let current = clip.bounds.minY
        // The table reuses the views of rows scrolled away, before the next
        // record. Once the offset has changed, only a view still at its row
        // is known to be the same row.
        let isScrolled = abs(current - record.offset) > 0.5
        let listed = record.rows.filter { held in
            let index = held.view.map { table.row(for: $0) } ?? -1
            return index >= 0 && (!isScrolled || index == held.index)
        }
        // With the same rows, one cut off by the top edge that changes height
        // grows off screen; with rows added or removed it is where a section
        // may just have been opened, so it counts.
        let whole = listed.filter { !$0.isClipped }
        let anchors = table.numberOfRows == record.rowCount && !whole.isEmpty ? whole : listed
        let shift = LeoSidebarScrollHold.shift(rowMoves: anchors.compactMap { held in held.view.map { $0.frame.minY - held.top } })
        let bottom = max(top, table.frame.height - clip.bounds.height + scrollView.contentInsets.bottom)
        let offset = LeoSidebarScrollHold.offset(current: current, recorded: record.offset, shift: shift, limits: top ... bottom)
        guard abs(offset - current) > 0.5 else { return }
        // What moved is accounted for from here on.
        self.record = Record(
            rows: record.rows.map { held in
                Held(
                    view: held.view, index: held.view.map { table.row(for: $0) } ?? held.index,
                    top: held.view?.frame.minY ?? held.top, isClipped: held.isClipped)
            },
            offset: offset, documentHeight: table.frame.height, rowCount: table.numberOfRows, listing: record.listing)
        let origin = NSPoint(x: clip.bounds.minX, y: offset)
        isHolding = true
        defer { isHolding = false }
        NotificationCenter.default.post(name: .leoSidebarWillHoldScroll, object: clip, userInfo: [LeoSidebarScrollHold.originKey: origin])
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }
}
