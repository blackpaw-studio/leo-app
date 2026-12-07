import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Texts the merge view tests resolve: 200 numbered lines, yours and the
/// agent's edits apart from one conflict, with chunks of different heights
/// on each side so the panes need pads to line up.
enum LeoMergeFixtures {
    static let baseLines = (1...200).map { "let value\($0) = compute(\($0))" }

    /// Line 20 becomes three lines; line 120 changes (the conflict).
    static let mineLines: [String] = {
        var lines = baseLines
        lines[119] = "let value120 = mine(120)"
        lines.replaceSubrange(19...19, with: ["let mineA = 1", "let mineB = 2", "let mineC = 3"])
        return lines
    }()

    /// Lines 60–64 go; line 120 becomes two (the conflict); two lines after 180.
    static let theirsLines: [String] = {
        var lines = baseLines
        lines.insert(contentsOf: ["let theirsA = 1", "let theirsB = 2"], at: 180)
        lines.replaceSubrange(119...119, with: ["let value120 = theirs(120)", "let theirsExtra = 120"])
        lines.removeSubrange(59...63)
        return lines
    }()

    static func text(_ lines: [String]) -> String { lines.joined(separator: "\n") + "\n" }
    static let base = text(baseLines)
    static let mine = text(mineLines)
    static let theirs = text(theirsLines)
}

/// A document whose buffer has unsaved edits while the agent changed the
/// file: the conflict the resolve view opens on.
@MainActor
enum LeoMergeConflict {
    static let rocket = LeoAgentEditLabel(agent: "Rocket", machine: "This Mac")

    static func open(
        _ sandbox: LeoFileSandbox, access: any LeoFileAccess, host: LeoHostID = .local,
        base: String = LeoMergeFixtures.base, mine: String = LeoMergeFixtures.mine, theirs: String = LeoMergeFixtures.theirs
    ) async throws -> LeoEditorDocument {
        let path = try sandbox.file("a.txt", base)
        let document = try await LeoEditorDocument.open(LeoEditorFileID(host: host, path: path), access: access, policy: .default)
        document.buffer.replaceUndoably(with: mine, actionName: "Typing", isOwnGroup: true)
        try sandbox.file("a.txt", theirs)
        #expect(await document.checkDisk() == .conflict)
        return document
    }
}

/// A resolve view in a window of its own, laid out the way the tab hosts it.
@MainActor
final class LeoMergeViewRig {
    let window: NSWindow
    let controller: LeoMergeViewController
    private(set) var exits: [LeoMergeViewController.Exit] = []

    init(
        document: LeoEditorDocument, label: LeoAgentEditLabel? = nil, size: NSSize = NSSize(width: 1000, height: 640),
        configure: (inout LeoMergeViewController.Dependencies) -> Void = { _ in }
    ) async {
        var dependencies = LeoMergeViewController.Dependencies.inline
        configure(&dependencies)
        controller = LeoMergeViewController(document: document, label: label ?? LeoMergeConflict.rocket, dependencies: dependencies)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        controller.onExit = { [weak self] exit in self?.exits.append(exit) }
        window.contentView = controller.view
        controller.view.frame = NSRect(origin: .zero, size: size)
        await controller.settle()
        layOut()
        // The view opens on the first conflict once the panes are sized.
        await nextTurn()
        layOut()
    }

    func close() {
        controller.close()
        window.contentView = nil
        window.close()
    }

    var panes: [LeoDiffSide] { [controller.agentPane, controller.yoursPane, controller.resultPane].compactMap { $0 } }

    func layOut() {
        controller.view.layoutSubtreeIfNeeded()
        for pane in panes {
            pane.layOutViewport()
            pane.textView.layoutSubtreeIfNeeded()
        }
        controller.view.layoutSubtreeIfNeeded()
    }

    /// Scrolls `pane` as a real scroll does: never past the document's ends.
    func scroll(_ pane: LeoDiffSide, toY y: CGFloat) {
        let clip = pane.scrollView.contentView
        let target = clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: y), size: clip.bounds.size)).origin
        clip.scroll(to: target)
        pane.scrollView.reflectScrolledClipView(clip)
        layOut()
    }

    /// Scrolls `pane` so `line` sits a third of the way down it.
    func scroll(_ pane: LeoDiffSide, showingLine line: Int) {
        guard let top = pane.textTop(ofLine: line) else { return }
        scroll(pane, toY: max(0, top - pane.scrollView.contentView.bounds.height / 3))
    }

    /// Types `text` into the Result at `location`, as the keyboard does.
    func type(_ text: String, inResultAt location: Int) throws {
        let textView = try #require(controller.resultPane?.textView)
        textView.setSelectedRange(NSRange(location: location, length: 0))
        textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// Each chunk's first row sits at the same height in every pane that has
    /// a line of it (TextKit's geometry, only lines laid out in every pane
    /// measured). Returns how many chunk starts were compared.
    @discardableResult
    func expectChunkStartsLevel(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
        let session = try #require(controller.session, sourceLocation: sourceLocation)
        let agent = try #require(controller.agentPane, sourceLocation: sourceLocation)
        let yours = try #require(controller.yoursPane, sourceLocation: sourceLocation)
        let result = try #require(controller.resultPane, sourceLocation: sourceLocation)
        let columns: [(LeoDiffSide, KeyPath<LeoMergeLayout.Extent, Range<Int>>, String)] = [
            (agent, \.theirs, "agent"), (yours, \.mine, "yours"), (result, \.result, "result"),
        ]
        var compared = 0
        for (index, extent) in session.extents.enumerated() {
            let starts = columns.compactMap { pane, lines, name -> (String, CGFloat)? in
                let first = extent[keyPath: lines]
                guard !first.isEmpty, LeoDiffSideProbe.viewportLines(pane)?.contains(first.lowerBound) == true,
                      let y = LeoDiffSideProbe.offsetFromTop(pane, line: first.lowerBound) else { return nil }
                let height = pane.scrollView.contentView.bounds.height
                return (0..<height).contains(y) ? (name, y) : nil
            }
            guard starts.count >= 2, let low = starts.map(\.1).min(), let high = starts.map(\.1).max() else { continue }
            #expect(high - low <= 1, "\(label): chunk \(index) starts at \(starts)", sourceLocation: sourceLocation)
            compared += 1
        }
        return compared
    }

    /// Each aligned row on screen in two or more panes (the k-th line of a
    /// chunk in each) sits at the same height in each; returns how many rows
    /// all three showed.
    @discardableResult
    func expectRowsLevel(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> Int {
        let session = try #require(controller.session, sourceLocation: sourceLocation)
        let columns: [(LeoDiffSide, KeyPath<LeoMergeLayout.Extent, Range<Int>>)] = [
            (try #require(controller.agentPane, sourceLocation: sourceLocation), \.theirs),
            (try #require(controller.yoursPane, sourceLocation: sourceLocation), \.mine),
            (try #require(controller.resultPane, sourceLocation: sourceLocation), \.result),
        ]
        var inAllThree = 0
        for extent in session.extents {
            let rows = columns.map { extent[keyPath: $0.1].count }.max() ?? 0
            for row in 0..<rows {
                let tops = columns.compactMap { pane, lines -> CGFloat? in
                    let range = extent[keyPath: lines]
                    guard row < range.count, LeoDiffSideProbe.viewportLines(pane)?.contains(range.lowerBound + row) == true,
                          let y = LeoDiffSideProbe.offsetFromTop(pane, line: range.lowerBound + row),
                          (0..<pane.scrollView.contentView.bounds.height).contains(y) else { return nil }
                    return y
                }
                guard tops.count >= 2, let low = tops.min(), let high = tops.max() else { continue }
                #expect(high - low <= 1, "\(label): row \(row) of a chunk at \(tops)", sourceLocation: sourceLocation)
                if tops.count == 3 { inAllThree += 1 }
            }
        }
        return inAllThree
    }

    /// Where each pane is: origin, lines in its viewport, visible height.
    var paneState: String {
        panes.map { pane in
            let clip = pane.scrollView.contentView.bounds
            return "y=\(clip.minY) h=\(clip.height) lines=\(LeoDiffSideProbe.viewportLines(pane).map { "\($0)" } ?? "nil")"
        }.joined(separator: " | ")
    }

    /// A main-loop turn: the work queued so far runs, then the window lays
    /// out and draws what needs it.
    func idleTurn() async {
        await nextTurn()
        window.layoutIfNeeded()
        window.displayIfNeeded()
    }

    func nextTurn() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }
}

extension LeoMergeViewController.Dependencies {
    /// Builds the merge without leaving the test's actor.
    static let inline = Self(
        makeSession: { base, mine, theirs in try? LeoMergeSession(base: base, mine: mine, theirs: theirs) },
        now: { Date(timeIntervalSince1970: 1_800_000_000) }
    )
}
