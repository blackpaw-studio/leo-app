import LeoKit

/// Why a view is about to reveal hidden text, for the owner deciding what
/// to do (folds, plan decision 3). Diff views reveal for every reason.
enum LeoRevealReason: Equatable {
    /// An edit is about to change the hidden text or join it to a visible
    /// line. The view reveals it whatever the owner does: no edit ever lands
    /// in hidden text.
    case edit
    /// A click on its pill, or VoiceOver pressing it.
    case pointer
    /// The selection settled inside it. `isUserMove` is a caret the user
    /// moved there (an arrow key: a fold stays shut and the caret steps past
    /// it); otherwise a jump put a selection there (a find match, go to line).
    case selection(isUserMove: Bool)
}

/// The owner is told a hidden range is being reached.
struct LeoRevealRequest: Equatable {
    let hidden: LeoTextProjection.HiddenRange
    /// The lines the view was asked to reveal (a selection's, an edit's).
    let lines: ClosedRange<Int>
    let reason: LeoRevealReason
}

extension LeoTextProjection.HiddenRange {
    /// The line whose row stands for the range: the placeholder row's own
    /// first line, or the host line above an inline range (its lines have
    /// no row of their own).
    var rowLine: Int { presentation == .inline ? lines.lowerBound - 1 : lines.lowerBound }

    /// The range's lines as a closed range (it is never empty).
    var closedLines: ClosedRange<Int> { lines.lowerBound...(lines.upperBound - 1) }
}
