/// Why something is being shown in a window. Task-local, so a `Task` started
/// by the show (an attach, however late it finishes) inherits it.
enum LeoShowCause: Equatable, Sendable {
    /// A deliberate show: the default, so a new show path records.
    case user
    /// ⌃Tab / ⌃⇧Tab: a row passed over quickly isn't kept.
    case rowStep
    /// Launch restore, or a neighbour taking over: adds no step.
    case automatic
    /// Back or Forward asked for in `origin`: moves that window's position.
    case history(origin: LeoWindowID, LeoNavigationHistory.Direction)

    @TaskLocal static var current: Self = .user
}
