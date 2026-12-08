import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Search then Replace All in a real folder, through the local command runner (rg, or git grep
/// where the host has none) and local file access (spec, Testing: "replace skips a file modified
/// between plan and write").
@MainActor
struct LeoReplaceIntegrationTests {
    @Test
    func searchThenReplaceSkipsFileModifiedBetween() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let root = LeoExecTestSupport.realPath(directory)
        let names = ["a.swift", "b.swift", "src/c.swift"]
        try FileManager.default.createDirectory(atPath: root + "/src", withIntermediateDirectories: true)
        for name in names {
            try "let value = OldName\nOldName()\n".write(toFile: root + "/" + name, atomically: true, encoding: .utf8)
        }
        for args in [["init", "-q"], ["add", "."], ["-c", "user.email=t@example.com", "-c", "user.name=T", "commit", "-q", "-m", "base"]] {
            let result = try await LeoLocalCommandRunner().run(LeoExecTestSupport.command(["git"] + args, directory: root))
            #expect(result.status == 0, "git \(args) failed: \(result.stderr)")
        }
        let workspace = LeoGitWorkspace(runner: LeoLocalCommandRunner(), directory: root, versionCache: LeoGitVersionCache(), sleep: { _ in })
        let model = LeoProjectSearchModel(workspace: workspace, hostID: "local", machineName: "This Mac", sleep: { _ in })
        let replace = LeoReplaceAllCoordinator(
            search: model, host: .local, root: root, store: { nil }, makeAccess: { _ in LeoFileAccessor.local() })

        model.input.pattern = "OldName"
        model.input.replacement = "NewName"
        model.submit()
        await model.settled()
        #expect(model.problem == nil)
        #expect(Set(model.files.map(\.path)) == Set(names))

        guard case .confirm(let confirmation) = await replace.replaceAll() else {
            Issue.record("Replace All didn't ask to confirm")
            return
        }
        #expect(confirmation.replacements == 6)
        #expect(confirmation.files == 3)
        // The fixture's pause: an agent rewrites b between planning and writing.
        try "agent: OldName stays\n".write(toFile: root + "/b.swift", atomically: true, encoding: .utf8)
        guard case .done(let report)? = await replace.confirm() else {
            Issue.record("Replace All didn't run")
            return
        }

        #expect(report.replacements == 4)
        #expect(report.skipped == [LeoReplaceSkip(path: "b.swift", reason: .changed)])
        #expect(try String(contentsOfFile: root + "/a.swift", encoding: .utf8) == "let value = NewName\nNewName()\n")
        #expect(try String(contentsOfFile: root + "/src/c.swift", encoding: .utf8) == "let value = NewName\nNewName()\n")
        #expect(try String(contentsOfFile: root + "/b.swift", encoding: .utf8) == "agent: OldName stays\n")

        let undo = try #require(await replace.undoReplaceAll())
        #expect(undo.restored == 2)
        #expect(try String(contentsOfFile: root + "/a.swift", encoding: .utf8) == "let value = OldName\nOldName()\n")
    }
}
