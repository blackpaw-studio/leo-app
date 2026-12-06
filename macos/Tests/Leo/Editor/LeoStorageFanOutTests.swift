import AppKit
import Testing

@testable import Ghostty

/// The buffer's fan-out stands where a content storage would as its text
/// storage's observer, so it answers what a text storage sends that
/// observer. On macOS 26.2, `-[NSTextStorage beginEditing]` sends
/// `beginEditingTransaction` (and `endEditing` its end) to the observer
/// unchecked: unanswered, every direct edit of a buffer (opening a file, a
/// reload) threw, AppKit swallowed it mid-task, and the app trapped later
/// on the stale task (CI run 47657498349).
@MainActor
struct LeoStorageFanOutTests {
    private static let begin = NSSelectorFromString("beginEditingTransaction")
    private static let end = NSSelectorFromString("endEditingTransaction")

    @Test func theStorageObserverAnswersTheEditingTransactionMessages() throws {
        let buffer = LeoEditorBuffer(text: "abc")
        let view = buffer.makeViewStack()
        defer { _ = view }

        let observer = try #require(buffer.textStorage.textStorageObserver as? NSObject)

        #expect(observer.responds(to: Self.begin))
        #expect(observer.responds(to: Self.end))
    }

    @Test func anEditInsideTheTransactionReachesEveryViewOnce() throws {
        let buffer = LeoEditorBuffer(text: "abc")
        let views = [buffer.makeViewStack(), buffer.makeViewStack()]
        let observer = try #require(buffer.textStorage.textStorageObserver as? NSObject)
        try #require(observer.responds(to: Self.begin) && observer.responds(to: Self.end))
        let before = views.map { $0.1.viewStack?.characterEdits ?? -1 }

        observer.perform(Self.begin)
        buffer.setText("abcd")
        observer.perform(Self.end)

        #expect(views.map { $0.1.string } == ["abcd", "abcd"])
        #expect(views.map { $0.1.viewStack?.characterEdits ?? -1 } == before.map { $0 + 1 })
    }
}
