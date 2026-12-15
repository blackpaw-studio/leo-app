import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The sheet's state follows its parent window: closing the window or ending
/// the sheet must leave Help ▸ What's New… able to show it again.
@MainActor struct LeoWhatsNewSheetPresenterTests {
    private var current: WindowBox
    private let presenter: LeoWhatsNewSheetPresenter

    @MainActor final class WindowBox { var window: NSWindow? }

    init() {
        let box = WindowBox()
        current = box
        presenter = LeoWhatsNewSheetPresenter(parentWindow: { box.window })
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: -6000, y: -6000, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderBack(nil)
        return window
    }

    private func model() -> LeoWhatsNewSheetModel {
        LeoWhatsNewSheetModel(version: LeoAppVersion("0.41.4")!, cards: [], openSystemSettings: {})
    }

    @Test func presentingAttachesTheSheetToTheParent() {
        let parent = makeWindow()
        defer { parent.close() }
        current.window = parent
        presenter.present(model())
        #expect(parent.attachedSheet != nil)
    }

    @Test func closingTheParentWindowLetsTheNextPresentShowAgain() {
        let first = makeWindow()
        current.window = first
        presenter.present(model())
        first.close()

        let second = makeWindow()
        defer { second.close() }
        current.window = second
        presenter.present(model())
        #expect(second.attachedSheet != nil)
    }

    @Test func endingTheSheetLetsTheNextPresentShowAgain() {
        let parent = makeWindow()
        defer { parent.close() }
        current.window = parent
        presenter.present(model())
        presenter.dismiss()
        #expect(parent.attachedSheet == nil)

        presenter.present(model())
        #expect(parent.attachedSheet != nil)
    }

    /// AppKit refuses `terminate:` while a sheet is attached, before the app
    /// delegate is asked: quitting first has to end the sheet.
    @Test func endingForQuitReportsWhetherASheetWasUp() {
        let parent = makeWindow()
        defer { parent.close() }
        current.window = parent
        #expect(!presenter.dismiss(), "nothing to end")

        presenter.present(model())
        #expect(presenter.dismiss())
        #expect(parent.attachedSheet == nil)
        #expect(!presenter.dismiss(), "already ended")
    }

    @Test func presentingWhileTheSheetIsUpDoesNotStackAnother() {
        let parent = makeWindow()
        defer { parent.close() }
        current.window = parent
        presenter.present(model())
        let shown = parent.attachedSheet
        presenter.present(model())
        #expect(parent.attachedSheet === shown)
    }
}
