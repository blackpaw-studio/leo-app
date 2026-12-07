import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Texts a diff view test shows: 150 numbered lines and an edited copy.
enum LeoDiffFixtures {
    static let oldLines = (1...150).map { "let value\($0) = compute(\($0)) // unchanged" }

    /// Line 10 becomes three; 40–43 go; 80–82 become one; line 120 changes
    /// within the line; five lines are added at the end.
    static let newLines: [String] = {
        var lines = Array(oldLines)
        lines.append(contentsOf: (1...5).map { "let tail\($0) = \($0)" })
        lines[119] = "let value120 = computeFaster(120) // changed"
        lines.replaceSubrange(79...81, with: ["let merged = (80, 81, 82)"])
        lines.removeSubrange(39...42)
        lines.replaceSubrange(9...9, with: ["let ten = 10", "let tenB = 10", "let tenC = 10"])
        return lines
    }()

    static func text(_ lines: [String]) -> String { lines.joined(separator: "\n") + "\n" }
    static let old = text(oldLines)
    static let new = text(newLines)

    static func diff(_ path: String = "Sources/Value.swift", old: String = old, new: String = new) -> LeoFileDiff {
        var hunks: [LeoHunk] = []
        if case .hunks(let built)? = try? LeoHunkBuilder.hunks(old: old, new: new) { hunks = built }
        return LeoFileDiff(
            path: path, oldPath: nil, status: .modified, similarity: nil, oldMode: nil, newMode: nil, isBinary: false,
            isSubmodule: false, hunks: hunks, isValidUTF8: true, oldBlob: nil, newBlob: nil)
    }

    static func file(_ path: String = "Sources/Value.swift", old: String = old, new: String = new) -> LeoChangedFile {
        LeoChangedFile(diff: diff(path, old: old, new: new), state: .loaded, additions: 9, deletions: 9)
    }

    static func content(
        old: String = old, new: String = new, scope: LeoDiffScope = .allChanges, headText: String? = nil
    ) -> LeoDiffContent {
        LeoDiffContent(file: file(old: old, new: new), scope: scope, oldText: old, newSide: .text(new), headText: headText)
    }

    /// A file whose diff is `hunks` (git's), shown beside texts that may
    /// have moved on since (unsaved edits).
    static func content(
        path: String = "Sources/Value.swift", hunks: [LeoHunk], old: String, shown new: String, headText: String? = nil
    ) -> LeoDiffContent {
        let diff = LeoFileDiff(
            path: path, oldPath: nil, status: .modified, similarity: nil, oldMode: nil, newMode: nil, isBinary: false,
            isSubmodule: false, hunks: hunks, isValidUTF8: true, oldBlob: nil, newBlob: nil)
        let file = LeoChangedFile(diff: diff, state: .loaded, additions: 1, deletions: 1)
        return LeoDiffContent(file: file, scope: .allChanges, oldText: old, newSide: .text(new), headText: headText)
    }

    static func hunks(old: String, new: String) -> [LeoHunk] {
        guard case .hunks(let built)? = try? LeoHunkBuilder.hunks(old: old, new: new) else { return [] }
        return built
    }
}

/// The diff view's git, scripted: one file's versions, and blame that records what it was asked.
final class LeoFakeDiffTextSource: LeoDiffTextSource, @unchecked Sendable {
    struct UnreadableIndex: Error {}

    private let lock = NSLock()
    private var blames: [ClosedRange<Int>] = []
    /// What the index holds now (`git add` changes it); nil: it can't be read.
    private var indexText: String?
    let oldText: String
    let headText: String?

    /// The index defaults to HEAD (`head`).
    init(old: String = LeoDiffFixtures.old, head: String? = LeoDiffFixtures.new, index: String?? = nil) {
        oldText = old
        headText = head
        indexText = index ?? head
    }

    var blameCalls: [ClosedRange<Int>] { lock.withLock { blames } }

    /// Stages (or unstages) behind the diff's back; nil makes the index unreadable.
    func setIndex(_ text: String?) { lock.withLock { indexText = text } }

    private func indexData() throws -> Data {
        guard let text = lock.withLock({ indexText }) else { throw UnreadableIndex() }
        return Data(text.utf8)
    }

    func versions(of file: LeoFileDiff, in set: LeoChangeSet) async -> LeoFileVersions {
        let old = Data(oldText.utf8)
        let head = headText.map { Data($0.utf8) }
        return LeoFileVersions(mergeBase: { old }, head: { head }, index: { [self] in try indexData() })
    }

    func index(of file: LeoFileDiff) async throws -> LeoFileBlob {
        LeoFileBlob(try indexData())
    }

    func newestCommit(path: String, lines: ClosedRange<Int>) async throws -> String? {
        lock.withLock {
            blames.append(lines)
            return "abc1234def\(blames.count)"
        }
    }
}

/// A diff view in a window of its own, laid out the way a tab would host it.
@MainActor
final class LeoDiffViewRig {
    let window: NSWindow
    let controller: LeoDiffViewController
    let changes: LeoChangesRig
    let texts: LeoFakeDiffTextSource

    init(
        size: NSSize = NSSize(width: 1000, height: 320), texts: LeoFakeDiffTextSource = LeoFakeDiffTextSource(),
        source: LeoFakeChangesSource = LeoFakeChangesSource(), documents: LeoDiffDocuments = .unavailable,
        changes: LeoChangesRig? = nil, changesConfigure: (inout LeoChangesDependencies) -> Void = { _ in },
        configure: (inout LeoDiffViewDependencies) -> Void = { _ in }
    ) {
        self.texts = texts
        self.changes = changes ?? LeoChangesRig(source, configure: changesConfigure)
        var dependencies = LeoDiffViewDependencies(model: self.changes.model, texts: { [texts] in texts }, documents: documents)
        configure(&dependencies)
        controller = LeoDiffViewController(dependencies: dependencies)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = controller.view
        controller.view.frame = NSRect(origin: .zero, size: size)
        layOut()
    }

    func close() async {
        await controller.close()
        window.contentView = nil
        window.close()
    }

    func layOut() {
        controller.view.layoutSubtreeIfNeeded()
        for side in [controller.oldSide, controller.newSide].compactMap({ $0 }) {
            side.textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
            side.textView.layoutSubtreeIfNeeded()
        }
        controller.view.layoutSubtreeIfNeeded()
    }

    func scroll(_ side: LeoDiffSide, toY y: CGFloat, x: CGFloat = 0) {
        let clip = side.scrollView.contentView
        // As a real scroll: never past the document's ends.
        let target = clip.constrainBoundsRect(NSRect(origin: NSPoint(x: x, y: y), size: clip.bounds.size)).origin
        clip.scroll(to: target)
        side.scrollView.reflectScrolledClipView(clip)
        layOut()
    }

    /// The lines TextKit has laid out in the side's viewport: measuring any
    /// other line would make TextKit lay it out, and hide what is on screen.
    func viewportLines(_ side: LeoDiffSide) -> ClosedRange<Int>? {
        LeoDiffSideProbe.viewportLines(side)
    }

    /// Each pair of lines on screen on both sides sits at the same height;
    /// returns how many pairs (and changed pairs) were on screen. Only lines
    /// in both viewports are measured.
    @discardableResult
    func expectPairsLevel(_ label: String, tolerance: CGFloat = 1, sourceLocation: SourceLocation = #_sourceLocation) throws -> (all: Int, changed: Int) {
        let layout = try #require(controller.layout, sourceLocation: sourceLocation)
        let old = try #require(controller.oldSide, sourceLocation: sourceLocation)
        let new = try #require(controller.newSide, sourceLocation: sourceLocation)
        guard let oldLines = viewportLines(old), let newLines = viewportLines(new) else { return (0, 0) }
        var counts = (all: 0, changed: 0)
        for pair in layout.pairs where oldLines.contains(pair.old) && newLines.contains(pair.new) {
            guard let oldY = offsetFromTop(old, line: pair.old), let newY = offsetFromTop(new, line: pair.new) else { continue }
            #expect(abs(oldY - newY) <= tolerance, "\(label): old \(pair.old) at \(oldY), new \(pair.new) at \(newY)", sourceLocation: sourceLocation)
            counts.all += 1
            if pair.isChange { counts.changed += 1 }
        }
        return counts
    }

    /// Every view under the diff view, depth first.
    func descendants(of view: NSView? = nil) -> [NSView] {
        let root = view ?? controller.view
        return root.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    /// The y of `line`'s text below the top of its side's visible area, read
    /// from TextKit's own selection geometry (not the layout under test); nil
    /// when the line isn't on screen.
    func offsetFromTop(_ side: LeoDiffSide, line: Int) -> CGFloat? {
        guard let y = LeoDiffSideProbe.offsetFromTop(side, line: line) else { return nil }
        return (0..<side.scrollView.contentView.bounds.height).contains(y) ? y : nil
    }
}

/// Reads a diff side's layout the way a test must: from TextKit's own
/// geometry, never from the layout under test.
@MainActor
enum LeoDiffSideProbe {
    /// The lines TextKit has laid out in the side's viewport: measuring any
    /// other line would make TextKit lay it out, and hide what is on screen.
    static func viewportLines(_ side: LeoDiffSide) -> ClosedRange<Int>? {
        let textView = side.textView
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange else { return nil }
        let document = layoutManager.documentRange.location
        let index = side.buffer.lineIndex
        let first = index.line(at: content.offset(from: document, to: viewport.location))
        let last = index.line(at: content.offset(from: document, to: viewport.endLocation))
        return first...max(first, last)
    }

    /// The y of `line`'s text below the top of its side's visible area (it
    /// may be above or below it), read from TextKit's selection geometry.
    static func offsetFromTop(_ side: LeoDiffSide, line: Int) -> CGFloat? {
        let textView = side.textView
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let range = side.buffer.lineIndex.range(ofLine: line),
              let start = content.location(layoutManager.documentRange.location, offsetBy: range.lowerBound),
              let caret = NSTextRange(location: start, end: start) else { return nil }
        var top: CGFloat?
        layoutManager.enumerateTextSegments(in: caret, type: .standard, options: []) { _, frame, _, _ in
            top = frame.minY
            return false
        }
        guard let top else { return nil }
        let clip = side.scrollView.contentView
        return textView.convert(NSPoint(x: 0, y: top + textView.textContainerOrigin.y), to: clip).y - clip.bounds.minY
    }
}

extension LeoDiffDocuments {
    /// No documents: a test that shows texts directly never opens one.
    static let unavailable = LeoDiffDocuments(
        acquire: { _ in throw CocoaError(.fileNoSuchFile) }, release: { _ in })
}

/// Revert's state in a hunk's header, as the one hunk-action table gives it (tests read it here).
enum LeoRevertState: Equatable {
    case hidden
    case disabled(String)
    case enabled
}

extension LeoDiffViewController {
    func revertAvailability(at index: Int) -> LeoRevertState {
        let state = revertState(at: index)
        guard state.isShown else { return .hidden }
        return state.reason.map { .disabled($0) } ?? .enabled
    }
}
