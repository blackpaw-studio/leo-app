/// Decides whether a navigation-stack change on iPhone was the user going
/// back to the list, as opposed to the split view swapping the secondary
/// column under a programmatic `select(_:)`.
///
/// A swap can report a stack without the new secondary before UIKit has
/// pushed it (timing differs by device), so "the secondary is absent" alone
/// is not a pop. It is a pop only once the current secondary has been seen
/// on the stack and then went missing. That holds for a Back tap, a Back
/// swipe and a cancelled swipe (the secondary stays on the stack) with no
/// dependence on animation timing.
struct SelectionPopDetector: Equatable {
    enum Verdict: Equatable {
        /// Nothing is selected, so there is nothing to pop.
        case notApplicable
        /// The secondary is on the stack.
        case stillShown
        case popped
        /// The secondary is missing but this is not the user going back.
        case suppressed(reason: String)
    }

    private var hasBeenShown = false

    /// A new secondary was installed: it has not been shown yet.
    mutating func secondaryReplaced() {
        hasBeenShown = false
    }

    /// The current secondary was seen on the iPhone stack.
    mutating func secondaryObserved() {
        hasBeenShown = true
    }

    mutating func evaluate(isSecondaryOnStack: Bool, hasSelection: Bool, transitionsInFlight: Int) -> Verdict {
        guard hasSelection else { return .notApplicable }
        if isSecondaryOnStack {
            secondaryObserved()
            return .stillShown
        }
        if transitionsInFlight > 0 { return .suppressed(reason: "sizeTransition") }
        return hasBeenShown ? .popped : .suppressed(reason: "secondaryNotYetShown")
    }
}
