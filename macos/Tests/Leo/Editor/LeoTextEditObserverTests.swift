import AppKit
import Testing

@testable import Ghostty

/// The observer follows one storage and nothing else in the process.
@MainActor
struct LeoTextEditObserverTests {
    @Test func reportsEditsToItsOwnStorage() {
        let storage = NSTextStorage(string: "abc")
        let observer = LeoTextEditObserver(storage: storage)
        var edits: [LeoTextEditObserver.Edit] = []
        _ = observer.observe { edits.append($0) }

        storage.replaceCharacters(in: NSRange(location: 1, length: 1), with: "XYZ")

        #expect(edits == [.init(range: NSRange(location: 1, length: 3), delta: 2)])
    }

    @Test func ignoresEveryOtherStorage() async {
        let storage = NSTextStorage(string: "abc")
        let observer = LeoTextEditObserver(storage: storage)
        var edits = 0
        _ = observer.observe { _ in edits += 1 }
        let other = NSTextStorage(string: "abc")

        other.replaceCharacters(in: NSRange(location: 0, length: 1), with: "z")
        // Off the main thread too: nothing of ours may run there.
        await Task.detached {
            let background = NSTextStorage(string: "abc")
            background.replaceCharacters(in: NSRange(location: 0, length: 1), with: "z")
        }.value

        #expect(edits == 0)
    }

    @Test func cancelStopsDelivery() {
        let storage = NSTextStorage(string: "abc")
        let observer = LeoTextEditObserver(storage: storage)
        var edits = 0
        let cancel = observer.observe { _ in edits += 1 }
        cancel()

        storage.replaceCharacters(in: NSRange(location: 0, length: 1), with: "z")

        #expect(edits == 0)
    }
}
