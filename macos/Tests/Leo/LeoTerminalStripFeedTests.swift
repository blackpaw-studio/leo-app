import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The strip's polling feed: reads the terminal's text, reduces it to the
/// strip's rows, and publishes only changes. Sleeping is injected, so no test
/// waits on a clock.
@MainActor
struct LeoTerminalStripFeedTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")
    private static let beta = LeoAgentID(host: .local, name: "beta")

    /// A read script: each poll takes the next text; when the script is spent
    /// the injected sleep throws, which ends `run`.
    private final class Script {
        private var texts: [String?]
        private(set) var reads = 0
        init(_ texts: [String?]) { self.texts = texts }
        func read() -> String? {
            reads += 1
            return texts.isEmpty ? nil : texts.removeFirst()
        }
        var isSpent: Bool { texts.isEmpty }
    }

    private func feed(sleeping script: Script) -> LeoTerminalStripFeed {
        LeoTerminalStripFeed(sleep: { _ in
            if script.isSpent { throw CancellationError() }
        })
    }

    private func published(_ feed: LeoTerminalStripFeed) -> Recorder {
        Recorder(feed.$lines)
    }

    private final class Recorder {
        private(set) var values: [[String]] = []
        private var subscription: AnyCancellable?
        init(_ publisher: Published<[String]>.Publisher) {
            subscription = publisher.sink { [weak self] in self?.values.append($0) }
        }
    }

    @Test func publishesTheRowsOfTheFirstReadImmediately() async {
        let script = Script(["one\ntwo\nstatus"])
        let feed = feed(sleeping: script)
        await feed.run(agent: Self.alpha, read: script.read)
        #expect(feed.lines == ["one", "two"])
    }

    @Test func unchangedRowsDoNotPublishAgain() async {
        let script = Script(["a\nstatus", "a\nstatus", "a\nstatus", "b\nstatus"])
        let feed = feed(sleeping: script)
        let recorder = published(feed)
        await feed.run(agent: Self.alpha, read: script.read)
        #expect(recorder.values == [[], ["a"], ["b"]])
    }

    @Test func blankRowsInsideTheTextAreKeptOutAndTheStatusRowIsDropped() async {
        let script = Script(["one\n\n\ntwo\n\nthree\n\ntmux status"])
        let feed = feed(sleeping: script)
        await feed.run(agent: Self.alpha, read: script.read)
        #expect(feed.lines == ["one", "two", "three"])
    }

    @Test func aTrailingNewlineDoesNotHideTheStatusRowFromTheFilter() async {
        let script = Script(["one\ntwo\ntmux status\n"])
        let feed = feed(sleeping: script)
        await feed.run(agent: Self.alpha, read: script.read)
        #expect(feed.lines == ["one", "two"])
    }

    @Test func noTerminalTextClearsTheRows() async {
        let script = Script(["a\nstatus", nil])
        let feed = feed(sleeping: script)
        let recorder = published(feed)
        await feed.run(agent: Self.alpha, read: script.read)
        #expect(recorder.values == [[], ["a"], []])
    }

    @Test func switchingAgentsClearsThePreviousAgentsRowsBeforeTheFirstRead() async {
        let first = Script(["same\nstatus"])
        let feed = feed(sleeping: first)
        await feed.run(agent: Self.alpha, read: first.read)
        let second = Script(["same\nstatus"])
        let recorder = published(feed)
        await feed.run(agent: Self.beta, read: second.read)
        // The new agent's identical text is published afresh, after a clear.
        #expect(recorder.values == [["same"], [], ["same"]])
    }

    @Test func rowsAreOnlyHandedToTheAgentTheyWereReadFor() async {
        let script = Script(["a\nstatus"])
        let feed = feed(sleeping: script)
        #expect(feed.lines(for: Self.alpha).isEmpty)
        await feed.run(agent: Self.alpha, read: script.read)
        #expect(feed.lines(for: Self.alpha) == ["a"])
        #expect(feed.lines(for: Self.beta).isEmpty)
    }

    @Test func cancellingStopsTheReads() async {
        let script = Script(["a\nstatus", "b\nstatus", "c\nstatus"])
        let feed = LeoTerminalStripFeed(sleep: { _ in try await Task.sleep(for: .seconds(3600)) })
        let task = Task { await feed.run(agent: Self.alpha, read: script.read) }
        let deadline = ContinuousClock.now + .seconds(5)
        while script.reads == 0, ContinuousClock.now < deadline { await Task.yield() }
        task.cancel()
        await task.value
        #expect(script.reads == 1)
        #expect(feed.lines == ["a"])
    }
}
