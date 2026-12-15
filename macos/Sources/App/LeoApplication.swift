import AppKit

/// Leo's `NSApplication`. WebKit hands a key the page left unhandled back
/// to `sendEvent`, where every event monitor -- the app's shortcuts and
/// keybindings among them -- key equivalent, menu and window would see
/// it. Keys the agent synthesized stop here instead, before any of those.
@objc(LeoApplication) final class LeoApplication: NSApplication {
    private let syntheticInputs = NSHashTable<LeoSyntheticInput>.weakObjects()

    /// Keys `input` synthesized that come back to `sendEvent` go to it,
    /// and nowhere else.
    func routeResentKeys(to input: LeoSyntheticInput) {
        syntheticInputs.add(input)
    }

    /// Ends app-owned sheets before a quit; true when one was up. AppKit's
    /// `terminate:` refuses while a sheet is attached to a window -- it
    /// brings the sheet forward and never asks the app delegate -- which
    /// would also stall Sparkle's install-on-quit relaunch.
    var endSheetsForQuit: (@MainActor () -> Bool)?

    override func terminate(_ sender: Any?) {
        guard endSheetsForQuit?() == true else { return super.terminate(sender) }
        // The sheet is detaching: ask AppKit again once it has.
        DispatchQueue.main.async { [weak self] in self?.quitNow(sender) }
    }

    private func quitNow(_ sender: Any?) { super.terminate(sender) }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, syntheticInputs.allObjects.contains(where: { $0.absorbResent(event) }) { return }
        super.sendEvent(event)
    }
}
