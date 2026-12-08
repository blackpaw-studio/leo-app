import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Quick Open against a real row pane: ⌥↩ goes through the editor groups the app already has
/// (orchestrator decision 1, acceptance 1), and a listed file that is gone reports it.
@MainActor
struct LeoQuickOpenPaneTests {
    private func makeController(
        pane: LeoRowPane, root: String, paths: [String]
    ) -> LeoQuickOpenController {
        let cache = LeoQuickOpenFileCache(load: {
            LeoLoadedFileList(list: LeoFileList(paths: paths, isTruncated: false), origin: .git)
        })
        let environment = LeoQuickOpenEnvironment.make(
            pane: pane, scope: LeoQuickOpenScope(host: .local, path: root), machineName: "This Mac",
            isHostOffline: { false }, reveal: { _ in })
        return LeoQuickOpenController(environment: environment, cache: cache)
    }

    private func names(_ tabs: LeoEditorTabs?) -> [String] { tabs?.tabs.compactMap { $0.document?.displayName } ?? [] }

    @Test
    func optionReturnOpensInNeighbourGroup() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let a = try sandbox.file("a.txt", "a")
            _ = try sandbox.file("b.txt", "b")
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            try await pane.tabs.open(LeoEditorFileID(host: .local, path: a))
            let controller = makeController(pane: pane, root: sandbox.root, paths: ["a.txt", "b.txt"])
            await controller.present()
            controller.setQuery("b.txt:1")
            await controller.settled()

            await controller.accept(.side)

            #expect(pane.groups.count == 2)
            #expect(names(pane.tabs) == ["a.txt"])
            #expect(names(pane.secondary) == ["b.txt"])
            await pane.release()
        }
    }

    @Test
    func returnOpensInTheFocusedGroup() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            _ = try sandbox.file("a.txt", "a")
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let controller = makeController(pane: pane, root: sandbox.root, paths: ["a.txt"])
            await controller.present()
            controller.setQuery("a.txt")
            await controller.settled()

            await controller.accept(.editor)

            #expect(names(pane.tabs) == ["a.txt"])
            #expect(pane.secondary == nil)
            await pane.release()
        }
    }

    @Test
    func aFileDeletedUnderTheListReportsItAndLeavesTheList() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            _ = try sandbox.file("a.txt", "a")
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let controller = makeController(pane: pane, root: sandbox.root, paths: ["a.txt", "gone.txt"])
            await controller.present()
            controller.setQuery("gone")
            await controller.settled()

            await controller.accept(.editor)
            await controller.settled()

            #expect(controller.notice == "This file no longer exists")
            #expect(pane.tabs.tabs.isEmpty)
            await controller.present()
            #expect(!controller.rows.contains { $0.path == "gone.txt" } || controller.rows.isEmpty)
            await pane.release()
        }
    }
}
