import Foundation
import LeoKit

/// What VoiceOver reads for the styles that draw an agent as one small
/// element (chip, tile, focus card): the display name is the label; the state,
/// the unread count, the progress, the detail line and the dispatch count are
/// the value.
enum LeoAgentAccessibility {
    static func label(name: String, isFocus: Bool = false) -> String {
        isFocus ? "\(name), focus agent" : name
    }

    static func value(
        row: LeoAgentRow, error: String?, unreadCount: Int, dispatches: LeoDispatchCount? = nil, now: Date? = nil
    ) -> String {
        let presentation = LeoAgentRowPresentation(row: row, error: error, now: now)
        let progress = presentation.task?.spokenValue
        // A task's detail line is its progress, which the value already speaks.
        let detail: String? = {
            if case .progress = presentation.detail, progress != nil { return nil }
            return presentation.detail.text
        }()
        return [
            presentation.state.accessibilityLabel,
            unreadCount > 0 ? "\(unreadCount) unread" : nil,
            progress,
            detail,
            dispatches?.spoken,
        ].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
