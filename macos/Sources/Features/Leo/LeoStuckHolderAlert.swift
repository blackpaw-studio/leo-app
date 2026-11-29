import AppKit
import Foundation

/// What the "old copy is still quitting" alert says and which button means
/// what (B-479). Shown when a copy launched during a quit has waited for the
/// old one to end for `LeoSingleInstance.exitWaitTimeout` and it hasn't, so
/// the launch never looks frozen. Nothing happens on a timer: killing the old
/// copy, waiting on, or giving up is the user's call (VISION 5).
struct LeoStuckHolderAlert: Equatable {
    let messageText = "Leo can’t start yet"
    let informativeText: String

    /// Buttons in display order; the first is the default (Return).
    static let buttons: [(title: String, choice: LeoStuckHolderChoice)] = [
        ("Keep Waiting", .keepWaiting),
        ("Force Quit the Old Copy", .forceQuit),
        ("Quit", .quit),
    ]

    init(pid: pid_t) {
        informativeText = "The previous copy of Leo (process \(pid)) is still quitting. "
            + "You can keep waiting for it, or force quit it and start now; "
            + "force quitting loses anything that copy hadn’t saved."
    }

    /// The choice for the button at `index` in `buttons` order; Quit for an
    /// unknown one, so a stray response never kills anything.
    static func choice(forButtonAt index: Int) -> LeoStuckHolderChoice {
        buttons.indices.contains(index) ? buttons[index].choice : .quit
    }

    @MainActor
    func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = messageText
        alert.informativeText = informativeText
        for button in Self.buttons { alert.addButton(withTitle: button.title) }
        return alert
    }

    /// The choice for a `runModal` response: `.abort` -- the alert closed
    /// because the old copy exited while it was up -- keeps waiting, which
    /// finds that copy gone and starts; a button maps by its position.
    static func choice(for response: NSApplication.ModalResponse) -> LeoStuckHolderChoice {
        guard response != .abort else { return .keepWaiting }
        return choice(forButtonAt: response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue)
    }

    /// Runs the alert modally.
    @MainActor
    func run() -> LeoStuckHolderChoice {
        Self.choice(for: makeAlert().runModal())
    }
}
