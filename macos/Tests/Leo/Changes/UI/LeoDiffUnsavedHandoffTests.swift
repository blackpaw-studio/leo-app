import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The diff is never the last holder of a document with unsaved edits: leaving the file (another
/// file, another scope, a refresh that drops it) hands the document to a background editor tab,
/// where the unsaved-edit gates (tab close, quit) already see it.
@MainActor
struct LeoDiffUnsavedHandoffTests {
    static let first = LeoChangesDiffHostTests.first
    static let second = LeoChangesDiffHostTests.second

    @MainActor final class Rig {
        let directory: URL
        let changes: LeoChangesRig
        let source: LeoFakeChangesSource
        let store = LeoEditorDocumentStore()
        let tabs: LeoEditorTabs
        let host: LeoChangesDiffHostViewController
        let window: NSWindow
        private let files: [LeoChangedFile]

        init() throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-handoff-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources"), withIntermediateDirectories: true)
            try LeoDiffFixtures.new.write(to: directory.appendingPathComponent(LeoDiffUnsavedHandoffTests.first), atomically: true, encoding: .utf8)
            try LeoChangesDiffHostTests.secondText.write(to: directory.appendingPathComponent(LeoDiffUnsavedHandoffTests.second), atomically: true, encoding: .utf8)
            files = [
                LeoDiffFixtures.file(LeoDiffUnsavedHandoffTests.first),
                LeoDiffFixtures.file(LeoDiffUnsavedHandoffTests.second, new: LeoChangesDiffHostTests.secondText),
            ]
            let root = directory.path
            let files = files
            source = LeoFakeChangesSource {
                $0.root = root
                $0.lists[.allChanges] = LeoChangesFixtures.set(files)
                $0.lists[.uncommitted] = LeoChangesFixtures.set([files[1]], scope: .uncommitted)
                for file in files { $0.loaded[file.path] = file }
            }
            changes = LeoChangesRig(source)
            let store = store
            tabs = LeoEditorTabs(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let tabs = tabs
            let texts = LeoFakeDiffTextSource()
            var dependencies = LeoDiffViewDependencies(
                model: changes.model, texts: { texts },
                documents: .store(store, makeAccess: { _ in LeoFileAccessor.local() }))
            dependencies.documents.keepEdits = { document in
                let outcome = try? await tabs.open(document.fileID, mode: .background)
                return outcome == .opened || outcome == .alreadyOpen
            }
            host = LeoChangesDiffHostViewController(dependencies: dependencies)
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host.view
        }

        /// Opens the model, shows the first file and types into its diff.
        func showFirstAndType() async throws -> LeoEditorDocument {
            await changes.model.open()
            await leoWaitUntil { self.host.shownPath == LeoDiffUnsavedHandoffTests.first }
            await host.settle()
            let side = try #require(host.diff.newSide)
            side.textView.setSelectedRange(NSRange(location: 0, length: 0))
            side.textView.insertText("let typed = 1\n", replacementRange: NSRange(location: 0, length: 0))
            let document = try #require(store.documents.first)
            #expect(document.isDirty)
            return document
        }

        /// Waits for the handoff, then checks the document survived, dirty, in an editor tab.
        func expectKept(_ document: LeoEditorDocument, sourceLocation: SourceLocation = #_sourceLocation) async {
            await leoWaitUntil { self.tabs.tab(for: document.fileID) != nil }
            #expect(store.document(for: document.fileID) === document, "still open in the store", sourceLocation: sourceLocation)
            #expect(document.isDirty, "still unsaved", sourceLocation: sourceLocation)
            #expect(tabs.tab(for: document.fileID)?.document === document, "owned by an editor tab", sourceLocation: sourceLocation)
            #expect(tabs.hasUnsavedEdits, "so the unsaved gates cover it", sourceLocation: sourceLocation)
            #expect(tabs.focusRequest == 0, "opened without taking focus", sourceLocation: sourceLocation)
        }

        func close() async {
            await host.close()
            await tabs.release()
            window.contentView = nil
            window.close()
            try? FileManager.default.removeItem(at: directory)
        }
    }

    @Test func selectingAnotherFileKeepsTheEditsInATab() async throws {
        let rig = try Rig()
        let document = try await rig.showFirstAndType()

        rig.changes.model.selectedPath = LeoDiffUnsavedHandoffTests.second
        await leoWaitUntil { rig.host.shownPath == LeoDiffUnsavedHandoffTests.second }
        await rig.host.settle()

        await rig.expectKept(document)
        await rig.close()
    }

    @Test func switchingScopeKeepsTheEditsInATab() async throws {
        let rig = try Rig()
        let document = try await rig.showFirstAndType()
        // The new scope lists only the second file, so the first leaves the diff.
        await rig.changes.model.setScope(.uncommitted)
        await leoWaitUntil { rig.host.shownPath == LeoDiffUnsavedHandoffTests.second }
        await rig.host.settle()

        await rig.expectKept(document)
        await rig.close()
    }

    @Test func aRefreshThatDropsTheFileKeepsTheEditsInATab() async throws {
        let rig = try Rig()
        let document = try await rig.showFirstAndType()
        let remaining = LeoDiffFixtures.file(LeoDiffUnsavedHandoffTests.second, new: LeoChangesDiffHostTests.secondText)
        rig.source.update { $0.lists[.allChanges] = LeoChangesFixtures.set([remaining]) }

        await rig.changes.model.refresh()
        await leoWaitUntil { rig.host.shownPath == LeoDiffUnsavedHandoffTests.second }
        await rig.host.settle()

        await rig.expectKept(document)
        await rig.close()
    }

    @Test func aCleanDocumentIsStillClosedOnLeaving() async throws {
        let rig = try Rig()
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == LeoDiffUnsavedHandoffTests.first }
        await rig.host.settle()
        let document = try #require(rig.store.documents.first)

        rig.changes.model.selectedPath = LeoDiffUnsavedHandoffTests.second
        await leoWaitUntil { rig.host.shownPath == LeoDiffUnsavedHandoffTests.second }
        await rig.host.settle()
        await leoWaitUntil { rig.store.document(for: document.fileID) == nil }

        #expect(rig.store.document(for: document.fileID) == nil, "nothing unsaved: no tab is opened for it")
        #expect(rig.tabs.tabs.isEmpty)
        await rig.close()
    }
}
