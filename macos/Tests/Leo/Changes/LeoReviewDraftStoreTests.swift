import Foundation
import LeoKit
import Testing

@testable import Ghostty

struct LeoReviewDraftStoreTests {
    private func root() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("leo-drafts-\(UUID().uuidString)", isDirectory: true)
    }

    private func draft(_ body: String, queued: Bool = false) -> LeoReviewDraft {
        LeoReviewDraft(
            comments: [LeoReviewComment(path: "a.swift", side: .new, line: 3, lineText: "x", body: body)], note: "overall", queued: queued)
    }

    private func entries(under url: URL) -> [String] {
        (FileManager.default.enumerator(atPath: url.path)?.allObjects as? [String]) ?? []
    }

    @Test func listsOnlyTheQueuedDraftsWithWhoseTheyAre() throws {
        let directory = root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LeoReviewDraftStore(directory: directory)
        let longName = String(repeating: "é/", count: 200)  // its file name is cut short
        try store.save(draft("a", queued: true), host: "remote:box", agent: "alfred")
        try store.save(draft("b", queued: true), host: "local", agent: longName)
        try store.save(draft("c"), host: "local", agent: "rocket")

        #expect(Set(store.queued()) == [.init(host: "remote:box", agent: "alfred"), .init(host: "local", agent: longName)])
    }

    @Test func aQueuedDraftWrittenBeforeNamesWereRecordedIsStillListed() throws {
        let directory = root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LeoReviewDraftStore(directory: directory)
        try store.save(draft("a", queued: true), host: "remote:box", agent: "al fred")
        // Strip the names, as an older build wrote the file.
        let url = store.url(host: "remote:box", agent: "al fred")
        var object = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        object["host"] = nil
        object["agent"] = nil
        try JSONSerialization.data(withJSONObject: object).write(to: url)

        #expect(store.queued() == [.init(host: "remote:box", agent: "al fred")])
    }

    @Test func roundTripsPerHostAndAgent() throws {
        let directory = root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LeoReviewDraftStore(directory: directory)

        try store.save(draft("one"), host: "local", agent: "alfred")
        try store.save(draft("two"), host: "local", agent: "rocket")
        try store.save(draft("three"), host: "remote:box", agent: "alfred")

        #expect(try store.load(host: "local", agent: "alfred").comments.first?.body == "one")
        #expect(try store.load(host: "local", agent: "rocket").comments.first?.body == "two")
        #expect(try store.load(host: "remote:box", agent: "alfred").comments.first?.body == "three")
        #expect(try store.load(host: "local", agent: "nobody") == LeoReviewDraft())
    }

    @Test func aTurnContextRoundTrips() throws {
        let directory = root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let range = LeoTurnRange(seq: 4, baseline: "aaa", end: "bbb")
        var saved = draft("on a turn")
        saved.context = LeoReviewContext(scope: .turn(range), base: nil)
        try LeoReviewDraftStore(directory: directory).save(saved, host: "local", agent: "alfred")

        let loaded = try LeoReviewDraftStore(directory: directory).load(host: "local", agent: "alfred")

        #expect(loaded.context?.scope == .turn(range))
    }

    @Test func survivesReload() throws {
        let directory = root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let saved = draft("kept", queued: true)
        try LeoReviewDraftStore(directory: directory).save(saved, host: "local", agent: "alfred")

        let reloaded = try LeoReviewDraftStore(directory: directory).load(host: "local", agent: "alfred")

        #expect(reloaded == saved)
        #expect(reloaded.queued)
    }

    @Test func savingAnEmptyDraftRemovesTheFile() throws {
        let directory = root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LeoReviewDraftStore(directory: directory)
        try store.save(draft("x"), host: "local", agent: "alfred")
        #expect(!entries(under: directory).isEmpty)

        try store.save(LeoReviewDraft(), host: "local", agent: "alfred")

        #expect(entries(under: directory).filter { $0.hasSuffix(".json") }.isEmpty)
    }

    @Test func hostileAgentNameStaysInDirectory() throws {
        let parent = root()
        let directory = parent.appendingPathComponent("Review", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let store = LeoReviewDraftStore(directory: directory)
        let hostile = ["../../evil", "../escape\0name", "a/../../b", "..", ".", "", String(repeating: "x/..", count: 200)]

        for name in hostile {
            try store.save(draft(name), host: "local", agent: name)
            let url = store.url(host: "local", agent: name)
            #expect(url.standardizedFileURL.path.hasPrefix(directory.standardizedFileURL.path + "/"))
            #expect(url.lastPathComponent.utf8.count <= 255)
            #expect(try store.load(host: "local", agent: name).comments.first?.body == name)
        }
        // Nothing was written next to the Review folder, and every hostile name got its own file.
        #expect(entries(under: parent).allSatisfy { $0 == "Review" || $0.hasPrefix("Review/") })
        #expect(entries(under: directory).filter { $0.hasSuffix(".json") }.count == hostile.count)
    }

    @Test func aHostileHostNameStaysInDirectoryToo() throws {
        let parent = root()
        let directory = parent.appendingPathComponent("Review", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let store = LeoReviewDraftStore(directory: directory)

        try store.save(draft("x"), host: "../../elsewhere", agent: "alfred")

        #expect(store.url(host: "../../elsewhere", agent: "alfred").standardizedFileURL.path.hasPrefix(directory.standardizedFileURL.path + "/"))
        #expect(entries(under: parent).allSatisfy { $0 == "Review" || $0.hasPrefix("Review/") })
    }

    @Test func differentNamesNeverShareAFile() {
        let store = LeoReviewDraftStore(directory: root())
        #expect(store.url(host: "local", agent: "a.b") != store.url(host: "local", agent: "a%2Eb"))
        #expect(store.url(host: "local", agent: "a/b") != store.url(host: "local", agent: "a_b"))
    }

    @Test func aCorruptFileThrowsAndIsMovedAsideNotOverwritten() throws {
        let directory = root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LeoReviewDraftStore(directory: directory)
        try store.save(draft("x"), host: "local", agent: "alfred")
        let url = store.url(host: "local", agent: "alfred")
        try Data("not json".utf8).write(to: url)

        #expect(throws: LeoReviewDraftError.self) { try store.load(host: "local", agent: "alfred") }

        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(entries(under: directory).contains { $0.hasSuffix(".corrupt") })
        #expect(try store.load(host: "local", agent: "alfred") == LeoReviewDraft())
    }
}
