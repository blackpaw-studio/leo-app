import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The agent's text kept beside a conflict (`theirsText`) is always the text
/// of the version the conflict shows, or nil -- never an older version's.
/// An earlier conflict resolved by Keep Mine, Take Agent's or Save Merge
/// leaves its agent's text in the document; a hunk revert (Changes view)
/// refused because the agent wrote again must not leave that older text
/// attached to the new conflict, or Take Agent's and Save Merge would
/// silently overwrite the agent's newer write. Every external change alters
/// the file's size, since SFTP v3 mtimes are whole seconds.
@MainActor
@Suite(.hostOnly)
struct LeoEditorDocumentStaleTheirsTests {
    /// How the earlier conflict was resolved.
    enum Resolution: CaseIterable, Sendable {
        case keepMine, takeTheirs, saveMerge
    }

    private static let firstAgentText = "one\nagent v1\n"
    private static let newerAgentText = "one\nagent v2, written during the revert\n"

    /// Opens a file, resolves a conflict with the agent's first write by
    /// `resolution` (the buffer is then clean and in sync, with that
    /// agent's text still kept), and has the agent write again.
    private func documentAfterResolvedConflict(
        _ resolution: Resolution,
        sandbox: LeoFileSandbox,
        access: any LeoFileAccess
    ) async throws -> LeoEditorDocument {
        let path = try sandbox.file("a.txt", "one\n")
        let document = try await LeoEditorDocument.open(LeoEditorFileID(host: .local, path: path), access: access, policy: .default)
        document.buffer.replaceUndoably(with: "mine\none\n", actionName: "Typing")
        try sandbox.file("a.txt", Self.firstAgentText)
        #expect(await document.checkDisk() == .conflict)
        switch resolution {
        case .keepMine: #expect(await document.keepMine() == .saved)
        case .takeTheirs: #expect(await document.takeTheirs())
        case .saveMerge: #expect(await document.saveMerge("mine\none\nagent v1\n") == .saved)
        }
        #expect(!document.isDirty)
        #expect(document.diskState == .inSync)
        #expect(document.theirsText == Self.firstAgentText, "the resolved conflict's agent text is still kept")
        try sandbox.file("a.txt", Self.newerAgentText)
        return document
    }

    /// The scenario: the revert's write is refused by the agent's newer
    /// write. The conflict then keeps that newer text, and Take Agent's
    /// takes it, based on its version, matching the disk.
    @Test(arguments: Resolution.allCases)
    func refusedRevertKeepsTheNewerAgentText(_ resolution: Resolution) async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let document = try await documentAfterResolvedConflict(resolution, sandbox: sandbox, access: access)

            #expect(await document.replaceSaved(with: "reverted\n", expecting: document.text) == .conflict)

            #expect(document.diskState == .changed)
            #expect(document.theirsText == nil || document.theirsText == Self.newerAgentText)
            #expect(await document.checkDisk() == .conflict, "the watcher's next check finds the same version")
            #expect(await document.takeTheirs())
            #expect(document.text == Self.newerAgentText)
            #expect(!document.isDirty)
            #expect(document.baseVersion == (try await access.stat(sandbox.path("a.txt"))).version)
            #expect(try sandbox.contents("a.txt") == Self.newerAgentText)
        }
    }

    /// Compare… then Save Merge in that state: the merge is built from the
    /// agent's text the conflict offers, and the agent's newer write must
    /// survive whatever is saved.
    @Test(arguments: Resolution.allCases)
    func saveMergeAfterRefusedRevertNeverDropsTheNewerAgentWrite(_ resolution: Resolution) async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let document = try await documentAfterResolvedConflict(resolution, sandbox: sandbox, access: access)
            #expect(await document.replaceSaved(with: "reverted\n", expecting: document.text) == .conflict)
            #expect(await document.checkDisk() == .conflict)
            // Compare… is offered only with the agent's text in hand.
            let theirs = try #require(document.theirsText)
            let mine = document.text
            let merge = try LeoThreeWayMerge.merge(base: document.baseText ?? "", mine: mine, theirs: theirs)

            _ = await document.saveMerge(merge.text(choosing: [:]), mergedWith: theirs, mine: mine)

            #expect(try sandbox.contents("a.txt").contains("agent v2, written during the revert"))
        }
    }
}
