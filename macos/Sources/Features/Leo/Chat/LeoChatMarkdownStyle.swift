import LeoKit
import SwiftUI

/// How chat Markdown is styled: pure, so it is testable without a view.
/// Your own bubbles are accent-filled, so links turn white and underlined and
/// code, quotes and rules sit on translucent white instead of the tint.
enum LeoChatMarkdownStyle {
    struct HeadingStyle: Equatable {
        let size: CGFloat
        let weight: Font.Weight
        var font: Font { .system(size: size, weight: weight) }
    }

    /// The chat bubble's text size (the system control size on macOS).
    static let bodySize: CGFloat = 13
    static let codeSize: CGFloat = 12
    static let translucentOpacity = 0.22

    /// H1 to H3 scaled down to suit a bubble; H4 and below are bold body text.
    static func headingStyle(level: Int) -> HeadingStyle {
        switch level {
        case ...1: HeadingStyle(size: 16, weight: .bold)
        case 2: HeadingStyle(size: 15, weight: .bold)
        case 3: HeadingStyle(size: bodySize, weight: .semibold)
        default: HeadingStyle(size: bodySize, weight: .bold)
        }
    }

    static func attributed(_ runs: [LeoMarkdownRun], isMine: Bool) -> AttributedString {
        var result = AttributedString()
        for run in runs {
            var piece = AttributedString(run.text)
            var intent: InlinePresentationIntent = []
            if run.traits.contains(.emphasis) { intent.insert(.emphasized) }
            if run.traits.contains(.strong) { intent.insert(.stronglyEmphasized) }
            if run.traits.contains(.code) { intent.insert(.code) }
            if run.traits.contains(.strikethrough) { intent.insert(.strikethrough) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            piece.link = run.link
            result += piece
        }
        return styleInline(result, isMine: isMine)
    }

    /// The own-bubble treatment on an already-attributed text.
    static func styleInline(_ source: AttributedString, isMine: Bool) -> AttributedString {
        guard isMine else { return source }
        var attributed = source
        for run in source.runs {
            if run.link != nil {
                attributed[run.range].underlineStyle = .single
                attributed[run.range].foregroundColor = .white
            }
            if run.inlinePresentationIntent?.contains(.code) == true {
                attributed[run.range].backgroundColor = Color.white.opacity(translucentOpacity)
            }
        }
        return attributed
    }

    // MARK: Block colours

    static func blockFill(isMine: Bool) -> Color {
        isMine ? Color.white.opacity(translucentOpacity) : Color.primary.opacity(0.06)
    }

    static func hairline(isMine: Bool) -> Color {
        isMine ? Color.white.opacity(0.4) : Color(nsColor: .separatorColor)
    }

    static func quoteBar(isMine: Bool) -> Color {
        isMine ? Color.white.opacity(0.6) : Color.secondary.opacity(0.5)
    }
}
