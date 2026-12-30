import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// B-064: the sidebar's "Agents" title and its New Agent button sat flush
/// against the window's titlebar. These host the real `LeoSidebarView` as
/// the content view of a real titled window (shown, never made key) and read
/// where the header lands through `leoSidebarHeaderFrameSink`, measured from
/// the top of the sidebar itself -- which fills the content area, so its top
/// is the titlebar's bottom edge.
@MainActor @Suite(.serialized)
struct LeoSidebarHeaderLayoutTests {
    private static let defaultWidth: CGFloat = 320
    private static let minimumSidebarWidth = LeoSidebarSplitMetrics.minimumWidth
    private static let height: CGFloat = 480

    @Test func headerTitleClearsTheTitlebarWithStandardSpacing() async throws {
        let (window, frames) = makeWindow(width: Self.defaultWidth)
        defer { window.close() }
        let title = try #require(await frames.settled(.title), "\(frames)")

        #expect(title.minY >= 8, "the Agents title sits \(title.minY) pt below the titlebar")
        #expect(
            LeoSidebarChromeMetrics.topInset == LeoSidebarChromeMetrics.itemSpacing,
            "the gap under the titlebar matches the rhythm between rows"
        )
    }

    @Test func newAgentButtonClearsTheTitlebarWithStandardSpacing() async throws {
        let (window, frames) = makeWindow(width: Self.defaultWidth)
        defer { window.close() }
        let button = try #require(await frames.settled(.accessory), "\(frames)")

        #expect(button.minY >= 6, "the New Agent button sits \(button.minY) pt below the titlebar")
    }

    @Test(arguments: [defaultWidth, minimumSidebarWidth])
    func headerTitleAndButtonShareARowWithAGapBetween(_ width: CGFloat) async throws {
        let (window, frames) = makeWindow(width: width)
        defer { window.close() }
        let title = try #require(await frames.settled(.title), "\(frames)")
        let button = try #require(await frames.settled(.accessory), "\(frames)")

        #expect(abs(title.midY - button.midY) <= 1, "title \(title) and button \(button) share a row")
        #expect(button.minX - title.maxX >= 8, "title \(title) and button \(button) keep a gap")
        #expect(button.maxX <= width, "the button \(button) stays inside the \(width) pt sidebar")
    }

    /// B-152: `headerRowHeight` is the row's height, not a minimum: the
    /// side panes' headers centre on `topInset + headerRowHeight / 2`
    /// (B-100), so a row that grew would move the sidebar's own line off it.
    @Test(arguments: [defaultWidth, minimumSidebarWidth])
    func headerRowIsExactlyHeaderRowHeightTallAndCentredOnItsLine(_ width: CGFloat) async throws {
        let (window, frames) = makeWindow(width: width)
        defer { window.close() }
        let row = try #require(await frames.settled(.row), "\(frames)")
        let title = try #require(await frames.settled(.title), "\(frames)")
        let button = try #require(await frames.settled(.accessory), "\(frames)")
        let height = LeoSidebarChromeMetrics.headerRowHeight
        let line = LeoSidebarChromeMetrics.topInset + height / 2

        #expect(row.height == height, "the header row \(row) is not \(height) pt tall")
        #expect(abs(row.midY - line) <= 0.5, "the header row \(row) centres off the \(line) pt line")
        #expect(abs(title.midY - line) <= 1, "the title \(title) centres off the \(line) pt line")
        #expect(abs(button.midY - line) <= 1, "the button \(button) centres off the \(line) pt line")
    }

    /// B-152: the row holds its height even when its accessory is taller,
    /// instead of growing and moving the line the side panes centre on.
    @Test func headerRowHoldsItsHeightAroundATallAccessory() async throws {
        let frames = HeaderFrames(contentSize: CGSize(width: Self.defaultWidth, height: Self.height))
        let window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: Self.defaultWidth, height: Self.height),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(
            rootView: LeoSidebarHeader("Agents") { Color.clear.frame(width: 20, height: 40) }
                .padding(.top, LeoSidebarChromeMetrics.topInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .environment(\.leoSidebarHeaderFrameSink) { part, frame in frames.record(part, frame) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.recordSidebar($0) }
        )
        window.orderFront(nil)
        let row = try #require(await frames.settled(.row), "\(frames)")

        #expect(row.height == LeoSidebarChromeMetrics.headerRowHeight, "the header row \(row) grew around its accessory")
    }

    /// One connectivity per width: a connected daemon (rows listed) at the
    /// default width, a loading one (no rows, its own sidebar row) at the minimum. The footer needs
    /// no daemon state, so it holds its place in all of them (B-113).
    private static let footerCases: [(CGFloat, LeoConnectivity)] = [
        (defaultWidth, .connected), (minimumSidebarWidth, .loading),
    ]

    /// B-065: the footer button bar sits below the list, inside the
    /// sidebar's margins, and doesn't move the header -- whatever the
    /// daemon's state (B-113).
    @Test(arguments: footerCases)
    func buttonBarSitsBelowTheListInsideTheSidebar(_ width: CGFloat, _ connectivity: LeoConnectivity) async throws {
        let (window, frames) = makeWindow(width: width, connectivity: connectivity)
        defer { window.close() }
        let bar = try #require(await frames.settled(.buttonBar), "\(frames)")
        let search = try #require(await frames.settled(.searchField), "\(frames)")
        let title = try #require(await frames.settled(.title), "\(frames)")
        let button = try #require(await frames.settled(.accessory), "\(frames)")
        let inset = LeoSidebarChromeMetrics.horizontalInset

        #expect(abs(bar.minX - inset) <= 1, "the bar \(bar) keeps the leading margin")
        #expect(abs(bar.maxX - (width - inset)) <= 1, "the bar \(bar) keeps the trailing margin of the \(width) pt sidebar")
        #expect(bar.minY > search.maxY + LeoSidebarChromeMetrics.itemSpacing, "the bar \(bar) sits below the search field \(search) and the list")
        #expect(
            abs(Self.height - bar.maxY - LeoSidebarChromeMetrics.itemSpacing) <= 1,
            "the bar \(bar) is pinned to the sidebar's bottom edge, one item-spacing up"
        )
        #expect(title.minY >= LeoSidebarChromeMetrics.topInset - 1, "the header \(title) keeps its top inset")
        #expect(button.minX - title.maxX >= LeoSidebarChromeMetrics.titleAccessoryMinSpacing, "title \(title) and button \(button) keep a gap")
    }

    @Test func titleAndTheThreeButtonsFitAtTheMinimumWidth() async throws {
        let width = Self.minimumSidebarWidth
        let (window, frames) = makeWindow(width: width, history: LeoWindowHistory(window: LeoWindowID()))
        defer { window.close() }
        let title = try #require(await frames.settled(.title), "\(frames)")
        let back = try #require(await frames.settled(.back), "\(frames)")
        let forward = try #require(await frames.settled(.forward), "\(frames)")
        let newAgent = try #require(await frames.settled(.newAgent), "\(frames)")

        #expect(title.minX >= 0)
        #expect(back.minX - title.maxX >= LeoSidebarChromeMetrics.titleAccessoryMinSpacing, "title \(title) and back \(back) keep a gap")
        #expect(forward.minX >= back.maxX, "back \(back) then forward \(forward)")
        #expect(newAgent.minX >= forward.maxX, "forward \(forward) then new agent \(newAgent)")
        #expect(newAgent.maxX <= width, "new agent \(newAgent) is inside the \(width) pt sidebar")
    }

    // MARK: - Harness

    /// Two running agents when connected; no rows in any other state.
    private func makeWindow(
        width: CGFloat, connectivity: LeoConnectivity = .connected, history: LeoWindowHistory? = nil
    ) -> (NSWindow, HeaderFrames) {
        let agents = connectivity == .connected ? (0 ..< 2).map {
            LeoAgentRow(host: .local, name: "agent-\($0)", template: nil, status: .running, activity: .idle, actionDetail: nil)
        } : []
        let model = LeoSidebarModel(snapshot: LeoSidebarSnapshot(rows: agents, connectivity: connectivity, generation: 1))
        let actions = LeoAgentActions(
            clients: FakeMachineClients(daemon: HeaderLayoutTestDaemon()), cli: .recordingForTests(), model: model, processRunner: LeoRecordingTemplateRunner(), refresh: {}
        )
        let frames = HeaderFrames(contentSize: CGSize(width: width, height: Self.height))
        let window = NSWindow(
            contentRect: NSRect(x: 120, y: 120, width: width, height: Self.height),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: LeoSidebarView(
                model: model, windowID: LeoWindowID(), actions: actions, terminals: LeoWindowTerminals(), history: history)
                .environment(\.leoSidebarHeaderFrameSink) { part, frame in frames.record(part, frame) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frames.recordSidebar($0) }
        )
        window.orderFront(nil)
        return (window, frames)
    }
}

/// The latest frame reported for each header part, relative to the
/// sidebar's own top-left corner (global space also counts the titlebar).
@MainActor
private final class HeaderFrames: CustomStringConvertible {
    private let contentSize: CGSize
    private var sidebar: CGRect?
    private var frames: [LeoSidebarHeaderPart: CGRect] = [:]

    init(contentSize: CGSize) {
        self.contentSize = contentSize
    }

    var description: String {
        "sidebar \(sidebar.map { "\($0)" } ?? "unreported") in a \(contentSize) content area; parts \(frames)"
    }

    func record(_ part: LeoSidebarHeaderPart, _ frame: CGRect) {
        frames[part] = frame
    }

    func recordSidebar(_ frame: CGRect) {
        sidebar = frame
    }

    /// `part`'s frame once layout has sized it, the sidebar fills the
    /// content area, and both have held still for a few polls; nil if that
    /// never happens.
    func settled(_ part: LeoSidebarHeaderPart, timeout: Duration = .seconds(10)) async -> CGRect? {
        let deadline = ContinuousClock.now + timeout
        var last: CGRect?
        var stablePolls = 0
        while ContinuousClock.now < deadline {
            let current = relativeFrame(of: part)
            stablePolls = (current != nil && current == last) ? stablePolls + 1 : 0
            if stablePolls >= 3 { return current }
            last = current
            try? await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }

    private func relativeFrame(of part: LeoSidebarHeaderPart) -> CGRect? {
        guard let sidebar, sidebar.size == contentSize, let frame = frames[part], !frame.isEmpty else { return nil }
        return frame.offsetBy(dx: -sidebar.minX, dy: -sidebar.minY)
    }
}

private struct HeaderLayoutTestDaemon: LeoDaemonClient {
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
