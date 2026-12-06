import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The index in Uncommitted: a file it doesn't have is "absent" (nothing
/// staged), and one that can't be read leaves the stage state unknown
/// (Revert disabled) rather than failing the diff.
@MainActor
struct LeoDiffIndexLoadTests {
    @Test func untrackedFileLoadsWithRevert() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        try repo.write("let fresh = 1\n", to: "b.swift")
        let rig = await repo.show("b.swift", scope: .uncommitted)
        defer { Task { await rig.close() } }
        await rig.controller.settle()
        #expect(rig.controller.messageText == nil)
        #expect(rig.controller.content?.indexText == "", "not in the index: absent, nothing staged")
        #expect(rig.controller.revertAvailability(at: 0) == .enabled)
    }

    @Test func unreadableIndexLoadsWithRevertDisabled() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        let rig = await repo.show(scope: .uncommitted) { LeoUnreadableIndexTexts(base: $0) }
        defer { Task { await rig.close() } }
        await rig.controller.settle()
        #expect(rig.controller.messageText == nil, "the diff still loads")
        #expect(rig.controller.hunks.count == 1)
        #expect(rig.controller.revertAvailability(at: 0) == .disabled(LeoDiffEditRule.stageUnknownReason))
    }
}

/// The row's real git, except that the index can't be read.
struct LeoUnreadableIndexTexts: LeoDiffTextSource {
    struct Unreadable: Error {}
    let base: LeoGitChangesSource

    private static func data(_ blob: LeoFileBlob) throws -> Data? {
        switch blob {
        case .absent: nil
        case .text(let text): Data(text.utf8)
        case .undecodable: throw Unreadable()
        }
    }

    func versions(of file: LeoFileDiff, in set: LeoChangeSet) async -> LeoFileVersions {
        let real = await base.versions(of: file, in: set)
        return LeoFileVersions(
            mergeBase: { try Self.data(await real.mergeBase()) }, head: { try Self.data(await real.head()) },
            index: { throw Unreadable() })
    }

    func index(of file: LeoFileDiff) async throws -> LeoFileBlob { throw Unreadable() }

    func newestCommit(path: String, lines: ClosedRange<Int>) async throws -> String? {
        try await base.newestCommit(path: path, lines: lines)
    }
}
