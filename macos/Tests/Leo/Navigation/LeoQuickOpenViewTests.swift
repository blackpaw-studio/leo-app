import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The panel follows its model: the arrows move the highlighted row, and nothing the view does
/// while it redraws moves the selection back.
@MainActor
struct LeoQuickOpenViewTests {
    private func makeView() async -> (LeoQuickOpenView, LeoQuickOpenController) {
        let paths = ["a.swift", "b.swift", "c.swift"]
        let cache = LeoQuickOpenFileCache(load: {
            LeoLoadedFileList(list: LeoFileList(paths: paths, isTruncated: false), origin: .git)
        })
        let environment = LeoQuickOpenEnvironment(
            host: .local, root: "/w", workspaceName: "w", machineName: "This Mac",
            recents: { [] }, openFiles: { [] }, currentFile: { nil }, badges: { [:] }, isHostOffline: { false },
            open: { _, _, _ in }, reveal: { _ in })
        let controller = LeoQuickOpenController(environment: environment, cache: cache)
        await controller.present()
        return (LeoQuickOpenView(controller: controller), controller)
    }

    /// The view redraws on the next main-queue turn.
    private func redraw() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    @Test
    func theArrowsMoveTheHighlightedRow() async {
        let (view, controller) = await makeView()
        await redraw()
        #expect(view.highlightedRow == 0)

        controller.moveSelection(by: 1)
        await redraw()
        #expect(view.highlightedRow == 1)

        controller.moveSelection(by: 1)
        await redraw()
        #expect(view.highlightedRow == 2)

        controller.moveSelection(by: -1)
        await redraw()
        #expect(view.highlightedRow == 1)
        #expect(controller.selectedIndex == 1)
    }
}
