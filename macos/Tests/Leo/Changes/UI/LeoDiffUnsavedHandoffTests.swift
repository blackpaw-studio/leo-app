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

    // MARK: The first edit hands the document over

    /// Types into the shown diff and lets the handoff finish.
    private func type(_ text: String, in rig: Rig) async throws {
        let side = try #require(rig.host.diff.newSide)
        side.textView.setSelectedRange(NSRange(location: 0, length: 0))
        side.textView.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        await rig.host.settle()
    }

    private func shownFirst(_ rig: Rig) async {
        await rig.changes.model.open()
        await leoWaitUntil { rig.host.shownPath == Self.first }
        await rig.host.settle()
    }

    @Test func typingIntoTheDiffPutsTheDocumentInABackgroundTabAtOnce() async throws {
        let rig = try Rig()
        await shownFirst(rig)
        #expect(rig.tabs.tabs.isEmpty)

        try await type("let typed = 1\n", in: rig)

        let document = try #require(rig.store.documents.first)
        #expect(rig.tabs.tab(for: document.fileID)?.document === document, "the same document, in a tab")
        #expect(rig.tabs.focusRequest == 0, "focus stays in the diff")
        #expect(rig.store.referenceCount(of: document) == 2, "the diff's hold and the tab's")
        await rig.close()
    }

    @Test func aDiffOnlyEditIsAskedAboutWhenTheWindowOrAppCloses() async throws {
        let rig = try Rig()
        await shownFirst(rig)
        try await type("let typed = 1\n", in: rig)
        var asked: [String] = []
        rig.tabs.confirmUnsaved = { document in
            asked.append(document.displayName)
            return .discard
        }
        // What the close-window and quit paths hand the gate: one entry per editor tab of the row.
        let entries = rig.tabs.tabs.map { LeoUnsavedEditorsGate.Entry(editor: $0) {} }
        let gate = LeoUnsavedEditorsGate { _, _ in false }

        let mayClose = await gate.resolve(entries)

        #expect(asked == ["First.swift"], "the gate sees the diff's unsaved document")
        #expect(mayClose)
        await rig.close()
    }

    @Test func aSecondEditOpensNoSecondTab() async throws {
        let rig = try Rig()
        await shownFirst(rig)

        try await type("let a = 1\n", in: rig)
        try await type("let b = 2\n", in: rig)

        #expect(rig.tabs.tabs.count == 1)
        await rig.close()
    }

    @Test func anEditorTabAlreadyHoldingTheDocumentIsLeftAlone() async throws {
        let rig = try Rig()
        await shownFirst(rig)
        let document = try #require(rig.store.documents.first)
        try await rig.tabs.open(document.fileID, mode: .user)
        let focus = rig.tabs.focusRequest

        try await type("let typed = 1\n", in: rig)

        #expect(rig.tabs.tabs.count == 1)
        #expect(rig.tabs.focusRequest == focus, "no focus taken")
        #expect(rig.store.referenceCount(of: document) == 2)
        await rig.close()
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
