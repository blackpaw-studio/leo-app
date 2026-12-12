import Foundation
import LeoKit

/// What the Changes menu items read: the window's front pane shows a file's diff, where that file
/// sits among the changed files, and how many hunks it has.
struct LeoChangesMenuState: Equatable {
    /// The Changes tab is in front and a file's diff is showing.
    var isDiffShown: Bool
    var navigation: LeoChangedFileNavigation
    var hunkCount: Int
}

/// View ▸ Previous/Next File and Previous/Next Change.
enum LeoChangesMenuCommands {
    enum Command: CaseIterable {
        case previousFile, nextFile, previousChange, nextChange
    }

    /// `state` is nil when the front pane has no Changes diff at all.
    static func isEnabled(_ command: Command, in state: LeoChangesMenuState?) -> Bool {
        guard let state, state.isDiffShown else { return false }
        switch command {
        case .previousFile: return state.navigation.previous != nil
        case .nextFile: return state.navigation.next != nil
        case .previousChange, .nextChange: return state.hunkCount > 0
        }
    }
}
