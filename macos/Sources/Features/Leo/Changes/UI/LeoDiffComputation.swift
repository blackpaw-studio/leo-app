import Foundation
import LeoKit

/// What a diff is worked out from: a snapshot of both texts, git's hunks,
/// and the layout options, so the work can run off the main actor.
struct LeoDiffInput: Equatable, Sendable {
    let gitHunks: [LeoHunk]
    let oldText: String
    let newText: String
    let hideWhitespace: Bool
    let options: LeoSideBySideLayout.Options
}

extension LeoDiffInput {
    /// Whether `other` differs from this snapshot at most in the comment gaps asked for.
    func differsOnlyInGaps(from other: LeoDiffInput) -> Bool {
        var options = other.options
        options.comments = self.options.comments
        return LeoDiffInput(
            gitHunks: other.gitHunks, oldText: other.oldText, newText: other.newText, hideWhitespace: other.hideWhitespace,
            options: options) == self
    }
}

/// A diff worked out from one snapshot: its hunks (git's while they still
/// describe the texts, else rebuilt), the side-by-side layout, intra-line
/// highlights and the longest lines. Each is a whole-text pass, which is
/// why an edit's recompute runs this on a detached task.
struct LeoDiffComputation: Sendable {
    let hunks: [LeoHunk]
    let layout: LeoSideBySideLayout
    let oldTokens: [Int: LeoDiffLineTokens]
    let newTokens: [Int: LeoDiffLineTokens]
    let longestLines: (old: Int, new: Int)

    init(_ input: LeoDiffInput) {
        hunks = LeoDiffHunks.resolve(input.gitHunks, old: input.oldText, new: input.newText, hideWhitespace: input.hideWhitespace)
        layout = LeoSideBySideLayout(
            hunks: hunks, oldLineCount: LeoSideBySideLayout.gitLineCount(of: input.oldText),
            newLineCount: LeoSideBySideLayout.gitLineCount(of: input.newText), options: input.options)
        let tokens = LeoDiffTokens.tokens(for: layout.pairs, old: input.oldText, new: input.newText)
        oldTokens = tokens.old
        newTokens = tokens.new
        longestLines = (LeoDiffTokens.longestLine(input.oldText), LeoDiffTokens.longestLine(input.newText))
    }

    private init(
        hunks: [LeoHunk], layout: LeoSideBySideLayout, oldTokens: [Int: LeoDiffLineTokens], newTokens: [Int: LeoDiffLineTokens],
        longestLines: (old: Int, new: Int)
    ) {
        self.hunks = hunks
        self.layout = layout
        self.oldTokens = oldTokens
        self.newTokens = newTokens
        self.longestLines = longestLines
    }

    /// The same diff with other comment gaps: only the layout is built again, from the hunks already
    /// worked out (a gap's height moves no line pair, so the highlights stand).
    func replacingGaps(in input: LeoDiffInput) -> LeoDiffComputation {
        LeoDiffComputation(
            hunks: hunks,
            layout: LeoSideBySideLayout(
                hunks: hunks, oldLineCount: LeoSideBySideLayout.gitLineCount(of: input.oldText),
                newLineCount: LeoSideBySideLayout.gitLineCount(of: input.newText), options: input.options),
            oldTokens: oldTokens, newTokens: newTokens, longestLines: longestLines)
    }

    /// Works the diff out on a detached task (the production `compute`).
    static func detached(_ input: LeoDiffInput) async -> LeoDiffComputation {
        await Task.detached(priority: .userInitiated) { LeoDiffComputation(input) }.value
    }
}
