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
}
