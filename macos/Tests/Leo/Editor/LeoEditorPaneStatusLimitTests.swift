import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A file past the rescan limit shows no leftovers from the file before it.
@MainActor
struct LeoEditorPaneStatusLimitTests {
    private func eventually(_ timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test func aFileOverTheRescanLimitDoesNotShowThePreviousFilesDetails() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
            let pane = LeoEditorPaneViewController(model: model)
            _ = pane.view
            let crlf = LeoEditorFileID(host: .local, path: try sandbox.file("crlf.txt", "a\r\nb\r\n"))
            let huge = LeoEditorFileID(
                host: .local,
                path: try sandbox.file("huge.txt", String(repeating: "x\n", count: LeoEditorPaneViewController.statusRescanLimit)))

            try await model.open(crlf)
            #expect(await eventually { pane.statusDetails.lineEndings == .crlf })
            try await model.open(huge)
            #expect(await eventually { pane.shownDocumentID == huge })
            #expect(await eventually { pane.statusDetails == LeoPaneStatusDetails() })
        }
    }
}
