import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Spec acceptance 2 through the path a user takes: Go to Symbol up over a real editor, the
/// arrows scrolled it, and Esc or a click elsewhere takes the panel away. The scroll must come
/// back exactly, and ↩ right after an arrow must leave nothing previewing.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoSymbolDismissalTests {
    private struct Rig {
        let window: NSWindow
        let host: NSView
        let pane: LeoRowPane
        let editor: LeoEditorPaneViewController
        let presenter: LeoQuickOpenPresenter
        var textView: LeoEditorTextView { editor.textView }
    }

    /// One-line Python functions every ten lines: fn0 on line 1, fn1 on line 11, ...
    private static let python = (0..<40).map { index in
        "def fn\(index)():\n" + (1..<10).map { "    value_\(index)_\($0) = \($0)\n" }.joined()
    }.joined()

    private func withRig(_ body: (Rig) async throws -> Void) async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            try await pane.tabs.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.py", Self.python)))
            let model = try #require(pane.tabs.selected)
            let editor = LeoEditorPaneViewController(model: model)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            let content = NSView(frame: window.contentRect(forFrameRect: window.frame))
            window.contentView = content
            let host = NSView(frame: NSRect(x: 200, y: 0, width: 600, height: 400))
            // Pinned, as the editor column pins it: left to its own constraints the view grows to
            // its text, everything is "visible" and a preview has nothing to scroll.
            editor.view.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(editor.view)
            content.addSubview(host)
            NSLayoutConstraint.activate([
                editor.view.topAnchor.constraint(equalTo: host.topAnchor), editor.view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
                editor.view.leadingAnchor.constraint(equalTo: host.leadingAnchor), editor.view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            ])
            window.layoutIfNeeded()
            let cache = LeoQuickOpenFileCache(load: {
                LeoLoadedFileList(list: LeoFileList(paths: ["a.py"], isTruncated: false), origin: .git)
            })
            let presenter = LeoQuickOpenPresenter(
                makeController: {
                    LeoQuickOpenController(
                        environment: LeoQuickOpenEnvironment.make(
                            pane: pane, scope: LeoQuickOpenScope(host: .local, path: sandbox.root), machineName: "This Mac",
                            isHostOffline: { false }, reveal: { _ in }),
                        cache: cache)
                },
                hostView: { host })
            let rig = Rig(window: window, host: host, pane: pane, editor: editor, presenter: presenter)
            defer { window.contentView = nil }
            await leoWaitUntil { rig.textView.string.utf16.count > 0 }
            // The first compile of a grammar takes a second or so: wait on it, not on a count of turns.
            await model.document?.buffer.highlighting.settled()
            window.layoutIfNeeded()
            do { try await body(rig) } catch {
                await pane.release()
                throw error
            }
            await pane.release()
        }
    }

    /// Opens Go to Symbol and arrows down until the editor has scrolled away from `start`.
    private func previewFarAway(_ rig: Rig, from start: LeoEditorTextView.ScrollPosition) async throws -> LeoQuickOpenController {
        await rig.presenter.show(query: "@")
        let controller = try #require(rig.presenter.controller)
        await controller.settled()
        for _ in 0..<30 { controller.moveSelection(by: 1) }
        await leoWaitUntil { rig.textView.scrollPosition != start && !rig.textView.previewBand.bandLines.isEmpty }
        #expect(rig.textView.scrollPosition != start, "the preview scrolled the editor")
        return controller
    }

    private func click(at point: NSPoint, in window: NSWindow) -> NSEvent {
        NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    @Test func escapeRestoresTheScrollAndTakesTheBandAway() async throws {
        try await withRig { rig in
            let start = rig.textView.scrollPosition
            let caret = rig.textView.selectedRange()
            let controller = try await previewFarAway(rig, from: start)

            // What the field's Esc runs: the presenter dismisses the panel and its controller ends the preview.
            controller.onCancel()
            await leoWaitUntil { rig.textView.previewBand.bandLines.isEmpty }

            #expect(!rig.presenter.isPresented)
            #expect(rig.textView.scrollPosition == start)
            #expect(rig.textView.selectedRange() == caret)
        }
    }

    @Test func aClickElsewhereRestoresTheScrollToo() async throws {
        try await withRig { rig in
            let start = rig.textView.scrollPosition
            _ = try await previewFarAway(rig, from: start)

            _ = rig.presenter.handleMouseDown(click(at: NSPoint(x: 100, y: 200), in: rig.window))
            await leoWaitUntil { rig.textView.previewBand.bandLines.isEmpty }

            #expect(!rig.presenter.isPresented)
            #expect(rig.textView.scrollPosition == start)
        }
    }

    @Test func returnRightAfterAnArrowLeavesNothingPreviewingAndTheCaretOnTheSymbol() async throws {
        try await withRig { rig in
            await rig.presenter.show(query: "@")
            let controller = try #require(rig.presenter.controller)
            await controller.settled()

            controller.moveSelection(by: 5)
            await controller.accept(.editor)
            // Previews and their end reach the view on the main queue: let all of them land.
            for _ in 0..<3 { await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } } }

            #expect(rig.textView.previewBand.bandLines.isEmpty, "↩ ends the preview it follows")
            let text = rig.textView.string as NSString
            let wanted = text.lineRange(for: NSRange(location: text.range(of: "def fn5").location, length: 0))
            #expect(text.lineRange(for: rig.textView.selectedRange()) == wanted)
            #expect(!rig.presenter.isPresented)
        }
    }
}
