import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Files past the editable limit get no change bars (engine spec, "Size limits").
@MainActor
struct LeoEditorPaneChangeBarsLimitTests {
    private func eventually(_ timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    @Test func aFileOverTheEditableLimitGetsNoChangeBars() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let store = LeoEditorDocumentStore()
            let bars = LeoChangeBarsModel(source: LeoFakeHeadSource(.untracked))
            store.changeBars = bars
            let policy = LeoEditorContentPolicy(editableLimit: 20, readLimit: 1000)
            let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() }, policy: policy, store: store)
            let pane = LeoEditorPaneViewController(model: model)
            _ = pane.view
            let small = LeoEditorFileID(host: .local, path: try sandbox.file("small.txt", "a\n"))
            let big = LeoEditorFileID(host: .local, path: try sandbox.file("big.txt", String(repeating: "line\n", count: 20)))

            try await model.open(small)
            #expect(await eventually { pane.shownDocumentID == small && bars.isTracking(small) }, "within the limit it is tracked")
            try await model.open(big)
            #expect(await eventually { pane.shownDocumentID == big })
            #expect(!bars.isTracking(big))
        }
    }
}
