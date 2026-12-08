import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// ⌘↩ in Quick Open: Files expands to the file and selects it.
@MainActor
struct LeoWorkspaceBrowserRevealTests {
    @Test
    func revealExpandsAndSelects() async throws {
        try await withLeoFileSandbox(.local) { files, access in
            try files.directory("src/deep/deeper")
            try files.file("src/deep/deeper/target.swift", "")
            try files.file("src/other.swift", "")
            let model = LeoWorkspaceBrowserModel(makeAccess: { _ in access }, openFile: { _ in .opened })
            let browser = LeoWorkspaceBrowserViewController(model: model)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            window.contentViewController = browser
            await model.open(LeoEditorAgentContext(host: .local, name: "scratch", workspace: files.root))
            browser.sync()

            let revealed = await browser.reveal(path: files.path("src/deep/deeper/target.swift"))

            #expect(revealed)
            #expect(model.isExpanded(files.path("src")))
            #expect(model.isExpanded(files.path("src/deep")))
            #expect(model.isExpanded(files.path("src/deep/deeper")))
            #expect(browser.title(ofRow: browser.outlineView.selectedRow) == "target.swift")
            window.close()
            await model.close()
        }
    }

    @Test
    func aPathOutsideTheRootIsNotRevealed() async throws {
        try await withLeoFileSandbox(.local) { files, access in
            try files.file("a.swift", "")
            let model = LeoWorkspaceBrowserModel(makeAccess: { _ in access }, openFile: { _ in .opened })
            await model.open(LeoEditorAgentContext(host: .local, name: "scratch", workspace: files.root))

            #expect(await model.reveal("/elsewhere/a.swift") == false)
            #expect(await model.reveal("\(files.root)-sibling/a.swift") == false)
            await model.close()
        }
    }
}
