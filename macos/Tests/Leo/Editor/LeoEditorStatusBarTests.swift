import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The status bar and jump bar under the header: what a real pane shows for the file on screen.
@MainActor
struct LeoEditorStatusBarTests {
    private func status(branch: String? = "main") -> LeoEditorStatus {
        LeoEditorStatus(
            branch: branch, machine: "This Mac", line: 3, column: 7, indentation: .spaces(2), lineEndings: .crlf,
            language: "Swift", cursorCount: 1)
    }

    @Test func theBarShowsEverySegmentAndHidesForNil() {
        let bar = LeoEditorStatusBar()
        bar.update(status())
        #expect(!bar.isHidden)
        #expect(bar.segmentTexts == ["main", "This Mac", "Ln 3, Col 7", "Spaces: 2", "UTF-8", "CRLF", "Swift"])
        bar.update(nil)
        #expect(bar.isHidden)
    }

    @Test func theJumpBarOffersSymbolsOnlyWhenTheFileHasThem() {
        let bar = LeoJumpBarView()
        let path = [LeoJumpBar.Segment(text: "a.swift", kind: .file)]
        bar.update(path, hasOutline: false)
        #expect(bar.segmentTexts == ["a.swift"])
        bar.update(path, hasOutline: true)
        #expect(bar.segmentTexts == ["a.swift", "Symbols"])
        bar.update(nil, hasOutline: true)
        #expect(bar.isHidden)
    }

    @Test func theOutlineListsAHeaderThenItsEntriesAndSelectsOnlyEntries() throws {
        let sections = LeoJumpBar.outline([
            .init(name: "Outer", kind: "class", line: 0), .init(name: "run", kind: "function", line: 4),
        ])
        let controller = LeoSymbolOutlineViewController(sections: sections)
        _ = controller.view
        #expect(controller.rows.count == 4)
        let table = try #require(firstDescendant(of: controller.view, NSTableView.self))
        #expect(!(table.delegate?.tableView?(table, shouldSelectRow: 0) ?? true), "a header can't be chosen")
        #expect(table.delegate?.tableView?(table, shouldSelectRow: 1) ?? false)
    }

    @Test(.timeLimit(.minutes(1)))
    func aPaneShowsTheCaretLanguageAndFileForATextFileAndNothingForNoFile() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
            let pane = LeoEditorPaneViewController(model: model)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = pane.view
            defer { window.contentView = nil }
            #expect(pane.statusBar.isHidden, "no file, no status")

            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.swift", "let a = 1\r\nlet b = 2\r\n")))
            #expect(await eventually { !pane.statusBar.isHidden })
            #expect(pane.statusBar.segmentTexts.contains("Swift"))
            #expect(pane.statusBar.segmentTexts.contains("CRLF"))
            #expect(pane.statusBar.segmentTexts.contains("Ln 1, Col 1"))
            #expect(pane.jumpBar.segmentTexts.contains("a.swift"))

            pane.textView.setSelectedRange(NSRange(location: 14, length: 0))
            #expect(await eventually { pane.statusBar.segmentTexts.contains("Ln 2, Col 4") })
        }
    }

    private func firstDescendant<T: NSView>(of view: NSView, _ type: T.Type) -> T? {
        for subview in view.subviews {
            if let match = subview as? T ?? firstDescendant(of: subview, type) { return match }
        }
        return nil
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }
}
