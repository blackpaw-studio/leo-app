import Foundation
import LeoKit
import Testing
import UIKit

@testable import Leo

@MainActor
struct ChatMarkdownTextTests {
    private let traits = UITraitCollection(preferredContentSizeCategory: .large)

    private func attributes(_ runs: [LeoMarkdownRun], style: ChatMarkdownText.Style = .body, traits: UITraitCollection? = nil) -> NSAttributedString {
        ChatMarkdownText.attributed(runs, style: style, traits: traits ?? self.traits)
    }

    @Test func allowedLinkCarriesLinkAttributeAndFilteredRunDoesNot() throws {
        let url = try #require(URL(string: "https://example.com"))
        let text = attributes([
            LeoMarkdownRun(text: "yes", link: url),
            LeoMarkdownRun(text: "no"),
        ])
        #expect(text.string == "yesno")
        #expect(text.attribute(.link, at: 0, effectiveRange: nil) as? URL == url)
        #expect(text.attribute(.link, at: 4, effectiveRange: nil) == nil)
    }

    @Test func strongAndEmphasisGiveBoldItalicFont() throws {
        let text = attributes([LeoMarkdownRun(text: "x", traits: [.strong, .emphasis])])
        let font = try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        #expect(font.fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(font.fontDescriptor.symbolicTraits.contains(.traitItalic))
    }

    @Test func fontGrowsWithAccessibilitySizes() throws {
        let large = attributes([LeoMarkdownRun(text: "x")])
        let huge = attributes([LeoMarkdownRun(text: "x")], traits: UITraitCollection(preferredContentSizeCategory: .accessibilityExtraLarge))
        let small = try #require(large.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        let big = try #require(huge.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)
        #expect(big.pointSize > small.pointSize)
    }

    // MARK: Appearance

    private func foreground(_ text: NSAttributedString, at index: Int = 0) -> UIColor? {
        text.attribute(.foregroundColor, at: index, effectiveRange: nil) as? UIColor
    }

    @Test func onAccentTextAndLinksAreWhiteAndUnderlined() throws {
        let url = try #require(URL(string: "https://example.com"))
        let text = ChatMarkdownText.attributed(
            [LeoMarkdownRun(text: "plain "), LeoMarkdownRun(text: "link", link: url), LeoMarkdownRun(text: "code", traits: .code)],
            style: .body, traits: traits, appearance: ChatMarkdownAppearance(palette: .onAccent, scale: .bubble))
        #expect(foreground(text) == .white)
        #expect(foreground(text, at: 6) == .white)
        #expect(text.attribute(.underlineStyle, at: 6, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(text.attribute(.backgroundColor, at: 10, effectiveRange: nil) as? UIColor != nil)
        #expect(text.attribute(.backgroundColor, at: 0, effectiveRange: nil) == nil)
    }

    @Test func standardAppearanceIsTheViewersUnchangedDefault() {
        let runs = [LeoMarkdownRun(text: "plain "), LeoMarkdownRun(text: "code", traits: .code)]
        let explicit = ChatMarkdownText.attributed(runs, style: .heading(1), traits: traits, appearance: .standard)
        #expect(explicit == attributes(runs, style: .heading(1)))
        #expect(foreground(explicit) == .label)
    }

    @Test func bubbleHeadingsAreSmallerThanDocumentHeadings() throws {
        func size(_ appearance: ChatMarkdownAppearance, level: Int) throws -> CGFloat {
            let text = ChatMarkdownText.attributed(
                [LeoMarkdownRun(text: "H")], style: .heading(level), traits: traits, appearance: appearance)
            return try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont).pointSize
        }
        let bubble = ChatMarkdownAppearance(palette: .standard, scale: .bubble)
        for level in 1...3 {
            #expect(try size(bubble, level: level) < size(.standard, level: level))
        }
        let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        #expect(try size(bubble, level: 4) == body)
    }

    /// A deeper heading is never larger than a shallower one, nor smaller than body text, at any text size.
    @Test(arguments: [
        UIContentSizeCategory.extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge, .extraExtraExtraLarge,
        .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge, .accessibilityExtraExtraLarge,
        .accessibilityExtraExtraExtraLarge,
    ])
    func headingSizesNeverIncreaseWithLevel(_ category: UIContentSizeCategory) throws {
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let body = UIFont.preferredFont(forTextStyle: .body, compatibleWith: traits).pointSize
        for appearance in [ChatMarkdownAppearance.standard, .bubble(isMine: false)] {
            let sizes = try (1...6).map { level -> CGFloat in
                let text = ChatMarkdownText.attributed(
                    [LeoMarkdownRun(text: "H")], style: .heading(level), traits: traits, appearance: appearance)
                return try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? UIFont).pointSize
            }
            #expect(sizes == sizes.sorted(by: >), "\(appearance) at \(category.rawValue): \(sizes)")
            if appearance.scale == .bubble { #expect(sizes.allSatisfy { $0 >= body }, "\(sizes) vs body \(body)") }
        }
    }
}
