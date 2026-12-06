import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Revert and its Undo give back exactly the bytes they took: CRLF line
/// endings, a byte-order mark, and a last line with no newline survive both
/// the saved path (a clean file) and the in-buffer one (a dirty file).
@MainActor
struct LeoHunkRevertRoundTripTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let old: String
        let new: String
        /// Where typing goes in the dirty path: line 1, clear of the hunk and its context.
        let typingAt: Int
        var testDescription: String { name }
    }

    private static let lines = (1...12).map { "let v\($0) = \($0)" }

    private static func changing(_ line: Int) -> [String] {
        var changed = lines
        changed[line - 1] = "let changed\(line) = 0"
        return changed
    }

    static let cases = [
        Case(
            name: "CRLF", old: lines.joined(separator: "\r\n") + "\r\n",
            new: changing(7).joined(separator: "\r\n") + "\r\n", typingAt: 0),
        Case(
            name: "BOM", old: "\u{FEFF}" + lines.joined(separator: "\n") + "\n",
            new: "\u{FEFF}" + changing(7).joined(separator: "\n") + "\n", typingAt: 1),
        Case(
            name: "no trailing newline", old: lines.joined(separator: "\n"),
            new: changing(12).joined(separator: "\n"), typingAt: 0),
    ]

    @Test(arguments: cases) func cleanRevertAndUndoKeepBytes(_ fixtureCase: Case) async throws {
        let fixture = try LeoDiffDocumentRig(old: fixtureCase.old, new: fixtureCase.new)
        defer { Task { await fixture.close() } }
        try await fixture.show(scope: .uncommitted)
        await fixture.controller.settle()
        try #require(fixture.controller.hunks.count == 1)

        await fixture.controller.revertHunk(at: 0)
        #expect(fixture.diskBytes == Data(fixtureCase.old.utf8), "the hunk's bytes went back exactly")
        try #require(fixture.controller.revertNotice == .reverted)
        await fixture.controller.undoRevert()
        #expect(fixture.diskBytes == Data(fixtureCase.new.utf8), "Undo put the bytes back exactly")
    }

    @Test(arguments: cases) func dirtyRevertAndUndoKeepText(_ fixtureCase: Case) async throws {
        let fixture = try LeoDiffDocumentRig(old: fixtureCase.old, new: fixtureCase.new)
        defer { Task { await fixture.close() } }
        let document = try await fixture.show(scope: .uncommitted)
        await fixture.controller.settle()
        try #require(fixture.controller.hunks.count == 1)
        let typed = { (text: String) in
            (text as NSString).replacingCharacters(in: NSRange(location: fixtureCase.typingAt, length: 0), with: "x")
        }
        try #require(fixture.controller.newSide).typeAsOneEvent("x", at: fixtureCase.typingAt)
        try #require(document.buffer.text == typed(fixtureCase.new))

        await fixture.controller.revertHunk(at: 0)
        #expect(document.buffer.text == typed(fixtureCase.old))
        document.buffer.undoManager.undo()
        #expect(document.buffer.text == typed(fixtureCase.new))
        document.buffer.undoManager.undo()
        #expect(document.buffer.text == fixtureCase.new && !document.isDirty)
        #expect(fixture.diskBytes == Data(fixtureCase.new.utf8), "nothing saved")
    }
}
