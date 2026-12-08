import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Replace All and Replace in This File write only what is on screen, only to the search's
/// results, and only within a memory budget.
@MainActor
struct LeoReplaceAllGuardTests {
    private typealias Support = LeoReplaceAllTests
    private static let original = "\(Support.old)\n"

    /// A rig whose reads wait for `reads`, over `a.swift` holding one match.
    private static func heldRig(_ sandbox: LeoFileSandbox, reads: LeoReplaceReadGate) async throws -> Support.Rig {
        try sandbox.file("a.swift", original)
        return await Support.rig(root: sandbox.root, reported: [Support.reported("a.swift", [(1, Support.old)])], access: {
            LeoReplaceHeldAccess(base: LeoFileAccessor.local(), reads: reads)
        })
    }

    // MARK: The search changed

    @Test
    func aReplacementChangedMidPlanWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reads = LeoReplaceReadGate()
            let rig = try await Self.heldRig(sandbox, reads: reads)

            let start = Task { await rig.replace.replaceAll() }
            await reads.arrivals(1)
            rig.model.input.replacement = "Other"
            reads.releaseAll()

            #expect(await start.value == .refused(LeoReplaceAllCoordinator.searchChangedMessage))
            #expect(rig.replace.confirmation == nil)
            #expect(await rig.replace.confirm() == nil)
            #expect(try sandbox.contents("a.swift") == Self.original)
            await rig.pane.release()
        }
    }

    @Test
    func aQueryChangedMidPlanWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reads = LeoReplaceReadGate()
            let rig = try await Self.heldRig(sandbox, reads: reads)

            let start = Task { await rig.replace.replaceAll() }
            await reads.arrivals(1)
            rig.model.input.pattern = "Old"
            reads.releaseAll()

            #expect(await start.value == .refused(LeoReplaceAllCoordinator.searchChangedMessage))
            #expect(rig.replace.confirmation == nil)
            #expect(await rig.replace.confirm() == nil)
            #expect(try sandbox.contents("a.swift") == Self.original)
            rig.model.cancel()
            await rig.pane.release()
        }
    }

    @Test
    func aReplacementChangedBeforeConfirmingWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", Self.original)
            let rig = await Support.rig(root: sandbox.root, reported: [Support.reported("a.swift", [(1, Support.old)])])
            let confirmation = try Support.confirmation(await rig.replace.replaceAll())
            #expect(confirmation.detail.contains("“\(Support.new)”"), "the sheet says what each match becomes")

            rig.model.input.replacement = "Other"

            #expect(await rig.replace.confirm() == .refused(LeoReplaceAllCoordinator.searchChangedMessage))
            #expect(try sandbox.contents("a.swift") == Self.original)
            await rig.pane.release()
        }
    }

    // MARK: Memory budget

    @Test
    func planningPastItsTextBudgetRefusesAndWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            for name in ["a.swift", "b.swift"] { try sandbox.file(name, Self.original) }
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let reported = ["a.swift", "b.swift"].map { Support.reported($0, [(1, Support.old)]) }
            let model = await LeoSearchTestSupport.searched(reported, pattern: Support.old, replacement: Support.new, root: sandbox.root)
            // One file's original and rewritten text fit; two don't.
            let replace = LeoReplaceAllCoordinator(
                search: model, host: .local, root: sandbox.root, store: { [weak pane] in pane?.tabs.store },
                makeAccess: { _ in LeoFileAccessor.local() }, planTextBudget: 2 * Self.original.utf8.count + 1)

            #expect(await replace.replaceAll() == .refused(LeoReplaceAllCoordinator.tooMuchTextMessage))
            #expect(replace.confirmation == nil)
            #expect(await replace.confirm() == nil)
            for name in ["a.swift", "b.swift"] { #expect(try sandbox.contents(name) == Self.original) }
            await pane.release()
        }
    }

    // MARK: Replace in This File

    @Test
    func replaceInFileRefusesAFileNotAmongTheResults() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", Self.original)
            try sandbox.file("b.swift", Self.original)
            let rig = await Support.rig(root: sandbox.root, reported: [Support.reported("a.swift", [(1, Support.old)])])
            let other = try await rig.document("b.swift")
            let tab = try #require(rig.pane.tabs.tab(for: other.fileID))

            #expect(await rig.replace.replaceInFile(tab) == .refused(LeoReplaceAllCoordinator.notAResultMessage))
            #expect(other.text == Self.original)
            await rig.pane.release()
        }
    }

    @Test
    func replaceInFileRefusesAResultReachedThroughASymlink() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("real.swift", Self.original)
            try FileManager.default.createSymbolicLink(atPath: sandbox.path("link.swift"), withDestinationPath: sandbox.path("real.swift"))
            let rig = await Support.rig(root: sandbox.root, reported: [Support.reported("link.swift", [(1, Support.old)])])
            let linked = try await rig.document("link.swift")
            let tab = try #require(rig.pane.tabs.tab(for: linked.fileID))

            #expect(await rig.replace.replaceInFile(tab) == .refused(LeoReplaceAllCoordinator.outsideWorkspaceMessage))
            #expect(linked.text == Self.original)
            await rig.pane.release()
        }
    }
}
