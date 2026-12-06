import Foundation
import LeoKit
import Testing

@testable import Ghostty

struct LeoReviewDraftStoreCaseTests {
    @Test func namesThatDifferOnlyInCaseNeverShareAFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-drafts-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LeoReviewDraftStore(directory: directory)
        func draft(_ body: String) -> LeoReviewDraft {
            LeoReviewDraft(comments: [LeoReviewComment(path: "a", side: .new, line: 1, lineText: "x", body: body)])
        }

        try store.save(draft("upper"), host: "local", agent: "Foo")
        try store.save(draft("lower"), host: "local", agent: "foo")

        #expect(store.url(host: "local", agent: "Foo").path.lowercased() != store.url(host: "local", agent: "foo").path.lowercased())
        #expect(try store.load(host: "local", agent: "Foo").comments.first?.body == "upper")
        #expect(try store.load(host: "local", agent: "foo").comments.first?.body == "lower")
    }

    @Test func hostsThatDifferOnlyInCaseNeverShareAFolder() {
        let store = LeoReviewDraftStore(directory: FileManager.default.temporaryDirectory)
        #expect(
            store.url(host: "remote:Box", agent: "a").deletingLastPathComponent().path.lowercased()
                != store.url(host: "remote:box", agent: "a").deletingLastPathComponent().path.lowercased())
    }
}
