import Foundation
import Testing

@testable import LeoKit

struct LeoLineDiffTests {
    private func changes(_ old: String, _ new: String) throws -> [LeoLineChange] {
        guard case .changes(let result) = try LeoLineDiff.changes(from: old, to: new) else {
            Issue.record("unexpected .tooLarge")
            return []
        }
        return result
    }

    @Test("identical and empty texts have no changes")
    func noChanges() throws {
        #expect(try changes("", "") == [])
        #expect(try changes("a\nb\n", "a\nb\n") == [])
    }

    @Test("a new file is all added; an emptied file is one deletion at the top")
    func allAddedAllDeleted() throws {
        #expect(try changes("", "a\nb\nc\n") == [.added(lines: 0..<3)])
        #expect(try changes("a\nb\nc\n", "") == [.deleted(afterLine: -1)])
    }

    @Test("an edited line is modified, a new line added, a removed line a deletion after its predecessor")
    func basicHunks() throws {
        #expect(try changes("a\nb\nc\n", "a\nB\nc\n") == [.modified(lines: 1..<2)])
        #expect(try changes("a\nc\n", "a\nb\nc\n") == [.added(lines: 1..<2)])
        #expect(try changes("a\nb\nc\n", "a\nc\n") == [.deleted(afterLine: 0)])
    }

    @Test("replacing one line with several is modified plus added; several with one is modified plus deleted")
    func unevenReplacement() throws {
        #expect(try changes("a\nb\nz\n", "a\nX\nY\nz\n") == [.modified(lines: 1..<2), .added(lines: 2..<3)])
        #expect(try changes("a\nb\nc\nz\n", "a\nX\nz\n") == [.modified(lines: 1..<2), .deleted(afterLine: 1)])
    }

    @Test("adding or removing the final newline modifies the last line, as git does")
    func trailingNewline() throws {
        #expect(try changes("a\nb", "a\nb\n") == [.modified(lines: 1..<2)])
        #expect(try changes("a\nb\n", "a\nb") == [.modified(lines: 1..<2)])
    }

    @Test("CRLF and LF lines differ; a CRLF file diffed with itself is clean")
    func crlf() throws {
        #expect(try changes("a\r\nb\r\n", "a\r\nb\r\n") == [])
        #expect(try changes("a\r\nb\r\n", "a\nb\n") == [.modified(lines: 0..<2)])
    }

    @Test("separate hunks stay separate")
    func multipleHunks() throws {
        let old = (0..<10).map(String.init).joined(separator: "\n") + "\n"
        let new = old.replacingOccurrences(of: "2\n", with: "two\n").replacingOccurrences(of: "8\n", with: "")
        #expect(try changes(old, new) == [.modified(lines: 2..<3), .deleted(afterLine: 7)])
    }

    @Test("beyond the edit-distance cap the result is tooLarge, not a stall")
    func capReturnsTooLarge() throws {
        let old = (0..<400).map { "old \($0)\n" }.joined()
        let new = (0..<400).map { "new \($0)\n" }.joined()
        #expect(try LeoLineDiff.changes(from: old, to: new, maxEditDistance: 50) == .tooLarge)
        // The same texts are fine under a roomier cap.
        #expect(try LeoLineDiff.changes(from: old, to: new, maxEditDistance: 1000) == .changes([.modified(lines: 0..<400)]))
    }

    @Test("a cancelled task stops the diff")
    func cancellation() async {
        let old = (0..<2000).map { "a \($0)\n" }.joined()
        let new = (0..<2000).map { "b \($0)\n" }.joined()
        let task = Task { try LeoLineDiff.changes(from: old, to: new, maxEditDistance: 10_000) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test("token diff marks only the changed words on each side")
    func tokenDiff() {
        let result = LeoLineDiff.tokenChanges(from: "let count = 1", to: "let total = 12")
        #expect(result.old == [4..<9, 12..<13])
        #expect(result.new == [4..<9, 12..<14])
    }

    @Test("token diff of equal lines is empty")
    func tokenDiffEqual() {
        let result = LeoLineDiff.tokenChanges(from: "same", to: "same")
        #expect(result.old.isEmpty && result.new.isEmpty)
    }

    @Test("token diff of a mostly rewritten line is empty past the share")
    func tokenDiffPastTheShare() {
        let old = "/// The buffer as of the last `edit` (the view owns the live text, so"
        let new = "/// The text, its undo and colours, shared by every view of the document"
        let result = LeoLineDiff.tokenChanges(from: old, to: new, maxChangedShare: 0.5)
        #expect(result.old.isEmpty && result.new.isEmpty)
        // Half the words changed is still a few words.
        let few = LeoLineDiff.tokenChanges(from: "let count = 1", to: "let total = 12", maxChangedShare: 0.5)
        #expect(few.old == [4..<9, 12..<13])
    }
}
