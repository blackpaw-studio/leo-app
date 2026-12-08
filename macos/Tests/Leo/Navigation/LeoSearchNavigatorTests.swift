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

        let shown = "private var restore: \(Self.old)\(Self.new) = \(Self.old)\(Self.new)()"
        #expect(row.string == shown)
        let struck = (shown as NSString).range(of: Self.old)
        let added = (shown as NSString).range(of: Self.new)
        #expect(row.attribute(.strikethroughStyle, at: struck.location, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(row.attribute(.strikethroughStyle, at: NSMaxRange(struck) - 1, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(row.attribute(.strikethroughStyle, at: added.location, effectiveRange: nil) == nil)
        #expect(row.attribute(.backgroundColor, at: added.location, effectiveRange: nil) != nil)
        // Without a replacement the match is highlighted, not struck.
        let plain = LeoSearchResultText.attributed(match, replacements: nil)
        #expect(plain.string == "private var restore: \(Self.old) = \(Self.old)()")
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
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now }
    ) async throws -> Opened {
        _ = try sandbox.file("a.swift", contents)
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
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
