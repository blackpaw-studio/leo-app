import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Search navigator (mockup 04): the summary and rows it shows for a search, how a match
/// row reads, and what clicking one does to the editor (the strikes and the banner).
@MainActor
struct LeoSearchNavigatorTests {
    private static let old = "LeoEditorLegacyTabCache"
    private static let new = "LeoClosedTabStack"

    private static func line(_ number: Int, _ text: String, _ needle: String = old) -> (number: Int, text: String, bytes: [Range<Int>]) {
        (number, text, [LeoSearchTestSupport.bytes(of: needle, in: text)])
    }

    private static let twoFiles = [
        LeoRgFile(path: "macos/Leo/Editor/LeoRowPanes.swift", lines: [
            line(86, "    private var restore: \(old)"),
            line(91, "        self.restore = \(old)(limit: 20)"),
        ]),
        LeoRgFile(path: "docs/plans/tabs.md", lines: [line(57, "in `\(old)`")]),
    ]

    private func navigator(_ model: LeoProjectSearchModel) -> LeoSearchNavigatorViewController {
        let navigator = LeoSearchNavigatorViewController(search: model, opener: nil)
        navigator.loadViewIfNeeded()
        navigator.reloadNow()
        return navigator
    }

    // MARK: The list

    @Test
    func summaryAndGroupedRows() async {
        let model = await LeoSearchTestSupport.searched(Self.twoFiles, pattern: Self.old)

        let navigator = navigator(model)

        #expect(navigator.summaryText == "3 results in 2 files")
        #expect(navigator.rows == [
            .file(path: "macos/Leo/Editor/LeoRowPanes.swift"), .match(path: "macos/Leo/Editor/LeoRowPanes.swift", index: 0),
            .match(path: "macos/Leo/Editor/LeoRowPanes.swift", index: 1),
            .file(path: "docs/plans/tabs.md"), .match(path: "docs/plans/tabs.md", index: 0),
        ])
        let header = navigator.fileHeader(for: "macos/Leo/Editor/LeoRowPanes.swift")
        #expect(header == LeoSearchFileHeader(name: "LeoRowPanes.swift", folder: "macos/Leo/Editor", count: 2, isDeleted: false))
        #expect(navigator.footerText == "Searched 12 files on Dionysus with ripgrep · 0.0 s")

        navigator.toggleCollapseAll()
        navigator.reloadNow()

        #expect(navigator.rows == [.file(path: "macos/Leo/Editor/LeoRowPanes.swift"), .file(path: "docs/plans/tabs.md")])
        #expect(navigator.collapseTitle == "Expand All")
    }

    @Test
    func replaceRowShowsStrikeAndReplacement() {
        let text = "    private var restore: \(Self.old) = \(Self.old)()"
        let first = (text as NSString).range(of: Self.old)
        let second = (text as NSString).range(of: Self.old, options: .backwards)
        let match = LeoSearchMatch(line: 86, ranges: [Range(first)!, Range(second)!], lineText: text)

        let row = LeoSearchResultText.attributed(match, replacements: [Self.new, Self.new])

        let shown = "…restore: \(Self.old)\(Self.new) = \(Self.old)\(Self.new)()"
        #expect(row.string == shown)
        let struck = (shown as NSString).range(of: Self.old)
        let added = (shown as NSString).range(of: Self.new)
        #expect(row.attribute(.strikethroughStyle, at: struck.location, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(row.attribute(.strikethroughStyle, at: NSMaxRange(struck) - 1, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(row.attribute(.strikethroughStyle, at: added.location, effectiveRange: nil) == nil)
        #expect(row.attribute(.backgroundColor, at: added.location, effectiveRange: nil) != nil)
        // Without a replacement the match is highlighted, not struck.
        let plain = LeoSearchResultText.attributed(match, replacements: nil)
        #expect(plain.string == "…restore: \(Self.old) = \(Self.old)()")
        #expect(plain.attribute(.strikethroughStyle, at: struck.location, effectiveRange: nil) == nil)
    }

    @Test
    func replacementsExpandCapturesPerMatch() {
        let text = "let a = foo(1), b = foo(22)"
        let ranges = [(text as NSString).range(of: "foo(1)"), (text as NSString).range(of: "foo(22)")].compactMap { Range($0) }
        let match = LeoSearchMatch(line: 1, ranges: ranges, lineText: text)
        var input = LeoProjectSearchInput()
        input.pattern = #"foo\((\d+)\)"#
        input.isRegex = true
        input.replacement = "bar[$1]"

        #expect(LeoSearchResultText.replacements(for: match, input: input) == ["bar[1]", "bar[22]"])
        input.replacement = ""
        #expect(LeoSearchResultText.replacements(for: match, input: input) == nil)
    }

    /// A clock that moves `step` on every reading, so a deadline passes after a fixed number of looks.
    private final class SteppingClock: @unchecked Sendable {
        private let lock = NSLock()
        private let step: Duration
        private var instant = ContinuousClock.now
        private(set) var readings = 0

        init(step: Duration) { self.step = step }

        func now() -> ContinuousClock.Instant {
            lock.lock()
            defer { lock.unlock() }
            readings += 1
            instant += step
            return instant
        }
    }

    @Test
    func catastrophicRowStopsAtItsDeadlineAndShowsPlain() {
        let text = String(repeating: "a", count: 40) + "!X"
        let match = LeoSearchMatch(line: 1, ranges: [41..<42], lineText: text)
        var input = LeoProjectSearchInput()
        input.pattern = "(a+)+$|X"
        input.isRegex = true
        input.replacement = "y"
        let clock = SteppingClock(step: .milliseconds(10))

        let replacements = LeoSearchResultText.replacements(for: match, input: input, now: { clock.now() })

        // The planner was asked to stop (the clock was read) and the row falls back to a plain match.
        #expect(clock.readings > 0)
        #expect(replacements == nil)
        #expect(LeoSearchResultText.attributed(match, replacements: replacements).attribute(
            .strikethroughStyle, at: 0, effectiveRange: nil) == nil)
    }

    @Test
    func longLineShowsColumnNote() {
        let text = String(repeating: "x", count: 1_000) + Self.old
        let match = LeoSearchMatch(line: 3, ranges: [1_000..<(1_000 + Self.old.utf16.count)], lineText: text)

        #expect(LeoSearchResultText.attributed(match, replacements: [Self.new]).string == "…match at column 1001")
        let near = LeoSearchMatch(line: 3, ranges: [10..<13], lineText: text)
        #expect(LeoSearchResultText.attributed(near, replacements: nil).string.hasPrefix("xxx"))
    }

    @Test
    func replaceAllShowsCountsAndTheModelsReason() async {
        let model = await LeoSearchTestSupport.searched(Self.twoFiles, pattern: Self.old, replacement: Self.new)
        let navigator = navigator(model)

        #expect(navigator.replaceAllTitle == "Replace All · 3 in 2 Files")
        // Step 10 wires the write; until then the button is shown, not live.
        #expect(!navigator.isReplaceAllEnabled)
        navigator.onReplaceAll = {}
        navigator.reloadNow()
        #expect(navigator.isReplaceAllEnabled)

        model.offlineReason = "Dionysus is offline"
        navigator.reloadNow()
        #expect(!navigator.isReplaceAllEnabled)
        #expect(navigator.replaceNote == "Dionysus is offline")
    }

    @Test
    func errorsShowAtTheirField() {
        let fields = LeoSearchFieldsView()

        fields.show(problem: .invalidGlob(field: .exclude, message: "Invalid glob '[': unclosed"))
        #expect(fields.errorText(for: .exclude) == "Invalid glob '[': unclosed")
        #expect(fields.errorText(for: .include) == nil)
        #expect(fields.errorText(for: .query) == nil)

        fields.show(problem: .invalidPattern("unclosed group"))
        #expect(fields.errorText(for: .query) == "unclosed group")
        #expect(fields.errorText(for: .exclude) == nil)

        fields.show(problem: nil)
        #expect(fields.errorText(for: .query) == nil)
    }

    // MARK: Opening a result

    private struct Opened {
        let pane: LeoRowPane
        let opener: LeoSearchResultOpener
        let model: LeoProjectSearchModel
    }

    private func open(
        _ sandbox: LeoFileSandbox, contents: String, reported: [LeoRgFile], replacement: String = new,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
        access: @escaping @MainActor () -> any LeoFileAccess = { LeoFileAccessor.local() }
    ) async throws -> Opened {
        _ = try sandbox.file("a.swift", contents)
        let pane = LeoRowPane(makeAccess: { _ in access() })
        let model = await LeoSearchTestSupport.searched(reported, pattern: Self.old, replacement: replacement, root: sandbox.root)
        let opener = LeoSearchResultOpener(
            search: model, host: .local, root: sandbox.root, tabs: { [weak pane] in pane?.focused }, now: now)
        return Opened(pane: pane, opener: opener, model: model)
    }

    private static func strikes(of tab: LeoEditorPaneModel, into box: StrikeBox) -> AnyCancellable {
        tab.previewRequests.sink { box.requests.append($0) }
    }

    private final class StrikeBox { var requests: [LeoEditorPreviewRequest] = [] }

    @Test
    func clickOpensAtMatchWithBanner() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let text = "one\n    private var restore: \(Self.old)\nthree \(Self.old)\n"
            let reported = [LeoRgFile(path: "a.swift", lines: [Self.line(2, "    private var restore: \(Self.old)")])]
            let opened = try await open(sandbox, contents: text, reported: reported)
            let match = try #require(opened.model.files.first?.matches.first)

            await opened.opener.open(path: "a.swift", match: match)

            let tab = try #require(opened.pane.tabs.selected)
            #expect(tab.document?.displayName == "a.swift")
            #expect(tab.reveal?.line == 2)
            #expect(tab.reveal?.column == 26)
            #expect(opened.opener.previewed === tab)
            #expect(tab.replacePreview == LeoReplacePreview(count: 2, canReplace: false))
            let banner = try #require(LeoEditorBanner.current(for: tab.document, replacePreview: tab.replacePreview))
            #expect(banner.message == "Previewing 2 replacements in this file · nothing is written until you replace")
            #expect(banner.actions == [.replaceInFile])
            #expect(LeoEditorBanner.Action.replaceInFile.title == "Replace in This File")
            #expect(!banner.isEnabled)
            await opened.pane.release()
        }
    }

    @Test
    func bannerCountIsPlannerCount() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            // rg reported one match; the buffer holds three (it was edited since the search).
            let text = "\(Self.old)\n\(Self.old) \(Self.old)\n"
            let reported = [LeoRgFile(path: "a.swift", lines: [Self.line(1, Self.old)])]
            let opened = try await open(sandbox, contents: text, reported: reported)
            let box = StrikeBox()
            var subscription: AnyCancellable?
            opened.opener.willPreview = { subscription = Self.strikes(of: $0, into: box) }

            await opened.opener.open(path: "a.swift", match: try #require(opened.model.files.first?.matches.first))

            let tab = try #require(opened.pane.tabs.selected)
            #expect(tab.replacePreview?.count == 3)
            let length = Self.old.utf16.count
            #expect(box.requests.last == .strike([
                NSRange(location: 0, length: length), NSRange(location: length + 1, length: length),
                NSRange(location: 2 * length + 2, length: length),
            ]))
            _ = subscription
            await opened.pane.release()
        }
    }

    @Test
    func cancelledPlanShowsNoPreview() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reported = [LeoRgFile(path: "a.swift", lines: [Self.line(1, Self.old)])]
            // The clock jumps an hour on each reading: the plan's deadline has passed before it starts.
            let start = ContinuousClock.now
            let ticks = LeoTicks()
            let opened = try await open(
                sandbox, contents: "\(Self.old)\n", reported: reported, now: { start + .seconds(3_600 * ticks.next()) })

            await opened.opener.open(path: "a.swift", match: try #require(opened.model.files.first?.matches.first))

            let tab = try #require(opened.pane.tabs.selected)
            #expect(tab.replacePreview == nil)
            #expect(LeoEditorBanner.current(for: tab.document, replacePreview: tab.replacePreview) == nil)
            await opened.pane.release()
        }
    }

    /// The preview belongs to the file it was planned for: when the tab loads another file, Replace
    /// edits must not strike (or banner) the new one.
    @Test
    func thePreviewEndsWhenItsTabLoadsAnotherFile() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let other = try sandbox.file("b.swift", "let c = \(Self.old)\n")
            let reported = [LeoRgFile(path: "a.swift", lines: [Self.line(1, Self.old)])]
            let opened = try await open(sandbox, contents: "\(Self.old)\n", reported: reported)
            let box = StrikeBox()
            var subscriptions: [AnyCancellable] = []
            opened.opener.willPreview = { subscriptions.append(Self.strikes(of: $0, into: box)) }
            await opened.opener.open(path: "a.swift", match: try #require(opened.model.files.first?.matches.first))
            let tab = try #require(opened.pane.tabs.selected)
            try await tab.open(LeoEditorFileID(host: .local, path: other))
            #expect(tab.document?.displayName == "b.swift")
            box.requests.removeAll()

            opened.model.input.replacement = "Edited"
            await opened.opener.settled()

            #expect(tab.replacePreview == nil)
            #expect(LeoEditorBanner.current(for: tab.document, replacePreview: tab.replacePreview) == nil)
            #expect(!box.requests.contains { if case .strike(let ranges) = $0 { !ranges.isEmpty } else { false } })
            #expect(opened.opener.previewed == nil)
            _ = subscriptions
            await opened.pane.release()
        }
    }

    @Test
    func openingAnotherResultEndsThePreviewFirst() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            _ = try sandbox.file("b.swift", "\(Self.old)\n")
            let reported = [
                LeoRgFile(path: "a.swift", lines: [Self.line(1, Self.old)]),
                LeoRgFile(path: "b.swift", lines: [Self.line(1, Self.old)]),
            ]
            let opened = try await open(sandbox, contents: "\(Self.old)\n", reported: reported)
            let box = StrikeBox()
            var subscriptions: [AnyCancellable] = []
            opened.opener.willPreview = { subscriptions.append(Self.strikes(of: $0, into: box)) }
            await opened.opener.open(path: "a.swift", match: try #require(opened.model.files.first?.matches.first))
            let first = try #require(opened.opener.previewed)

            await opened.opener.open(path: "b.swift", match: try #require(opened.model.files.last?.matches.first))

            #expect(first.replacePreview == nil)
            #expect(box.requests.contains(.end(restoringScroll: false)))
            #expect(box.requests.contains(.strike([])))
            #expect(opened.opener.previewed !== first)
            #expect(opened.opener.previewed?.replacePreview?.count == 1)
            _ = subscriptions
            await opened.pane.release()
        }
    }

    /// A result in a file already open in a shown tab: its view ends with the planner's matches
    /// struck (a reveal on an open tab came after the strike and wiped it, in the capture).
    @Test
    func aResultInAnOpenTabIsDrawnStruck() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let text = "import AppKit\n\nlet a: \(Self.old)\nlet b = \(Self.old)(limit: 20)\n"
            let reported = [LeoRgFile(path: "a.swift", lines: [Self.line(3, "let a: \(Self.old)")])]
            let opened = try await open(sandbox, contents: text, reported: reported)
            let fileID = LeoEditorFileID(host: .local, path: (sandbox.root as NSString).appendingPathComponent("a.swift"))
            try await opened.pane.tabs.open(fileID)
            let tab = try #require(opened.pane.tabs.tab(for: fileID))
            let view = LeoEditorPaneViewController(model: tab)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view.view
            defer { window.contentView = nil }
            await leoWaitUntil { view.textView.string == text }
            await view.textView.highlighting.settled()
            window.layoutIfNeeded()
            let first = (text as NSString).range(of: Self.old)
            let frame = try #require(view.textView.layoutFrame(of: first))
            let unstruck = try #require(Self.redTint(of: view.textView, in: frame))

            await opened.opener.open(path: "a.swift", match: try #require(opened.model.files.first?.matches.first))
            let second = (text as NSString).range(of: Self.old, range: NSRange(location: NSMaxRange(first), length: text.utf16.count - NSMaxRange(first)))
            await leoWaitUntil { view.textView.decorations.struckRanges == [first, second] }
            // Whatever the reveal does on its later run-loop turns, the strikes stay.
            for _ in 0..<5 { await Task.yield(); RunLoop.main.run(until: Date()) }
            window.layoutIfNeeded()

            #expect(view.textView.decorations.struckRanges == [first, second])
            // The text was laid out before the strike: it must still draw tinted.
            let struck = try #require(Self.redTint(of: view.textView, in: frame))
            #expect(struck > unstruck + Self.visibleTint)
            #expect(tab.replacePreview?.count == 2)
            await opened.pane.release()
        }
    }

    /// How much redder than before a struck match must draw: its tint is a
    /// quarter-alpha red, far above this, while the same unstruck text
    /// draws the same both times.
    private static let visibleTint: CGFloat = 0.05

    /// How much redder than green `rect` of `view` draws, on average.
    @MainActor
    private static func redTint(of view: NSView, in rect: NSRect) -> CGFloat? {
        guard !rect.isEmpty, let rep = view.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        view.cacheDisplay(in: rect, to: rep)
        var total: CGFloat = 0
        var count: CGFloat = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                total += color.redComponent - color.greenComponent
                count += 1
            }
        }
        return count > 0 ? total / count : nil
    }

    /// Mockup 04 at a narrow column: about one token of lead, then the whole struck match and the
    /// start of its replacement (a fixed lead used to fill the column before the match).
    @Test
    func aNarrowRowStillShowsTheMatchAndItsReplacement() throws {
        let text = "        let closedTabs = makeRestorePolicy(for: window); self.restore = \(Self.old)(limit: 20)"
        let match = LeoSearchMatch(line: 91, ranges: [Range((text as NSString).range(of: Self.old))!], lineText: text)
        let row = LeoSearchMatchRowView(frame: NSRect(x: 0, y: 0, width: 280, height: 22))
        let window = NSWindow(contentRect: row.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = row
        defer { window.close() }
        row.show(match, replacements: [Self.new])
        row.layoutSubtreeIfNeeded()

        // The replacement's green follows the whole struck match: any green in view means the
        // match is wholly shown and the replacement has begun.
        let rep = try #require(row.bitmapImageRepForCachingDisplay(in: row.bounds))
        row.cacheDisplay(in: row.bounds, to: rep)
        var greenest: CGFloat = 0
        for x in 0..<rep.pixelsWide {
            for y in 0..<rep.pixelsHigh {
                guard let rgb = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                greenest = max(greenest, rgb.greenComponent - rgb.redComponent)
            }
        }
        #expect(greenest > Self.visibleTint)
    }

    /// Two opens whose files arrive out of order (⌘G held, or A then B on a slow remote): the
    /// later one keeps the preview, and the earlier, arriving last, previews and reveals nothing.
    @Test
    func aLateOpenNeverTakesThePreviewFromANewerOne() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            _ = try sandbox.file("b.swift", "\n\(Self.old)\n")
            let gate = LeoReadGate(holding: "a.swift")
            let reported = [
                LeoRgFile(path: "a.swift", lines: [Self.line(1, Self.old)]),
                LeoRgFile(path: "b.swift", lines: [Self.line(2, Self.old)]),
            ]
            let opened = try await open(
                sandbox, contents: "\(Self.old)\n", reported: reported,
                access: { LeoPathGatedAccess(base: LeoFileAccessor.local(), gate: gate) })
            var previewedPaths: [String] = []
            opened.opener.willPreview = { previewedPaths.append(($0.document?.fileID.path as NSString?)?.lastPathComponent ?? "?") }
            let first = try #require(opened.model.files.first?.matches.first)
            let slow = Task { await opened.opener.open(path: "a.swift", match: first) }
            await leoWaitUntil { gate.isWaiting }
            try #require(gate.isWaiting)

            await opened.opener.open(path: "b.swift", match: try #require(opened.model.files.last?.matches.first))
            let latest = try #require(opened.opener.previewed)
            gate.open()
            await slow.value
            await opened.opener.settled()

            #expect(opened.opener.previewed === latest)
            #expect(previewedPaths == ["b.swift"])
            #expect(latest.replacePreview?.count == 1)
            #expect(opened.pane.tabs.selected === latest)
            #expect(latest.reveal?.line == 2)
            let early = opened.pane.tabs.tabs.first { $0 !== latest }
            #expect(early?.replacePreview == nil)
            await opened.pane.release()
        }
    }

    /// An empty Replace field replaces nothing (the spec previews nothing for it, and a blind
    /// delete of every match is unsafe): Replace All is off and says why.
    @Test
    func anEmptyReplacementDisablesReplaceAllWithItsReason() async {
        let model = await LeoSearchTestSupport.searched(Self.twoFiles, pattern: Self.old)
        let navigator = navigator(model)
        navigator.onReplaceAll = {}
        navigator.reloadNow()

        #expect(!navigator.isReplaceAllEnabled)
        #expect(navigator.replaceNote == LeoProjectSearchModel.emptyReplacementReason)

        model.input.replacement = Self.new
        navigator.reloadNow()
        #expect(navigator.isReplaceAllEnabled)
        #expect(navigator.replaceNote == nil)
    }

    @Test
    func emptyReplacementPreviewsNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reported = [LeoRgFile(path: "a.swift", lines: [Self.line(1, Self.old)])]
            let opened = try await open(sandbox, contents: "\(Self.old)\n", reported: reported, replacement: "")

            await opened.opener.open(path: "a.swift", match: try #require(opened.model.files.first?.matches.first))

            #expect(opened.pane.tabs.selected?.reveal?.line == 1)
            #expect(opened.pane.tabs.selected?.replacePreview == nil)
            await opened.pane.release()
        }
    }

    @Test
    func aDeletedResultIsStruckThrough() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reported = [LeoRgFile(path: "gone.swift", lines: [Self.line(1, Self.old)])]
            let opened = try await open(sandbox, contents: "", reported: reported)

            await opened.opener.open(path: "gone.swift", match: try #require(opened.model.files.first?.matches.first))

            #expect(opened.model.isDeleted("gone.swift"))
            #expect(opened.pane.tabs.tabs.isEmpty)
            await opened.pane.release()
        }
    }
}

/// Counts readings of a fake clock.
final class LeoTicks: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.withLock {
            count += 1
            return count
        }
    }
}
