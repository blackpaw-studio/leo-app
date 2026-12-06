import Foundation

/// Blame answers that outlive a diff view's header rebuilds: typing re-diffs
/// the file and rebuilds the headers (and their origins), and a committed
/// hunk's HEAD lines don't move with it. Answers are kept per HEAD text and
/// HEAD-side line range for one file (the view starts a new cache per
/// file); a different HEAD starts over. Failures aren't kept.
@MainActor
final class LeoDiffBlameCache {
    private var head: String?
    private var shas: [ClosedRange<Int>: String] = [:]

    /// Answers for `head`'s lines from now on (a new HEAD forgets the old).
    func use(head: String?) {
        guard head != self.head else { return }
        self.head = head
        shas = [:]
    }

    subscript(lines: ClosedRange<Int>) -> String? {
        get { shas[lines] }
        set { shas[lines] = newValue }
    }
}
