import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Replace All's planning phase: it can be cancelled, shows its progress, and reads a few files
/// at a time without changing what it counts.
@MainActor
struct LeoReplaceAllPlanningTests {
    private typealias Support = LeoReplaceAllTests

    private static func files(_ count: Int, in sandbox: LeoFileSandbox) throws -> [LeoRgFile] {
        try (0..<count).map { index in
            let name = "f\(index).swift"
            try sandbox.file(name, String(repeating: "\(Support.old) ", count: index + 1) + "\n")
            return Support.reported(name, [(1, Support.old)])
        }
    }

    @Test
    func cancelMidPlanWritesNothingAndSettlesIdle() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reported = try Self.files(3, in: sandbox)
            let reads = LeoReplaceReadGate()
            let rig = await Support.rig(root: sandbox.root, reported: reported, access: {
                LeoReplaceHeldAccess(base: LeoFileAccessor.local(), reads: reads)
            })

            let start = Task { await rig.replace.replaceAll() }
            await reads.arrivals(1)
            #expect(rig.replace.isBusy)
            rig.replace.cancel()
            reads.releaseAll()

            guard case .refused = await start.value else {
                Issue.record("a cancelled plan must not ask to confirm")
                return
            }
            #expect(!rig.replace.isBusy)
            #expect(rig.replace.confirmation == nil)
            #expect(await rig.replace.confirm() == nil)
            #expect(rig.replace.notice?.lines.contains { $0.hasPrefix("Replaced") } != true)
            #expect(rig.replace.notice?.isPlanning != true)
            for (index, file) in reported.enumerated() {
                #expect(try sandbox.contents(file.path) == String(repeating: "\(Support.old) ", count: index + 1) + "\n")
            }
            await rig.pane.release()
        }
    }

    @Test
    func progressCountsAdvance() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let rig = await Support.rig(root: sandbox.root, reported: try Self.files(3, in: sandbox))
            var seen: [String] = []
            let subscription = rig.replace.$notice.sink { notice in
                if let notice, notice.isPlanning { seen += notice.lines }
            }

            _ = try Support.confirmation(await rig.replace.replaceAll())

            #expect(seen == (0...3).map { "Planning \($0) of 3 files…" })
            #expect(rig.replace.notice?.isPlanning != true)
            subscription.cancel()
            await rig.pane.release()
        }
    }

    /// Four reads wait for each other before any returns: planning one file at a time never
    /// gets past the first (the time limit fails it).
    @Test(.timeLimit(.minutes(1)))
    func parallelPlanningKeepsThePlannerCounts() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reported = try Self.files(6, in: sandbox)
            let reads = LeoReplaceReadGate(barrier: 4)
            let rig = await Support.rig(root: sandbox.root, reported: reported, access: {
                LeoReplaceHeldAccess(base: LeoFileAccessor.local(), reads: reads)
            })

            let confirmation = try Support.confirmation(await rig.replace.replaceAll())

            #expect(confirmation.replacements == 1 + 2 + 3 + 4 + 5 + 6)
            #expect(confirmation.files == 6)
            #expect(reads.maxInFlight == 4)
            let report = try Support.report(await rig.replace.confirm())
            #expect(report.replacements == 21)
            #expect(try sandbox.contents("f5.swift") == String(repeating: "\(Support.new) ", count: 6) + "\n")
            await rig.pane.release()
        }
    }

    // MARK: The notice

    @Test
    func failuresGroupByMessageWithCappedPaths() {
        let lost = (1...8).map { LeoReplaceSkip(path: "f\($0).swift", reason: .failed("The connection was lost")) }
        let denied = LeoReplaceSkip(path: "z.swift", reason: .failed("Permission denied"))
        let report = LeoReplaceAllReport(replacements: 1, files: 1, skipped: lost + [denied], canUndo: true)

        #expect(report.skippedLines == [
            "8 files were not modified (The connection was lost): f1.swift, f2.swift, f3.swift, f4.swift, f5.swift and 3 more",
            "1 file was not modified (Permission denied): z.swift",
        ])
    }
}

/// Reads wait until `barrier` of them have arrived, or until `releaseAll()`. Tests await
/// arrivals instead of sleeping.
final class LeoReplaceReadGate: @unchecked Sendable {
    private let lock = NSLock()
    private let barrier: Int?
    private var arrived = 0
    private var inFlight = 0
    private(set) var maxInFlight = 0
    private var isReleased = false
    private var held: [CheckedContinuation<Void, Never>] = []
    private var arrivalWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    /// nil: every read waits for `releaseAll()`.
    init(barrier: Int? = nil) { self.barrier = barrier }

    func enter() async {
        await withCheckedContinuation { continuation in
            let (resumed, woken) = lock.withLock { () -> ([CheckedContinuation<Void, Never>], [CheckedContinuation<Void, Never>]) in
                arrived += 1
                inFlight += 1
                maxInFlight = max(maxInFlight, inFlight)
                let woken = arrivalWaiters.filter { $0.count <= arrived }.map(\.continuation)
                arrivalWaiters.removeAll { $0.count <= arrived }
                if let barrier, arrived >= barrier { isReleased = true }
                guard isReleased else {
                    held.append(continuation)
                    return ([], woken)
                }
                defer { held = [] }
                return (held + [continuation], woken)
            }
            woken.forEach { $0.resume() }
            resumed.forEach { $0.resume() }
        }
    }

    func leave() { lock.withLock { inFlight -= 1 } }

    /// Returns once `count` reads have arrived.
    func arrivals(_ count: Int) async {
        await withCheckedContinuation { continuation in
            let isDone = lock.withLock { () -> Bool in
                if arrived >= count { return true }
                arrivalWaiters.append((count, continuation))
                return false
            }
            if isDone { continuation.resume() }
        }
    }

    func releaseAll() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            isReleased = true
            defer { held = [] }
            return held
        }
        all.forEach { $0.resume() }
    }
}

/// Local file access whose `read`s go through `reads`.
struct LeoReplaceHeldAccess: LeoFileAccess {
    let base: any LeoFileAccess
    let reads: LeoReplaceReadGate

    func list(_ path: String) async throws -> [LeoFileEntry] { try await base.list(path) }
    func stat(_ path: String) async throws -> LeoFileStat { try await base.stat(path) }
    func homeDirectory() async throws -> String { try await base.homeDirectory() }
    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents {
        await reads.enter()
        defer { reads.leave() }
        return try await base.read(path, maxBytes: maxBytes)
    }
    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        try await base.write(data, to: path, expecting: expected)
    }
    func remove(_ path: String) async throws { try await base.remove(path) }
    func close() async { await base.close() }
}
