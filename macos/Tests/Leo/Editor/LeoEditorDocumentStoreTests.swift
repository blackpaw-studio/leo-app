import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A row's document store (engine spec, step 10): one document per file,
/// shared by every view of it and counted by them. Closing one of several
/// views neither closes the document nor asks about its edits; the last
/// close asks, as a lone tab's always has.
@MainActor
struct LeoEditorDocumentStoreTests {
    private final class Prompts {
        var asked: [String] = []
        var answer: LeoUnsavedChangesChoice
        init(_ answer: LeoUnsavedChangesChoice) { self.answer = answer }
    }

    private func file(_ path: String) -> LeoEditorFileID { LeoEditorFileID(host: .local, path: path) }

    /// Two views (tab models) on one store, each recording its prompts.
    private func twoViews(answering answer: LeoUnsavedChangesChoice = .cancel) -> (LeoEditorPaneModel, LeoEditorPaneModel, Prompts) {
        let store = LeoEditorDocumentStore()
        let prompts = Prompts(answer)
        let views = (0..<2).map { _ in
            let view = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            view.confirmUnsaved = { document in
                prompts.asked.append(document.displayName)
                return prompts.answer
            }
            return view
        }
        return (views[0], views[1], prompts)
    }

    @Test
    func theSameFileGivesTheSameDocument() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (a, b, _) = twoViews()
            let path = try sandbox.file("a.txt", "a")
            try await a.open(file(path))
            try await b.open(file(path))

            #expect(a.document != nil)
            #expect(a.document === b.document)
            await a.release()
            await b.release()
        }
    }

    @Test
    func aSaveIsPublishedOnceWithItsFileWhicheverViewSavedIt() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (a, b, _) = twoViews()
            let store = a.store
            let path = try sandbox.file("a.txt", "a")
            let other = try sandbox.file("b.txt", "b")
            try await a.open(file(path))
            try await b.open(file(path))
            var saved: [LeoEditorFileID] = []
            let subscription = store.didSave.sink { saved.append($0) }
            defer { subscription.cancel() }

            // A dirty buffer that is never saved, a save with nothing to save, then a real save.
            let document = try #require(a.document)
            document.edit("a, edited")
            #expect(saved.isEmpty)
            #expect(await document.save() == .saved)
            #expect(await document.save() == .unchanged)

            #expect(saved == [file(path)])
            // Saving a file the store holds only through one view still reports it.
            try await b.open(file(other))
            let second = try #require(b.document)
            second.edit("b, edited")
            #expect(await second.save() == .saved)
            #expect(saved == [file(path), file(other)])
            await a.release()
            await b.release()
        }
    }

    @Test
    func closingOneOfTwoViewsNeitherClosesNorPrompts() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (a, b, prompts) = twoViews()
            let path = try sandbox.file("a.txt", "a")
            try await a.open(file(path))
            try await b.open(file(path))
            let document = try #require(b.document)
            document.edit("a, edited")

            #expect(await a.close())

            #expect(prompts.asked.isEmpty)
            #expect(a.document == nil)
            #expect(b.document === document)
            #expect(document.isDirty)
            // Still open: its file access saves.
            #expect(await document.save() == .saved)
            #expect(try sandbox.contents("a.txt") == "a, edited")
            await b.release()
        }
    }

    @Test
    func theLastClosePromptsWhenDirty() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (a, b, prompts) = twoViews(answering: .cancel)
            let path = try sandbox.file("a.txt", "a")
            try await a.open(file(path))
            try await b.open(file(path))
            b.document?.edit("a, edited")
            #expect(await a.close())

            #expect(await b.close() == false, "Cancel keeps the last view")

            #expect(prompts.asked == ["a.txt"])
            #expect(b.document?.text == "a, edited")
            prompts.answer = .discard
            #expect(await b.close())
            #expect(prompts.asked == ["a.txt", "a.txt"])
        }
    }

    /// Review P1: a close saving (edits locked) while the same file opens in
    /// another view, which types: when the save lands and the close
    /// finishes, the typing survives and the document is dirty.
    @Test(.timeLimit(.minutes(1)))
    func typingInAnotherViewDuringAClosingSaveSurvives() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let closing = LeoEditorPaneModel(makeAccess: { _ in access }, store: store)
            let other = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let fileID = file(try sandbox.file("a.txt", "a"))
            try await closing.open(fileID)
            let document = try #require(closing.document)
            document.edit("a, edited")
            closing.confirmUnsaved = { _ in .save }
            access.hangsWrites = true
            let close = Task { await closing.close() }
            await access.waitUntilWriting()
            #expect(closing.isCommittedToClose)

            try await other.open(fileID)
            #expect(other.document === document)
            let (_, typing) = document.buffer.makeViewStack()
            typing.setSelectedRange(NSRange(location: (document.buffer.text as NSString).length, length: 0))
            typing.insertText(", typed", replacementRange: typing.selectedRange())
            access.release()

            #expect(await close.value)
            #expect(try sandbox.contents("a.txt") == "a, edited", "the close saved what it was asked to")
            #expect(other.document === document)
            #expect(document.text == "a, edited, typed")
            #expect(typing.string == "a, edited, typed")
            #expect(document.isDirty)
            await other.release()
        }
    }

    /// Only the closing view releases its lock: another view of the
    /// document letting go of it (or leaving anyway) leaves it locked.
    @Test(.timeLimit(.minutes(1)))
    func anotherViewCannotReleaseTheClosingViewsLock() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let closing = LeoEditorPaneModel(makeAccess: { _ in access }, store: store)
            let other = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let fileID = file(try sandbox.file("a.txt", "a"))
            try await closing.open(fileID)
            let document = try #require(closing.document)
            document.edit("a, edited")
            closing.confirmUnsaved = { _ in .save }
            access.hangsWrites = true
            let close = Task { await closing.close() }
            await access.waitUntilWriting()
            try await other.open(fileID)

            other.abandon()
            #expect(document.isEditLocked)
            try await other.open(fileID)
            #expect(await other.close())
            #expect(document.isEditLocked)

            access.release()
            #expect(await close.value)
            #expect(!document.isEditLocked)
        }
    }

    /// ⌘W on a clean tab while its focus disk check is reading a file an
    /// agent just changed: the silent reload lands during the close's wait,
    /// which loses nothing, so the close still goes through.
    @Test(.timeLimit(.minutes(1)))
    func closingACleanTabWhileAReloadLandsStillCloses() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access }, store: store)
            try await model.open(file(try sandbox.file("a.txt", "a")))
            let document = try #require(model.document)
            try sandbox.file("a.txt", "the agent's version")
            access.hangsReads = true
            let check = Task { await document.checkDisk() }
            await access.waitUntilReading()

            let close = Task { await model.close() }
            while !model.isCommittedToClose { await Task.yield() }
            access.release()
            await check.value

            #expect(await close.value)
            #expect(model.document == nil)
            #expect(store.documents.isEmpty)
        }
    }

    /// Two opens of one file racing each other read it once and share it.
    @Test
    func concurrentAcquiresShareOneOpen() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let fileID = file(try sandbox.file("a.txt", "a"))
            var opens = 0
            let open: @MainActor () async throws -> LeoEditorDocument = {
                opens += 1
                return try await LeoEditorDocument.open(fileID, access: LeoFileAccessor.local(), policy: .default)
            }
            let first = Task { try await store.acquire(fileID, open: open) }
            let second = Task { try await store.acquire(fileID, open: open) }
            let one = try await first.value
            let two = try await second.value

            #expect(one === two)
            #expect(opens == 1)
            #expect(store.referenceCount(of: one) == 2)
            await store.release(one)
            await store.release(two)
            #expect(store.documents.isEmpty)
        }
    }

    /// The last release closes the document; the next acquire opens afresh.
    @Test
    func theLastReleaseLetsTheDocumentGo() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let fileID = file(try sandbox.file("a.txt", "a"))
            let open: @MainActor () async throws -> LeoEditorDocument = {
                try await LeoEditorDocument.open(fileID, access: LeoFileAccessor.local(), policy: .default)
            }
            let first = try await store.acquire(fileID, open: open)
            await store.release(first)

            let second = try await store.acquire(fileID, open: open)

            #expect(second !== first)
            #expect(store.referenceCount(of: first) == 0)
            await store.release(second)
        }
    }

    /// A document open in two views is one dirty document.
    @Test
    func aDocumentInTwoViewsIsListedOnceAsDirty() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let tabs = LeoEditorTabs(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let other = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let path = try sandbox.file("a.txt", "a")
            try await tabs.open(file(path))
            try await other.open(file(path))
            tabs.document?.edit("a, edited")

            #expect(store.dirtyDocuments.map(\.displayName) == ["a.txt"])
            await tabs.release()
            await other.release()
        }
    }

    /// The row's change bars hold a file's `HEAD` text; the last view letting go frees it.
    @Test
    func theLastReleaseClosesTheFilesChangeBars() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let bars = LeoChangeBarsModel(source: LeoFakeHeadSource(.untracked))
            store.changeBars = bars
            let a = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let b = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, store: store)
            let id = file(try sandbox.file("a.txt", "a"))
            try await a.open(id)
            try await b.open(id)
            bars.open(id) { "a" }

            await a.release()
            #expect(bars.isTracking(id), "another view still shows it")
            await b.release()
            #expect(!bars.isTracking(id))
        }
    }

    @Test
    func abandoningTheLastReferenceClosesTheFilesChangeBarsToo() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let bars = LeoChangeBarsModel(source: LeoFakeHeadSource(.untracked))
            store.changeBars = bars
            let id = file(try sandbox.file("a.txt", "a"))
            let document = try await store.acquire(id) {
                try await LeoEditorDocument.open(id, access: LeoFileAccessor.local(), policy: .default)
            }
            bars.open(id) { "a" }
            store.abandon(document)
            #expect(!bars.isTracking(id))
        }
    }
}
