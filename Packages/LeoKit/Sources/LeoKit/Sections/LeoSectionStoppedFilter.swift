import Foundation

/// The "Hide Stopped" split both apps share. Each app decides what "stopped"
/// means for one of its agents; this only applies the rule.
public enum LeoSectionStoppedFilter {
    /// - `members`: the section's agents, in any order (the order is kept).
    /// - `isStopped`: the app's resolved stopped tier. Moved agents count on the Mac.
    /// - `keep`: agents that always stay shown, such as the selected agent
    ///   and any the user has revealed.
    /// - Returns the members to show and how many stopped, unkept ones were hidden.
    public static func split<Member: Hashable>(
        members: [Member], isStopped: (Member) -> Bool, keep: Set<Member>
    ) -> (shown: [Member], hiddenCount: Int) {
        let shown = members.filter { keep.contains($0) || !isStopped($0) }
        return (shown, members.count - shown.count)
    }
}
