import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Up and Down through the sidebar's tile agents. The list steps only through
/// rows it tags, and a tile has none, so this watches the two keys while focus
/// is in the sidebar's list and hands `LeoSidebarKeyStep`'s answer back:
/// `handle` returns true when it consumed the key.
struct LeoSidebarArrowKeys: NSViewRepresentable {
    /// The dispatch popover's keys, offered first.
    var popover: (LeoDispatchPopoverKeys.Key) -> Bool = { _ in false }
    let handle: (LeoSidebarKeyStep.Direction) -> Bool

    func makeNSView(context: Context) -> LeoSidebarArrowKeysView { LeoSidebarArrowKeysView() }

    func updateNSView(_ view: LeoSidebarArrowKeysView, context: Context) {
        view.popover = popover
        view.handle = handle
    }
}

final class LeoSidebarArrowKeysView: NSView {
    var popover: (LeoDispatchPopoverKeys.Key) -> Bool = { _ in false }
    var handle: (LeoSidebarKeyStep.Direction) -> Bool = { _ in false }
    private var monitor: Any?

    private static let upArrowKeyCode: UInt16 = 126
    private static let downArrowKeyCode: UInt16 = 125
    private static let excludedModifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]

    /// The direction `event` presses, with no ⇧⌃⌥⌘ held; nil for any other key.
    static func direction(of event: NSEvent) -> LeoSidebarKeyStep.Direction? {
        guard event.type == .keyDown, event.modifierFlags.isDisjoint(with: excludedModifiers) else { return nil }
        switch event.keyCode {
        case upArrowKeyCode: return .up
        case downArrowKeyCode: return .down
        default: return nil
        }
    }

    /// The popover key `event` presses, with no ⇧⌃⌥⌘ held; nil for any other.
    static func popoverKey(of event: NSEvent) -> LeoDispatchPopoverKeys.Key? {
        guard event.type == .keyDown, event.modifierFlags.isDisjoint(with: excludedModifiers) else { return nil }
        switch Int(event.keyCode) {
        case kVK_UpArrow: return .up
        case kVK_DownArrow: return .down
        case kVK_LeftArrow: return .left
        case kVK_RightArrow: return .right
        case kVK_Return, kVK_ANSI_KeypadEnter: return .returnKey
        default: return nil
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let key = Self.popoverKey(of: event), isListFocused(event) else { return event }
            if popover(key) { return nil }
            guard let direction = Self.direction(of: event), handle(direction) else { return event }
            return nil
        }
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    /// Focus is on a view of this sidebar's list: not the search field's
    /// editor (its arrows move the caret), not a terminal.
    private func isListFocused(_ event: NSEvent) -> Bool {
        guard let window, event.window === window, let responder = window.firstResponder as? NSView, !(responder is NSText) else {
            return false
        }
        var ancestor: NSView? = superview
        while let view = ancestor, !String(describing: type(of: view)).hasPrefix("NSHostingView") {
            ancestor = view.superview
        }
        guard let host = ancestor else { return false }
        return responder.isDescendant(of: host)
    }
}
