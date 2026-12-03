import Foundation

/// The Focus style's card/helpers split. The focus agent comes from the
/// stored manual order, not the displayed one, so a section sorted by
/// Activity or Status never hops the card between agents as they work.
public enum LeoSectionFocus {
    /// - `stored`: the section's `agents` (manual order).
    /// - `shown`: the visible members in the section's sorted order (an agent
    ///   in Needs You, or since deleted, is absent).
    /// - Returns the first stored member that is shown as the focus, and the
    ///   rest of `shown`, in order, as helpers.
    public static func split(stored: [String], shown: [String]) -> (focus: String?, helpers: [String]) {
        let visible = Set(shown)
        let focus = stored.first { visible.contains($0) }
        return (focus, shown.filter { $0 != focus })
    }
}
