import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The review diff compares a git blob (`LeoFileBlob`) with the editor's buffer
/// (`LeoEditorContentPolicy`). Both must decode the same bytes to the same text, or every
/// recompute shows a fake hunk on line 1.
struct LeoEditorBlobParityTests {
    private static let bom = Data([0xEF, 0xBB, 0xBF])

    @Test func aBOMFileHasNoHunksBetweenItsBlobAndItsBuffer() throws {
        let bytes = Self.bom + Data("first\nsecond\n".utf8)
        let blob = try #require(LeoFileBlob(bytes).text)
        let buffer = LeoEditorContentPolicy.default.evaluate(bytes).text
        #expect(try LeoHunkBuilder.hunks(old: blob, new: buffer) == .hunks([]))
    }

    @Test func aBOMFileEditedOnLaterLinesShowsOnlyThatHunk() throws {
        let blob = try #require(LeoFileBlob(Self.bom + Data("a\nb\nc\n".utf8)).text)
        let buffer = LeoEditorContentPolicy.default.evaluate(Self.bom + Data("a\nb\nC\n".utf8)).text
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: blob, new: buffer) else {
            Issue.record("tooLarge")
            return
        }
        #expect(hunks.count == 1)
        #expect(hunks[0].lines.first?.text == "\u{FEFF}a")
    }
}
