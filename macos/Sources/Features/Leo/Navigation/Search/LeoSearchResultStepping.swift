/// Who answers ⌘G/⇧⌘G (plan decision 10): the Search navigator steps its results while it holds
/// the keyboard, or while the editor does with its own find bar closed and Search the navigator
/// in use (the user just opened a result). Otherwise the editor's finder, or a focused terminal's
/// Ghostty search, keeps them.
enum LeoSearchResultStepping {
    enum Focus: Equatable {
        case searchNavigator
        case editor(findBarShown: Bool)
        /// A terminal, or anything else.
        case other
    }

    static func steps(focus: Focus, searchIsLastNavigator: Bool, hasResults: Bool) -> Bool {
        guard hasResults else { return false }
        switch focus {
        case .searchNavigator: return true
        case .editor(let findBarShown): return searchIsLastNavigator && !findBarShown
        case .other: return false
        }
    }
}

/// The window (its controller) that can step the Search navigator's results for an editor's ⌘G.
@MainActor protocol LeoSearchResultStepper: AnyObject {
    func stepSearchResults(forward: Bool, findBarShown: Bool) -> Bool
}
