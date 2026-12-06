import Foundation
import Testing

@testable import Ghostty

struct LeoTextDiffTests {
    private func change(_ old: String, _ new: String) -> LeoTextDiff.Change {
        LeoTextDiff.change(from: old as NSString, to: new as NSString)
    }

    @Test func identicalTextsAreNoChange() {
        #expect(change("abc", "abc").isEmpty)
        #expect(change("", "").isEmpty)
    }

    @Test func aMiddleEditKeepsTheHeadAndTail() {
        let diff = change("let a = 1\nlet b", "let a = 99\nlet b")
        #expect(diff.old == NSRange(location: 8, length: 1))
        #expect(diff.new == NSRange(location: 8, length: 2))
    }

    @Test func anAppendAndAnEmptyOldAreWholeInsertions() {
        #expect(change("ab", "abcd") == .init(old: NSRange(location: 2, length: 0), new: NSRange(location: 2, length: 2)))
        #expect(change("", "xy") == .init(old: NSRange(location: 0, length: 0), new: NSRange(location: 0, length: 2)))
    }

    @Test func repeatedTextDoesNotCountAUnitTwice() {
        // Head and tail may not overlap: "aa" -> "aaa" is one inserted unit.
        let diff = change("aa", "aaa")
        #expect(diff.old.length == 0)
        #expect(diff.new.length == 1)
    }

    @Test func aChangedEmojiIsReplacedWholeNotSplit() {
        let diff = change("\u{1F600}a", "\u{1F601}a")
        #expect(diff.old == NSRange(location: 0, length: 2))
        #expect(diff.new == NSRange(location: 0, length: 2))
    }
}
