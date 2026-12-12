import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor @Suite struct LeoChatMarkdownStyleTests {
    private let link = URL(string: "https://example.com")

    private func runs() -> [LeoMarkdownRun] {
        [
            LeoMarkdownRun(text: "see "),
            LeoMarkdownRun(text: "docs", link: link),
            LeoMarkdownRun(text: " and "),
            LeoMarkdownRun(text: "code", traits: .code),
        ]
    }

    private func attribute<T>(_ text: String, in attributed: AttributedString, _ keyPath: KeyPath<AttributedSubstring, T?>) -> T? {
        attributed.range(of: text).flatMap { attributed[$0][keyPath: keyPath] }
    }

    @Test func ownBubbleLinksAreWhiteAndUnderlinedAndCodeHasABackground() {
        let attributed = LeoChatMarkdownStyle.attributed(runs(), isMine: true)
        #expect(attribute("docs", in: attributed, \.link) == link)
        #expect(attribute("docs", in: attributed, \.underlineStyle) == .single)
        #expect(attribute("docs", in: attributed, \.foregroundColor) == .white)
        #expect(attribute("code", in: attributed, \.backgroundColor) != nil)
        #expect(attribute("see ", in: attributed, \.backgroundColor) == nil)
    }

    @Test func agentBubbleLinksKeepTheDefaultTint() {
        let attributed = LeoChatMarkdownStyle.attributed(runs(), isMine: false)
        #expect(attribute("docs", in: attributed, \.link) == link)
        #expect(attribute("docs", in: attributed, \.foregroundColor) == nil)
        #expect(attribute("docs", in: attributed, \.underlineStyle) == nil)
        #expect(attribute("code", in: attributed, \.backgroundColor) == nil)
    }

    @Test func inlineTraitsSurviveAsPresentationIntents() throws {
        let styled = LeoChatMarkdownStyle.attributed(
            [LeoMarkdownRun(text: "b", traits: [.strong, .emphasis]), LeoMarkdownRun(text: "s", traits: .strikethrough)], isMine: false)
        let strong = try #require(attribute("b", in: styled, \.inlinePresentationIntent))
        #expect(strong.contains(.stronglyEmphasized) && strong.contains(.emphasized))
        #expect(attribute("s", in: styled, \.inlinePresentationIntent)?.contains(.strikethrough) == true)
    }

    @Test func headingsShrinkWithLevelAndFourAndBelowAreBoldBodySize() {
        let sizes = (1...4).map { LeoChatMarkdownStyle.headingStyle(level: $0).size }
        #expect(sizes == sizes.sorted(by: >))
        let four = LeoChatMarkdownStyle.headingStyle(level: 4)
        #expect(four.size == LeoChatMarkdownStyle.bodySize)
        #expect(four.weight == .bold)
        #expect(LeoChatMarkdownStyle.headingStyle(level: 6) == four)
        #expect(LeoChatMarkdownStyle.headingStyle(level: 1).size > LeoChatMarkdownStyle.bodySize)
    }

    /// A deeper heading is never bigger than a shallower one, nor smaller than body text.
    @Test func headingSizesNeverIncreaseWithLevel() {
        let sizes = (1...6).map { LeoChatMarkdownStyle.headingStyle(level: $0).size }
        #expect(sizes == sizes.sorted(by: >), "\(sizes)")
        #expect(sizes.allSatisfy { $0 >= LeoChatMarkdownStyle.bodySize })
    }
}
