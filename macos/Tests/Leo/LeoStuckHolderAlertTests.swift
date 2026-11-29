import AppKit
import Foundation
import Testing

@testable import Ghostty

struct LeoStuckHolderAlertTests {
    @Test func theAlertNamesTheStuckProcessAndOffersForceQuit() {
        let content = LeoStuckHolderAlert(pid: 4242)

        #expect(content.informativeText.contains("4242"))
        #expect(LeoStuckHolderAlert.buttons.map(\.title).contains("Force Quit the Old Copy"))
    }

    /// Return must never be the destructive button.
    @MainActor
    @Test func theDefaultButtonKeepsWaiting() {
        let alert = LeoStuckHolderAlert(pid: 1).makeAlert()

        #expect(alert.buttons.first?.title == "Keep Waiting")
        #expect(alert.buttons.first?.keyEquivalent == "\r")
        #expect(LeoStuckHolderAlert.choice(forButtonAt: 0) == .keepWaiting)
    }

    @Test func eachButtonMapsToItsChoice() {
        #expect(LeoStuckHolderAlert.buttons.map(\.choice) == [.keepWaiting, .forceQuit, .quit])
        #expect(LeoStuckHolderAlert.choice(forButtonAt: 1) == .forceQuit)
        #expect(LeoStuckHolderAlert.choice(forButtonAt: 2) == .quit)
    }

    @Test(arguments: [-1, 3, 99])
    func anUnknownButtonQuitsInsteadOfKilling(index: Int) {
        #expect(LeoStuckHolderAlert.choice(forButtonAt: index) == .quit)
    }

    /// The alert is closed (`abortModal`) when the old copy exits while it's
    /// up: that's the moment to start, never to quit.
    @Test func anAlertAbortedBecauseTheOldCopyExitedKeepsWaiting() {
        #expect(LeoStuckHolderAlert.choice(for: .abort) == .keepWaiting)
        #expect(LeoStuckHolderAlert.choice(for: .alertFirstButtonReturn) == .keepWaiting)
        #expect(LeoStuckHolderAlert.choice(for: .alertSecondButtonReturn) == .forceQuit)
        #expect(LeoStuckHolderAlert.choice(for: .alertThirdButtonReturn) == .quit)
    }
}
