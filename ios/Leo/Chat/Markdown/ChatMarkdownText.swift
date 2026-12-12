import LeoKit
import UIKit

/// How Markdown is drawn: the document viewer's own look (`.standard`,
/// `.document`) or inside a chat bubble, where text sits on the accent fill
/// (`.onAccent`: white text, translucent white fills) and headings are scaled down.
struct ChatMarkdownAppearance: Equatable {
    enum Palette: Equatable { case standard, onAccent }
    enum Scale: Equatable { case document, bubble }

    var palette: Palette = .standard
    var scale: Scale = .document

    static let standard = ChatMarkdownAppearance()

    /// A chat bubble's look: your own bubbles are accent-filled.
    static func bubble(isMine: Bool) -> ChatMarkdownAppearance {
        ChatMarkdownAppearance(palette: isMine ? .onAccent : .standard, scale: .bubble)
    }

    var isOnAccent: Bool { palette == .onAccent }

    /// Code blocks and table headers. A bubble's own fill is `secondarySystemBackground`,
    /// so inside one they need a different shade to show.
    var codeFill: UIColor {
        if isOnAccent { return Self.translucentWhite }
        return scale == .bubble ? .tertiarySystemFill : .secondarySystemBackground
    }

    var tableHeaderFill: UIColor {
        if isOnAccent { return Self.translucentWhite }
        return scale == .bubble ? .systemGray5 : .secondarySystemBackground
    }
    /// Fills for code, table headers and the like: translucent white on the accent bubble.
    static let translucentWhite = UIColor.white.withAlphaComponent(0.22)
    static let hairlineWhite = UIColor.white.withAlphaComponent(0.4)
    static let dimWhite = UIColor.white.withAlphaComponent(0.8)
}

/// Turns parsed inline runs into attributed text. Fonts follow Dynamic Type;
/// colors are dynamic so light and dark switch without a refresh. The `.link`
/// attribute comes only from `run.link`, which the parser has already
/// filtered through the link allowlist.
enum ChatMarkdownText {
    enum Style: Equatable { case body, heading(Int), tableHeader, quote }

    private static let codeBaseSize: CGFloat = 15

    static func attributed(
        _ runs: [LeoMarkdownRun], style: Style, traits: UITraitCollection, appearance: ChatMarkdownAppearance = .standard
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in runs {
            result.append(NSAttributedString(string: run.text, attributes: attributes(for: run, style: style, traits: traits, appearance: appearance)))
        }
        return result
    }

    // MARK: Fonts

    private static func baseFont(_ style: Style, traits: UITraitCollection, scale: ChatMarkdownAppearance.Scale) -> UIFont {
        switch style {
        case .body, .quote:
            return .preferredFont(forTextStyle: .body, compatibleWith: traits)
        case .tableHeader:
            return weighted(.body, .semibold, traits: traits)
        case .heading(let level) where scale == .bubble:
            return bubbleHeading(level, traits: traits)
        case .heading(let level):
            switch level {
            case 1: return weighted(.title1, .bold, traits: traits)
            case 2: return weighted(.title2, .bold, traits: traits)
            case 3: return weighted(.title3, .semibold, traits: traits)
            case 4: return weighted(.headline, .semibold, traits: traits)
            case 5: return weighted(.subheadline, .semibold, traits: traits)
            default: return weighted(.footnote, .semibold, traits: traits)
            }
        }
    }

    /// Smaller than the document's, to suit a bubble. Sizes never grow with the
    /// level and never drop below body text; H3 and below differ by weight alone.
    private static func bubbleHeading(_ level: Int, traits: UITraitCollection) -> UIFont {
        switch level {
        case ...1: weighted(.title2, .bold, traits: traits)
        case 2: weighted(.title3, .bold, traits: traits)
        case 3: weighted(.body, .semibold, traits: traits)
        default: weighted(.body, .bold, traits: traits)
        }
    }

    private static func weighted(_ textStyle: UIFont.TextStyle, _ weight: UIFont.Weight, traits: UITraitCollection) -> UIFont {
        let size = UIFont.preferredFont(forTextStyle: textStyle, compatibleWith: traits).pointSize
        return .systemFont(ofSize: size, weight: weight)
    }

    static func monospacedFont(traits: UITraitCollection) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(
            for: .monospacedSystemFont(ofSize: codeBaseSize, weight: .regular),
            compatibleWith: traits
        )
    }

    private static func font(for run: LeoMarkdownRun, style: Style, traits: UITraitCollection, scale: ChatMarkdownAppearance.Scale) -> UIFont {
        let base = run.traits.contains(.code) ? monospacedFont(traits: traits) : baseFont(style, traits: traits, scale: scale)
        var symbolic = base.fontDescriptor.symbolicTraits
        if run.traits.contains(.strong) { symbolic.insert(.traitBold) }
        if run.traits.contains(.emphasis) || run.traits.contains(.image) { symbolic.insert(.traitItalic) }
        guard symbolic != base.fontDescriptor.symbolicTraits,
              let descriptor = base.fontDescriptor.withSymbolicTraits(symbolic) else { return base }
        return UIFont(descriptor: descriptor, size: base.pointSize)
    }

    // MARK: Attributes

    private static func attributes(
        for run: LeoMarkdownRun, style: Style, traits: UITraitCollection, appearance: ChatMarkdownAppearance
    ) -> [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(for: run, style: style, traits: traits, scale: appearance.scale),
            .foregroundColor: foreground(for: run, style: style, appearance: appearance),
        ]
        if run.traits.contains(.code) {
            attributes[.backgroundColor] = appearance.isOnAccent ? ChatMarkdownAppearance.translucentWhite : UIColor.tertiarySystemFill
        }
        if run.traits.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let link = run.link {
            attributes[.link] = link
            // Text views recolour links with `linkTextAttributes`; these cover non-UITextView drawing too.
            if appearance.isOnAccent { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        }
        return attributes
    }

    private static func foreground(for run: LeoMarkdownRun, style: Style, appearance: ChatMarkdownAppearance) -> UIColor {
        let isDim = run.traits.contains(.image) || style == .quote
        if appearance.isOnAccent { return isDim ? ChatMarkdownAppearance.dimWhite : .white }
        return isDim ? .secondaryLabel : .label
    }
}
