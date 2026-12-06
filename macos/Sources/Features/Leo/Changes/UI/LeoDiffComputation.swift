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

    /// Works the diff out on a detached task (the production `compute`).
    static func detached(_ input: LeoDiffInput) async -> LeoDiffComputation {
        await Task.detached(priority: .userInitiated) { LeoDiffComputation(input) }.value
    }
}
