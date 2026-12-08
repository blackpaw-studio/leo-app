import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Go to Symbol against a real editor tab: the arrows preview without touching the caret, Esc
/// brings the scroll back exactly, and ↩ lands the caret on the symbol after the preview has gone.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoSymbolNavigatorPaneTests {
    /// A Python file of `count` one-line functions on lines 1, 11, 21... with filler between.
    private static func python(functions count: Int) -> String {
        (0..<count).map { index in
            "def fn\(index)():\n" + (1..<10).map { "    value_\(index)_\($0) = \($0)\n" }.joined()
        }.joined()
    }

    private struct Rig {
        let tabs: LeoEditorTabs
        let pane: LeoEditorPaneViewController
        let window: NSWindow
        var textView: LeoEditorTextView { pane.textView }
    }

    private func withRig(_ body: (Rig) async throws -> Void) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let tabs = LeoEditorTabs(makeAccess: { _ in LeoFileAccessor.local() })
            let file = LeoEditorFileID(host: .local, path: try sandbox.file("a.py", Self.python(functions: 40)))
            try await tabs.open(file)
            let model = try #require(tabs.selected)
            let pane = LeoEditorPaneViewController(model: model)
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = pane.view
            defer { window.contentView = nil }
            let rig = Rig(tabs: tabs, pane: pane, window: window)
            await leoWaitUntil { rig.textView.string.utf16.count > 0 }
            // The first compile of a grammar takes a second or so: wait on it, not on a count of turns.
            await model.document?.buffer.highlighting.settled()
            window.layoutIfNeeded()
            try await body(rig)
        }
    }

    private func started(_ rig: Rig) async -> LeoSymbolNavigator {
        let tabs = rig.tabs
        let navigator = LeoSymbolNavigator(environment: LeoSymbolEnvironment(session: { await LeoSymbolSession.make(tabs: tabs) }))
        navigator.begin(filter: "")
        await navigator.settled()
        return navigator
    }

    @Test func theFilesFunctionsAreListed() async throws {
        try await withRig { rig in
            let navigator = await started(rig)

            #expect(navigator.items.count == 41, "one header and the 40 functions")
            #expect(navigator.header == "a.py · tree-sitter")
        }
    }

    @Test func aPythonClassesDefsAreMethodsAndTitleFromTheirName() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let tabs = LeoEditorTabs(makeAccess: { _ in LeoFileAccessor.local() })
            let source = "class Box:\n    def open(self):\n        def helper():\n            pass\n\ndef f():\n    pass\n"
            try await tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("b.py", source)))
            let model = try #require(tabs.selected)
            let pane = LeoEditorPaneViewController(model: model)
            _ = pane.view
            await model.document?.buffer.highlighting.settled()

            let navigator = LeoSymbolNavigator(environment: LeoSymbolEnvironment(session: { await LeoSymbolSession.make(tabs: tabs) }))
            navigator.begin(filter: "")
            await navigator.settled()

            let headers = navigator.items.compactMap { if case .header(let title) = $0 { title } else { nil } }
            #expect(headers == ["Types", "Functions", "Methods"])
            let titles = navigator.items.compactMap { item -> String? in
                guard case .symbol(let symbol) = item else { return nil }
                return symbol.title
            }
            #expect(titles == ["Box", "helper()", "f()", "open(self)"])
        }
    }

    @Test func arrowPreviewsWithoutCaretMove() async throws {
        try await withRig { rig in
            let navigator = await started(rig)
            let caret = rig.textView.selectedRange()

            for _ in 0..<30 { navigator.moveSelection(by: 1) }
            await leoWaitUntil { !rig.textView.previewBand.bandLines.isEmpty && rig.textView.previewBand.bandLines != [0..<1] }

            #expect(rig.textView.previewBand.bandLines == [300..<301], "fn30 is on line 301")
            #expect(rig.textView.selectedRange() == caret, "a preview never moves the caret")
            #expect(rig.pane.model.document?.isDirty == false)
        }
    }

    @Test func escapeRestoresScroll() async throws {
        try await withRig { rig in
            let navigator = await started(rig)
            let start = rig.textView.scrollPosition

            for _ in 0..<30 { navigator.moveSelection(by: 1) }
            await leoWaitUntil { rig.textView.scrollPosition != start }
            #expect(rig.textView.scrollPosition != start)

            navigator.end(restoringScroll: true)
            await leoWaitUntil { rig.textView.previewBand.bandLines.isEmpty }

            #expect(rig.textView.scrollPosition == start)
            #expect(rig.textView.previewBand.bandLines.isEmpty)
        }
    }

    @Test func returnJumpsToLineWithNoBandLeftBehind() async throws {
        try await withRig { rig in
            let navigator = await started(rig)
            for _ in 0..<5 { navigator.moveSelection(by: 1) }
            await leoWaitUntil { rig.textView.previewBand.bandLines == [50..<51] }

            let jumped = try await navigator.accept()
            await leoWaitUntil { rig.textView.previewBand.bandLines.isEmpty }

            #expect(jumped)
            let text = rig.textView.string as NSString
            #expect(text.lineRange(for: rig.textView.selectedRange()) == text.lineRange(for: NSRange(location: text.range(of: "def fn5").location, length: 0)))
            #expect(rig.textView.previewBand.bandLines.isEmpty)
        }
    }
}
