import Foundation

/// Where an alert for an agent or chat thread goes.
public enum LeoAlertRoute: Equatable, Sendable {
    case toast, banner, none
}

public enum LeoAlertRouting {
    /// The thing the user is looking at never alerts; with Leo frontmost and a
    /// window to put it in the alert is a toast, otherwise a macOS banner.
    public static func route(
        isLeoFrontmost: Bool, hasVisibleLeoWindow: Bool, isTargetFocusedAndVisible: Bool
    ) -> LeoAlertRoute {
        if isTargetFocusedAndVisible { return .none }
        return isLeoFrontmost && hasVisibleLeoWindow ? .toast : .banner
    }

    /// Matches the daemon's push filter: a message from the agent (posts a
    /// `leo client` token makes included), not a system notice or a permission
    /// prompt, which mirrors a dialog the terminal can answer, unlike an ask.
    public static func chatAlertWorthy(_ message: LeoChatMessage) -> Bool {
        message.isFromAgent && message.kind != .system && message.kind != .permission
    }
}

extension LeoAttentionTransition {
    /// The toast an attention transition raises; nil for states that don't alert.
    public var toastKind: LeoToast.Kind? {
        switch to {
        case .needsInput: .needsInput
        case .finished: .finished
        case .errored: .errored
        case .working, .unknown: nil
        }
    }
}
