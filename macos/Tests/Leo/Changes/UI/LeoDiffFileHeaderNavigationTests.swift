import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The diff header's file controls: the path picker button, previous and next file, the file list toggle.
@MainActor
struct LeoDiffFileHeaderNavigationTests {
    private func header(_ state: LeoDiffFileNavigationState) -> LeoDiffFileHeaderView {
        let header = LeoDiffFileHeaderView()
        header.show(path: "macos/Sources/Thing.swift", additions: 3, deletions: 1)
        header.setFileNavigation(state)
        return header
    }

    private func state(previous: Bool, next: Bool, files: Bool = true, listShown: Bool = false) -> LeoDiffFileNavigationState {
        LeoDiffFileNavigationState(hasPrevious: previous, hasNext: next, hasFiles: files, isFileListShown: listShown, isAvailable: true)
    }

    @Test func middleFileEnablesBothFileButtons() {
        let header = header(state(previous: true, next: true))
        #expect(header.previousFileButton.isEnabled)
        #expect(header.nextFileButton.isEnabled)
        #expect(header.pathButton.isEnabled)
    }

    @Test func firstFileDisablesPreviousOnly() {
        let header = header(state(previous: false, next: true))
        #expect(!header.previousFileButton.isEnabled)
        #expect(header.nextFileButton.isEnabled)
    }

    @Test func lastFileDisablesNextOnly() {
        let header = header(state(previous: true, next: false))
        #expect(header.previousFileButton.isEnabled)
        #expect(!header.nextFileButton.isEnabled)
    }

    @Test func oneFileDisablesBothButShowsThePicker() {
        let header = header(state(previous: false, next: false))
        #expect(!header.previousFileButton.isEnabled)
        #expect(!header.nextFileButton.isEnabled)
        #expect(header.pathButton.isEnabled)
        #expect(header.fileListButton.isEnabled)
    }

    @Test func zeroFilesDisablesEveryFileControl() {
        let header = header(state(previous: false, next: false, files: false))
        for button in [header.previousFileButton, header.nextFileButton, header.pathButton, header.fileListButton] {
            #expect(!button.isEnabled)
        }
    }

    @Test func unavailableHidesTheFileControls() {
        let header = header(LeoDiffFileNavigationState())
        for button in [header.previousFileButton, header.nextFileButton, header.fileListButton] {
            #expect(button.isHidden)
        }
        var asked = false
        header.onPickFile = { _ in asked = true }
        header.pathButton.performClick(nil)
        #expect(!asked, "outside Changes the path is just a label")
    }

    @Test func theFileListButtonReadsOnWhileTheColumnShowsChanges() {
        let on = header(state(previous: false, next: false, listShown: true)).fileListButton
        let off = header(state(previous: false, next: false, listShown: false)).fileListButton
        #expect(on.state == .on)
        #expect(off.state == .off)
        // Lit like the toolbar toggles: an accent-tinted symbol, not just a slightly darker bezel.
        #expect(on.contentTintColor == .controlAccentColor)
        #expect(off.contentTintColor == nil)
        #expect(on.layer?.backgroundColor != nil, "an accent tint behind the bezel")
        #expect(off.layer?.backgroundColor == nil)
        // The system must not also fill the bezel with the accent when on (macOS 26 does), or the accent symbol vanishes into it.
        let changeBackgroundMask: UInt = 8  // NSChangeBackgroundCellMask
        let fills = ((on.cell as? NSButtonCell)?.showsStateBy.rawValue ?? changeBackgroundMask) & changeBackgroundMask != 0
        #expect(!fills, "the on state is drawn by the button itself, so the symbol stays visible")
    }

    @Test func everyControlHasASymbolAndALabel() {
        let header = header(state(previous: true, next: true))
        let buttons: [(NSButton, String)] = [
            (header.previousFileButton, "Previous File"), (header.nextFileButton, "Next File"),
            (header.fileListButton, "Show File List"), (header.previousButton, "Previous Change"),
            (header.nextButton, "Next Change"),
        ]
        for (button, label) in buttons {
            #expect(button.image != nil, "\(label) has a symbol")
            #expect(button.accessibilityLabel() == label)
        }
        #expect(header.previousFileButton.toolTip == "Previous File")
        #expect(header.fileListButton.toolTip == "Show File List")
    }

    @Test func voiceOverReadsThePathAndTheHintOnlyWhereItOpensThePicker() {
        let available = header(state(previous: true, next: true))
        #expect(available.pathButton.accessibilityLabel() == "macos/Sources/Thing.swift")
        #expect(available.pathButton.accessibilityHelp() == "Changed Files")
        #expect(available.pathButton.accessibilityRole() == .button)
        #expect(!available.pathButton.refusesFirstResponder)

        let outside = header(LeoDiffFileNavigationState())
        #expect(outside.pathButton.accessibilityLabel() == "macos/Sources/Thing.swift")
        #expect(outside.pathButton.accessibilityHelp() == nil)
        #expect(outside.pathButton.accessibilityRole() == .staticText)
        #expect(outside.pathButton.refusesFirstResponder)
        #expect(outside.pathButton.action == nil)
    }

    @Test func thePathButtonKeepsTheTitleAndAsksForThePicker() {
        let header = header(state(previous: true, next: true))
        var anchor: NSView?
        header.onPickFile = { anchor = $0 }

        header.pathButton.performClick(nil)

        #expect(header.titleText == "macos/Sources/Thing.swift")
        #expect(anchor === header.pathButton)
    }

    @Test func theFileButtonsFireTheirCallbacks() {
        let header = header(state(previous: true, next: true))
        var fired: [String] = []
        header.onPreviousFile = { fired.append("previous") }
        header.onNextFile = { fired.append("next") }
        header.onToggleFileList = { fired.append("list") }

        header.previousFileButton.performClick(nil)
        header.nextFileButton.performClick(nil)
        header.fileListButton.performClick(nil)

        #expect(fired == ["previous", "next", "list"])
    }

    /// The path is what a reviewer reads first: however narrow the pane gets, it keeps a readable stretch.
    @Test func theNarrowestHeaderStillShowsAStretchOfThePath() {
        let header = header(state(previous: true, next: true))
        let width = Self.narrowWidth
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        header.frame = NSRect(x: 0, y: 0, width: width, height: LeoDiffFileHeaderView.height)
        window.contentView?.addSubview(header)

        header.layoutSubtreeIfNeeded()
        header.layoutSubtreeIfNeeded()

        #expect(header.pathButton.frame.width >= Self.readablePathWidth)
        window.close()
    }

    /// The least width the Changes pane is laid out at, and the path width worth reading (a folder and the start of a name).
    private static let narrowWidth: CGFloat = 640
    private static let readablePathWidth: CGFloat = 60
}
