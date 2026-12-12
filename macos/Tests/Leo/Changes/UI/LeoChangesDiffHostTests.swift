import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The pinned Changes tab's content: the diff of the file the navigator selects.
@MainActor
struct LeoChangesDiffHostTests {
    static let first = "Sources/First.swift"
    static let second = "Sources/Second.swift"
    /// The second file's working text: the old text with one line changed.
    static let secondText = LeoDiffFixtures.text(
        LeoDiffFixtures.oldLines.enumerated().map { $0.offset == 60 ? "let value61 = second(61) // changed" : $0.element })

    /// Two changed files in a working tree, a navigator and the tab's content over one model.
    @MainActor final class Rig {
        let directory: URL
        let changes: LeoChangesRig
        let host: LeoChangesDiffHostViewController
        let navigator: LeoChangesNavigatorViewController
        let window: NSWindow

        init(fileList: LeoChangesFileListControl = .none) throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-host-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources"), withIntermediateDirectories: true)
            try LeoDiffFixtures.new.write(to: directory.appendingPathComponent(first), atomically: true, encoding: .utf8)
            try secondText.write(to: directory.appendingPathComponent(second), atomically: true, encoding: .utf8)
            let files = [LeoDiffFixtures.file(first), LeoDiffFixtures.file(second, new: secondText)]
            let root = directory.path
            let source = LeoFakeChangesSource {
                $0.root = root
                $0.lists[.allChanges] = LeoChangesFixtures.set(files)
                for file in files { $0.loaded[file.path] = file }
            }
            changes = LeoChangesRig(source)
            let texts = LeoFakeDiffTextSource()
            let dependencies = LeoDiffViewDependencies(
                model: changes.model, texts: { texts },
                documents: .store(LeoEditorDocumentStore(), makeAccess: { _ in LeoFileAccessor.local() }))
            host = LeoChangesDiffHostViewController(dependencies: dependencies, fileList: fileList)
            navigator = LeoChangesNavigatorViewController(model: changes.model)
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host.view
            _ = navigator.view
        }

        func close() async {
            await host.close()
            window.contentView = nil
            window.close()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    @Test func theFirstFileIsSelectedAndShownOnOpen() async throws {
        let rig = try Rig()
        await rig.changes.model.open()

        await leoWaitUntil { rig.host.shownPath == Self.first }
        await rig.host.settle()

        #expect(rig.changes.model.selectedPath == Self.first)
        #expect(rig.host.diff.path == Self.first)
        #expect(rig.host.diff.newSide?.buffer.text == LeoDiffFixtures.new)
        await rig.close()
    }

    @Test func selectingANavigatorRowShowsThatFilesDiff() async throws {
        let rig = try Rig()
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == Self.first }

        rig.navigator.selectRow(1)
        await leoWaitUntil { rig.host.shownPath == Self.second }
        await rig.host.settle()

        #expect(rig.host.diff.path == Self.second)
        #expect(rig.host.diff.newSide?.buffer.text == Self.secondText)
        #expect(rig.host.diff.messageText == nil)
        await rig.close()
    }

    // MARK: File switching

    @Test func switchingFilesKeepsTheInlineChoice() async throws {
        let rig = try Rig()
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == Self.first }
        await rig.host.settle()
        rig.host.diff.setViewMode(.inline)

        rig.changes.model.selectNextFile()
        await leoWaitUntil { rig.host.shownPath == Self.second }
        await rig.host.settle()

        #expect(rig.host.diff.path == Self.second)
        #expect(rig.host.diff.viewMode == .inline)
        #expect(rig.host.diff.fileHeader.modeControl.selectedSegment == 1)
        await rig.close()
    }

    @Test func switchingFilesStartsTheNewDiffAtTheTop() async throws {
        let rig = try Rig()
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == Self.first }
        await rig.host.settle()
        rig.host.view.layoutSubtreeIfNeeded()
        rig.host.diff.showHunk(rig.host.diff.hunks.count - 1)
        let scrolled = try #require(rig.host.diff.newSide?.scrollView.contentView.bounds.minY)
        try #require(scrolled > 0, "the first file is scrolled down before the switch")

        rig.changes.model.selectNextFile()
        await leoWaitUntil { rig.host.shownPath == Self.second }
        await rig.host.settle()
        rig.host.view.layoutSubtreeIfNeeded()

        #expect(rig.host.diff.newSide?.scrollView.contentView.bounds.minY == 0)
        await rig.close()
    }

    @Test func theHeaderFileControlsFollowTheSelection() async throws {
        let rig = try Rig()
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == Self.first }
        let header = rig.host.diff.fileHeader

        #expect(!header.fileListButton.isHidden)
        await leoWaitUntil { header.nextFileButton.isEnabled }
        #expect(!header.previousFileButton.isEnabled)

        rig.changes.model.selectNextFile()
        await leoWaitUntil { header.previousFileButton.isEnabled }
        #expect(!header.nextFileButton.isEnabled)
        await rig.close()
    }

    @Test func theHeaderFileButtonsMoveTheSharedSelectionTheNavigatorMirrors() async throws {
        let rig = try Rig()
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == Self.first }
        let header = rig.host.diff.fileHeader
        await leoWaitUntil { header.nextFileButton.isEnabled }

        header.nextFileButton.performClick(nil)
        await leoWaitUntil { rig.host.shownPath == Self.second }
        #expect(rig.changes.model.selectedPath == Self.second)
        #expect(rig.navigator.selectedRowPath == Self.second)

        await leoWaitUntil { header.previousFileButton.isEnabled }
        header.previousFileButton.performClick(nil)
        await leoWaitUntil { rig.host.shownPath == Self.first }
        #expect(rig.navigator.selectedRowPath == Self.first)
        await rig.close()
    }

    @Test func theFileListButtonReflectsAndFlipsTheColumn() async throws {
        let shown = CurrentValueSubject<Bool, Never>(false)
        var toggles = 0
        let rig = try Rig(fileList: LeoChangesFileListControl(isShown: shown.eraseToAnyPublisher(), toggle: { toggles += 1 }))
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == Self.first }
        let button = rig.host.diff.fileHeader.fileListButton
        #expect(button.state == .off)

        shown.send(true)
        await leoWaitUntil { button.state == .on }
        button.performClick(nil)

        #expect(toggles == 1)
        await rig.close()
    }
}
