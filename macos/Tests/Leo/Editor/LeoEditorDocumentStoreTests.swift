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
}
