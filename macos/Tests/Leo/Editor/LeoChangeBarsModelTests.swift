import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A fake `LeoHeadBlobSource`: answers from a table and counts its fetches.
@MainActor
final class LeoFakeHeadSource: LeoHeadBlobSource {
    var blob: LeoHeadBlob
    private(set) var fetches = 0

    init(_ blob: LeoHeadBlob) { self.blob = blob }

    func head(for file: LeoEditorFileID) async -> LeoHeadBlob {
        fetches += 1
        return blob
    }
}

/// A debounce sleeper the test fires by hand: each `sleep` parks until `fire()`,
/// and a cancelled one throws, so a superseded edit never lands.
@MainActor
final class LeoDebounceSleeper {
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, Error>)] = []

    var pending: Int { waiters.count }

    func sleep(_ duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler(
            operation: { () async throws in try await self.park(id) },
            onCancel: { Task { @MainActor in self.cancel(id) } })
    }

    private func park(_ id: UUID) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            if Task.isCancelled {
                continuation.resume(throwing: CancellationError())
            } else {
                waiters.append((id, continuation))
            }
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    func fire() {
        let ready = waiters
        waiters = []
        ready.forEach { $0.continuation.resume() }
    }
}

/// Holds a diff until the test opens it, to land one after a newer edit.
actor LeoDiffGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

@MainActor
struct LeoChangeBarsModelTests {
    private let file = LeoEditorFileID(host: .local, path: "/repo/a.swift")

    @MainActor private final class Rig {
        final class Flag { var value = false }

        let source: LeoFakeHeadSource
        let sleeper = LeoDebounceSleeper()
        private let frozen = Flag()
        var isFrozen: Bool {
            get { frozen.value }
            set { frozen.value = newValue }
        }
        var text: String
        let model: LeoChangeBarsModel
        var received: [[LeoLineChange]] = []

        init(head: LeoHeadBlob, text: String, file: LeoEditorFileID, diff: LeoChangeBarsModel.Diff? = nil) {
            source = LeoFakeHeadSource(head)
            self.text = text
            let sleeper = sleeper
            let frozen = frozen
            model = LeoChangeBarsModel(
                source: source, sleep: { try await sleeper.sleep($0) },
                diff: diff ?? LeoChangeBarsModel.defaultDiff,
                isFrozen: { _ in frozen.value })
        }
    }

    /// Lets the tasks the model started run to their next suspension.
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    @Test func untrackedFileIsAllAdded() async throws {
        let rig = Rig(head: .untracked, text: "a\nb\nc\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file) == [.added(lines: 0..<3)])
    }

    @Test func notARepositoryHasNoBars() async throws {
        let rig = Rig(head: .unavailable, text: "a\nb\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file).isEmpty)
    }

    @Test func trackedFileDiffsAgainstHead() async throws {
        let rig = Rig(head: .text("a\nb\nc\n"), text: "a\nB\nc\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file) == [.modified(lines: 1..<2)])
    }

    @Test func anEditUpdatesOnlyAfterTheDebounce() async throws {
        let rig = Rig(head: .text("a\nb\n"), text: "a\nb\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file).isEmpty)

        rig.text = "a\nb\nc\n"
        rig.model.textChanged(file)
        await settle()
        #expect(rig.model.changes(for: file).isEmpty, "nothing lands before the debounce fires")
        rig.sleeper.fire()
        await settle()
        #expect(rig.model.changes(for: file) == [.added(lines: 2..<3)])
    }

    @Test func aRapidSecondEditSupersedesTheFirst() async throws {
        let rig = Rig(head: .text("a\n"), text: "a\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        rig.text = "a\nx\n"
        rig.model.textChanged(file)
        await settle()
        rig.text = "a\nx\ny\n"
        rig.model.textChanged(file)
        await settle()
        #expect(rig.sleeper.pending == 1, "the older debounce was cancelled")
        rig.sleeper.fire()
        await settle()
        #expect(rig.model.changes(for: file) == [.added(lines: 1..<3)])
    }

    @Test func aStaleDiffIsDropped() async throws {
        let gate = LeoDiffGate()
        let slowFirst: LeoChangeBarsModel.Diff = { old, new in
            // The first edit's diff (one added line) parks until after the second edit's lands.
            if new == "a\nx\n" { await gate.wait() }
            return try LeoLineDiff.changes(from: old, to: new)
        }
        let rig = Rig(head: .text("a\n"), text: "a\n", file: file, diff: slowFirst)
        rig.model.open(file) { [rig] in rig.text }
        await settle()

        rig.text = "a\nx\n"
        rig.model.textChanged(file)
        await settle()
        rig.sleeper.fire()
        await settle()  // the first diff is now parked in the gate
        rig.text = "a\nx\ny\n"
        rig.model.textChanged(file)
        await settle()
        rig.sleeper.fire()
        await settle()
        #expect(rig.model.changes(for: file) == [.added(lines: 1..<3)])

        await gate.open()
        await settle()
        #expect(rig.model.changes(for: file) == [.added(lines: 1..<3)], "the older diff must not overwrite the newer")
    }

    @Test func offlineFreezesTheBars() async throws {
        let rig = Rig(head: .text("a\nb\n"), text: "a\nB\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        let frozen = rig.model.changes(for: file)
        #expect(frozen == [.modified(lines: 1..<2)])

        rig.isFrozen = true
        rig.text = "a\nB\nc\n"
        rig.model.textChanged(file)
        rig.source.blob = .unavailable
        rig.model.refreshHead(file)
        await settle()
        rig.sleeper.fire()
        await settle()
        #expect(rig.model.changes(for: file) == frozen)
    }

    @Test func aFailedHeadFetchKeepsTheLastBars() async throws {
        let rig = Rig(head: .text("a\nb\n"), text: "a\nB\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        rig.source.blob = .failed
        rig.model.refreshHead(file)
        await settle()
        #expect(rig.model.changes(for: file) == [.modified(lines: 1..<2)])
    }

    @Test func refreshingHeadRefetchesAndRediffs() async throws {
        let rig = Rig(head: .text("a\nb\n"), text: "a\nB\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        rig.source.blob = .text("a\nB\n")  // committed since
        rig.model.refreshHead(file)
        await settle()
        #expect(rig.model.changes(for: file).isEmpty)
        #expect(rig.source.fetches == 2)
    }

    @Test func headIsFetchedOnceAcrossEdits() async throws {
        let rig = Rig(head: .text("a\n"), text: "a\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        for _ in 0..<3 {
            rig.text += "x\n"
            rig.model.textChanged(file)
            await settle()
            rig.sleeper.fire()
            await settle()
        }
        #expect(rig.source.fetches == 1)
    }

    @Test func tooLargeADiffDrawsNoBars() async throws {
        let rig = Rig(head: .text("a\n"), text: "b\n", file: file, diff: { _, _ in .tooLarge })
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file).isEmpty)
    }

    @Test func closingForgetsTheFile() async throws {
        let rig = Rig(head: .untracked, text: "a\n", file: file)
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        rig.model.close(file)
        #expect(rig.model.changes(for: file).isEmpty)
    }

    @Test func anUntrackedFileOverTheDiffLimitIsStillAllAdded() async throws {
        let text = (1...3000).map { "line \($0)\n" }.joined()
        let rig = Rig(head: .untracked, text: text, file: file, diff: { _, _ in .tooLarge })
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file) == [.added(lines: 0..<3000)])
    }

    @Test func anUntrackedFileCountsAFinalLineWithoutANewline() async throws {
        let rig = Rig(head: .untracked, text: "a\r\nb\nc", file: file, diff: { _, _ in .tooLarge })
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file) == [.added(lines: 0..<3)])
    }

    @Test func anEmptyUntrackedFileHasNoBars() async throws {
        let rig = Rig(head: .untracked, text: "", file: file, diff: { _, _ in .tooLarge })
        rig.model.open(file) { [rig] in rig.text }
        await settle()
        #expect(rig.model.changes(for: file).isEmpty)
    }
}
