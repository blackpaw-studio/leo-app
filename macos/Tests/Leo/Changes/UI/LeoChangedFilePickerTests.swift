import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The popover over the diff header's path: every changed file, filtered by what is typed.
@MainActor
struct LeoChangedFilePickerTests {
    private typealias Fx = LeoChangesFixtures

    private func opened(_ paths: [String], selected: String? = nil) async -> (picker: LeoChangedFilePickerViewController, rig: LeoChangesRig) {
        let source = LeoFakeChangesSource { state in
            state.lists[.allChanges] = Fx.set(paths.map { Fx.listed($0) })
            for path in paths { state.loaded[path] = Fx.loaded(path) }
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        if let selected { rig.model.selectedPath = selected }
        let picker = LeoChangedFilePickerViewController(model: rig.model)
        _ = picker.view
        return (picker, rig)
    }

    private func press(_ command: Selector, in picker: LeoChangedFilePickerViewController) -> Bool {
        picker.control(picker.searchField, textView: NSTextView(), doCommandBy: command)
    }

    @Test func opensOnTheCurrentFileWithEveryFileListedInOrder() async {
        let (picker, _) = await opened(["a.swift", "b/b.swift", "c.swift"], selected: "b/b.swift")

        #expect(picker.shownPaths == ["a.swift", "b/b.swift", "c.swift"])
        #expect(picker.highlightedPath == "b/b.swift")
        #expect(picker.isRowVisible(path: "b/b.swift"))
    }

    @Test func theCurrentFileFarDownTheListStartsInView() async {
        let paths = (0..<300).map { String(format: "f%03d.swift", $0) }
        let (picker, _) = await opened(paths, selected: "f250.swift")

        #expect(picker.highlightedPath == "f250.swift")
        #expect(picker.isRowVisible(path: "f250.swift"))
    }

    @Test func typingFiltersByEveryWordAndHighlightsTheFirstMatch() async {
        let (picker, _) = await opened(["leo/changes/Model.swift", "leo/editor/Model.swift", "other/Thing.swift"], selected: "other/Thing.swift")

        picker.setQuery("LEO model")

        #expect(picker.shownPaths == ["leo/changes/Model.swift", "leo/editor/Model.swift"])
        #expect(picker.highlightedPath == "leo/changes/Model.swift")
    }

    @Test func theSearchFieldAlwaysShowsTheQueryThatFiltersTheRows() async {
        let (picker, _) = await opened(["leo/a.swift", "other/b.swift"])

        picker.setQuery("leo")
        #expect(picker.searchField.stringValue == "leo")
        #expect(picker.shownPaths == ["leo/a.swift"])

        picker.searchField.stringValue = "other"
        picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: picker.searchField))
        #expect(picker.shownPaths == ["other/b.swift"])

        picker.setQuery("")
        #expect(picker.searchField.stringValue.isEmpty)
    }

    @Test func aQueryWithNoMatchShowsNoRowsAndSaysSo() async {
        let (picker, rig) = await opened(["a.swift"], selected: "a.swift")
        var closed = 0
        picker.onClose = { closed += 1 }

        picker.setQuery("zzz")
        _ = press(#selector(NSResponder.insertNewline(_:)), in: picker)

        #expect(picker.shownPaths.isEmpty)
        #expect(picker.isShowingNoMatches)
        #expect(rig.model.selectedPath == "a.swift", "Return with nothing listed picks nothing")
        #expect(closed == 0)
    }

    @Test func downThenReturnSelectsThatFileAndCloses() async {
        let (picker, rig) = await opened(["a.swift", "b.swift", "c.swift"], selected: "a.swift")
        var closed = 0
        picker.onClose = { closed += 1 }

        #expect(press(#selector(NSResponder.moveDown(_:)), in: picker))
        #expect(press(#selector(NSResponder.insertNewline(_:)), in: picker))

        #expect(rig.model.selectedPath == "b.swift")
        #expect(closed == 1)
    }

    @Test func upAtTheFirstRowStaysAndDownAtTheLastStays() async {
        let (picker, _) = await opened(["a.swift", "b.swift"], selected: "a.swift")

        _ = press(#selector(NSResponder.moveUp(_:)), in: picker)
        #expect(picker.highlightedPath == "a.swift")
        _ = press(#selector(NSResponder.moveDown(_:)), in: picker)
        _ = press(#selector(NSResponder.moveDown(_:)), in: picker)
        #expect(picker.highlightedPath == "b.swift")
    }

    @Test func escapeClosesAndLeavesTheSelectionAlone() async {
        let (picker, rig) = await opened(["a.swift", "b.swift"], selected: "a.swift")
        var closed = 0
        picker.onClose = { closed += 1 }
        _ = press(#selector(NSResponder.moveDown(_:)), in: picker)

        #expect(press(#selector(NSResponder.cancelOperation(_:)), in: picker))

        #expect(rig.model.selectedPath == "a.swift")
        #expect(closed == 1)
    }

    @Test func clickingARowPicksIt() async throws {
        let (picker, rig) = await opened(["a.swift", "b.swift"], selected: "a.swift")
        var closed = 0
        picker.onClose = { closed += 1 }

        // What a click does: the table selects the row, then sends its action to its target.
        picker.table.selectRowIndexes([1], byExtendingSelection: false)
        let action = try #require(picker.table.action)
        #expect(NSApp.sendAction(action, to: picker.table.target, from: picker.table))

        #expect(rig.model.selectedPath == "b.swift")
        #expect(closed == 1)
    }

    @Test func aThousandFilesFilterToTheRightRows() async {
        let paths = (0..<1_000).map { "dir\($0 % 10)/file\($0).swift" }
        let (picker, _) = await opened(paths, selected: "dir5/file505.swift")
        #expect(picker.shownPaths.count == 1_000)

        picker.setQuery("dir3 file9")

        #expect(picker.shownPaths.count == 11)
        #expect(picker.shownPaths.allSatisfy { $0.hasPrefix("dir3/file9") })
        picker.setQuery("")
        #expect(picker.shownPaths.count == 1_000)
        #expect(picker.highlightedPath == "dir5/file505.swift", "clearing the query goes back to the current file")
    }

    @Test func aListPastTheCapOffersShowAll() async {
        let paths = (0..<1_005).map { String(format: "f%04d.swift", $0) }
        let (picker, rig) = await opened(paths)

        #expect(picker.shownPaths.count == 1_000)
        #expect(picker.footerText == "and 5 more \u{00B7} Show All")

        await picker.showAll()

        #expect(rig.model.hiddenFileCount == 0)
        #expect(picker.shownPaths.count == 1_005)
        #expect(picker.footerText == nil)
    }
}
